// Replays a submitted game the way the app's GameController plays it
// (lib/features/game/application/game_controller.dart) and computes the
// score on the server.
import { checkAnswer, InvalidRunError, type QuestionBank } from './questions';
import { difficultyFor, pointsFor, RULES, timeLimitFor, type Mode } from './rules';

export interface RunAnswer {
  id: string;
  /** Option text picked; null when time ran out. */
  answer: string | null;
  /** Time spent on the question, in microseconds. */
  elapsedUs: number;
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

export function replay(mode: Mode, answers: readonly RunAnswer[], bank: QuestionBank): ReplayResult {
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
    const checked = checkAnswer(bank, a.id, a.answer, expected);
    const elapsed = a.elapsedUs;
    playedUs += elapsed;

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
      if (elapsed < MIN_ANSWER_US) throw new InvalidRunError(`Answered too fast (#${questionNumber})`);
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

    over =
      (rules.maxLives !== null && lives <= 0) ||
      (shared !== null && remaining <= 0) ||
      (rules.questionCount !== null && questionNumber >= rules.questionCount);
  });

  // Only the daily challenge can be ended early (its single attempt is
  // recorded when the player quits); other modes are submitted only after
  // the game is over.
  if (!over && mode !== 'daily') throw new InvalidRunError('The game is not over');
  return { score, correct: correctCount, answered: answers.length, playedUs };
}
