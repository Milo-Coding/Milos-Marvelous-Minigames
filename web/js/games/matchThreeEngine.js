// Swap-to-match puzzle on an 8x8 board, row-major. Swapping two adjacent gems
// must line up 3+ of a kind; matches clear, gems fall, cascades score more.
import { makeRng, rint, rpick, rshuffle } from "../core/rng.js";

export const SIZE = 8, KINDS = 6, POINTS = 10;
export const MODES = {
  easy: { moves: 30, target: 2000 },
  medium: { moves: 25, target: 2800 },
  hard: { moves: 20, target: 3350 },
};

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
    const counts = Array(KINDS).fill(0);
    for (const g of cells) { const k = matchKind(g); if (k != null) counts[k]++; }
    let kind = 0;
    for (let k = 1; k < KINDS; k++) if (counts[k] > counts[kind]) kind = k;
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
  return { id: e.nextID++, kind: kind ?? rint(e.rng, KINDS), special: null };
}

function makeStableBoard(e) {
  for (;;) {
    const kinds = Array(SIZE * SIZE).fill(-1);
    for (let i = 0; i < kinds.length; i++) {
      const r = Math.floor(i / SIZE), c = i % SIZE;
      let allowed = [...Array(KINDS).keys()];
      if (c >= 2 && kinds[i - 1] === kinds[i - 2]) allowed = allowed.filter((k) => k !== kinds[i - 1]);
      if (r >= 2 && kinds[i - SIZE] === kinds[i - 2 * SIZE]) allowed = allowed.filter((k) => k !== kinds[i - SIZE]);
      kinds[i] = rpick(e.rng, allowed);
    }
    if (validSwaps(kinds.map((k) => ({ kind: k }))).length) return kinds.map((k) => newGem(e, k));
  }
}

export function create(difficulty, seed, unlimited = false) {
  const e = { difficulty, score: 0, movesLeft: MODES[difficulty].moves, rng: makeRng(seed), nextID: 0, unlimited, playedCount: 0, board: [] };
  e.board = makeStableBoard(e);
  return e;
}

export const didWin = (e) => !e.unlimited && e.score >= MODES[e.difficulty].target;
export const isFinished = (e) => !e.unlimited && (didWin(e) || e.movesLeft === 0);
export const movesPlayed = (e) => e.playedCount;

/** Applies a swap; returns the steps to animate, or null when it makes no match. */
export function applySwap(e, a, b) {
  if (isFinished(e) || !areAdjacent(a, b)) return null;
  const cells = e.board.slice();
  [cells[a], cells[b]] = [cells[b], cells[a]];
  let forced = swapActivation(cells, a, b);
  if (!forced.cells.size && !matches(cells).size) return null;
  const steps = [{ kind: "swap", board: cells.slice(), score: e.score }];
  let cascade = 1;
  for (;;) {
    const res = resolve(cells, forced.cells, forced.fired, cascade === 1 ? [a, b] : []);
    forced = { cells: new Set(), fired: new Set() };
    if (!res.cleared.size) break;
    e.score += res.cleared.size * POINTS * cascade;
    for (const i of res.cleared) cells[i] = null;
    for (const [i, sp] of res.created) cells[i] = { ...cells[i], special: sp };
    steps.push({ kind: "clear", board: cells.slice(), score: e.score, cascade, blasts: res.blasts });
    for (let c = 0; c < SIZE; c++) {
      const col = [];
      for (let r = 0; r < SIZE; r++) if (cells[r * SIZE + c]) col.push(cells[r * SIZE + c]);
      const missing = SIZE - col.length;
      for (let r = 0; r < SIZE; r++) cells[r * SIZE + c] = r < missing ? newGem(e) : col[r - missing];
    }
    steps.push({ kind: "fall", board: cells.slice(), score: e.score, cascade });
    cascade++;
  }
  e.board = cells;
  e.playedCount++;
  if (!e.unlimited) e.movesLeft--;
  if (!isFinished(e) && !validSwaps(e.board).length) {
    let gems = e.board.slice();
    do rshuffle(e.rng, gems); while (matches(gems).size || !validSwaps(gems).length);
    e.board = gems;
    steps.push({ kind: "shuffle", board: gems.slice(), score: e.score });
  }
  return steps;
}
