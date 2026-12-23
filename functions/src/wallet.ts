// Coins and power-ups. The wallet lives in wallets/{uid} and only these
// rules change it; the app keeps a copy so power-ups work offline.
//
// Item ids, prices and the starter gift mirror the app
// (lib/features/shop/domain/power_up.dart, wallet.dart).

export const ITEMS = ['fifty', 'freeze', 'skip', 'revive'] as const;
export type Item = (typeof ITEMS)[number];

/** Power-ups used on a single question (revive is per game). */
export const QUESTION_ITEMS: readonly Item[] = ['fifty', 'freeze', 'skip'];

export const PRICES: Record<Item, number> = { fifty: 20, freeze: 25, skip: 30, revive: 60 };

/** Coin pack product id → coins it adds. */
export const COIN_PACKS: Record<string, number> = {
  coins_100: 100,
  coins_550: 550,
  coins_1200: 1200,
  coins_2500: 2500,
  coins_4000: 4000,
};

export type Uses = Record<Item, number>;

export interface Wallet {
  coins: number;
  items: Uses;
}

export class WalletError extends Error {}

/** The player can't afford it. */
export class NotEnoughCoinsError extends Error {}

export const noUses = (): Uses => ({ fifty: 0, freeze: 0, skip: 0, revive: 0 });

/** What every new account starts with. */
export const starterWallet = (): Wallet => ({
  coins: 0,
  items: { fifty: 1, freeze: 1, skip: 1, revive: 1 },
});

const count = (value: unknown): number =>
  Number.isSafeInteger(value) && (value as number) > 0 ? (value as number) : 0;

function readUses(data: unknown): Uses {
  const uses = noUses();
  if (typeof data === 'object' && data !== null) {
    for (const item of ITEMS) uses[item] = count((data as Record<string, unknown>)[item]);
  }
  return uses;
}

/** A stored wallet document, tolerating missing or odd fields. */
export function readWallet(data: unknown): Wallet {
  const doc = (typeof data === 'object' && data !== null ? data : {}) as Record<string, unknown>;
  return { coins: count(doc.coins), items: readUses(doc.items) };
}

export function readRecordedUses(data: unknown): Uses {
  return readUses(data);
}

/** Exchanges coins for [quantity] × [item]. */
export function buyItems(wallet: Wallet, item: Item, quantity: number): Wallet {
  const cost = PRICES[item] * quantity;
  if (cost > wallet.coins) throw new NotEnoughCoinsError();
  return { coins: wallet.coins - cost, items: { ...wallet.items, [item]: wallet.items[item] + quantity } };
}

/**
 * A game reports the running total of power-ups it has used. Only what is
 * new since the last report is taken, so a repeated report changes
 * nothing. Refused (nothing taken) if the wallet doesn't hold it all.
 */
export function applySpend(
  wallet: Wallet,
  recorded: Uses,
  uses: Uses,
): { accepted: boolean; wallet: Wallet; recorded: Uses } {
  const extra = noUses();
  for (const item of ITEMS) extra[item] = Math.max(0, uses[item] - recorded[item]);
  if (ITEMS.some((item) => wallet.items[item] < extra[item])) {
    return { accepted: false, wallet, recorded };
  }
  const items = { ...wallet.items };
  const total = { ...recorded };
  for (const item of ITEMS) {
    items[item] -= extra[item];
    total[item] = Math.max(recorded[item], uses[item]);
  }
  return { accepted: true, wallet: { coins: wallet.coins, items }, recorded: total };
}

/** Power-ups a submitted run used. */
export function usesInRun(
  answers: readonly { powerUps?: readonly Item[] }[],
  revivedAt: readonly number[],
): Uses {
  const uses = noUses();
  for (const answer of answers) for (const item of answer.powerUps ?? []) uses[item]++;
  uses.revive = revivedAt.length;
  return uses;
}

export const anyUses = (uses: Uses): boolean => ITEMS.some((item) => uses[item] > 0);

/** Whether the uses the server was told about cover what a run used. */
export const covers = (recorded: Uses, needed: Uses): boolean =>
  ITEMS.every((item) => recorded[item] >= needed[item]);

// -------------------------------------------------------------- requests

const GAME_ID = /^[A-Za-z0-9_-]{8,64}$/;

export function parseGameId(value: unknown): string {
  if (typeof value !== 'string' || !GAME_ID.test(value)) throw new WalletError('Bad game id');
  return value;
}

export function parseBuy(data: unknown): { item: Item; quantity: number } {
  const { item, quantity } = (typeof data === 'object' && data !== null ? data : {}) as Record<
    string,
    unknown
  >;
  if (!ITEMS.includes(item as Item)) throw new WalletError('Unknown item');
  if (!Number.isSafeInteger(quantity) || (quantity as number) < 1 || (quantity as number) > 50) {
    throw new WalletError('Bad quantity');
  }
  return { item: item as Item, quantity: quantity as number };
}

/** A game can't use more than this many of one power-up. */
const MAX_USES = 400;

export function parseSpend(data: unknown): { gameId: string; uses: Uses } {
  const { gameId, uses } = (typeof data === 'object' && data !== null ? data : {}) as Record<
    string,
    unknown
  >;
  if (typeof uses !== 'object' || uses === null) throw new WalletError('Bad uses');
  for (const [key, value] of Object.entries(uses)) {
    if (!ITEMS.includes(key as Item)) throw new WalletError('Unknown item');
    if (!Number.isSafeInteger(value) || (value as number) < 0 || (value as number) > MAX_USES) {
      throw new WalletError('Bad uses');
    }
  }
  return { gameId: parseGameId(gameId), uses: readUses(uses) };
}
