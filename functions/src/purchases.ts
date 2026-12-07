// Confirms in-app purchases with Google Play and the App Store.
//
// Pure functions with the HTTP client injected, so every decision can be
// unit-tested without talking to Google or Apple.
import { createPrivateKey, sign } from 'node:crypto';

import { COIN_PACKS } from './wallet';

/** Non-consumable product id → entitlement it grants. */
export const PRODUCTS = { remove_ads: 'removeAds' } as const;
export type EntitlementProduct = keyof typeof PRODUCTS;

/** An entitlement product, or a coin pack (see COIN_PACKS). */
export type ProductId = string;

export const isEntitlementProduct = (id: string): id is EntitlementProduct => id in PRODUCTS;

export class InvalidPurchaseError extends Error {}

/** The store couldn't be reached or answered unexpectedly: try later. */
export class StoreUnavailableError extends Error {}

export interface PurchaseRequest {
  platform: 'android' | 'ios';
  productId: ProductId;
  /** Google Play purchase token. */
  token?: string;
  /** App Store transaction id. */
  transactionId?: string;
}

export function parsePurchaseRequest(data: unknown): PurchaseRequest {
  if (typeof data !== 'object' || data === null) throw new InvalidPurchaseError('Missing data');
  const { platform, productId, token, transactionId } = data as Record<string, unknown>;
  if (platform !== 'android' && platform !== 'ios') throw new InvalidPurchaseError('Bad platform');
  if (
    typeof productId !== 'string' ||
    !(Object.hasOwn(PRODUCTS, productId) || Object.hasOwn(COIN_PACKS, productId))
  ) {
    throw new InvalidPurchaseError('Unknown product');
  }
  if (platform === 'android') {
    if (typeof token !== 'string' || token.length < 10 || token.length > 4096) {
      throw new InvalidPurchaseError('Bad purchase token');
    }
    return { platform, productId, token };
  }
  if (typeof transactionId !== 'string' || !/^\d{1,30}$/.test(transactionId)) {
    throw new InvalidPurchaseError('Bad transaction id');
  }
  return { platform, productId, transactionId };
}

export interface HttpResponse {
  status: number;
  body: unknown;
}

export type HttpGet = (url: string, headers: Record<string, string>) => Promise<HttpResponse>;

export interface PurchaseCheck {
  valid: boolean;
  /** Stable id of the purchase (order id / original transaction id). */
  purchaseId?: string;
  reason?: string;
}

// -------------------------------------------------------------- Google Play

/**
 * purchases.products.get from the Google Play Developer API.
 * https://developers.google.com/android-publisher/api-ref/rest/v3/purchases.products
 */
export async function verifyGooglePlay(
  request: PurchaseRequest,
  options: { packageName: string; accessToken: string; http: HttpGet },
): Promise<PurchaseCheck> {
  const url =
    'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' +
    `${encodeURIComponent(options.packageName)}/purchases/products/` +
    `${encodeURIComponent(request.productId)}/tokens/${encodeURIComponent(request.token ?? '')}`;
  const response = await options.http(url, { Authorization: `Bearer ${options.accessToken}` });
  if (response.status === 400 || response.status === 404 || response.status === 410) {
    return { valid: false, reason: 'Google Play does not know this purchase' };
  }
  if (response.status !== 200) {
    throw new StoreUnavailableError(`Google Play answered ${response.status}`);
  }
  const body = response.body as { purchaseState?: number; orderId?: string };
  // 0 = purchased, 1 = cancelled (refunded), 2 = pending.
  if (body.purchaseState !== 0) {
    return { valid: false, reason: body.purchaseState === 2 ? 'Payment pending' : 'Purchase cancelled' };
  }
  return { valid: true, purchaseId: body.orderId ?? `token:${(request.token ?? '').slice(0, 40)}` };
}

// ---------------------------------------------------------------- App Store

const base64url = (data: Buffer | string) => Buffer.from(data).toString('base64url');

/**
 * Token for the App Store Server API, signed with an App Store Connect
 * in-app purchase key (ES256).
 * https://developer.apple.com/documentation/appstoreserverapi/generating-json-web-tokens-for-api-requests
 */
export function makeAppleJwt(options: {
  keyId: string;
  issuerId: string;
  privateKeyPem: string;
  bundleId: string;
  now: Date;
}): string {
  const header = { alg: 'ES256', kid: options.keyId, typ: 'JWT' };
  const iat = Math.floor(options.now.getTime() / 1000);
  const payload = {
    iss: options.issuerId,
    iat,
    exp: iat + 20 * 60,
    aud: 'appstoreconnect-v1',
    bid: options.bundleId,
  };
  const input = `${base64url(JSON.stringify(header))}.${base64url(JSON.stringify(payload))}`;
  const signature = sign('sha256', Buffer.from(input), {
    key: createPrivateKey(options.privateKeyPem),
    dsaEncoding: 'ieee-p1363',
  });
  return `${input}.${base64url(signature)}`;
}

const APPLE_PRODUCTION = 'https://api.storekit.itunes.apple.com';
const APPLE_SANDBOX = 'https://api.storekit-sandbox.itunes.apple.com';

/** Reads a JWS payload. Only used on data fetched from Apple over HTTPS. */
function jwsPayload(jws: string): Record<string, unknown> {
  const parts = jws.split('.');
  if (parts.length !== 3) throw new StoreUnavailableError('Malformed transaction from Apple');
  return JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')) as Record<string, unknown>;
}

/**
 * Get Transaction Info from the App Store Server API (production first,
 * then sandbox for TestFlight / sandbox testers).
 * https://developer.apple.com/documentation/appstoreserverapi/get-transaction-info
 */
export async function verifyAppStore(
  request: PurchaseRequest,
  options: { bundleId: string; jwt: string; http: HttpGet },
): Promise<PurchaseCheck> {
  const headers = { Authorization: `Bearer ${options.jwt}` };
  const path = `/inApps/v1/transactions/${encodeURIComponent(request.transactionId ?? '')}`;
  let response = await options.http(APPLE_PRODUCTION + path, headers);
  if (response.status === 404) response = await options.http(APPLE_SANDBOX + path, headers);
  if (response.status === 404 || response.status === 400) {
    return { valid: false, reason: 'The App Store does not know this purchase' };
  }
  if (response.status !== 200) {
    throw new StoreUnavailableError(`App Store answered ${response.status}`);
  }
  const signed = (response.body as { signedTransactionInfo?: unknown }).signedTransactionInfo;
  if (typeof signed !== 'string') throw new StoreUnavailableError('No transaction from Apple');
  const tx = jwsPayload(signed);
  if (tx.bundleId !== options.bundleId) return { valid: false, reason: 'Purchase is for another app' };
  if (tx.productId !== request.productId) return { valid: false, reason: 'Purchase is for another product' };
  if (tx.revocationDate !== undefined) return { valid: false, reason: 'Purchase was refunded' };
  const id = tx.originalTransactionId ?? tx.transactionId;
  return { valid: true, purchaseId: typeof id === 'string' ? `apple:${id}` : undefined };
}
