// Cat Hatch engine: colored Blocks slide one cell at a time; a Block that
// slides onto Cats of its color swallows them, and a Cat of another color is
// in the way. A Block that has taken all the Cats it has room for is gone.
// Drop every Cat in as few moves as possible.
import { makeRng, rint, rpick, rshuffle } from "../core/rng.js";
import { levelSeed, ramp, isChallenge } from "../core/levels.js";
import { clone } from "../core/store.js";

export const DIRS = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
export const COLOR_NAMES = ["Red", "Blue", "Green", "Yellow", "Purple", "Teal"];
const UNDO_DEPTH = 200;
export const canLose = false;

/** What a level's board is made of. The same numbers as CatHatchEngine.Config. */
export function config(level) {
  const blocks = ramp(level, 3, 8);
  return {
    size: ramp(level, 6, 10), colors: Math.min(6, blocks), blocks, walls: ramp(level, 2, 13), minCats: ramp(level, 6, 24), maxRoom: ramp(level, 3, 6),
    walkSteps: ramp(level, 300, 2000),
    // How many Blocks should start shut in. A Challenge shuts in two more.
    stuck: Math.min(blocks - 1, ramp(level, 0, 3) + (isChallenge(level) ? 2 : 0)),
  };
}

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
export function deal(c, rng, stuck = c.stuck) {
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
  const order = [], solution = [], claimed = blocks.map(() => 0);
  const names = Object.keys(DIRS);
  for (let s = 0; s < c.walkSteps; s++) {
    // Of two Blocks, move the one that has reached fewer cells, so every color gets room for its Cats.
    const one = rint(rng, blocks.length), other = rint(rng, blocks.length);
    const i = claimed[other] < claimed[one] ? other : one, d = rpick(rng, names), dist = 1 + rint(rng, n);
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
        if (startEmpty[at] && first[at] === -1) { first[at] = i; claimed[i]++; order.push([row + r, col + c0]); }
      }
    }
  }
  // Plant Cats, never beside a Block of their color, and further off where there's room.
  const picks = [];
  for (const b of start) {
    const same = start.filter((x) => x.color === b.color).flatMap(cellsOf);
    const reached = rshuffle(rng, order.filter(([r, col]) => first[r * n + col] === b.id))
      .map((cell) => ({ cell, steps: Math.min(...same.map(([r, col]) => Math.abs(r - cell[0]) + Math.abs(col - cell[1]))) }));
    const spots = [...reached.filter((x) => x.steps >= 3), ...reached.filter((x) => x.steps === 2)];
    if (!spots.length) return null;
    picks.push({ cells: spots.slice(0, c.maxRoom).map((x) => x.cell) });
  }
  let total = picks.reduce((sum, p) => sum + p.cells.length, 0);
  if (total < c.minCats) return null;
  const target = c.minCats + rint(rng, 3);
  while (total > target) {
    const p = rpick(rng, picks.filter((q) => q.cells.length > 1));
    p.cells.pop();
    total--;
  }
  let cats = [];
  picks.forEach((p, i) => {
    for (const cell of p.cells) cats.push({ color: start[i].color, cell });
    start[i].room = p.cells.length;
  });
  if (stuckBlocks(n, walls, { blocks: start, cats }) < stuck) return null;
  cats = rshuffle(rng, cats).map((cat, id) => ({ id, ...cat }));
  return { walls, board: { blocks: start, cats }, solution };
}

/**
 * How many Blocks stay shut in until some Block is moved out of the way
 * (dragged without dropping a Cat). It plays generously: a Block that can
 * reach any Cat of its color vanishes, along with that color's Cats. Blocks
 * still stuck after that are stuck in real play too, until one of them is
 * moved aside. So the count may be too low, never too high.
 */
export function stuckBlocks(n, walls, board) {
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
  return stuck.length;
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

/** A game on a hand-made board (for checks). */
export function fromBoard(level, size, walls, board, par = 1) {
  return { level, size, walls, board: clone(board), start: clone(board), par, totalCats: board.cats.length, moves: 0, lastMoved: null, history: [] };
}

export function create(level) {
  const c = config(level), rng = makeRng(levelSeed(level, "catHatch"));
  // Shut-in Blocks are rare, so after enough tries the best deal will do.
  let best = null;
  for (let tries = 0; !best || (best.stuck < c.stuck && tries < 500); tries++) {
    const d = deal(c, rng, best ? best.stuck + 1 : 0);
    const par = d && fewestMoves(c.size, d.walls, d.board);
    if (par) best = { game: fromBoard(level, c.size, d.walls, d.board, par), stuck: stuckBlocks(c.size, d.walls, d.board) };
  }
  return best.game;
}
export const restarted = (e) => fromBoard(e.level, e.size, e.walls, e.start, e.par);

/**
 * About the fewest moves that drop every Cat, or null past `limit`. One move
 * drags a Block anywhere it can reach, taking the Cats it meets. A Block that
 * can fill up always does, as that only clears the way. When none can, the
 * places Blocks could be left are tried, and the few boards that open up the
 * most are followed.
 */
export function fewestMoves(n, walls, board, limit = 30, width = 12) {
  const settle = (node) => {
    for (;;) {
      const reaches = [];
      let filled = false;
      for (const b of node.blocks) {
        const r = reach(b, n, walls, node);
        if (r.cats.length >= b.room) {
          const taken = new Set(r.cats.slice(0, b.room));
          node.cats = node.cats.filter((c) => !taken.has(c.id));
          node.blocks = node.blocks.filter((x) => x !== b);
          node.moves++;
          filled = true;
          break;
        }
        reaches.push({ id: b.id, ...r });
      }
      if (filled) continue;
      node.open = reaches.reduce((sum, r) => sum + r.cells.length + r.cats.length * 8, 0);
      node.reaches = reaches;
      return node;
    }
  };
  let beam = [settle({ blocks: board.blocks, cats: board.cats, moves: 0 })], best = null;
  const seen = new Set();
  while (beam.length) {
    const next = [];
    for (const node of beam) {
      if (!node.cats.length) { best = Math.min(best ?? Infinity, node.moves); continue; }
      if (node.moves >= Math.min(limit, best ?? Infinity)) continue;
      for (const r of node.reaches) {
        const home = node.blocks.find((b) => b.id === r.id);
        const away = ([row, col]) => Math.abs(row - home.row) + Math.abs(col - home.col);
        // The spots furthest from here open the most; a few are enough.
        const spots = r.cells.sort((a, b) => away(b) - away(a) || a[0] - b[0] || a[1] - b[1]).slice(0, 12);
        for (const [row, col] of spots) {
          const to = {
            blocks: node.blocks.map((b) => (b === home ? { ...b, row, col, room: b.room - r.cats.length } : b)),
            cats: node.cats.filter((c) => !r.cats.includes(c.id)), moves: node.moves + 1,
          };
          const key = to.blocks.map((b) => `${b.id},${b.row},${b.col}`).join(";") + "|" + to.cats.length;
          if (seen.has(key)) continue;
          seen.add(key);
          next.push(settle(to));
        }
      }
    }
    beam = next.sort((a, b) => a.blocks.length - b.blocks.length || a.moves - b.moves || b.open - a.open).slice(0, width);
  }
  return best;
}

/** Everywhere a Block can slide to, and the Cats it would take on the way. */
function reach(b, n, walls, { blocks, cats: all }) {
  const shut = new Uint8Array(n * n), seen = new Uint8Array(n * n), catAt = new Map();
  for (const [r, c] of walls) shut[r * n + c] = 1;
  for (const o of blocks) if (o !== b) for (const [r, c] of o.shape) shut[(o.row + r) * n + o.col + c] = 1;
  for (const { id, color, cell: [r, c] } of all) if (color === b.color) catAt.set(r * n + c, id); else shut[r * n + c] = 1;
  const queue = [[b.row, b.col]], cells = [[b.row, b.col]], cats = [];
  seen[b.row * n + b.col] = 1;
  while (queue.length) {
    const [row, col] = queue.pop();
    for (const [dr, dc] of Object.values(DIRS)) {
      const r0 = row + dr, c0 = col + dc;
      if (r0 < 0 || c0 < 0 || r0 >= n || c0 >= n || seen[r0 * n + c0]) continue;
      if (!b.shape.every(([r, c]) => r0 + r < n && c0 + c < n && !shut[(r0 + r) * n + c0 + c])) continue;
      seen[r0 * n + c0] = 1;
      for (const [r, c] of b.shape) {
        const k = (r0 + r) * n + c0 + c;
        if (catAt.has(k)) { cats.push(catAt.get(k)); catAt.delete(k); }
      }
      queue.push([r0, c0]);
      cells.push([r0, c0]);
    }
  }
  return { cells, cats };
}

export const dropped = (e) => e.totalCats - e.board.cats.length;
export const isWon = (e) => e.board.cats.length === 0;
export const isLost = () => false;
/** The most moves that still earn 3 and 2 Stars. */
export const starLimits = (e) => [e.par + 1 + Math.floor(e.par / 5), e.par * 2];
export function starsOf(e) {
  const [three, two] = starLimits(e);
  return e.moves <= three ? 3 : e.moves <= two ? 2 : 1;
}
export const hasStarted = (e) => e.moves > 0;
export const canUndo = (e) => e.history.length > 0 && !isWon(e);
export const blockById = (e, id) => e.board.blocks.find((b) => b.id === id);

/** The Cats Block `id` would swallow sliding one cell `d`, or null if it can't move. */
function swallowed(e, id, d) {
  const b = blockById(e, id);
  if (isWon(e) || !b) return null;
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
  // Dragging the same Block on is still the same move.
  if (e.lastMoved !== id) e.moves++;
  e.lastMoved = id;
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
  e.lastMoved = null;
}
