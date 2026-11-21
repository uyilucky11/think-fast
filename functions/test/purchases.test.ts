import assert from 'node:assert/strict';
import { generateKeyPairSync, verify } from 'node:crypto';
import { describe, test } from 'node:test';

import {
  InvalidPurchaseError,
  makeAppleJwt,
  parsePurchaseRequest,
  StoreUnavailableError,
  verifyAppStore,
  verifyGooglePlay,
  type HttpGet,
  type HttpResponse,
} from '../src/purchases';

/** Fake HTTP: answers by URL prefix and records the calls. */
function fakeHttp(routes: [string, HttpResponse][]): HttpGet & { calls: string[] } {
  const calls: string[] = [];
  const get: HttpGet = async (url) => {
    calls.push(url);
    for (const [prefix, response] of routes) if (url.startsWith(prefix)) return response;
    return { status: 500, body: null };
  };
  return Object.assign(get, { calls });
}

const jws = (payload: object) =>
  `e30.${Buffer.from(JSON.stringify(payload)).toString('base64url')}.sig`;

describe('parsePurchaseRequest', () => {
  test('accepts what the app sends', () => {
    assert.deepEqual(parsePurchaseRequest({ platform: 'android', productId: 'remove_ads', token: 'x'.repeat(40) }), {
      platform: 'android',
      productId: 'remove_ads',
      token: 'x'.repeat(40),
    });
    assert.equal(
      parsePurchaseRequest({ platform: 'ios', productId: 'remove_ads', transactionId: '2000000123456789' })
        .transactionId,
      '2000000123456789',
    );
  });

  test('rejects anything else', () => {
    const bad: unknown[] = [
      null,
      { platform: 'web', productId: 'remove_ads', token: 'x'.repeat(40) },
      { platform: 'android', productId: 'free_money', token: 'x'.repeat(40) },
      { platform: 'android', productId: 'remove_ads' },
      { platform: 'ios', productId: 'remove_ads', transactionId: '../../etc' },
    ];
    for (const data of bad) assert.throws(() => parsePurchaseRequest(data), InvalidPurchaseError);
  });
});

describe('Google Play', () => {
  const request = parsePurchaseRequest({ platform: 'android', productId: 'remove_ads', token: 'tok'.repeat(10) });
  const options = (http: HttpGet) => ({ packageName: 'com.thinkfast.game', accessToken: 'at', http });
  const play = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.thinkfast.game/';

  test('a purchased product is valid', async () => {
    const http = fakeHttp([[play, { status: 200, body: { purchaseState: 0, orderId: 'GPA.1234' } }]]);
    assert.deepEqual(await verifyGooglePlay(request, options(http)), { valid: true, purchaseId: 'GPA.1234' });
    assert.match(http.calls[0], /purchases\/products\/remove_ads\/tokens\/tok/);
  });

  test('refunded, pending and unknown purchases are not', async () => {
    for (const [status, body] of [
      [200, { purchaseState: 1 }],
      [200, { purchaseState: 2 }],
      [404, null],
      [410, null],
    ] as const) {
      const http = fakeHttp([[play, { status, body }]]);
      assert.equal((await verifyGooglePlay(request, options(http))).valid, false, `${status}`);
    }
  });

  test('server errors mean "try again later", not "invalid"', async () => {
    const http = fakeHttp([[play, { status: 503, body: null }]]);
    await assert.rejects(verifyGooglePlay(request, options(http)), StoreUnavailableError);
  });
});

describe('App Store', () => {
  const request = parsePurchaseRequest({ platform: 'ios', productId: 'remove_ads', transactionId: '2000000123' });
  const prod = 'https://api.storekit.itunes.apple.com/inApps/v1/transactions/2000000123';
  const sandbox = 'https://api.storekit-sandbox.itunes.apple.com/inApps/v1/transactions/2000000123';
  const good = { bundleId: 'com.thinkfast.game', productId: 'remove_ads', transactionId: '2000000123', originalTransactionId: '2000000100' };
  const options = (http: HttpGet) => ({ bundleId: 'com.thinkfast.game', jwt: 'jwt', http });

  test('a production purchase is valid', async () => {
    const http = fakeHttp([[prod, { status: 200, body: { signedTransactionInfo: jws(good) } }]]);
    assert.deepEqual(await verifyAppStore(request, options(http)), { valid: true, purchaseId: 'apple:2000000100' });
    assert.deepEqual(http.calls, [prod]);
  });

  test('falls back to the sandbox (TestFlight / testers)', async () => {
    const http = fakeHttp([
      [prod, { status: 404, body: { errorCode: 4040010 } }],
      [sandbox, { status: 200, body: { signedTransactionInfo: jws(good) } }],
    ]);
    assert.equal((await verifyAppStore(request, options(http))).valid, true);
    assert.deepEqual(http.calls, [prod, sandbox]);
  });

  test('wrong app, wrong product, refunded or unknown are not valid', async () => {
    for (const body of [
      { signedTransactionInfo: jws({ ...good, bundleId: 'com.other.app' }) },
      { signedTransactionInfo: jws({ ...good, productId: 'other' }) },
      { signedTransactionInfo: jws({ ...good, revocationDate: 1700000000000 }) },
    ]) {
      const http = fakeHttp([[prod, { status: 200, body }]]);
      assert.equal((await verifyAppStore(request, options(http))).valid, false);
    }
    const unknown = fakeHttp([[prod, { status: 404, body: null }], [sandbox, { status: 404, body: null }]]);
    assert.equal((await verifyAppStore(request, options(unknown))).valid, false);
  });

  test('server errors mean "try again later"', async () => {
    const http = fakeHttp([[prod, { status: 500, body: null }]]);
    await assert.rejects(verifyAppStore(request, options(http)), StoreUnavailableError);
  });

  test('the API token is a valid ES256 JWT with Apple\'s claims', () => {
    const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
    const now = new Date('2026-11-21T10:00:00Z');
    const jwt = makeAppleJwt({ keyId: 'KEY123', issuerId: 'issuer-uuid', privateKeyPem: pem, bundleId: 'com.thinkfast.game', now });
    const [h, p, s] = jwt.split('.');
    assert.deepEqual(JSON.parse(Buffer.from(h, 'base64url').toString()), { alg: 'ES256', kid: 'KEY123', typ: 'JWT' });
    const payload = JSON.parse(Buffer.from(p, 'base64url').toString());
    assert.equal(payload.aud, 'appstoreconnect-v1');
    assert.equal(payload.bid, 'com.thinkfast.game');
    assert.equal(payload.iss, 'issuer-uuid');
    assert.equal(payload.exp - payload.iat, 1200);
    assert.ok(
      verify('sha256', Buffer.from(`${h}.${p}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(s, 'base64url')),
    );
  });
});
