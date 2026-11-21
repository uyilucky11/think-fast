import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

import { checkAnswer, parseBank } from '../src/questions';
import type { Difficulty } from '../src/rules';

interface Generated {
  id: string;
  difficulty: Difficulty;
  answer: string;
  wrong: string[];
}

// Written by test/features/leaderboard/replay_fixture_test.dart from the
// app's real maths and sequence generators.
const questions = JSON.parse(
  readFileSync(join(__dirname, '..', '..', 'test', 'fixtures', 'generated_questions.json'), 'utf8'),
) as Generated[];
const emptyBank = parseBank([]);

test('the fixture has every generator and difficulty', () => {
  for (const prefix of ['math:', 'seq:']) {
    for (const difficulty of ['easy', 'medium', 'hard']) {
      assert.ok(
        questions.filter((q) => q.id.startsWith(prefix) && q.difficulty === difficulty).length >= 100,
        `${prefix} ${difficulty}`,
      );
    }
  }
});

test('the server agrees with the app on every generated question', () => {
  for (const q of questions) {
    assert.equal(checkAnswer(emptyBank, q.id, q.answer, q.difficulty).correct, true, `${q.id} -> ${q.answer}`);
    for (const wrong of q.wrong) {
      assert.equal(checkAnswer(emptyBank, q.id, wrong, q.difficulty).correct, false, `${q.id} -> ${wrong}`);
    }
  }
});
