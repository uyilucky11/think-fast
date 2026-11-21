// Works out, on the server, whether an answer to a question is right.
//
// Curated questions (bank ids such as "gk_001") are looked up in a copy of
// the app's question bank. Generated questions carry their content in their
// id ("math:12 × 4 = ?", "seq:2, 4, 8, 16, 32"), so the server computes the
// answer itself instead of trusting the app.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

import type { Difficulty } from './rules';

export class InvalidRunError extends Error {}

interface BankQuestion {
  difficulty: Difficulty;
  answer: string;
  wrong: readonly string[];
}

export type QuestionBank = ReadonlyMap<string, BankQuestion>;

const DIFFICULTIES: readonly Difficulty[] = ['easy', 'medium', 'hard'];

export function parseBank(sources: readonly string[]): QuestionBank {
  const bank = new Map<string, BankQuestion>();
  for (const source of sources) {
    const json = JSON.parse(source) as { questions?: unknown };
    if (!Array.isArray(json.questions)) throw new Error('Bad question file');
    for (const raw of json.questions as Record<string, unknown>[]) {
      const { id, difficulty, answer, wrong } = raw;
      if (
        typeof id !== 'string' ||
        !DIFFICULTIES.includes(difficulty as Difficulty) ||
        typeof answer !== 'string' ||
        !Array.isArray(wrong) ||
        !wrong.every((w) => typeof w === 'string')
      ) {
        throw new Error(`Bad bank question ${String(id)}`);
      }
      if (bank.has(id)) throw new Error(`Duplicate bank id ${id}`);
      bank.set(id, { difficulty: difficulty as Difficulty, answer, wrong });
    }
  }
  return bank;
}

export function loadBank(dir: string): QuestionBank {
  const files = readdirSync(dir).filter((name) => name.endsWith('.json'));
  if (files.length === 0) throw new Error(`No question files in ${dir}`);
  return parseBank(files.map((name) => readFileSync(join(dir, name), 'utf8')));
}

export interface CheckedAnswer {
  /** Null when the player ran out of time. */
  correct: boolean | null;
  /** Difficulty the app scored the question at. */
  difficulty: Difficulty;
}

/**
 * Checks [answer] to question [id], asked when the rules called for
 * [expected] difficulty. Throws [InvalidRunError] for anything the real app
 * could not have produced.
 */
export function checkAnswer(
  bank: QuestionBank,
  id: string,
  answer: string | null,
  expected: Difficulty,
): CheckedAnswer {
  if (id.startsWith('math:')) {
    const prompt = id.slice('math:'.length);
    const problem = parseMath(prompt);
    if (!problem.difficulties.includes(expected)) {
      throw new InvalidRunError(`"${prompt}" is not a ${expected} question`);
    }
    return { correct: judgeNumber(answer, (n) => n === problem.answer), difficulty: expected };
  }
  if (id.startsWith('seq:')) {
    const terms = parseTerms(id.slice('seq:'.length));
    const accepted = alternativeAnswers(terms);
    if (accepted.size === 0) throw new InvalidRunError(`Not a sequence: ${id}`);
    // The app never offers another rule's answer as a wrong option, so any
    // rule's next term is the right one.
    return { correct: judgeNumber(answer, (n) => accepted.has(n)), difficulty: expected };
  }
  const question = bank.get(id);
  if (question === undefined) throw new InvalidRunError(`Unknown question ${id}`);
  if (answer === null) return { correct: null, difficulty: question.difficulty };
  if (answer === question.answer) return { correct: true, difficulty: question.difficulty };
  if (question.wrong.includes(answer)) {
    return { correct: false, difficulty: question.difficulty };
  }
  throw new InvalidRunError(`"${answer}" is not an option of ${id}`);
}

function judgeNumber(answer: string | null, isRight: (n: number) => boolean): boolean | null {
  if (answer === null) return null;
  if (!/^-?\d{1,9}$/.test(answer)) throw new InvalidRunError(`Not a number: ${answer}`);
  return isRight(Number(answer));
}

// ------------------------------------------------------------------ maths
//
// Prompts mirror lib/features/questions/domain/generators/
// math_question_generator.dart, including the operand ranges per
// difficulty, so a run can't pass off easy sums as hard questions.

const PLUS = '+';
const MINUS = '−';
const TIMES = '×';
const DIVIDE = '÷';

interface MathProblem {
  answer: number;
  difficulties: Difficulty[];
}

const between = (n: number, min: number, max: number) => n >= min && n <= max;

export function parseMath(prompt: string): MathProblem {
  const percent = /^What is (\d+)% of (\d+)\?$/.exec(prompt);
  if (percent) {
    const p = Number(percent[1]);
    const of = Number(percent[2]);
    if (![10, 20, 25, 50, 75].includes(p) || of % 20 !== 0 || !between(of / 20, 2, 25)) {
      throw new InvalidRunError(`Unexpected percentage: ${prompt}`);
    }
    return { answer: Math.floor((of * p) / 100), difficulties: ['hard'] };
  }

  const square = /^(\d+)² = \?$/.exec(prompt);
  if (square) {
    const n = Number(square[1]);
    if (!between(n, 11, 20)) throw new InvalidRunError(`Unexpected square: ${prompt}`);
    return { answer: n * n, difficulties: ['hard'] };
  }

  const ops = `[${PLUS}${MINUS}${TIMES}${DIVIDE}]`;
  const match = new RegExp(`^(\\d+) (${ops}) (\\d+)(?: (${ops}) (\\d+))? = \\?$`).exec(prompt);
  if (!match) throw new InvalidRunError(`Unexpected maths prompt: ${prompt}`);
  const a = Number(match[1]);
  const op = match[2];
  const b = Number(match[3]);

  if (match[4] !== undefined) {
    const op2 = match[4];
    const c = Number(match[5]);
    if (op === PLUS && op2 === TIMES && between(a, 2, 20) && between(b, 2, 9) && between(c, 2, 9)) {
      return { answer: a + b * c, difficulties: ['hard'] };
    }
    if (
      op === TIMES &&
      op2 === MINUS &&
      between(a, 3, 12) &&
      between(b, 3, 12) &&
      between(c, 1, Math.min(a * b - 1, 30))
    ) {
      return { answer: a * b - c, difficulties: ['hard'] };
    }
    throw new InvalidRunError(`Unexpected maths prompt: ${prompt}`);
  }

  const difficulties: Difficulty[] = [];
  let answer: number;
  switch (op) {
    case PLUS:
      answer = a + b;
      if (between(a, 1, 20) && between(b, 1, 20)) difficulties.push('easy');
      if (between(a, 15, 99) && between(b, 15, 99)) difficulties.push('medium');
      break;
    case MINUS:
      answer = a - b;
      if (between(a, 5, 20) && between(b, 1, a)) difficulties.push('easy');
      if (between(a, 30, 99) && between(b, 11, a - 5)) difficulties.push('medium');
      break;
    case TIMES:
      answer = a * b;
      if (between(a, 2, 5) && between(b, 1, 10)) difficulties.push('easy');
      if (between(a, 3, 12) && between(b, 3, 12)) difficulties.push('medium');
      if (between(a, 13, 99) && between(b, 3, 9)) difficulties.push('hard');
      break;
    default: // DIVIDE
      if (!between(b, 2, 12) || a % b !== 0 || !between(a / b, 2, 12)) {
        throw new InvalidRunError(`Unexpected division: ${prompt}`);
      }
      answer = a / b;
      difficulties.push('medium');
  }
  if (difficulties.length === 0) throw new InvalidRunError(`Unexpected maths prompt: ${prompt}`);
  return { answer, difficulties };
}

// -------------------------------------------------------------- sequences
//
// Port of the rule detectors in sequence_question_generator.dart.

const VISIBLE_TERMS = 5;

function parseTerms(text: string): number[] {
  const parts = text.split(', ');
  if (parts.length !== VISIBLE_TERMS || !parts.every((p) => /^-?\d{1,9}$/.test(p))) {
    throw new InvalidRunError(`Unexpected sequence: ${text}`);
  }
  return parts.map(Number);
}

const diffs = (t: number[]) => t.slice(1).map((v, i) => v - t[i]);
const allEqual = (values: number[]) => new Set(values).size <= 1;

function isPrime(n: number): boolean {
  if (n < 2) return false;
  for (let i = 2; i * i <= n; i++) if (n % i === 0) return false;
  return true;
}

function nextPrime(n: number): number {
  let candidate = n + 1;
  while (!isPrime(candidate)) candidate++;
  return candidate;
}

type Rule = (t: number[]) => number | null;

const RULES: Rule[] = [
  (t) => {
    const d = diffs(t);
    return allEqual(d) ? t[t.length - 1] + d[d.length - 1] : null;
  },
  (t) => {
    if (t.includes(0)) return null;
    for (let i = 1; i < t.length; i++) if (t[i] % t[i - 1] !== 0) return null;
    const ratios = t.slice(1).map((v, i) => Math.trunc(v / t[i]));
    return allEqual(ratios) ? t[t.length - 1] * ratios[ratios.length - 1] : null;
  },
  (t) => {
    for (let i = 2; i < t.length; i++) if (t[i] !== t[i - 1] + t[i - 2]) return null;
    return t[t.length - 1] + t[t.length - 2];
  },
  (t) => {
    const d1 = diffs(t);
    const d2 = diffs(d1);
    return allEqual(d2) ? t[t.length - 1] + d1[d1.length - 1] + d2[d2.length - 1] : null;
  },
  (t) => {
    const d1 = diffs(t);
    const d2 = diffs(d1);
    const d3 = diffs(d2);
    return allEqual(d3)
      ? t[t.length - 1] + d1[d1.length - 1] + d2[d2.length - 1] + d3[d3.length - 1]
      : null;
  },
  (t) => {
    const d = diffs(t);
    for (let i = 2; i < d.length; i++) if (d[i] !== d[i - 2]) return null;
    return t[t.length - 1] + d[d.length - 2];
  },
  (t) => {
    const c = t.slice(1).map((v, i) => v - 2 * t[i]);
    return allEqual(c) ? 2 * t[t.length - 1] + c[c.length - 1] : null;
  },
  (t) => {
    if (!t.every(isPrime)) return null;
    for (let i = 1; i < t.length; i++) if (nextPrime(t[i - 1]) !== t[i]) return null;
    return nextPrime(t[t.length - 1]);
  },
];

export function alternativeAnswers(terms: number[]): Set<number> {
  const answers = new Set<number>();
  for (const rule of RULES) {
    const next = rule(terms);
    if (next !== null) answers.add(next);
  }
  return answers;
}
