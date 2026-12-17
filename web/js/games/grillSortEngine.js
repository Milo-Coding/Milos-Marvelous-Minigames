// Grill Sort: food on Grills of 3 Spots. Move one item at a time to an empty
// Spot on another Grill; three of a kind on one Grill clears them, and an
// empty Grill refills from its Plate Stack. Locked Grills open once their
// key food is cleared. Spots are {grill, index}.
import { makeRng, rint, rpick, rshuffle } from "../core/rng.js";
import { clone } from "../core/store.js";

export const SPOTS = 3;
const CONFIG = {
  easy: { grills: 6, kinds: 6, plateDepth: 1, lockedGrills: 0, seconds: 300, freeSpots: 6 },
  medium: { grills: 9, kinds: 9, plateDepth: 2, lockedGrills: 1, seconds: 300, freeSpots: 6 },
  hard: { grills: 12, kinds: 12, plateDepth: 3, lockedGrills: 2, seconds: 240, freeSpots: 6 },
};

const isEmpty = (g) => g.spots.every((s) => s == null);
const hasRoom = (g) => g.spots.includes(null);

function deal(c, rng) {
  const capacity = c.grills * SPOTS * (1 + c.plateDepth);
  const triples = (capacity - c.freeSpots) / 3;
  const items = [];
  for (let t = 0; t < triples; t++) items.push(t % c.kinds, t % c.kinds, t % c.kinds);
  for (;;) {
    rshuffle(rng, items);
    const locked = new Set(rshuffle(rng, [...Array(c.grills).keys()]).slice(0, c.lockedGrills));
    const open = [];
    for (let g = 0; g < c.grills; g++) if (!locked.has(g)) for (let i = 0; i < SPOTS; i++) open.push(g * SPOTS + i);
    const empty = new Set(rshuffle(rng, open).slice(0, c.freeSpots));
    let k = 0;
    const grills = [...Array(c.grills).keys()].map((g) => ({
      spots: [...Array(SPOTS).keys()].map((i) => (empty.has(g * SPOTS + i) ? null : items[k++])),
      plates: [...Array(c.plateDepth)].map(() => [items[k++], items[k++], items[k++]]),
      lockKey: null,
    }));
    const layers = grills.flatMap((g) => [g.spots.filter((x) => x != null), ...g.plates]);
    if (layers.some((l) => l.length === 3 && l[0] === l[1] && l[1] === l[2])) continue;
    for (const g of locked) {
      const outside = grills.filter((_, i) => !locked.has(i)).flatMap((x) => x.spots.filter((s) => s != null));
      grills[g].lockKey = rpick(rng, outside);
    }
    return grills;
  }
}

export function fromGrills(grills, seconds = 300, seed = 1, difficulty = "easy") {
  const items = grills.reduce((n, g) => n + g.spots.filter((s) => s != null).length + g.plates.reduce((a, p) => a + p.length, 0), 0);
  return {
    difficulty, grills: clone(grills), cleared: 0, totalTriples: items / 3, timeLeft: seconds,
    undosLeft: 1, shufflesLeft: 1, moveCount: 0, rng: makeRng(seed), undoSnapshot: null, lastClear: null,
    start: { grills: clone(grills), cleared: 0 }, startSeconds: seconds,
  };
}

export function create(difficulty, seed) {
  const rng = makeRng(seed);
  const c = CONFIG[difficulty];
  let grills;
  for (;;) {
    grills = deal(c, rng);
    if (isSolvable(grills, 12, rng)) break;
  }
  const e = fromGrills(grills, c.seconds, seed, difficulty);
  e.rng = rng;
  return e;
}

export const isWon = (e) => e.cleared === e.totalTriples;
export const isOutOfTime = (e) => e.timeLeft <= 0;
export function hasMove(e) {
  const open = e.grills.map((_, i) => i).filter((i) => e.grills[i].lockKey == null);
  const withRoom = open.filter((i) => hasRoom(e.grills[i]));
  return open.some((g) => !isEmpty(e.grills[g]) && withRoom.some((r) => r !== g));
}
export const isStuck = (e) => !isWon(e) && !hasMove(e) && e.shufflesLeft === 0;
export const isFinished = (e) => isWon(e) || isOutOfTime(e) || isStuck(e);
export const canUndo = (e) => e.undosLeft > 0 && e.undoSnapshot != null && !isFinished(e);
export const canShuffle = (e) => e.shufflesLeft > 0 && !isFinished(e);
export const itemAt = (e, s) => e.grills[s.grill].spots[s.index];

export function canMove(e, from, to) {
  if (isFinished(e) || from.grill === to || to < 0 || to >= e.grills.length) return false;
  if (itemAt(e, from) == null || e.grills[from.grill].lockKey != null || e.grills[to].lockKey != null) return false;
  return hasRoom(e.grills[to]);
}

function settle(e, touched) {
  const queue = touched.slice();
  while (queue.length) {
    const g = queue.pop();
    const spots = e.grills[g].spots;
    const k = spots[0];
    if (k != null && spots.every((x) => x === k)) {
      e.grills[g].spots = [null, null, null];
      e.cleared++;
      e.lastClear = g;
      e.grills.forEach((gr, i) => { if (gr.lockKey === k) { gr.lockKey = null; queue.push(i); } });
    }
    if (isEmpty(e.grills[g]) && e.grills[g].plates.length) {
      e.grills[g].spots = e.grills[g].plates.shift().slice();
      queue.push(g);
    }
  }
}

/** Moves the item on `from` to Grill `to` (into `index` if free). Mutates e. */
export function move(e, from, to, index = null) {
  if (!canMove(e, from, to)) return false;
  const spots = e.grills[to].spots;
  const target = index != null && spots[index] == null ? index : spots.indexOf(null);
  e.undoSnapshot = { grills: clone(e.grills), cleared: e.cleared };
  const kind = itemAt(e, from);
  e.grills[from.grill].spots[from.index] = null;
  spots[target] = kind;
  e.moveCount++;
  e.lastClear = null;
  settle(e, [to, from.grill]);
  return true;
}

export function undo(e) {
  if (!canUndo(e)) return;
  e.grills = e.undoSnapshot.grills;
  e.cleared = e.undoSnapshot.cleared;
  e.undoSnapshot = null;
  e.undosLeft--;
  e.lastClear = null;
}

export function shuffle(e) {
  if (!canShuffle(e)) return;
  const spots = [];
  e.grills.forEach((g, gi) => { if (g.lockKey == null) g.spots.forEach((s, i) => { if (s != null) spots.push({ grill: gi, index: i }); }); });
  const items = rshuffle(e.rng, spots.map((s) => itemAt(e, s)));
  spots.forEach((s, i) => { e.grills[s.grill].spots[s.index] = items[i]; });
  e.shufflesLeft--;
  e.undoSnapshot = null;
  e.lastClear = null;
  settle(e, [...new Set(spots.map((s) => s.grill))]);
}

export function restart(e) {
  e.grills = clone(e.start.grills);
  e.cleared = 0;
  e.timeLeft = e.startSeconds;
  e.undosLeft = 1; e.shufflesLeft = 1; e.moveCount = 0; e.undoSnapshot = null; e.lastClear = null;
}

export function tick(e, dt) {
  if (!isFinished(e)) e.timeLeft = Math.max(0, e.timeLeft - dt);
}

function moves(e) {
  const out = [];
  e.grills.forEach((g, gi) => {
    if (g.lockKey != null) return;
    for (let i = 0; i < SPOTS; i++) {
      if (g.spots[i] == null) continue;
      for (let t = 0; t < e.grills.length; t++) if (canMove(e, { grill: gi, index: i }, t)) out.push([{ grill: gi, index: i }, t]);
    }
  });
  return out;
}

function greedyMove(e, rng) {
  const all = moves(e);
  if (!all.length) return null;
  const count = (k, g) => e.grills[g].spots.filter((x) => x === k).length;
  const score = ([from, to]) => {
    const k = itemAt(e, from), src = e.grills[from.grill];
    let s = 0;
    const there = count(k, to);
    if (there === 2) s += 100;
    if (there === 1) s += 20;
    if (count(k, from.grill) >= 2) s -= 30;
    if (src.spots.filter((x) => x != null).length === 1) s += src.plates.length ? 15 : 5;
    if (e.grills[to].spots.some((x) => x != null && x !== k)) s -= 10;
    return s;
  };
  const scored = all.map((m) => [m, score(m)]);
  const best = Math.max(...scored.map((x) => x[1]));
  const slack = rint(rng, 4) === 0 ? 15 : 0;
  return rpick(rng, scored.filter((x) => x[1] >= best - slack))[0];
}

function isSolvable(grills, attempts, rng) {
  for (let a = 0; a < attempts; a++) {
    const e = fromGrills(grills, Infinity);
    let steps = 0;
    while (!isWon(e) && steps < 600) {
      const m = greedyMove(e, rng);
      if (!m) break;
      move(e, m[0], m[1]);
      e.undoSnapshot = null;
      steps++;
    }
    if (isWon(e)) return true;
  }
  return false;
}
