import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, test } from 'node:test';

import { InvalidRunError, loadBank } from '../src/questions';
import { MIN_ANSWER_US, replay, type RunAnswer } from '../src/replay';
import { parseSubmission, type Submission } from '../src/submission';

// Paths are relative to the compiled file in lib/test/.
const root = join(__dirname, '..', '..');
const bank = loadBank(join(root, 'data', 'questions'));
// Recorded by test/features/leaderboard/replay_fixture_test.dart (Dart).
const runs: Submission[] = (
  JSON.parse(readFileSync(join(root, 'test', 'fixtures', 'app_runs.json'), 'utf8')) as unknown[]
).map(parseSubmission);

const clone = (answers: RunAnswer[]) => answers.map((a) => ({ ...a }));

describe('games recorded by the app', () => {
  test('the fixture covers every mode', () => {
    for (const mode of ['classic', 'timeAttack', 'survival', 'daily']) {
      assert.ok(runs.some((r) => r.mode === mode && r.score > 0), mode);
    }
  });

  runs.forEach((run, i) => {
    test(`#${i + 1} ${run.mode}: replays to the app's score ${run.score}`, () => {
      assert.equal(replay(run.mode, run.answers, bank).score, run.score);
    });
  });
});

describe('tampered games are rejected', () => {
  const scored = runs.filter((r) => r.mode === 'classic' && r.answers.some((a) => a.answer !== null));
  const run = scored.find((r) => r.answers.length >= 5)!;

  const rejects = (mode: Submission['mode'], answers: RunAnswer[]) =>
    assert.throws(() => replay(mode, answers, bank), InvalidRunError);

  test('a faked wrong answer turned right changes the score', () => {
    const answers = clone(run.answers);
    const wrong = answers.findIndex((a) => a.id.startsWith('math:') && a.answer !== null);
    assert.ok(wrong >= 0);
    // Change a maths answer to some other number: the score must not match.
    const original = replay(run.mode, run.answers, bank).score;
    answers[wrong].answer = String(Number(answers[wrong].answer) + 1000);
    let changed: number | null = null;
    try {
      changed = replay(run.mode, answers, bank).score;
    } catch (error) {
      assert.ok(error instanceof InvalidRunError);
    }
    assert.notEqual(changed, original);
  });

  test('an answer that is not an option', () => {
    const answers = clone(run.answers);
    const i = answers.findIndex((a) => !a.id.includes(':') && a.answer !== null);
    if (i < 0) return;
    answers[i].answer = 'Definitely not an option';
    rejects(run.mode, answers);
  });

  test('a question that does not exist', () => {
    const answers = clone(run.answers);
    answers[0].id = 'gk_does_not_exist';
    rejects(run.mode, answers);
  });

  test('impossibly fast answers', () => {
    const answers = clone(run.answers);
    const i = answers.findIndex((a) => a.answer !== null);
    answers[i].elapsedUs = MIN_ANSWER_US - 1;
    rejects(run.mode, answers);
  });

  test('answers after the time limit', () => {
    const answers = clone(run.answers);
    const i = answers.findIndex((a) => a.answer !== null);
    answers[i].elapsedUs = 15_000_001;
    rejects(run.mode, answers);
  });

  test('extra answers after game over', () => {
    rejects(run.mode, [...clone(run.answers), { ...run.answers[0] }]);
  });

  test('a game cut short (only the daily may end early)', () => {
    rejects(run.mode, clone(run.answers).slice(0, run.answers.length - 1));
    const daily = runs.find((r) => r.mode === 'daily')!;
    assert.doesNotThrow(() => replay('daily', daily.answers.slice(0, 3), bank));
  });

  test('an easy sum passed off as a hard question', () => {
    // Question 16+ of a classic game is hard; "2 + 3" is an easy prompt.
    const answers: RunAnswer[] = [];
    for (let i = 0; i < 16; i++) {
      answers.push({ id: 'math:2 + 3 = ?', answer: '5', elapsedUs: 1_000_000 });
    }
    assert.throws(() => replay('classic', answers, bank), /not a medium question/);
  });

  test('a run played on another mode does not replay to the same score', () => {
    const daily = runs.find((r) => r.mode === 'daily' && r.score > 0)!;
    let other: number | null = null;
    try {
      other = replay('timeAttack', daily.answers, bank).score;
    } catch (error) {
      assert.ok(error instanceof InvalidRunError);
    }
    assert.notEqual(other, daily.score);
  });
});
