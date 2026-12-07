// THINK FAST Cloud Functions.
//
// submitScore is the only way onto a leaderboard: it replays the submitted
// answers, recomputes the score and records it only if it matches.
// deleteAccount removes a player and all their data (an App Store and
// Google Play requirement). verifyPurchase confirms in-app purchases with
// Google Play / the App Store before granting them. getWallet, buyItems
// and spendItems keep each player's coins and power-ups.
import { join } from 'node:path';

import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore, type Firestore, type Transaction } from 'firebase-admin/firestore';
import { defineBoolean, defineSecret, defineString } from 'firebase-functions/params';
import { logger } from 'firebase-functions/v2';
import { GoogleAuth } from 'google-auth-library';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import {
  InvalidPurchaseError,
  isEntitlementProduct,
  makeAppleJwt,
  parsePurchaseRequest,
  PRODUCTS,
  StoreUnavailableError,
  verifyAppStore,
  verifyGooglePlay,
  type HttpGet,
  type PurchaseCheck,
} from './purchases';
import { InvalidRunError, loadBank } from './questions';
import { replay } from './replay';
import { boardIdFor, isCurrentDay, parseSubmission, publicName } from './submission';
import {
  anyUses,
  applySpend,
  buyItems as buyWithCoins,
  COIN_PACKS,
  covers,
  NotEnoughCoinsError,
  parseBuy,
  parseSpend,
  readRecordedUses,
  readWallet,
  starterWallet,
  usesInRun,
  WalletError,
  type Wallet,
} from './wallet';

initializeApp();

// The app's question bank, copied in by `npm run build`.
const bank = loadBank(join(__dirname, '..', '..', 'data', 'questions'));

/**
 * Refuse calls without a valid App Check token. Off by default so the
 * functions work before App Check is registered; turn on (ENFORCE_APP_CHECK
 * = true in functions/.env) once Play Integrity / App Attest are set up.
 */
const ENFORCE_APP_CHECK = defineBoolean('ENFORCE_APP_CHECK', { default: false });

function requireApp(request: { app?: unknown }): void {
  if (ENFORCE_APP_CHECK.value() && !request.app) {
    throw new HttpsError('failed-precondition', 'Please update the game from the store.');
  }
}

/** A run can't have been played faster than real time allows. */
const REAL_TIME_SLACK = 0.9;

export const submitScore = onCall(
  { region: 'us-central1', maxInstances: 10, timeoutSeconds: 20 },
  async (request) => {
    const auth = request.auth;
    if (!auth) throw new HttpsError('unauthenticated', 'Sign in to submit scores.');
    requireApp(request);
    const uid = auth.uid;

    let submission;
    let result;
    try {
      submission = parseSubmission(request.data);
      result = replay(submission.mode, submission.answers, bank, submission.revivedAt);
    } catch (error) {
      if (error instanceof InvalidRunError) {
        logger.warn('Rejected run', { uid, reason: error.message });
        throw new HttpsError('invalid-argument', 'This score could not be verified.');
      }
      throw error;
    }
    if (result.score !== submission.score) {
      logger.warn('Score mismatch', { uid, claimed: submission.score, replayed: result.score });
      throw new HttpsError('invalid-argument', 'This score could not be verified.');
    }
    const now = new Date();
    if (submission.mode === 'daily' && !isCurrentDay(submission.day, now)) {
      throw new HttpsError('failed-precondition', 'That daily challenge has closed.');
    }

    const boardId = boardIdFor(submission);
    const isAnonymous = auth.token.firebase?.sign_in_provider === 'anonymous';
    const name = publicName(uid, isAnonymous, auth.token.name);
    const db = getFirestore();
    const entryRef = db.doc(`leaderboards/${boardId}/entries/${uid}`);
    // Server-only bookkeeping; security rules deny all client access.
    const stateRef = db.doc(`serverState/${uid}`);
    // Power-ups must have been paid for (reported by spendItems) first.
    const needed = usesInRun(submission.answers, submission.revivedAt);
    const usesRef = anyUses(needed)
      ? submission.gameId === undefined
        ? null
        : gameUsesRef(db, uid, submission.gameId)
      : undefined;
    if (usesRef === null) {
      logger.warn('Power-ups without a game id', { uid });
      throw new HttpsError('invalid-argument', 'This score could not be verified.');
    }

    const best = await db.runTransaction(async (tx) => {
      const [entry, state, uses] = await Promise.all([
        tx.get(entryRef),
        tx.get(stateRef),
        usesRef ? tx.get(usesRef) : Promise.resolve(null),
      ]);
      if (uses && !covers(readRecordedUses(uses.get('uses')), needed)) {
        logger.warn('Power-ups not paid for', { uid, gameId: submission.gameId });
        throw new HttpsError('failed-precondition', 'This score could not be verified.');
      }
      const lastAt = state.get(`lastSubmitAt.${boardId}`);
      if (typeof lastAt === 'number') {
        const gap = now.getTime() - lastAt;
        if (gap < (result.playedUs / 1000) * REAL_TIME_SLACK) {
          throw new HttpsError('resource-exhausted', 'Submitting too fast. Try again later.');
        }
      }
      const existing = entry.get('score');
      if (submission.mode === 'daily' && entry.exists) {
        throw new HttpsError('already-exists', "Today's score is already on the leaderboard.");
      }
      tx.set(stateRef, { lastSubmitAt: { [boardId]: now.getTime() } }, { merge: true });
      if (typeof existing === 'number' && existing >= result.score) {
        tx.update(entryRef, { name, uid });
        return existing;
      }
      tx.set(entryRef, {
        // Lets deleteAccount find every entry of a player.
        uid,
        name,
        score: result.score,
        mode: submission.mode,
        correct: result.correct,
        answered: result.answered,
        playedMs: Math.round(result.playedUs / 1000),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return result.score;
    });

    const above = await db
      .collection(`leaderboards/${boardId}/entries`)
      .where('score', '>', best)
      .count()
      .get();
    return { accepted: true, best, rank: above.data().count + 1 };
  },
);

/** Firestore allows at most 500 writes per batch. */
const DELETE_BATCH = 400;

export const deleteAccount = onCall(
  { region: 'us-central1', maxInstances: 10, timeoutSeconds: 60 },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError('unauthenticated', 'Sign in first.');
    requireApp(request);
    const db = getFirestore();
    const entries = await db.collectionGroup('entries').where('uid', '==', uid).get();
    const games = await db.collection(`itemUses/${uid}/games`).get();
    const refs = [
      ...entries.docs.map((doc) => doc.ref),
      ...games.docs.map((doc) => doc.ref),
      db.doc(`users/${uid}`),
      db.doc(`serverState/${uid}`),
      // Coins and power-ups belong to the account and go with it.
      db.doc(`wallets/${uid}`),
      // Purchases stay with the store account and can be restored later.
      db.doc(`entitlements/${uid}`),
    ];
    for (let i = 0; i < refs.length; i += DELETE_BATCH) {
      const batch = db.batch();
      for (const ref of refs.slice(i, i + DELETE_BATCH)) batch.delete(ref);
      await batch.commit();
    }
    // Last, so a failure above can be retried while still signed in.
    await getAuth().deleteUser(uid);
    logger.info('Deleted account', { uid, entries: entries.size });
    return { deleted: true, leaderboardEntries: entries.size };
  },
);

// ------------------------------------------------------------ purchases

const ANDROID_PACKAGE = defineString('ANDROID_PACKAGE_NAME', { default: 'com.thinkfast.game' });
const IOS_BUNDLE_ID = defineString('IOS_BUNDLE_ID', { default: 'com.thinkfast.game' });
// App Store Connect > Users and Access > Integrations > In-App Purchase key.
const APPLE_KEY_ID = defineString('APPLE_IAP_KEY_ID', { default: '' });
const APPLE_ISSUER_ID = defineString('APPLE_IAP_ISSUER_ID', { default: '' });
const APPLE_PRIVATE_KEY = defineSecret('APPLE_IAP_PRIVATE_KEY');

const httpGet: HttpGet = async (url, headers) => {
  const response = await fetch(url, { headers });
  const text = await response.text();
  let body: unknown = null;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    body = text;
  }
  return { status: response.status, body };
};

const playAuth = new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/androidpublisher'] });

export const verifyPurchase = onCall(
  { region: 'us-central1', maxInstances: 10, timeoutSeconds: 30, secrets: [APPLE_PRIVATE_KEY] },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError('unauthenticated', 'Sign in first.');
    requireApp(request);
    let purchase;
    try {
      purchase = parsePurchaseRequest(request.data);
    } catch (error) {
      if (error instanceof InvalidPurchaseError) throw new HttpsError('invalid-argument', error.message);
      throw error;
    }

    let check: PurchaseCheck;
    try {
      if (purchase.platform === 'android') {
        const accessToken = await playAuth.getAccessToken();
        if (!accessToken) throw new StoreUnavailableError('No Google access token');
        check = await verifyGooglePlay(purchase, {
          packageName: ANDROID_PACKAGE.value(),
          accessToken,
          http: httpGet,
        });
      } else {
        if (!APPLE_KEY_ID.value() || !APPLE_ISSUER_ID.value()) {
          throw new HttpsError('failed-precondition', 'App Store verification is not configured.');
        }
        const jwt = makeAppleJwt({
          keyId: APPLE_KEY_ID.value(),
          issuerId: APPLE_ISSUER_ID.value(),
          privateKeyPem: APPLE_PRIVATE_KEY.value(),
          bundleId: IOS_BUNDLE_ID.value(),
          now: new Date(),
        });
        check = await verifyAppStore(purchase, { bundleId: IOS_BUNDLE_ID.value(), jwt, http: httpGet });
      }
    } catch (error) {
      if (error instanceof HttpsError) throw error;
      logger.error('Store check failed', { uid, platform: purchase.platform, error: String(error) });
      throw new HttpsError('unavailable', 'The store could not be reached. Try again later.');
    }

    if (!check.valid) {
      logger.warn('Purchase not valid', { uid, platform: purchase.platform, reason: check.reason });
      return { valid: false, reason: check.reason };
    }

    const db = getFirestore();
    const purchaseKey = `${purchase.platform}:${check.purchaseId ?? 'unknown'}`.replace(/\//g, '_');

    if (!isEntitlementProduct(purchase.productId)) {
      // A coin pack: credit it once, however often it is verified (the app
      // retries until the store has consumed it).
      const coins = COIN_PACKS[purchase.productId];
      const purchaseRef = db.doc(`purchases/${purchaseKey}`);
      const walletRef = db.doc(`wallets/${uid}`);
      const outcome = await db.runTransaction(async (tx) => {
        const [record, wallet] = await Promise.all([tx.get(purchaseRef), loadWallet(tx, walletRef)]);
        if (record.get('credited') === true) return { credited: false, wallet };
        const after: Wallet = { ...wallet, coins: wallet.coins + coins };
        tx.set(walletRef, { ...after, updatedAt: FieldValue.serverTimestamp() });
        tx.set(purchaseRef, {
          platform: purchase.platform,
          productId: purchase.productId,
          uids: [uid],
          credited: true,
          creditedUid: uid,
          coins,
          verifiedAt: FieldValue.serverTimestamp(),
        });
        return { credited: true, wallet: after };
      });
      logger.info('Coins', { uid, productId: purchase.productId, credited: outcome.credited });
      return { valid: true, credited: outcome.credited, wallet: outcome.wallet };
    }

    const entitlement = PRODUCTS[purchase.productId];
    await Promise.all([
      db.doc(`entitlements/${uid}`).set(
        { [entitlement]: true, updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      ),
      // Audit trail: which accounts claimed which purchase.
      db.doc(`purchases/${purchaseKey}`).set(
        {
          platform: purchase.platform,
          productId: purchase.productId,
          uids: FieldValue.arrayUnion(uid),
          verifiedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      ),
    ]);
    return { valid: true, entitlements: { [entitlement]: true } };
  },
);

// ------------------------------------------------------------ wallet

function gameUsesRef(db: Firestore, uid: string, gameId: string) {
  return db.doc(`itemUses/${uid}/games/${gameId}`);
}

/** The player's wallet; a new account starts with the starter gift. */
async function loadWallet(
  tx: Transaction,
  ref: FirebaseFirestore.DocumentReference,
): Promise<Wallet> {
  const doc = await tx.get(ref);
  if (doc.exists) return readWallet(doc.data());
  const wallet = starterWallet();
  tx.set(ref, { ...wallet, updatedAt: FieldValue.serverTimestamp() });
  return wallet;
}

function walletCall<T>(
  name: string,
  handler: (uid: string, data: unknown) => Promise<T>,
) {
  return onCall({ region: 'us-central1', maxInstances: 10, timeoutSeconds: 20 }, async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError('unauthenticated', 'Sign in first.');
    requireApp(request);
    try {
      return await handler(uid, request.data);
    } catch (error) {
      if (error instanceof WalletError) throw new HttpsError('invalid-argument', error.message);
      if (error instanceof NotEnoughCoinsError) {
        throw new HttpsError('failed-precondition', 'Not enough coins.', 'not-enough-coins');
      }
      throw error;
    }
  });
}

export const getWallet = walletCall('getWallet', async (uid) => {
  const db = getFirestore();
  const ref = db.doc(`wallets/${uid}`);
  const wallet = await db.runTransaction((tx) => loadWallet(tx, ref));
  return { wallet };
});

export const buyItems = walletCall('buyItems', async (uid, data) => {
  const { item, quantity } = parseBuy(data);
  const db = getFirestore();
  const ref = db.doc(`wallets/${uid}`);
  const wallet = await db.runTransaction(async (tx) => {
    const after = buyWithCoins(await loadWallet(tx, ref), item, quantity);
    tx.set(ref, { ...after, updatedAt: FieldValue.serverTimestamp() });
    return after;
  });
  return { wallet };
});

export const spendItems = walletCall('spendItems', async (uid, data) => {
  const { gameId, uses } = parseSpend(data);
  const db = getFirestore();
  const walletRef = db.doc(`wallets/${uid}`);
  const usesRef = gameUsesRef(db, uid, gameId);
  const outcome = await db.runTransaction(async (tx) => {
    const [record, wallet] = await Promise.all([tx.get(usesRef), loadWallet(tx, walletRef)]);
    const result = applySpend(wallet, readRecordedUses(record.get('uses')), uses);
    if (result.accepted) {
      tx.set(walletRef, { ...result.wallet, updatedAt: FieldValue.serverTimestamp() });
      tx.set(usesRef, { uses: result.recorded, updatedAt: FieldValue.serverTimestamp() });
    }
    return result;
  });
  if (!outcome.accepted) logger.warn('Spend refused', { uid, gameId });
  return { accepted: outcome.accepted, wallet: outcome.wallet };
});
