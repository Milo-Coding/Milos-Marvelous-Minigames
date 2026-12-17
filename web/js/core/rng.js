// Deterministic RNG (mulberry32). All game randomness goes through this so a
// seed always gives the same board. The state is a plain object so it can be
// saved as JSON along with a game.

export function makeRng(seed = randomSeed()) {
  return { s: seed >>> 0 };
}

export function randomSeed() {
  return (Math.random() * 0x100000000) >>> 0;
}

/** A float in [0, 1). */
export function rnext(r) {
  r.s = (r.s + 0x6d2b79f5) >>> 0;
  let t = r.s;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}

/** An integer in [0, n). */
export function rint(r, n) {
  return Math.floor(rnext(r) * n);
}

/** An integer in [lo, hi] inclusive. */
export function rrange(r, lo, hi) {
  return lo + rint(r, hi - lo + 1);
}

/** A float in [lo, hi). */
export function rfloat(r, lo, hi) {
  return lo + rnext(r) * (hi - lo);
}

export function rpick(r, arr) {
  return arr[rint(r, arr.length)];
}

export function rshuffle(r, arr) {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = rint(r, i + 1);
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

/** A shared non-seeded RNG for effects and anything that needn't replay. */
export const fx = {
  next: Math.random,
  int: (n) => Math.floor(Math.random() * n),
  range: (lo, hi) => lo + Math.random() * (hi - lo),
  pick: (arr) => arr[Math.floor(Math.random() * arr.length)],
};
