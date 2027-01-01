// The shape every level game shares, and the levels a player has passed. The
// same rules as Core/Levels.swift, so change both together.
import { data } from "./store.js";

/** Where difficulty stops climbing. */
export const TOP_LEVEL = 60;
const TRIES_BEFORE_SKIP = 3;

export const isChallenge = (level) => level > 0 && level % 5 === 0;
/** Level 0 stands for a game's Unlimited mode. */
export const levelName = (level) => level === 0 ? "Unlimited" : `${isChallenge(level) ? "Challenge" : "Level"} ${level}`;

/** How hard a level is, 0 to 1. A Challenge jumps ahead of the curve. */
export function levelDifficulty(level) {
  const t = Math.min(1, (Math.max(1, level) - 1) / (TOP_LEVEL - 1));
  return Math.min(1, t ** 0.8 + (isChallenge(level) ? 0.15 : 0));
}

/** A whole number that goes from a to b as levels get harder. */
export const ramp = (level, a, b) => Math.round(a + (b - a) * levelDifficulty(level));

/** The same level of the same game always deals the same board (FNV-1a). */
export function levelSeed(level, gameID) {
  let x = 0x811c9dc5;
  for (const ch of `${gameID}#${level}`) x = Math.imul(x ^ ch.charCodeAt(0), 0x01000193);
  return x >>> 0;
}

/**
 * A game's progress: {stars: {level: best}, losses}. 0 stars means skipped;
 * losses count on the newest level only.
 */
export const levels = {
  load(gameID) { return data.get(gameID + ".levels") ?? { stars: {}, losses: 0 }; },
  newest(p) { return Math.max(0, ...Object.keys(p.stars).map(Number)) + 1; },
  totalStars(p) { return Object.values(p.stars).reduce((a, b) => a + b, 0); },
  canSkip(p) { return p.losses >= TRIES_BEFORE_SKIP; },
  win(gameID, level, stars) {
    return update(gameID, (p) => {
      const newest = levels.newest(p);
      if (level < 1 || level > newest) return;
      if (level === newest) p.losses = 0;
      p.stars[level] = Math.max(p.stars[level] ?? 0, Math.min(3, Math.max(1, stars)));
    });
  },
  lose(gameID, level) { return update(gameID, (p) => { if (level === levels.newest(p)) p.losses++; }); },
  skip(gameID) {
    return update(gameID, (p) => {
      if (!levels.canSkip(p)) return;
      p.stars[levels.newest(p)] = 0;
      p.losses = 0;
    });
  },
};

function update(gameID, change) {
  const p = levels.load(gameID);
  change(p);
  data.set(gameID + ".levels", p);
  return p;
}
