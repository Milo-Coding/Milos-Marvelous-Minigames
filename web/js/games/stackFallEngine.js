// Stack Fall: four-block pieces fall into a 10x20 Well; full rows clear and
// every 10 rows the pieces fall faster. Kinds 0..6 are I O T S Z J L.
import { makeRng, randomSeed, rshuffle } from "../core/rng.js";

export const COLS = 10, ROWS = 20, PREVIEW = 3;
const LOCK_DELAY = 0.5, MAX_RESETS = 15;
const I = 0, O = 1;
const BOX = [4, 2, 3, 3, 3, 3, 3];
const SPAWN = [
  [[1, 0], [1, 1], [1, 2], [1, 3]], [[0, 0], [0, 1], [1, 0], [1, 1]], [[0, 1], [1, 0], [1, 1], [1, 2]],
  [[0, 1], [0, 2], [1, 0], [1, 1]], [[0, 0], [0, 1], [1, 1], [1, 2]], [[0, 0], [1, 0], [1, 1], [1, 2]], [[0, 2], [1, 0], [1, 1], [1, 2]],
];
export const KIND_COLOR = [4, 2, 8, 3, 0, 6, 1];

export function kindCells(kind, rotation) {
  let cells = SPAWN[kind];
  for (let i = 0; i < rotation % 4; i++) cells = cells.map(([r, c]) => [c, BOX[kind] - 1 - r]);
  return cells;
}
export const pieceCells = (p) => kindCells(p.kind, p.rotation).map(([r, c]) => [p.row + r, p.col + c]);
const spawnPiece = (kind) => (kind === I ? { kind, rotation: 0, row: -1, col: 3 } : kind === O ? { kind, rotation: 0, row: 0, col: 4 } : { kind, rotation: 0, row: 0, col: 3 });

function kicks(kind, rotation) {
  const up = kind === I ? [
    [[0, 0], [-2, 0], [1, 0], [-2, -1], [1, 2]], [[0, 0], [-1, 0], [2, 0], [-1, 2], [2, -1]],
    [[0, 0], [2, 0], [-1, 0], [2, 1], [-1, -2]], [[0, 0], [1, 0], [-2, 0], [1, -2], [-2, 1]],
  ] : [
    [[0, 0], [-1, 0], [-1, 1], [0, -2], [-1, -2]], [[0, 0], [1, 0], [1, -1], [0, 2], [1, 2]],
    [[0, 0], [1, 0], [1, 1], [0, -2], [1, -2]], [[0, 0], [-1, 0], [-1, -1], [0, 2], [-1, 2]],
  ];
  return up[rotation % 4].map(([x, y]) => [x, -y]);
}

function refill(e) { while (e.queue.length < 7 + PREVIEW) e.queue.push(...rshuffle(e.rng, [0, 1, 2, 3, 4, 5, 6])); }
function takeNext(e) { const k = e.queue.shift(); refill(e); return k; }
function spawn(e, kind) {
  e.active = spawnPiece(kind);
  e.fallTimer = 0; e.lockTimer = 0; e.lockResets = 0; e.lowestRow = e.active.row;
  if (!fits(e, e.active)) e.isOver = true;
}

/** startLevel is picked before the run: a higher one falls faster and pays
 *  more from the first piece. */
export function create(startLevel, seed = randomSeed()) {
  const e = { startLevel, rng: makeRng(seed), grid: [...Array(ROWS)].map(() => Array(COLS).fill(null)),
    active: null, hold: null, canHold: true, queue: [], score: 0, lines: 0, locked: 0, isOver: false, fallTimer: 0, lockTimer: 0, lockResets: 0, lowestRow: 0 };
  refill(e);
  spawn(e, takeNext(e));
  return e;
}

export const restarted = (e) => create(e.startLevel);
export const isFinished = (e) => e.isOver;
export const level = (e) => e.startLevel + Math.floor(e.lines / 10);
export const nextKinds = (e) => e.queue.slice(0, PREVIEW);
export const hasStarted = (e) => e.locked > 0 || e.score > 0;
export const fallInterval = (lv) => Math.max(0.05, Math.pow(0.05, (lv - 1) / 14));
export function fits(e, p) {
  return pieceCells(p).every(([r, c]) => c >= 0 && c < COLS && r < ROWS && (r < 0 || e.grid[r][c] == null));
}
const moved = (p, dr = 0, dc = 0) => ({ ...p, row: p.row + dr, col: p.col + dc });
export const isGrounded = (e) => !fits(e, moved(e.active, 1));
export function ghost(e) { let p = e.active; while (fits(e, moved(p, 1))) p = moved(p, 1); return p; }

function shifted(e) {
  if (e.active.row > e.lowestRow) { e.lowestRow = e.active.row; e.lockResets = 0; }
  if (e.lockResets < MAX_RESETS) { if (e.lockTimer > 0) e.lockResets++; e.lockTimer = 0; }
}
export function move(e, dc) {
  if (e.isOver) return false;
  const p = moved(e.active, 0, dc);
  if (!fits(e, p)) return false;
  e.active = p; shifted(e); return true;
}
export function rotate(e) {
  if (e.isOver || e.active.kind === O) return false;
  for (const [dc, dr] of kicks(e.active.kind, e.active.rotation)) {
    const p = { ...moved(e.active, dr, dc), rotation: (e.active.rotation + 1) % 4 };
    if (fits(e, p)) { e.active = p; shifted(e); return true; }
  }
  return false;
}
export function softDrop(e) {
  if (e.isOver || isGrounded(e)) return false;
  e.active.row++; e.score++; e.fallTimer = 0; shifted(e); return true;
}
export function hardDrop(e) {
  if (e.isOver) return null;
  const g = ghost(e);
  e.score += 2 * (g.row - e.active.row);
  e.active = g;
  return lock(e);
}
export function hold(e) {
  if (e.isOver || !e.canHold) return false;
  const cur = e.active.kind;
  const incoming = e.hold ?? takeNext(e);
  e.hold = cur;
  spawn(e, incoming);
  e.canHold = false;
  return true;
}
export function tick(e, dt) {
  if (e.isOver) return null;
  if (isGrounded(e)) { e.fallTimer = 0; e.lockTimer += dt; return e.lockTimer >= LOCK_DELAY ? lock(e) : null; }
  e.fallTimer += dt;
  const iv = fallInterval(level(e));
  while (e.fallTimer >= iv && !isGrounded(e)) {
    e.fallTimer -= iv;
    e.active.row++;
    if (e.active.row > e.lowestRow) { e.lowestRow = e.active.row; e.lockResets = 0; }
  }
  if (isGrounded(e)) e.fallTimer = 0;
  return null;
}
function lock(e) {
  const cells = pieceCells(e.active);
  for (const [r, c] of cells) if (r >= 0) e.grid[r][c] = e.active.kind;
  e.locked++;
  e.canHold = true;
  if (cells.some(([r]) => r < 0)) { e.isOver = true; return null; }
  const full = [...Array(ROWS).keys()].filter((r) => e.grid[r].every((x) => x != null));
  const points = [0, 100, 300, 500, 800][full.length] * level(e);
  if (full.length) {
    e.grid = [...[...Array(full.length)].map(() => Array(COLS).fill(null)), ...e.grid.filter((_, r) => !full.includes(r))];
    e.lines += full.length;
    e.score += points;
  }
  spawn(e, takeNext(e));
  return { rows: full, points };
}
