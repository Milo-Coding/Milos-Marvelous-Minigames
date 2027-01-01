// Swap-to-match puzzle on an 8x8 board, row-major. Swapping two adjacent gems
// must line up 3+ of a kind; matches clear, gems fall, cascades score more.
// Level 0 is Unlimited, with no goals and no move limit.
import { makeRng, randomSeed, rint, rpick, rshuffle } from "../core/rng.js";
import { isChallenge, levelDifficulty, levelSeed, ramp } from "../core/levels.js";

export const SIZE = 8, POINTS = 10;
export const canLose = true;

/**
 * Levels take turns: score, collect, ice. A Challenge asks for two things at
 * once. Goals are {type: "score", count}, {type: "collect", kind, count} or
 * {type: "ice"}.
 */
function config(level, rng) {
  const kinds = level < 9 ? 5 : 6, moves = ramp(level, 20, 26), iceMargin = level < 20 ? 1 : 0;
  const collect = (n, count) => rshuffle(rng, [...Array(kinds).keys()]).slice(0, n).sort().map((kind) => ({ type: "collect", kind, count }));
  if (isChallenge(level)) return { kinds, goals: [...collect(1, ramp(level, 10, 22)), { type: "ice" }], moves: moves + 4, ice: ramp(level, 6, 16), doubleIce: ramp(level, 0, 6), iceMargin };
  if (level % 5 === 1 || level % 5 === 4) return { kinds, goals: [{ type: "score", count: Math.floor(((1000 + 1300 * levelDifficulty(level)) * (kinds === 5 ? 1.25 : 1)) / 50) * 50 }], moves, ice: 0, doubleIce: 0 };
  if (level % 5 === 2) return { kinds, goals: collect(level < 12 ? 2 : level < 32 ? 3 : 4, ramp(level, 14, 22)), moves, ice: 0, doubleIce: 0 };
  return { kinds, goals: [{ type: "ice" }], moves: moves + 4, ice: ramp(level, 6, 20), doubleIce: ramp(level, 0, 8), iceMargin };
}

/** Ice lies in the same patch on both halves, and never in a corner. */
function layIce(c, rng) {
  const ice = Array(SIZE * SIZE).fill(0), m = c.iceMargin, half = [];
  if (!c.ice) return ice;
  for (let r = m; r < SIZE - m; r++) for (let k = m; k < SIZE / 2; k++) if (k || (r && r < SIZE - 1)) half.push(r * SIZE + k);
  rshuffle(rng, half);
  const centers = half.slice(0, 2);
  const near = (i) => Math.min(...centers.map((x) => Math.abs(Math.floor(x / SIZE) - Math.floor(i / SIZE)) + Math.abs((x % SIZE) - (i % SIZE))));
  const cells = half.sort((a, b) => near(a) - near(b)).flatMap((i) => [i, Math.floor(i / SIZE) * SIZE + SIZE - 1 - (i % SIZE)]);
  cells.slice(0, c.ice).forEach((i, n) => { ice[i] = n < c.doubleIce ? 2 : 1; });
  return ice;
}

/** What's still missing for a goal, given {score, collected, ice}. */
export const missing = (goal, s) => goal.type === "score" ? Math.max(0, goal.count - s.score)
  : goal.type === "collect" ? Math.max(0, goal.count - s.collected[goal.kind]) : s.ice.reduce((a, b) => a + b, 0);
export const isUnlimited = (e) => e.level === 0;
export const movesLeft = (e) => Math.max(0, e.moves - e.movesPlayed);
export const isWon = (e) => !isUnlimited(e) && e.goals.every((g) => missing(g, e) === 0);
export const isLost = (e) => !isUnlimited(e) && !isWon(e) && movesLeft(e) === 0;
export const isFinished = (e) => isWon(e) || isLost(e);
export const hasStarted = (e) => e.movesPlayed > 0;
/** Moves that must be left for 3 and 2 stars. */
export const starLimits = (e) => [Math.max(2, Math.floor((e.moves * 3) / 10)), Math.max(1, Math.floor(e.moves / 8))];
export const starsOf = (e) => (movesLeft(e) >= starLimits(e)[0] ? 3 : movesLeft(e) >= starLimits(e)[1] ? 2 : 1);

const matchKind = (g) => (g && g.special !== "colorClearer" ? g.kind : null);
export const areAdjacent = (a, b) =>
  Math.abs(Math.floor(a / SIZE) - Math.floor(b / SIZE)) + Math.abs((a % SIZE) - (b % SIZE)) === 1;

export function runs(cells) {
  const out = [];
  for (let line = 0; line < SIZE; line++) {
    for (const horizontal of [true, false]) {
      const idx = (k) => (horizontal ? line * SIZE + k : k * SIZE + line);
      let start = 0;
      for (let k = 1; k <= SIZE; k++) {
        const sk = matchKind(cells[idx(start)]);
        const same = k < SIZE && sk != null && matchKind(cells[idx(k)]) === sk;
        if (!same) {
          if (k - start >= 3 && sk != null) {
            const c = [];
            for (let j = start; j < k; j++) c.push(idx(j));
            out.push({ cells: c, horizontal });
          }
          start = k;
        }
      }
    }
  }
  return out;
}
export const matches = (cells) => new Set(runs(cells).flatMap((r) => r.cells));

function swapActivation(cells, a, b) {
  const ga = cells[a], gb = cells[b];
  if (!ga || !gb) return { cells: new Set(), fired: new Set() };
  const n = SIZE * SIZE;
  const ca = ga.special === "colorClearer", cb = gb.special === "colorClearer";
  if (ca && cb) return { cells: new Set([...Array(n).keys()]), fired: new Set([a, b]) };
  if (ca || cb) {
    const [clearer, other] = ca ? [a, gb] : [b, ga];
    const s = new Set([clearer]);
    for (let i = 0; i < n; i++) if (matchKind(cells[i]) === other.kind) s.add(i);
    return { cells: s, fired: new Set([clearer]) };
  }
  if (ga.special && gb.special) return { cells: new Set([a, b]), fired: new Set() };
  return { cells: new Set(), fired: new Set() };
}

function isPowerupSwap(cells, a, b) {
  const x = cells[a]?.special, y = cells[b]?.special;
  return x === "colorClearer" || y === "colorClearer" || (!!x && !!y);
}

function blast(special, index, cells) {
  const r = Math.floor(index / SIZE), c = index % SIZE;
  const s = new Set();
  if (special === "rowClearer") for (let k = 0; k < SIZE; k++) s.add(r * SIZE + k);
  else if (special === "columnClearer") for (let k = 0; k < SIZE; k++) s.add(k * SIZE + c);
  else if (special === "bomb") {
    for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
      if (r + dr >= 0 && r + dr < SIZE && c + dc >= 0 && c + dc < SIZE) s.add((r + dr) * SIZE + c + dc);
    }
  } else {
    const counts = Array(6).fill(0);
    for (const g of cells) { const k = matchKind(g); if (k != null) counts[k]++; }
    let kind = 0;
    for (let k = 1; k < 6; k++) if (counts[k] > counts[kind]) kind = k;
    cells.forEach((g, i) => { if (matchKind(g) === kind) s.add(i); });
    s.add(index);
  }
  return s;
}

function powerupsCreated(found, cells, swapped) {
  const created = new Map();
  const used = new Set();
  const place = (special, cands, preferring) => {
    const free = cands.filter((i) => !cells[i]?.special && !created.has(i));
    if (!free.length) return;
    const spot = preferring.find((p) => free.includes(p)) ?? free[Math.floor(free.length / 2)];
    created.set(spot, special);
  };
  found.forEach((run, i) => {
    if (run.cells.length >= 5) { used.add(i); place("colorClearer", run.cells, swapped); }
  });
  found.forEach((hr, i) => {
    if (!hr.horizontal || used.has(i)) return;
    for (let j = 0; j < found.length; j++) {
      const v = found[j];
      if (v.horizontal || used.has(j)) continue;
      const shared = hr.cells.find((x) => v.cells.includes(x));
      if (shared == null) continue;
      used.add(i); used.add(j);
      place("bomb", [shared, ...hr.cells, ...v.cells], [shared]);
      break;
    }
  });
  found.forEach((run, i) => {
    if (run.cells.length === 4 && !used.has(i)) place(run.horizontal ? "rowClearer" : "columnClearer", run.cells, swapped);
  });
  return created;
}

function resolve(cells, forced, alreadyFired, swapped) {
  const found = runs(cells);
  const created = powerupsCreated(found, cells, swapped);
  const cleared = new Set([...forced, ...found.flatMap((r) => r.cells)]);
  const fired = new Set(alreadyFired);
  const blasts = {};
  const pending = [...cleared];
  while (pending.length) {
    const i = pending.pop();
    const sp = cells[i]?.special;
    if (!sp || fired.has(i)) continue;
    fired.add(i);
    blasts[i] = sp;
    for (const hit of blast(sp, i, cells)) {
      if (!cleared.has(hit) && cells[hit]) { cleared.add(hit); pending.push(hit); }
    }
  }
  for (const k of created.keys()) cleared.delete(k);
  for (const i of alreadyFired) if (cells[i]?.special === "colorClearer") blasts[i] = "colorClearer";
  return { cleared, created, blasts };
}

export function validSwaps(cells) {
  const moves = [];
  const w = cells.slice();
  for (let i = 0; i < SIZE * SIZE; i++) {
    for (const j of [i + 1, i + SIZE]) {
      if (j >= SIZE * SIZE || !areAdjacent(i, j)) continue;
      [w[i], w[j]] = [w[j], w[i]];
      if (isPowerupSwap(w, i, j) || matches(w).size) moves.push([i, j]);
      [w[i], w[j]] = [w[j], w[i]];
    }
  }
  return moves;
}

function newGem(e, kind) {
  return { id: e.nextID++, kind: kind ?? rint(e.rng, e.kinds), special: null };
}

function makeStableBoard(e) {
  for (;;) {
    const kinds = Array(SIZE * SIZE).fill(-1);
    for (let i = 0; i < kinds.length; i++) {
      const r = Math.floor(i / SIZE), c = i % SIZE;
      let allowed = [...Array(e.kinds).keys()];
      if (c >= 2 && kinds[i - 1] === kinds[i - 2]) allowed = allowed.filter((k) => k !== kinds[i - 1]);
      if (r >= 2 && kinds[i - SIZE] === kinds[i - 2 * SIZE]) allowed = allowed.filter((k) => k !== kinds[i - SIZE]);
      kinds[i] = rpick(e.rng, allowed);
    }
    if (validSwaps(kinds.map((k) => ({ kind: k }))).length) return kinds.map((k) => newGem(e, k));
  }
}

export function create(level) {
  const rng = makeRng(level === 0 ? randomSeed() : levelSeed(level, "matchThree"));
  const c = level === 0 ? { kinds: 6, goals: [], moves: 0, ice: 0 } : config(level, rng);
  const e = { level, kinds: c.kinds, goals: c.goals, moves: c.moves, score: 0, movesPlayed: 0, collected: Array(c.kinds).fill(0), ice: layIce(c, rng), rng, nextID: 0, board: [] };
  e.board = makeStableBoard(e);
  return e;
}
export const restarted = (e) => create(e.level);

/** Applies a swap; returns the steps to animate, or null when it makes no match. */
export function applySwap(e, a, b) {
  if (isFinished(e) || !areAdjacent(a, b)) return null;
  const cells = e.board.slice();
  [cells[a], cells[b]] = [cells[b], cells[a]];
  let forced = swapActivation(cells, a, b);
  if (!forced.cells.size && !matches(cells).size) return null;
  const step = (kind, board, more) => ({ kind, board: board.slice(), score: e.score, ice: e.ice.slice(), collected: e.collected.slice(), ...more });
  const steps = [step("swap", cells)];
  let cascade = 1;
  for (;;) {
    const res = resolve(cells, forced.cells, forced.fired, cascade === 1 ? [a, b] : []);
    forced = { cells: new Set(), fired: new Set() };
    if (!res.cleared.size) break;
    e.score += res.cleared.size * POINTS * cascade;
    for (const i of res.cleared) {
      const k = matchKind(cells[i]);
      if (k != null) e.collected[k]++;
      cells[i] = null;
    }
    // A gem that turned into a Powerup was part of a match too.
    for (const i of res.created.keys()) e.collected[cells[i].kind]++;
    for (const i of [...res.cleared, ...res.created.keys()]) if (e.ice[i]) e.ice[i]--;
    for (const [i, sp] of res.created) cells[i] = { ...cells[i], special: sp };
    steps.push(step("clear", cells, { cascade, blasts: res.blasts }));
    for (let c = 0; c < SIZE; c++) {
      const col = [];
      for (let r = 0; r < SIZE; r++) if (cells[r * SIZE + c]) col.push(cells[r * SIZE + c]);
      const missing = SIZE - col.length;
      for (let r = 0; r < SIZE; r++) cells[r * SIZE + c] = r < missing ? newGem(e) : col[r - missing];
    }
    steps.push(step("fall", cells, { cascade }));
    cascade++;
  }
  e.board = cells;
  e.movesPlayed++;
  if (!isFinished(e) && !validSwaps(e.board).length) {
    let gems = e.board.slice();
    do rshuffle(e.rng, gems); while (matches(gems).size || !validSwaps(gems).length);
    e.board = gems;
    steps.push(step("shuffle", gems));
  }
  return steps;
}
