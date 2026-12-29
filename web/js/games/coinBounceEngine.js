// Coin Bounce engine: coins bounce in an open-topped drum (field 100 x 136
// units) and pay each time they hit a Pad. Cash buys Pads, Coins and Merges.
import { makeRng, rfloat } from "../core/rng.js";

export const W = 100, H = 136;
export const START_COINS = 3, MAX_COINS = 12, MAX_PADS = 5, STEP = 1 / 120;
/** Goal: how much to earn in all. Time: seconds to do it in. */
export const TUNING = {
  easy: { goal: 2500, time: 240 },
  medium: { goal: 5000, time: 240 },
  hard: { goal: 10000, time: 240 },
};
/** What each kind of coin pays per hit, from Copper up. */
export const VALUES = [1, 3, 9, 27, 81, 243];
export const NAMES = ["Copper", "Gold", "Emerald", "Sapphire", "Ruby", "Diamond"];
export const PRICE = { pad: [80, 2.2], coin: [10, 1.18], merge: [15, 1.2] };

/** The drum's walls, from the left lip around the bottom to the right lip. */
export const DRUM = [[36, 42], [13, 62], [13, 102], [36, 125], [64, 125], [87, 102], [87, 62], [64, 42]];
/** The walls Pads go on, in the order they're bought. */
export const PAD_WALLS = [3, 2, 4, 1, 5];
export const PAD_RADIUS = 1.4;
const PAD_LIFT = 2.6;
/** The belt: coins ride it from the machine and drop off its end. */
export const BELT = { y: 26, from: 14, to: 46, speed: 45, gap: 0.45 };
const LIP_Y = 42, LIP_LEFT = 36, LIP_RIGHT = 64;
const GRAVITY = 220, WALL_BOUNCE = 0.55, PAY_REST = 0.12, MAX_SPEED = 210;

/** Every wall with its inward normal and the Pad that would sit on it. */
export const WALLS = DRUM.slice(1).map((b, i) => {
  const a = DRUM[i], dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy);
  const t = [dx / len, dy / len], n = [t[1], -t[0]];
  const mid = [(a[0] + b[0]) / 2 + n[0] * PAD_LIFT, (a[1] + b[1]) / 2 + n[1] * PAD_LIFT], half = len / 2 - 4;
  return { a, b, n, pad: { a: [mid[0] - t[0] * half, mid[1] - t[1] * half], b: [mid[0] + t[0] * half, mid[1] + t[1] * half] } };
});

export const radiusOf = (tier) => 3.3 + tier * 0.3;

export function create(difficulty, seed) {
  const e = { difficulty, rng: makeRng(seed), coins: [], pads: 1, cash: 0, earned: 0, timeLeft: TUNING[difficulty].time,
    coinsBought: 0, merges: 0, beltRest: 0, nextID: 0 };
  for (let i = 0; i < START_COINS; i++) addCoin(e);
  return e;
}

export const goal = (e) => TUNING[e.difficulty].goal;
export const isWon = (e) => e.earned >= goal(e);
export const isLost = (e) => !isWon(e) && e.timeLeft <= 0;
export const isOver = (e) => isWon(e) || isLost(e);
export const hasStarted = (e) => e.timeLeft < TUNING[e.difficulty].time;

const priced = ([base, growth], bought) => Math.round(base * Math.pow(growth, bought));
export const padPrice = (e) => priced(PRICE.pad, e.pads - 1);
export const coinPrice = (e) => priced(PRICE.coin, e.coinsBought);
export const mergePrice = (e) => priced(PRICE.merge, e.merges);

/** The lowest kind there are two of, or -1. The top kind can't merge. */
export function mergeTier(e) {
  for (let t = 0; t < VALUES.length - 1; t++) if (e.coins.filter((c) => c.tier === t).length >= 2) return t;
  return -1;
}
export const padsFull = (e) => e.pads >= MAX_PADS;
export const coinsFull = (e) => e.coins.length >= MAX_COINS;
export const canBuyPad = (e) => !isOver(e) && !padsFull(e) && e.cash >= padPrice(e);
export const canBuyCoin = (e) => !isOver(e) && !coinsFull(e) && e.cash >= coinPrice(e);
export const canMerge = (e) => !isOver(e) && mergeTier(e) >= 0 && e.cash >= mergePrice(e);

function addCoin(e) {
  e.coins.push({ id: e.nextID++, tier: 0, state: "queued", x: BELT.from, y: BELT.y - radiusOf(0), vx: 0, vy: 0, rest: 0 });
}

export function buyPad(e) {
  if (!canBuyPad(e)) return false;
  e.cash -= padPrice(e);
  e.pads++;
  return true;
}
export function buyCoin(e) {
  if (!canBuyCoin(e)) return false;
  e.cash -= coinPrice(e);
  e.coinsBought++;
  addCoin(e);
  return true;
}
/** Two coins of a kind become one of the next. Returns the new coin, with where the other was, or null. */
export function merge(e) {
  if (!canMerge(e)) return null;
  const pair = e.coins.filter((c) => c.tier === mergeTier(e)).sort((a, b) => (b.state === "drum") - (a.state === "drum") || a.id - b.id);
  const [keep, gone] = pair;
  e.cash -= mergePrice(e);
  e.merges++;
  e.coins.splice(e.coins.indexOf(gone), 1);
  keep.tier++;
  return { coin: keep, x: gone.x, y: gone.y };
}

/** Moves the game on. Returns events: { kind: "paid", amount, x, y, pad }. */
export function tick(e, seconds) {
  const events = [];
  let left = seconds;
  while (left > 1e-9 && !isOver(e)) {
    const dt = Math.min(left, STEP);
    left -= dt;
    step(e, dt, events);
  }
  return events;
}

function step(e, dt, events) {
  e.timeLeft = Math.max(0, e.timeLeft - dt);
  e.beltRest = Math.max(0, e.beltRest - dt);
  for (const c of e.coins) {
    c.rest = Math.max(0, c.rest - dt);
    const r = radiusOf(c.tier);
    if (c.state === "queued") {
      if (e.beltRest > 0) continue;
      e.beltRest = BELT.gap;
      c.state = "belt"; c.x = BELT.from; c.vx = BELT.speed; c.vy = 0;
    }
    if (c.state === "belt") {
      c.x += BELT.speed * dt;
      c.y = BELT.y - r;
      if (c.x >= BELT.to) { c.state = "drum"; c.vx = rfloat(e.rng, 8, 22); c.vy = 0; }
      continue;
    }
    c.vy += GRAVITY * dt;
    const speed = Math.hypot(c.vx, c.vy);
    if (speed > MAX_SPEED) { c.vx *= MAX_SPEED / speed; c.vy *= MAX_SPEED / speed; }
    c.x += c.vx * dt;
    c.y += c.vy * dt;
    // A coin that hops over the lip falls past the drum and rides the belt again.
    if (c.state === "drum" && c.y < LIP_Y && (c.x < LIP_LEFT || c.x > LIP_RIGHT)) c.state = "loose";
    if (c.state === "loose" && c.y > H + r) c.state = "queued";
  }
  const inside = e.coins.filter((c) => c.state === "drum");
  for (let i = 0; i < inside.length; i++) for (let j = i + 1; j < inside.length; j++) bump(inside[i], inside[j]);
  for (const c of inside) {
    for (let k = 0; k < e.pads; k++) hitPad(e, c, k, events);
    for (const w of WALLS) hitWall(c, w);
  }
}

function bump(a, b) {
  const dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy), gap = radiusOf(a.tier) + radiusOf(b.tier) - d;
  if (gap <= 0 || d < 1e-6) return;
  const nx = dx / d, ny = dy / d, into = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny;
  a.x -= (nx * gap) / 2; a.y -= (ny * gap) / 2; b.x += (nx * gap) / 2; b.y += (ny * gap) / 2;
  if (into <= 0) return;
  const push = into * 0.95;
  a.vx -= push * nx; a.vy -= push * ny; b.vx += push * nx; b.vy += push * ny;
}

/** How far along a-b the point nearest (x, y) is, 0 to 1. */
function along(a, b, x, y) {
  const dx = b[0] - a[0], dy = b[1] - a[1];
  return Math.max(0, Math.min(1, ((x - a[0]) * dx + (y - a[1]) * dy) / (dx * dx + dy * dy)));
}

/** A Pad throws the coin back off its wall at a set speed, and pays. */
function hitPad(e, c, k, events) {
  const { n, pad } = WALLS[PAD_WALLS[k]], t = along(pad.a, pad.b, c.x, c.y);
  const px = pad.a[0] + (pad.b[0] - pad.a[0]) * t, py = pad.a[1] + (pad.b[1] - pad.a[1]) * t;
  const reach = radiusOf(c.tier) + PAD_RADIUS, gap = reach - Math.hypot(c.x - px, c.y - py);
  if (gap <= 0) return;
  c.x += n[0] * gap; c.y += n[1] * gap;
  const vn = c.vx * n[0] + c.vy * n[1];
  if (vn >= 0) return;
  const kick = [165, 145, 145, 105, 105][k], slide = -c.vx * n[1] + c.vy * n[0], s = slide * 0.6 + rfloat(e.rng, -28, 28);
  c.vx = n[0] * kick - n[1] * s;
  c.vy = n[1] * kick + n[0] * s - (k >= 3 ? 50 : 0); // Side Pads toss up a little too.
  if (c.rest > 0) return;
  c.rest = PAY_REST;
  const amount = VALUES[c.tier];
  e.cash += amount;
  e.earned += amount;
  events.push({ kind: "paid", amount, x: px, y: py, pad: k });
}

function hitWall(c, { a, b, n }) {
  const t = along(a, b, c.x, c.y), px = a[0] + (b[0] - a[0]) * t, py = a[1] + (b[1] - a[1]) * t;
  const dx = c.x - px, dy = c.y - py, d = Math.hypot(dx, dy), r = radiusOf(c.tier);
  let nx = n[0], ny = n[1], gap;
  if (t > 0 && t < 1) gap = r - (dx * nx + dy * ny); // Beside the wall: always push inward.
  else { if (d >= r || d < 1e-6) return; nx = dx / d; ny = dy / d; gap = r - d; }
  if (gap <= 0) return;
  c.x += nx * gap; c.y += ny * gap;
  const vn = c.vx * nx + c.vy * ny;
  if (vn < 0) { c.vx -= (1 + WALL_BOUNCE) * vn * nx; c.vy -= (1 + WALL_BOUNCE) * vn * ny; }
}
