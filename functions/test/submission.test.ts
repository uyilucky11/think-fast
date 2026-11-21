import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { InvalidRunError } from '../src/questions';
import { boardIdFor, isCurrentDay, parseSubmission, publicName } from '../src/submission';

const valid = {
  mode: 'daily',
  day: '2026-11-20',
  score: 340,
  answers: [{ id: 'math:2 + 3 = ?', answer: '5', elapsedUs: 1_200_000 }],
};

describe('parseSubmission', () => {
  test('accepts what the app sends', () => {
    const s = parseSubmission(valid);
    assert.equal(s.mode, 'daily');
    assert.equal(boardIdFor(s), 'daily-2026-11-20');
    assert.equal(boardIdFor({ ...s, mode: 'classic' }), 'classic');
  });

  test('rejects malformed data', () => {
    const bad: unknown[] = [
      null,
      { ...valid, mode: 'zen' },
      { ...valid, day: '2026-02-30' },
      { ...valid, day: '20261120' },
      { ...valid, score: -1 },
      { ...valid, score: 1.5 },
      { ...valid, answers: [] },
      { ...valid, answers: [{ id: 'x', answer: 5, elapsedUs: 1 }] },
      { ...valid, answers: [{ id: 'x', answer: null, elapsedUs: -1 }] },
      { ...valid, answers: new Array(401).fill(valid.answers[0]) },
    ];
    for (const data of bad) assert.throws(() => parseSubmission(data), InvalidRunError, JSON.stringify(data)?.slice(0, 60));
  });
});

describe('isCurrentDay', () => {
  const now = new Date('2026-11-20T12:00:00Z');
  test('today, and yesterday/tomorrow in other time zones', () => {
    assert.ok(isCurrentDay('2026-11-20', now));
    assert.ok(isCurrentDay('2026-11-21', now)); // already the 21st in UTC+14
    assert.ok(isCurrentDay('2026-11-19', new Date('2026-11-20T10:00:00Z'))); // still the 19th in UTC-12
  });
  test('older or later days are closed', () => {
    assert.ok(!isCurrentDay('2026-11-18', now));
    assert.ok(!isCurrentDay('2026-11-23', now));
  });
});

describe('publicName', () => {
  test('profile name, or the same tag the app shows', () => {
    assert.equal(publicName('abcd1234', false, '  Ada  '), 'Ada');
    assert.equal(publicName('abcd1234', true, 'Ada'), 'Guest-ABCD');
    assert.equal(publicName('abcd1234', false, undefined), 'Player-ABCD');
  });
});
