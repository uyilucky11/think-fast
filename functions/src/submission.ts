// Validates the shape of a score submission before anything is replayed.
import { InvalidRunError } from './questions';
import type { RunAnswer } from './replay';
import { MODES, type Mode } from './rules';
import { parseGameId, QUESTION_ITEMS, WalletError, type Item } from './wallet';

export interface Submission {
  mode: Mode;
  /** Player's local date the game started on, yyyy-mm-dd. */
  day: string;
  score: number;
  answers: RunAnswer[];
  /** Ties the run to its reported power-up use; needed when it used any. */
  gameId?: string;
  /** See replay(). */
  revivedAt: number[];
}

export const MAX_ANSWERS = 400;
const MAX_ELAPSED_US = 120_000_000;

export function parseSubmission(data: unknown): Submission {
  if (typeof data !== 'object' || data === null) throw new InvalidRunError('Missing data');
  const { mode, day, score, answers, gameId, revivedAt } = data as Record<string, unknown>;
  if (!MODES.includes(mode as Mode)) throw new InvalidRunError('Unknown mode');
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day) || !isRealDate(day)) {
    throw new InvalidRunError('Bad day');
  }
  if (!Number.isSafeInteger(score) || (score as number) < 0) throw new InvalidRunError('Bad score');
  if (!Array.isArray(answers) || answers.length === 0 || answers.length > MAX_ANSWERS) {
    throw new InvalidRunError('Bad answers');
  }
  const parsed = answers.map((raw, index): RunAnswer => {
    if (typeof raw !== 'object' || raw === null) throw new InvalidRunError(`Bad answer #${index + 1}`);
    const { id, answer, elapsedUs, powerUps } = raw as Record<string, unknown>;
    if (
      typeof id !== 'string' ||
      id.length === 0 ||
      id.length > 200 ||
      !(answer === null || (typeof answer === 'string' && answer.length <= 200)) ||
      !Number.isSafeInteger(elapsedUs) ||
      (elapsedUs as number) < 0 ||
      (elapsedUs as number) > MAX_ELAPSED_US
    ) {
      throw new InvalidRunError(`Bad answer #${index + 1}`);
    }
    if (
      powerUps !== undefined &&
      (!Array.isArray(powerUps) ||
        powerUps.length > QUESTION_ITEMS.length ||
        powerUps.some((p) => !QUESTION_ITEMS.includes(p as Item)))
    ) {
      throw new InvalidRunError(`Bad power-ups #${index + 1}`);
    }
    return {
      id,
      answer: answer as string | null,
      elapsedUs: elapsedUs as number,
      ...(powerUps === undefined ? {} : { powerUps: powerUps as Item[] }),
    };
  });
  const revives = revivedAt ?? [];
  if (
    !Array.isArray(revives) ||
    revives.length > 5 ||
    revives.some((i) => !Number.isSafeInteger(i) || (i as number) < 1 || (i as number) > parsed.length)
  ) {
    throw new InvalidRunError('Bad revives');
  }
  let id: string | undefined;
  if (gameId !== undefined && gameId !== null) {
    try {
      id = parseGameId(gameId);
    } catch (error) {
      if (error instanceof WalletError) throw new InvalidRunError(error.message);
      throw error;
    }
  }
  return {
    mode: mode as Mode,
    day,
    score: score as number,
    answers: parsed,
    revivedAt: revives as number[],
    ...(id === undefined ? {} : { gameId: id }),
  };
}

function isRealDate(day: string): boolean {
  const date = new Date(`${day}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === day;
}

/**
 * A daily run must be for a date that is "today" somewhere on Earth right
 * now (time zones span UTC−12 to UTC+14), so old dailies can't be farmed.
 */
export function isCurrentDay(day: string, now: Date): boolean {
  const start = Date.parse(`${day}T00:00:00Z`);
  const end = start + 24 * 3600_000;
  const t = now.getTime();
  return t >= start - 14 * 3600_000 && t < end + 12 * 3600_000;
}

export function boardIdFor(submission: Submission): string {
  return submission.mode === 'daily' ? `daily-${submission.day}` : submission.mode;
}

/**
 * Leaderboard name: the account's profile name, else the same tag the app
 * shows ("Guest-XXXX" for guests, "Player-XXXX" for accounts without a name,
 * e.g. Apple accounts that don't share one).
 */
export function publicName(uid: string, isAnonymous: boolean, name: unknown): string {
  if (!isAnonymous && typeof name === 'string' && name.trim().length > 0) {
    return name.trim().slice(0, 40);
  }
  return `${isAnonymous ? 'Guest' : 'Player'}-${uid.slice(0, 4).toUpperCase()}`;
}
