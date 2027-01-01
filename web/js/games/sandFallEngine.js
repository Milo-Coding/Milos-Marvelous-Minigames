// Sand Fall: one-color pieces fall into a 15x30 Well and crumble into sand
// (4x4 grains per block). A color that connects wall to wall clears.
// A grain byte holds color (low 3 bits, 1...5) and shade (bits 3-4).
import { makeRng, randomSeed, rint, rrange, rshuffle } from "../core/rng.js";
import { kindCells } from "./stackFallEngine.js";

export const COLS = 15, ROWS = 30, N = 4, W = COLS * N, H = ROWS * N, PREVIEW = 2, RULES_VERSION = 3;
const LOCK_DELAY = 0.4, MAX_RESETS = 12, SAND_STEP = 1 / 120, BANDS_PER_LEVEL = 5;
/** How many sand colors a run may have. */
export const COLOR_CHOICES = [3, 4, 5];
const I = 0, O = 1;

export const colorOf = (g) => g & 7;
export const shadeOf = (g) => (g >> 3) & 3;

export const blocksOf = (p) => kindCells(p.kind, p.rotation).map(([r, c]) => [p.col + c, p.y + r * N]);
const spawnPiece = (n) => {
  const mid = Math.floor(COLS / 2);
  return n.kind === I ? { kind: n.kind, color: n.color, rotation: 0, col: mid - 2, y: -N } : { kind: n.kind, color: n.color, rotation: 0, col: mid - 1, y: 0 };
};

function refill(e) {
  while (e.queue.length < 7 + PREVIEW) e.queue.push(...rshuffle(e.rng, [0, 1, 2, 3, 4, 5, 6]).map((kind) => ({ kind, color: rrange(e.rng, 1, e.colors) })));
}
function takeNext(e) { const n = e.queue.shift(); refill(e); return n; }
function spawn(e, n) {
  e.active = spawnPiece(n);
  e.fallTimer = 0; e.lockTimer = 0; e.lockResets = 0; e.lowestY = e.active.y;
  if (!fits(e, e.active)) e.isOver = true;
}

export function create(colors, startLevel = 1, seed = randomSeed()) {
  const e = { colors, startLevel, rulesVersion: RULES_VERSION, rng: makeRng(seed), grains: Array(W * H).fill(0), active: null, queue: [], score: 0, bands: 0, locked: 0, chain: 0,
    isOver: false, isSettled: true, fallTimer: 0, lockTimer: 0, sandTimer: 0, lockResets: 0, lowestY: 0, steps: 0 };
  refill(e);
  spawn(e, takeNext(e));
  return e;
}

export const restarted = (e) => create(e.colors, e.startLevel);
export const isFinished = (e) => e.isOver;
export const hasStarted = (e) => e.locked > 0;
export const level = (e) => e.startLevel + Math.floor(e.bands / BANDS_PER_LEVEL);
export const nextPieces = (e) => e.queue.slice(0, PREVIEW);
export const fallInterval = (lv) => Math.max(0.1, 0.8 * Math.pow(0.85, lv - 1));

export function fits(e, p) {
  for (const [col, by] of blocksOf(p)) {
    if (col < 0 || col >= COLS || by + N > H) return false;
    for (let y = Math.max(0, by); y < by + N; y++) {
      const row = y * W + col * N;
      for (let i = row; i < row + N; i++) if (e.grains[i]) return false;
    }
  }
  return true;
}
export const isGrounded = (e) => !fits(e, { ...e.active, y: e.active.y + 1 });

function shifted(e) {
  if (e.active.y > e.lowestY) { e.lowestY = e.active.y; e.lockResets = 0; }
  if (e.lockResets < MAX_RESETS) { if (e.lockTimer > 0) e.lockResets++; e.lockTimer = 0; }
}
export function move(e, dc) {
  if (e.isOver) return false;
  const p = { ...e.active, col: e.active.col + dc };
  if (!fits(e, p)) return false;
  e.active = p; shifted(e); return true;
}
export function rotate(e) {
  if (e.isOver || e.active.kind === O) return false;
  for (const [dc, dy] of [[0, 0], [-1, 0], [1, 0], [-2, 0], [2, 0], [0, -N / 2], [0, -N]]) {
    const p = { ...e.active, rotation: (e.active.rotation + 1) % 4, col: e.active.col + dc, y: e.active.y + dy };
    if (fits(e, p)) { e.active = p; shifted(e); return true; }
  }
  return false;
}
export function softDrop(e) {
  if (e.isOver || isGrounded(e)) return false;
  for (let i = 0; i < N && !isGrounded(e); i++) e.active.y++;
  e.fallTimer = 0; shifted(e); return true;
}
export function hardDrop(e) {
  if (e.isOver) return [];
  while (!isGrounded(e)) e.active.y++;
  return lock(e);
}
export function tick(e, dt) {
  if (e.isOver) return [];
  const clears = [];
  e.sandTimer += dt;
  let budget = 8;
  while (e.sandTimer >= SAND_STEP && budget > 0) {
    e.sandTimer -= SAND_STEP;
    budget--;
    if (e.isSettled) continue;
    if (stepSand(e)) clears.push(...clearBands(e));
  }
  if (budget === 0) e.sandTimer = 0;
  if (isGrounded(e)) {
    e.fallTimer = 0;
    e.lockTimer += dt;
    if (e.lockTimer >= LOCK_DELAY) clears.push(...lock(e));
    return clears;
  }
  e.fallTimer += dt;
  const iv = fallInterval(level(e)) / N;
  while (e.fallTimer >= iv && !isGrounded(e)) {
    e.fallTimer -= iv;
    e.active.y++;
    if (e.active.y > e.lowestY) { e.lowestY = e.active.y; e.lockResets = 0; }
  }
  if (isGrounded(e)) e.fallTimer = 0;
  return clears;
}
function lock(e) {
  let outside = false;
  for (const [col, by] of blocksOf(e.active)) {
    for (let y = by; y < by + N; y++) {
      if (y < 0) { outside = true; continue; }
      for (let x = col * N; x < col * N + N; x++) e.grains[y * W + x] = e.active.color | (rint(e.rng, 4) << 3);
    }
  }
  e.locked++;
  e.chain = 0;
  e.isSettled = false;
  if (outside) { e.isOver = true; return []; }
  const clears = clearBands(e);
  spawn(e, takeNext(e));
  return clears;
}

export function stepSand(e) {
  const g = e.grains;
  let moved = false;
  e.steps++;
  const leftFirst = e.steps % 2 === 0;
  const blocks = e.isOver ? [] : blocksOf(e.active);
  const open = (x, y) => {
    if (x < 0 || x >= W || g[y * W + x]) return false;
    for (const [col, by] of blocks) if (Math.floor(x / N) === col && y >= by && y < by + N) return false;
    return true;
  };
  const slides = (x, y) => open(x, y + 1) && (y + 2 >= H || open(x, y + 2));
  for (let y = H - 2; y >= 0; y--) {
    for (let i = 0; i < W; i++) {
      const x = leftFirst ? i : W - 1 - i;
      const v = g[y * W + x];
      if (!v) continue;
      let to = null;
      if (open(x, y + 1)) to = x;
      else {
        const first = rint(e.rng, 2) === 0 ? -1 : 1;
        if (slides(x + first, y)) to = x + first;
        else if (slides(x - first, y)) to = x - first;
      }
      if (to != null) { g[y * W + x] = 0; g[(y + 1) * W + to] = v; moved = true; }
    }
  }
  e.isSettled = !moved;
  return moved;
}

function clearBands(e) {
  const g = e.grains, clears = [];
  const seen = new Uint8Array(g.length);
  for (let y = 0; y < H; y++) {
    const start = y * W;
    const color = colorOf(g[start]);
    if (!color || seen[start]) continue;
    let touches = false;
    for (let yy = 0; yy < H; yy++) if (colorOf(g[yy * W + W - 1]) === color) { touches = true; break; }
    if (!touches) continue;
    const patch = [], stack = [start];
    seen[start] = 1;
    let reachesRight = false;
    while (stack.length) {
      const i = stack.pop();
      patch.push(i);
      const x = i % W, yy = Math.floor(i / W);
      if (x === W - 1) reachesRight = true;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        if (!dx && !dy) continue;
        const nx = x + dx, ny = yy + dy;
        if (nx < 0 || nx >= W || ny < 0 || ny >= H) continue;
        const j = ny * W + nx;
        if (!seen[j] && colorOf(g[j]) === color) { seen[j] = 1; stack.push(j); }
      }
    }
    if (reachesRight) {
      e.chain++;
      const points = patch.length * e.chain * level(e);
      for (const i of patch) g[i] = 0;
      e.score += points;
      e.bands++;
      e.isSettled = false;
      clears.push({ color, grains: patch, chain: e.chain, points });
    }
  }
  return clears;
}
