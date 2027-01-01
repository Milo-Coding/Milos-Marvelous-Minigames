// Coin Bounce engine: coins bounce in an open-topped drum (field 100 x 136
// units) and pay each time they hit a Pad. Cash buys more Coins and Pads and
// better ones; earning the Goal wins, and the faster the better.
import { makeRng, rfloat } from "../core/rng.js";

export const W = 100, H = 136;
export const START_COINS = 3, MAX_COINS = 12, MAX_PADS = 5, STEP = 1 / 120;
export const GOAL = 1_000_000, RULES_VERSION = 2, IS_RACE = true;
/** What each kind of coin pays per hit, from Copper up. */
export const VALUES = [1, 3, 9, 27, 81, 243, 729, 2187];
export const NAMES = ["Copper", "Gold", "Emerald", "Sapphire", "Ruby", "Diamond", "Opal", "Sunstone"];
/** [first price, growth] of each thing in the shop. */
export const PRICE = { pad: [120, 12], coin: [12, 1.52], merge: [20, 1.62], polish: [300, 6.5], press: [1200, 15] };
/** What a Pad can be: double pays twice; spark lights the coin, so the next
 *  other Pad pays three times; jackpot pays fifteen times on every tenth hit. */
export const PAD_KINDS = ["double", "spark", "jackpot"];
/** Every sixth coin bought is a Lucky Coin, up to two at once. */
export const LUCKY_EVERY = 6, MAX_LUCKY = 2;
export const JACKPOT_HITS = 10;
const JACKPOT_PAYS = 15, SPARK_PAYS = 3, MAX_POLISH = 8;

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

export const radiusOf = (tier) => 3.3 + tier * 0.25;

export function create(seed = (Math.random() * 2 ** 32) >>> 0) {
  const e = { rulesVersion: RULES_VERSION, rng: makeRng(seed), coins: [], pads: [{ kind: "plain", hits: 0 }], cash: 0, earned: 0, score: 0, seconds: 0,
    press: 0, polish: 0, coinsBought: 0, merges: 0, beltRest: 0, nextID: 0 };
  for (let i = 0; i < START_COINS; i++) addCoin(e);
  return e;
}

export const isFinished = (e) => e.earned >= GOAL;
export const hasStarted = (e) => e.seconds > 0;
export const restarted = () => create();

/** What a coin counts as: a Lucky Coin is worth as much as the best other one. */
export function tierOf(e, c) {
  if (!c.isLucky) return c.tier;
  const others = e.coins.filter((o) => !o.isLucky).map((o) => o.tier);
  return others.length ? Math.max(...others) : e.press;
}

const priced = ([base, growth], bought) => Math.round(base * Math.pow(growth, bought));
/** What one more costs; null when there are no more to buy. */
export const price = {
  pad: (e) => (e.pads.length >= MAX_PADS ? null : priced(PRICE.pad, e.pads.length - 1)),
  coin: (e) => (e.coins.length >= MAX_COINS ? null : priced(PRICE.coin, e.coinsBought)),
  merge: (e) => (mergeTier(e) < 0 ? null : priced(PRICE.merge, e.merges)),
  polish: (e) => (e.polish >= MAX_POLISH ? null : priced(PRICE.polish, e.polish)),
  // The press stops short of the two best kinds: those have to be merged.
  press: (e) => (e.press >= VALUES.length - 3 ? null : priced(PRICE.press, e.press)),
};
export const canBuy = (e, what) => { const p = price[what](e); return !isFinished(e) && p != null && e.cash >= p; };

/** The lowest kind there are two of, or -1. The best kind can't merge. */
export function mergeTier(e) {
  for (let t = 0; t < VALUES.length - 1; t++) if (e.coins.filter((c) => c.tier === t && !c.isLucky).length >= 2) return t;
  return -1;
}
export const luckyNext = (e) => (e.coinsBought + 1) % LUCKY_EVERY === 0 && e.coins.filter((c) => c.isLucky).length < MAX_LUCKY;

function addCoin(e, isLucky = false) {
  e.coins.push({ id: e.nextID++, tier: e.press, isLucky, litBy: null, state: "queued", x: BELT.from, y: BELT.y - radiusOf(0), vx: 0, vy: 0, rest: 0 });
}

function pay(e, what) {
  if (!canBuy(e, what)) return false;
  e.cash -= price[what](e);
  return true;
}
export function buyPad(e, kind) {
  if (!pay(e, "pad")) return false;
  e.pads.push({ kind, hits: 0 });
  return true;
}
export function buyCoin(e) {
  const isLucky = luckyNext(e);
  if (!pay(e, "coin")) return false;
  e.coinsBought++;
  addCoin(e, isLucky);
  return true;
}
/** All Pads pay more: half again as much as when they were new. */
export function polishPads(e) {
  if (!pay(e, "polish")) return false;
  e.polish++;
  return true;
}
/** Coins come out one kind better, and worse ones are stamped again. */
export function improvePress(e) {
  if (!pay(e, "press")) return false;
  e.press++;
  for (const c of e.coins) c.tier = Math.max(c.tier, e.press);
  return true;
}
/** Two coins of a kind become one of the next. Returns the new coin, with where the other was, or null. */
export function merge(e) {
  const tier = mergeTier(e);
  if (!pay(e, "merge")) return null;
  const [keep, gone] = e.coins.filter((c) => c.tier === tier && !c.isLucky).sort((a, b) => (b.state === "drum") - (a.state === "drum") || a.id - b.id);
  e.merges++;
  e.coins.splice(e.coins.indexOf(gone), 1);
  keep.tier++;
  return { coin: keep, x: gone.x, y: gone.y };
}

/** Moves the game on. Returns events: { kind: "paid", amount, x, y, pad, isBig }. */
export function tick(e, seconds) {
  const events = [];
  let left = seconds;
  while (left > 1e-9 && !isFinished(e)) {
    const dt = Math.min(left, STEP);
    left -= dt;
    step(e, dt, events);
  }
  e.score = e.earned;
  return events;
}

function step(e, dt, events) {
  e.seconds += dt;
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
    for (let k = 0; k < e.pads.length; k++) hitPad(e, c, k, events);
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
  const p = e.pads[k];
  let times = 1, isBig = false;
  if (c.litBy != null && c.litBy !== k) { times = SPARK_PAYS; isBig = true; c.litBy = null; }
  if (p.kind === "double") times *= 2;
  else if (p.kind === "spark") c.litBy = k;
  else if (p.kind === "jackpot" && ++p.hits >= JACKPOT_HITS) { p.hits = 0; times *= JACKPOT_PAYS; isBig = true; }
  const amount = Math.round(VALUES[tierOf(e, c)] * times * (1 + e.polish * 0.5));
  e.cash += amount;
  e.earned += amount;
  events.push({ kind: "paid", amount, x: px, y: py, pad: k, isBig });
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
