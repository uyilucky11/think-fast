// Replays a submitted game the way the app's GameController plays it
// (lib/features/game/application/game_controller.dart) and computes the
// score on the server.
import { checkAnswer, InvalidRunError, type QuestionBank } from './questions';
import { difficultyFor, pointsFor, RULES, timeLimitFor, type Mode } from './rules';
import type { Item } from './wallet';

export interface RunAnswer {
  id: string;
  /** Option text picked; null when time ran out. */
  answer: string | null;
  /** Time spent on the question, in microseconds (clock time: a time
   * freeze doesn't count). */
  elapsedUs: number;
  /** Power-ups used on the question (fifty, freeze, skip). */
  powerUps?: Item[];
}

export interface ReplayResult {
  score: number;
  correct: number;
  answered: number;
  /** Total time spent answering, in microseconds. */
  playedUs: number;
}

/**
 * Quicker than any human can read a question and tap an answer. The 3-2-1
 * countdown hides the first question, so this applies to every answer.
 */
export const MIN_ANSWER_US = 250_000;

/** Revives allowed per game, and the time one puts on a shared clock. */
export const MAX_REVIVES = 1;
export const REVIVE_TIME_US = 15_000_000;

/** A time freeze stops the clock this long (not counted in elapsedUs). */
export const FREEZE_US = 5_000_000;

/**
 * [revivedAt]: the number of answers given when each Extra life was used;
 * a revive is only possible at the moment the game would have ended.
 */
export function replay(
  mode: Mode,
  answers: readonly RunAnswer[],
  bank: QuestionBank,
  revivedAt: readonly number[] = [],
): ReplayResult {
  if (revivedAt.length > MAX_REVIVES) throw new InvalidRunError('Too many revives');
  const revives = new Set(revivedAt);
  if (revives.size !== revivedAt.length) throw new InvalidRunError('Repeated revive');
  const rules = RULES[mode];
  const shared = rules.totalTime;
  let lives = rules.maxLives ?? 0;
  let remaining = shared ?? 0; // shared clock only
  let score = 0;
  let streak = 0;
  let correctCount = 0;
  let playedUs = 0;
  let over = false;

  answers.forEach((a, index) => {
    if (over) throw new InvalidRunError(`Answers after the game ended (#${index + 1})`);
    const questionNumber = index + 1;
    const expected = difficultyFor(rules, questionNumber, correctCount);
    const powerUps = a.powerUps ?? [];
    if (new Set(powerUps).size !== powerUps.length) {
      throw new InvalidRunError(`Power-up used twice (#${questionNumber})`);
    }
    const skipped = powerUps.includes('skip');
    if (skipped && a.answer !== null) throw new InvalidRunError(`Skipped and answered (#${questionNumber})`);
    const checked = checkAnswer(bank, a.id, a.answer, expected);
    const elapsed = a.elapsedUs;
    playedUs += elapsed;

    if (skipped) {
      // No points, no life lost, the combo carries on; the clock keeps
      // what was left.
      const clock = shared !== null ? remaining : timeLimitFor(rules, checked.difficulty, questionNumber);
      if (elapsed >= clock) throw new InvalidRunError(`Skipped after time ran out (#${questionNumber})`);
      if (shared !== null) remaining = clock - elapsed;
      over = isOver(questionNumber);
      return;
    }

    // How much clock was left when the player answered.
    const clock = shared !== null ? remaining : timeLimitFor(rules, checked.difficulty, questionNumber);
    let remainingAtAnswer: number;
    if (checked.correct === null) {
      // A timeout fires on the tick that empties the clock.
      if (elapsed < clock || elapsed > clock + rules.maxTickDelta) {
        throw new InvalidRunError(`Impossible timeout timing (#${questionNumber})`);
      }
      remainingAtAnswer = 0;
    } else {
      if (elapsed >= clock) throw new InvalidRunError(`Answered after time ran out (#${questionNumber})`);
      // Frozen time doesn't show on the clock but the player still had it.
      const thinking = elapsed + (powerUps.includes('freeze') ? FREEZE_US : 0);
      if (thinking < MIN_ANSWER_US) throw new InvalidRunError(`Answered too fast (#${questionNumber})`);
      remainingAtAnswer = clock - elapsed;
    }

    const correct = checked.correct === true;
    streak = correct ? streak + 1 : 0;
    if (correct) {
      const window = rules.speedBonusWindow;
      score += pointsFor(
        checked.difficulty,
        window !== null ? window - elapsed : remainingAtAnswer,
        window ?? clock,
        streak,
      );
      correctCount++;
    } else if (rules.maxLives !== null) {
      lives--;
    }

    if (shared !== null) {
      remaining = remainingAtAnswer;
      if (checked.correct !== null) {
        remaining += correct ? rules.correctTimeBonus : -rules.wrongTimePenalty;
        remaining = Math.min(shared, Math.max(0, remaining));
      }
    }

    over = isOver(questionNumber);
  });

  function isOver(questionNumber: number): boolean {
    const outOfQuestions = rules.questionCount !== null && questionNumber >= rules.questionCount;
    const ended =
      outOfQuestions || (rules.maxLives !== null && lives <= 0) || (shared !== null && remaining <= 0);
    if (!ended || !revives.has(questionNumber)) return ended;
    // An Extra life: only when lives or time ran out, not questions.
    if (outOfQuestions) throw new InvalidRunError('Revived a finished game');
    revives.delete(questionNumber);
    if (rules.maxLives !== null) lives = 1;
    if (shared !== null) remaining = Math.min(shared, REVIVE_TIME_US);
    return false;
  }

  if (revives.size > 0) throw new InvalidRunError('Revive the game never needed');

  // Only the daily challenge can be ended early (its single attempt is
  // recorded when the player quits); other modes are submitted only after
  // the game is over.
  if (!over && mode !== 'daily') throw new InvalidRunError('The game is not over');
  return { score, correct: correctCount, answered: answers.length, playedUs };
}
