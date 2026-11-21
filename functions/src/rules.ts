// Server copy of the app's game rules (lib/features/game/domain/game_rules.dart).
// Every time is in microseconds, like the app's Duration values, so the
// replayed score matches the app's to the point.
//
// test/replay.test.ts replays games recorded by the real app and fails if
// this file and the Dart rules drift apart.

export type Mode = 'classic' | 'timeAttack' | 'survival' | 'daily';
export type Difficulty = 'easy' | 'medium' | 'hard';

export const MODES: readonly Mode[] = ['classic', 'timeAttack', 'survival', 'daily'];

const SECOND = 1_000_000;
const MS = 1_000;

export interface Rules {
  /** Null: no lives (the mode ends on its shared clock). */
  maxLives: number | null;
  easyTimeLimit: number;
  mediumTimeLimit: number;
  hardTimeLimit: number;
  ramp: 'questionNumber' | 'correctAnswers';
  mediumFrom: number;
  hardFrom: number;
  timeLimitShrink: number;
  minTimeLimit: number;
  totalTime: number | null;
  correctTimeBonus: number;
  wrongTimePenalty: number;
  speedBonusWindow: number | null;
  questionCount: number | null;
  /** Longest single clock tick; bounds how far past zero a timeout lands. */
  maxTickDelta: number;
}

const base: Rules = {
  maxLives: 3,
  easyTimeLimit: 10 * SECOND,
  mediumTimeLimit: 12 * SECOND,
  hardTimeLimit: 15 * SECOND,
  ramp: 'questionNumber',
  mediumFrom: 6,
  hardFrom: 16,
  timeLimitShrink: 0,
  minTimeLimit: 4 * SECOND,
  totalTime: null,
  correctTimeBonus: 0,
  wrongTimePenalty: 0,
  speedBonusWindow: null,
  questionCount: null,
  maxTickDelta: 100 * MS,
};

export const RULES: Record<Mode, Rules> = {
  classic: base,
  timeAttack: {
    ...base,
    maxLives: null,
    totalTime: 60 * SECOND,
    correctTimeBonus: 1 * SECOND,
    wrongTimePenalty: 3 * SECOND,
    speedBonusWindow: 6 * SECOND,
    ramp: 'correctAnswers',
    mediumFrom: 5,
    hardFrom: 12,
  },
  survival: {
    ...base,
    maxLives: 1,
    mediumFrom: 4,
    hardFrom: 10,
    timeLimitShrink: 250 * MS,
    minTimeLimit: 5 * SECOND,
  },
  daily: { ...base, questionCount: 15, mediumFrom: 6, hardFrom: 11 },
};

export function difficultyFor(
  rules: Rules,
  questionNumber: number,
  correctCount: number,
): Difficulty {
  const value = rules.ramp === 'questionNumber' ? questionNumber : correctCount + 1;
  if (value >= rules.hardFrom) return 'hard';
  if (value >= rules.mediumFrom) return 'medium';
  return 'easy';
}

export function timeLimitFor(
  rules: Rules,
  difficulty: Difficulty,
  questionNumber: number,
): number {
  const limit =
    difficulty === 'easy'
      ? rules.easyTimeLimit
      : difficulty === 'medium'
        ? rules.mediumTimeLimit
        : rules.hardTimeLimit;
  if (rules.timeLimitShrink === 0) return limit;
  const shrunk = limit - rules.timeLimitShrink * (questionNumber - 1);
  return shrunk < rules.minTimeLimit ? rules.minTimeLimit : shrunk;
}

export function basePoints(difficulty: Difficulty): number {
  return difficulty === 'easy' ? 100 : difficulty === 'medium' ? 200 : 300;
}

export function comboMultiplier(streak: number): number {
  if (streak >= 10) return 3;
  if (streak >= 6) return 2;
  if (streak >= 3) return 1.5;
  return 1;
}

/** Dart's double.round(): halves round away from zero. */
function dartRound(value: number): number {
  return value < 0 ? -Math.round(-value) : Math.round(value);
}

export function pointsFor(
  difficulty: Difficulty,
  remaining: number,
  timeLimit: number,
  streak: number,
): number {
  const points = basePoints(difficulty);
  const fraction =
    timeLimit <= 0 ? 0 : Math.min(1, Math.max(0, remaining / timeLimit));
  const speedBonus = dartRound(points * fraction);
  return dartRound((points + speedBonus) * comboMultiplier(streak));
}
