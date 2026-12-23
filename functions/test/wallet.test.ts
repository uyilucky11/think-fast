import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, test } from 'node:test';

import { parsePurchaseRequest } from '../src/purchases';
import { InvalidRunError, loadBank } from '../src/questions';
import { replay, type RunAnswer } from '../src/replay';
import { parseSubmission, type Submission } from '../src/submission';
import {
  applySpend,
  buyItems,
  covers,
  noUses,
  NotEnoughCoinsError,
  parseBuy,
  parseSpend,
  readWallet,
  starterWallet,
  usesInRun,
  WalletError,
  type Uses,
} from '../src/wallet';

const root = join(__dirname, '..', '..');
const bank = loadBank(join(root, 'data', 'questions'));
// Recorded by test/features/leaderboard/replay_fixture_test.dart (Dart).
const runs: Submission[] = (
  JSON.parse(readFileSync(join(root, 'test', 'fixtures', 'app_powerup_runs.json'), 'utf8')) as unknown[]
).map(parseSubmission);

const uses = (partial: Partial<Uses>): Uses => ({ ...noUses(), ...partial });

describe('wallet', () => {
  test('a stored wallet is read defensively', () => {
    assert.deepEqual(readWallet(undefined), { coins: 0, items: noUses() });
    assert.deepEqual(readWallet({ coins: -5, items: { skip: 2, bogus: 9, fifty: 1.5 } }), {
      coins: 0,
      items: uses({ skip: 2 }),
    });
  });

  test('buying takes the price in coins', () => {
    const after = buyItems({ coins: 100, items: noUses() }, 'skip', 2);
    assert.deepEqual(after, { coins: 40, items: uses({ skip: 2 }) });
    assert.throws(() => buyItems({ coins: 59, items: noUses() }, 'revive', 1), NotEnoughCoinsError);
  });

  test('a spend takes only what is new, so repeating it is harmless', () => {
    const wallet = { coins: 10, items: uses({ fifty: 3, freeze: 1 }) };
    const first = applySpend(wallet, noUses(), uses({ fifty: 2 }));
    assert.equal(first.accepted, true);
    assert.deepEqual(first.wallet.items, uses({ fifty: 1, freeze: 1 }));
    const again = applySpend(first.wallet, first.recorded, uses({ fifty: 2 }));
    assert.deepEqual(again.wallet, first.wallet);
    const more = applySpend(first.wallet, first.recorded, uses({ fifty: 3, freeze: 1 }));
    assert.deepEqual(more.wallet.items, noUses());
    assert.equal(more.wallet.coins, 10);
  });

  test('a spend the wallet cannot cover is refused whole', () => {
    const wallet = { coins: 0, items: uses({ fifty: 1, skip: 1 }) };
    const result = applySpend(wallet, noUses(), uses({ fifty: 1, skip: 2 }));
    assert.equal(result.accepted, false);
    assert.deepEqual(result.wallet, wallet);
  });

  test('new players get one of each power-up', () => {
    assert.deepEqual(starterWallet().items, uses({ fifty: 1, freeze: 1, skip: 1, revive: 1 }));
  });

  test('requests are validated', () => {
    assert.deepEqual(parseBuy({ item: 'freeze', quantity: 3 }), { item: 'freeze', quantity: 3 });
    for (const bad of [{}, { item: 'gold', quantity: 1 }, { item: 'skip', quantity: 0 }, { item: 'skip', quantity: 1.5 }]) {
      assert.throws(() => parseBuy(bad), WalletError);
    }
    assert.deepEqual(parseSpend({ gameId: 'abcDEF123_-xyz', uses: { skip: 2 } }).uses, uses({ skip: 2 }));
    for (const bad of [
      { gameId: 'short', uses: {} },
      { gameId: 'abcDEF123xyz', uses: { gold: 1 } },
      { gameId: 'abcDEF123xyz', uses: { skip: -1 } },
      { gameId: 'abc/../x12345', uses: {} },
    ]) {
      assert.throws(() => parseSpend(bad), WalletError);
    }
  });

  test('coin packs are known products', () => {
    for (const productId of ['coins_100', 'coins_550', 'coins_1200', 'coins_2500', 'coins_4000', 'remove_ads']) {
      assert.equal(parsePurchaseRequest({ platform: 'android', productId, token: 'x'.repeat(20) }).productId, productId);
    }
    assert.throws(() => parsePurchaseRequest({ platform: 'android', productId: 'coins_9999', token: 'x'.repeat(20) }));
    assert.throws(() => parsePurchaseRequest({ platform: 'android', productId: 'toString', token: 'x'.repeat(20) }));
  });
});

describe('games with power-ups recorded by the app', () => {
  test('the fixture uses every power-up', () => {
    const used = runs.reduce((total, run) => {
      const u = usesInRun(run.answers, run.revivedAt);
      for (const item of Object.keys(u) as (keyof Uses)[]) total[item] += u[item];
      return total;
    }, noUses());
    for (const item of Object.keys(used) as (keyof Uses)[]) assert.ok(used[item] > 0, item);
  });

  runs.forEach((run, i) => {
    test(`#${i + 1} ${run.mode}: replays to the app's score ${run.score}`, () => {
      assert.equal(replay(run.mode, run.answers, bank, run.revivedAt).score, run.score);
    });
  });

  test('a paid-for run is covered, an unpaid one is not', () => {
    const run = runs.find((r) => r.revivedAt.length > 0)!;
    const needed = usesInRun(run.answers, run.revivedAt);
    assert.ok(covers(needed, needed));
    assert.ok(!covers({ ...needed, revive: 0 }, needed));
  });
});

describe('tampered power-up games are rejected', () => {
  const clone = (answers: RunAnswer[]) => answers.map((a) => ({ ...a, powerUps: a.powerUps && [...a.powerUps] }));
  const revived = runs.find((r) => r.revivedAt.length > 0 && r.mode !== 'timeAttack')!;
  const skippedRun = runs.find((r) => r.answers.some((a) => a.powerUps?.includes('skip')))!;

  test('a revive removed: the game ended earlier', () => {
    assert.throws(() => replay(revived.mode, revived.answers, bank, []), InvalidRunError);
  });

  test('a revive where the game had not ended', () => {
    assert.throws(() => replay(revived.mode, revived.answers, bank, [1]), InvalidRunError);
  });

  test('two revives', () => {
    assert.throws(
      () => replay(revived.mode, revived.answers, bank, [...revived.revivedAt, revived.answers.length]),
      InvalidRunError,
    );
  });

  test('a skipped question claimed as answered right changes the score', () => {
    const answers = clone(skippedRun.answers);
    const i = answers.findIndex((a) => a.powerUps?.includes('skip'));
    answers[i].powerUps = answers[i].powerUps!.filter((p) => p !== 'skip');
    let score: number | null = null;
    try {
      score = replay(skippedRun.mode, answers, bank, skippedRun.revivedAt).score;
    } catch (error) {
      assert.ok(error instanceof InvalidRunError);
    }
    assert.notEqual(score, skippedRun.score);
  });

  test('a skip with an answer, or a power-up used twice', () => {
    const answers = clone(skippedRun.answers);
    const i = answers.findIndex((a) => a.powerUps?.includes('skip'));
    answers[i].answer = 'anything';
    assert.throws(() => replay(skippedRun.mode, answers, bank, skippedRun.revivedAt), InvalidRunError);
    const twice = clone(skippedRun.answers);
    twice[0].powerUps = ['freeze', 'freeze'];
    assert.throws(() => replay(skippedRun.mode, twice, bank, skippedRun.revivedAt), InvalidRunError);
  });

  test('submissions with bad power-up data are refused', () => {
    const base = { mode: 'classic', day: '2026-11-20', score: 0, answers: [{ id: 'x', answer: null, elapsedUs: 1 }] };
    assert.throws(() => parseSubmission({ ...base, revivedAt: [0] }), InvalidRunError);
    assert.throws(() => parseSubmission({ ...base, revivedAt: 'x' }), InvalidRunError);
    assert.throws(() => parseSubmission({ ...base, gameId: 'no' }), InvalidRunError);
    assert.throws(
      () => parseSubmission({ ...base, answers: [{ id: 'x', answer: null, elapsedUs: 1, powerUps: ['revive'] }] }),
      InvalidRunError,
    );
    assert.deepEqual(parseSubmission({ ...base, gameId: 'abcDEF123xyz' }).gameId, 'abcDEF123xyz');
  });
});
