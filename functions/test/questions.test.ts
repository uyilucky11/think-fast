import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { alternativeAnswers, checkAnswer, InvalidRunError, parseBank, parseMath } from '../src/questions';

const bank = parseBank([
  JSON.stringify({
    questions: [
      { id: 'gk_1', difficulty: 'easy', prompt: 'Largest planet?', answer: 'Jupiter', wrong: ['Mars', 'Earth'] },
    ],
  }),
]);

describe('maths prompts (one per generator)', () => {
  const cases: [string, number, string[]][] = [
    ['7 + 9 = ?', 16, ['easy']],
    ['18 − 4 = ?', 14, ['easy']],
    ['4 × 7 = ?', 28, ['easy', 'medium']],
    ['47 + 38 = ?', 85, ['medium']],
    ['91 − 27 = ?', 64, ['medium']],
    ['9 × 12 = ?', 108, ['medium']],
    ['84 ÷ 7 = ?', 12, ['medium']],
    ['47 × 6 = ?', 282, ['hard']],
    ['5 + 3 × 4 = ?', 17, ['hard']],
    ['7 × 8 − 20 = ?', 36, ['hard']],
    ['17² = ?', 289, ['hard']],
    ['What is 75% of 160?', 120, ['hard']],
  ];
  for (const [prompt, answer, difficulties] of cases) {
    test(prompt, () => {
      assert.deepEqual(parseMath(prompt), { answer, difficulties });
    });
  }

  test('rejects prompts the app never generates', () => {
    for (const prompt of ['1000 + 1 = ?', '7 ÷ 2 = ?', '2 ^ 3 = ?', 'What is 33% of 90?', '30² = ?']) {
      assert.throws(() => parseMath(prompt), InvalidRunError, prompt);
    }
  });
});

describe('sequences', () => {
  test('finds the next term for each kind of rule', () => {
    assert.ok(alternativeAnswers([2, 5, 8, 11, 14]).has(17)); // constant step
    assert.ok(alternativeAnswers([3, 6, 12, 24, 48]).has(96)); // doubling
    assert.ok(alternativeAnswers([1, 4, 9, 16, 25]).has(36)); // squares
    assert.ok(alternativeAnswers([1, 8, 27, 64, 125]).has(216)); // cubes
    assert.ok(alternativeAnswers([2, 3, 5, 8, 13]).has(21)); // fibonacci-like
    assert.ok(alternativeAnswers([1, 3, 7, 15, 31]).has(63)); // double and add
    assert.ok(alternativeAnswers([1, 3, 8, 10, 15]).has(17)); // alternating steps
    assert.ok(alternativeAnswers([7, 11, 13, 17, 19]).has(23)); // primes
  });

  test('right and wrong answers', () => {
    assert.equal(checkAnswer(bank, 'seq:2, 4, 6, 8, 10', '12', 'easy').correct, true);
    assert.equal(checkAnswer(bank, 'seq:2, 4, 6, 8, 10', '14', 'easy').correct, false);
    assert.equal(checkAnswer(bank, 'seq:2, 4, 6, 8, 10', null, 'easy').correct, null);
    assert.throws(() => checkAnswer(bank, 'seq:1, 7, 2, 9, 4', '3', 'easy'), InvalidRunError);
  });
});

describe('curated questions', () => {
  test('uses the bank answer and difficulty', () => {
    assert.deepEqual(checkAnswer(bank, 'gk_1', 'Jupiter', 'hard'), { correct: true, difficulty: 'easy' });
    assert.deepEqual(checkAnswer(bank, 'gk_1', 'Mars', 'hard'), { correct: false, difficulty: 'easy' });
    assert.throws(() => checkAnswer(bank, 'gk_1', 'Pluto', 'easy'), InvalidRunError);
    assert.throws(() => checkAnswer(bank, 'gk_2', 'Jupiter', 'easy'), InvalidRunError);
  });
});
