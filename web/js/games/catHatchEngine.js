// Cat Hatch engine: colored Blocks slide one cell at a time; a Block that
// slides onto Cats of its color swallows them, and a Cat of another color is
// in the way. A Block that has taken all the Cats it has room for is gone.
// Drop every Cat before time runs out.
import { makeRng, rint, rpick, rshuffle } from "../core/rng.js";
import { clone } from "../core/store.js";

export const DIRS = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
export const COLOR_NAMES = ["Red", "Blue", "Green", "Yellow", "Purple"];
const UNDO_DEPTH = 200;
// apart: the fewest steps between a Cat and any Block of its color; nearShare: how
// many of the Cats may break that; clearing: some Block must be moved out of the way.
const CONFIG = {
  easy: { size: 6, colors: 3, blocks: 5, walls: 0, seconds: 120, minCats: 8, maxRoom: 3, walkSteps: 80, apart: 2, nearShare: 0.4, clearing: false },
  medium: { size: 7, colors: 4, blocks: 5, walls: 3, seconds: 150, minCats: 10, maxRoom: 4, walkSteps: 160, apart: 2, nearShare: 0, clearing: true },
  hard: { size: 8, colors: 5, blocks: 6, walls: 5, seconds: 180, minCats: 14, maxRoom: 5, walkSteps: 500, apart: 3, nearShare: 0, clearing: true },
};

const norm = (cells) => {
  const r = Math.min(...cells.map((c) => c[0])), c0 = Math.min(...cells.map((c) => c[1]));
  return cells.map(([a, b]) => [a - r, b - c0]).sort((x, y) => x[0] - y[0] || x[1] - y[1]);
};
/** Every block shape in every turn, smallest row and col at 0. */
export const SHAPES = (() => {
  const bases = [
    [[0, 0], [0, 1]], [[0, 0], [0, 1], [0, 2]], [[0, 0], [1, 0], [1, 1]], [[0, 0], [0, 1], [0, 2], [0, 3]],
    [[0, 0], [1, 0], [2, 0], [2, 1]], [[0, 0], [0, 1], [0, 2], [1, 1]], [[0, 0], [0, 1], [1, 0], [1, 1]],
  ];
  const all = [], keys = new Set();
  for (const base of bases) {
    let s = base;
    for (let t = 0; t < 4; t++) {
      for (const v of [s, s.map(([r, c]) => [r, -c])]) {
        const n = norm(v), k = JSON.stringify(n);
        if (!keys.has(k)) { keys.add(k); all.push(n); }
      }
      s = s.map(([r, c]) => [c, -r]);
    }
  }
  return all;
})();

export const cellsOf = (b) => b.shape.map(([r, c]) => [b.row + r, b.col + c]);
export const heightOf = (b) => Math.max(...b.shape.map((c) => c[0])) + 1;
export const widthOf = (b) => Math.max(...b.shape.map((c) => c[1])) + 1;

/**
 * Places Walls and Blocks, then slides Blocks around at random. A cell that
 * started empty and was first reached by Block B may hold a Cat of B's color:
 * replaying the slides swallows each Cat before anything else needs its cell,
 * so the board can always be solved. Returns null when the try came out thin
 * or too easy.
 */
export function deal(c, rng) {
  const n = c.size;
  const all = [];
  for (let r = 0; r < n; r++) for (let col = 0; col < n; col++) all.push([r, col]);
  const owner = Array(n * n).fill(-1);
  for (const [r, col] of rshuffle(rng, all).slice(0, c.walls)) owner[r * n + col] = -2;
  const walls = [];
  owner.forEach((o, i) => { if (o === -2) walls.push([Math.floor(i / n), i % n]); });
  const blocks = [];
  for (let i = 0; i < c.blocks; i++) {
    let placed = false;
    for (let t = 0; t < 60 && !placed; t++) {
      const shape = rpick(rng, SHAPES);
      const b = { id: i, color: i % c.colors, shape, row: 0, col: 0, room: 0 };
      b.row = rint(rng, n - heightOf(b) + 1);
      b.col = rint(rng, n - widthOf(b) + 1);
      if (cellsOf(b).every(([r, col]) => owner[r * n + col] === -1)) {
        for (const [r, col] of cellsOf(b)) owner[r * n + col] = i;
        blocks.push(b);
        placed = true;
      }
    }
    if (!placed) return null;
  }
  const start = clone(blocks);
  const startEmpty = owner.map((o) => o === -1);
  const first = Array(n * n).fill(-1);
  const order = [], solution = [];
  const names = Object.keys(DIRS);
  for (let s = 0; s < c.walkSteps; s++) {
    const i = rint(rng, blocks.length), d = rpick(rng, names), dist = 1 + rint(rng, n);
    const [dr, dc] = DIRS[d];
    const b = blocks[i];
    for (let k = 0; k < dist; k++) {
      const row = b.row + dr, col = b.col + dc;
      const open = b.shape.every(([r, c0]) => {
        const at = (row + r) * n + col + c0;
        return row + r >= 0 && row + r < n && col + c0 >= 0 && col + c0 < n && (owner[at] === -1 || owner[at] === i);
      });
      if (!open) break;
      for (const [r, c0] of b.shape) owner[(b.row + r) * n + b.col + c0] = -1;
      b.row = row; b.col = col;
      solution.push({ block: i, dir: d });
      for (const [r, c0] of b.shape) {
        const at = (row + r) * n + col + c0;
        owner[at] = i;
        if (startEmpty[at] && first[at] === -1) { first[at] = i; order.push([row + r, col + c0]); }
      }
    }
  }
  // Plant Cats, on cells away from every Block of their color where possible.
  const picks = [];
  for (const b of start) {
    const near = [], far = [];
    for (const [r, col] of rshuffle(rng, order.filter(([r, col]) => first[r * n + col] === b.id))) {
      const d = Math.min(...start.filter((x) => x.color === b.color).flatMap(cellsOf).map(([r2, c2]) => Math.abs(r - r2) + Math.abs(col - c2)));
      (d < c.apart ? near : far).push([r, col]);
    }
    const usable = c.nearShare > 0 ? [...far, ...near] : far;
    if (!usable.length) return null;
    picks.push({ cells: usable.slice(0, c.maxRoom), far: far.length });
  }
  let total = picks.reduce((sum, p) => sum + p.cells.length, 0);
  if (total < c.minCats) return null;
  const target = c.minCats + rint(rng, 3);
  while (total > target) {
    const p = rpick(rng, picks.filter((q) => q.cells.length > 1));
    p.cells.pop();
    total--;
  }
  const near = picks.reduce((sum, p) => sum + Math.max(0, p.cells.length - p.far), 0);
  if (near > total * c.nearShare) return null;
  let cats = [];
  picks.forEach((p, i) => {
    for (const cell of p.cells) cats.push({ color: start[i].color, cell });
    start[i].room = p.cells.length;
  });
  if (c.clearing && !needsClearing(n, walls, { blocks: start, cats })) return null;
  cats = rshuffle(rng, cats).map((cat, id) => ({ id, ...cat }));
  return { walls, board: { blocks: start, cats }, solution };
}

/**
 * Whether some Block must be moved out of the way (dragged without dropping
 * a Cat) before the board can be solved. It plays generously: a Block that
 * can reach any Cat of its color vanishes, along with that color's Cats.
 * Blocks still stuck after that are stuck in real play too, until one of
 * them is moved aside. So a yes is always right; a no may be too modest.
 */
export function needsClearing(n, walls, board) {
  let stuck = board.blocks;
  const gone = new Set();
  for (let freed = true; freed && stuck.length; ) {
    freed = false;
    for (const b of stuck) {
      if (!canReachACat(n, walls, board.cats, stuck, gone, b)) continue;
      stuck = stuck.filter((x) => x !== b);
      gone.add(b.color);
      freed = true;
    }
  }
  return stuck.length > 0;
}

function canReachACat(n, walls, cats, blocks, gone, b) {
  const shut = new Uint8Array(n * n), goal = new Uint8Array(n * n), seen = new Uint8Array(n * n);
  for (const [r, c] of walls) shut[r * n + c] = 1;
  for (const o of blocks) if (o !== b) for (const [r, c] of cellsOf(o)) shut[r * n + c] = 1;
  for (const { color, cell: [r, c] } of cats) {
    if (color === b.color) goal[r * n + c] = 1;
    else if (!gone.has(color)) shut[r * n + c] = 1;
  }
  const queue = [[b.row, b.col]];
  seen[b.row * n + b.col] = 1;
  while (queue.length) {
    const [row, col] = queue.pop();
    for (const [dr, dc] of Object.values(DIRS)) {
      const r0 = row + dr, c0 = col + dc;
      if (r0 < 0 || c0 < 0 || r0 >= n || c0 >= n || seen[r0 * n + c0]) continue;
      if (!b.shape.every(([r, c]) => r0 + r < n && c0 + c < n && !shut[(r0 + r) * n + c0 + c])) continue;
      if (b.shape.some(([r, c]) => goal[(r0 + r) * n + c0 + c])) return true;
      seen[r0 * n + c0] = 1;
      queue.push([r0, c0]);
    }
  }
  return false;
}

function raw(difficulty, size, walls, board, seconds) {
  return { difficulty, size, walls, board: clone(board), start: clone(board), timeLeft: seconds, startSeconds: seconds,
    totalCats: board.cats.length, moves: 0, history: [] };
}

export function create(difficulty, seed) {
  const c = CONFIG[difficulty], rng = makeRng(seed);
  let d = null;
  while (!d) d = deal(c, rng);
  return raw(difficulty, c.size, d.walls, d.board, c.seconds);
}

/** A game on a hand-made board (for checks). */
export function fromBoard(size, walls, board, seconds = 120, difficulty = "easy") {
  return raw(difficulty, size, walls, board, seconds);
}

export const CONFIGS = CONFIG;
export const dropped = (e) => e.totalCats - e.board.cats.length;
export const isWon = (e) => e.board.cats.length === 0;
export const isOutOfTime = (e) => !isWon(e) && e.timeLeft <= 0;
export const isFinished = (e) => isWon(e) || isOutOfTime(e);
export const hasStarted = (e) => e.moves > 0;
export const canUndo = (e) => e.history.length > 0 && !isFinished(e);
export const blockById = (e, id) => e.board.blocks.find((b) => b.id === id);

/** The Cats Block `id` would swallow sliding one cell `d`, or null if it can't move. */
function swallowed(e, id, d) {
  const b = blockById(e, id);
  if (isFinished(e) || !b) return null;
  const n = e.size, [dr, dc] = DIRS[d];
  const others = new Set();
  for (const o of e.board.blocks) if (o.id !== id) for (const [r, c] of cellsOf(o)) others.add(r * n + c);
  const walls = new Set(e.walls.map(([r, c]) => r * n + c));
  const taken = [];
  for (const [r0, c0] of cellsOf(b)) {
    const r = r0 + dr, c = c0 + dc;
    if (r < 0 || r >= n || c < 0 || c >= n || walls.has(r * n + c) || others.has(r * n + c)) return null;
    const cat = e.board.cats.find((x) => x.cell[0] === r && x.cell[1] === c);
    if (cat) {
      if (cat.color !== b.color) return null;
      taken.push(cat);
    }
  }
  return taken.length <= b.room ? taken : null;
}

export const canSlide = (e, id, d) => swallowed(e, id, d) != null;

/** Slides one cell. Returns null if blocked, else {dropped: [catIds], emptied}. */
export function slide(e, id, d) {
  const taken = swallowed(e, id, d);
  if (!taken) return null;
  const b = blockById(e, id);
  b.row += DIRS[d][0]; b.col += DIRS[d][1];
  b.room -= taken.length;
  const ids = new Set(taken.map((c) => c.id));
  e.board.cats = e.board.cats.filter((c) => !ids.has(c.id));
  e.moves++;
  const emptied = taken.length > 0 && b.room === 0;
  if (emptied) e.board.blocks = e.board.blocks.filter((x) => x.id !== id);
  return { dropped: [...ids], emptied };
}

/** Remembers `before` (the board as a drag began) for Undo, if the board moved since. */
export function markUndoPoint(e, before) {
  if (JSON.stringify(before) === JSON.stringify(e.board)) return;
  e.history.push(before);
  if (e.history.length > UNDO_DEPTH) e.history.shift();
}

export function undo(e) {
  if (!canUndo(e)) return;
  e.board = e.history.pop();
}

export function restart(e) {
  e.board = clone(e.start);
  e.history = [];
  e.timeLeft = e.startSeconds;
  e.moves = 0;
}

export function tick(e, seconds) {
  if (!isFinished(e)) e.timeLeft = Math.max(0, e.timeLeft - seconds);
}
