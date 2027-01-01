// Paint Sort's rules: pour the run of one color on top of a vial onto the same
// color or into an empty vial. The same rules as PaintSortEngine.swift.
import { levelDifficulty, levelSeed, ramp, isChallenge } from "../core/levels.js";
import { makeRng, rshuffle } from "../core/rng.js";

export const CAP = 4;
export const canLose = false;

export function config(level) {
  const colors = ramp(level, 3, 12);
  // A Challenge hides every vial. Elsewhere hiding starts at level 16.
  const hiddenVials = isChallenge(level) ? colors : level < 16 ? 0 : Math.round(colors * (0.15 + 0.5 * levelDifficulty(level)));
  return { colors, empty: 2, hiddenVials };
}

const uniform = (v) => v.every((x) => x === v[0]);
const isDone = (v) => v.length === 0 || (v.length === CAP && uniform(v));
const runOf = (v) => { let n = 0; while (n < v.length && v[v.length - 1 - n] === v.at(-1)) n++; return n; };

/** A game on hand-made vials (for checks). */
export function fromVials(level, vials, hidden = vials.map(() => 0), par = 1) {
  const e = { level, vials: vials.map((v) => v.slice()), hidden: [...hidden], par, moveCount: 0, history: [], start: vials.map((v) => v.slice()), startHidden: [...hidden] };
  e.vials.forEach((_, i) => reveal(e, i));
  return e;
}

export function create(level) {
  const c = config(level), rng = makeRng(levelSeed(level, "paintSort"));
  const layers = [...Array(c.colors * CAP)].map((_, i) => i % c.colors);
  for (;;) {
    rshuffle(rng, layers);
    const vials = [...Array(c.colors)].map((_, i) => layers.slice(i * CAP, (i + 1) * CAP));
    if (vials.some(uniform)) continue;
    for (let i = 0; i < c.empty; i++) vials.push([]);
    const steps = solution(vials);
    if (!steps) continue;
    const covered = new Set(rshuffle(rng, [...Array(c.colors).keys()]).slice(0, c.hiddenVials));
    return fromVials(level, vials, vials.map((_, i) => (covered.has(i) ? CAP - 1 : 0)), steps.length);
  }
}
export const restarted = (e) => fromVials(e.level, e.start, e.startHidden, e.par);

export const isWon = (e) => e.vials.every(isDone);
export const isLost = () => false;
export const hasStarted = (e) => e.moveCount > 0;
/** The most pours that still earn 3 and 2 Stars. Hidden layers allow more. */
export function starLimits(e) {
  const extra = e.startHidden.filter((n) => n > 0).length;
  // Whole-number math: 1.15 and 1.6 aren't exact.
  return [Math.ceil((e.par * 115) / 100) + extra, Math.ceil((e.par * 16) / 10) + extra * 2];
}
export function starsOf(e) {
  const [three, two] = starLimits(e);
  return e.moveCount <= three ? 3 : e.moveCount <= two ? 2 : 1;
}
export const sorted = (e) => e.vials.filter((v) => v.length === CAP && uniform(v)).length;
export const colorCount = (e) => new Set(e.vials.flat()).size;
export const canUndo = (e) => e.history.length > 0 && !isWon(e);
export const isStuck = (e) => !isWon(e) && !e.vials.some((_, f) => e.vials.some((_, t) => canPour(e, f, t)));

export function canPour(e, f, t) {
  const from = e.vials[f], to = e.vials[t];
  return f !== t && from.length > 0 && to.length < CAP && (!to.length || to.at(-1) === from.at(-1));
}

export function pour(e, f, t) {
  if (isWon(e) || !canPour(e, f, t)) return 0;
  e.history.push(e.vials.map((v) => v.slice()));
  const moved = Math.min(runOf(e.vials[f]), CAP - e.vials[t].length);
  e.vials[t].push(...e.vials[f].splice(-moved));
  e.moveCount++;
  reveal(e, f);
  return moved;
}

/** Shows the top layer, and any under it of the same color. What has been seen stays seen through an Undo. */
function reveal(e, i) {
  const v = e.vials[i];
  e.hidden[i] = v.length && e.hidden[i] >= v.length ? v.length - runOf(v) : Math.min(e.hidden[i], v.length);
}

/** Undone pours still count. */
export function undo(e) { if (canUndo(e)) e.vials = e.history.pop(); }

/**
 * About the fewest pours that sort the vials, as [from, to] pairs, or null. A
 * beam search: every step keeps the boards with the fewest runs of color,
 * since no pour can join more than two runs into one.
 */
export function solution(vials, width = 80) {
  // A vial packed into a number: 4 bits a layer, top layer lowest, colors from 1.
  const packed = (v) => v.reduce((n, c) => (n << 4) | (c + 1), 0);
  const depth = (v) => { let n = 0; for (; v; v >>>= 4) n++; return n; };
  const run = (v) => { const top = v & 15; let n = 0; for (; v && (v & 15) === top; v >>>= 4) n++; return n; };
  const done = (v) => !v || (depth(v) === CAP && run(v) === CAP);
  const runs = (v) => { let n = 0; while (v) { v >>>= 4 * run(v); n++; } return n; };
  const key = (v) => String.fromCharCode(...v.slice().sort((a, b) => a - b));
  const start = vials.map(packed);
  let beam = [{ vials: start, runs: start.reduce((n, v) => n + runs(v), 0), step: null, prev: null }];
  const seen = new Set([key(start)]);
  for (let s = 0; s < vials.length * CAP * 2; s++) {
    const next = [];
    for (const node of beam) {
      if (node.vials.every(done)) {
        const path = [];
        for (let n = node; n.prev; n = n.prev) path.unshift(n.step);
        return path;
      }
      node.vials.forEach((from, f) => {
        if (done(from)) return;
        const top = from & 15, count = run(from), whole = count === depth(from);
        let triedEmpty = false;
        node.vials.forEach((to, t) => {
          if (t === f) return;
          if (!to) {
            // Moving a one-color vial into an empty one gains nothing, and all empty vials are alike.
            if (whole || triedEmpty) return;
            triedEmpty = true;
          } else if ((to & 15) !== top || depth(to) === CAP) return;
          const moved = Math.min(count, CAP - depth(to));
          const v = node.vials.slice();
          v[f] = from >>> (4 * moved);
          for (let i = 0; i < moved; i++) v[t] = (v[t] << 4) | top;
          const k = key(v);
          if (seen.has(k)) return;
          seen.add(k);
          next.push({ vials: v, runs: node.runs - (moved === count && to ? 1 : 0) + (moved < count ? 1 : 0), step: [f, t], prev: node });
        });
      });
    }
    if (!next.length) return null;
    beam = next.sort((a, b) => a.runs - b.runs).slice(0, width);
  }
  return null;
}
