// Gate Rush engine: a squad runs up an endless road (100 x 170 units),
// passing gates that change its size, shooting enemies and crates.
import { makeRng, rnext, rrange, rfloat, rpick, rshuffle } from "../core/rng.js";

export const W = 100, H = 170, SQUAD_Y = 150, START = 5, MAX_SQUAD = 300;
const SEG_GAP = 80, MAX_FIRE = 8, MAX_DMG = 10, MAX_SPREAD = 4, PER_BOSS = 8, BULLET_SPEED = 170, STEER = 160;
/** Goes up when the rules change enough that old Bests can't be compared. */
export const RULES_VERSION = 2;
/**
 * Hard starts softer than Medium but scrolls faster, and toughens and bites
 * faster, so it overtakes Medium partway through a run.
 * hp: how tough enemies start; growth: how much tougher each segment, compounding; bite: extra shooters a hit takes, per segment.
 */
export const TUNING = {
  easy: { hp: 0.6, growth: 1.023, bite: 0.05 },
  medium: { hp: 0.65, growth: 1.023, bite: 0.07 },
  hard: { hp: 0.5, growth: 1.03, bite: 0.1 },
};
/** A Boss that reaches the Squad takes half of it, and at least this many. */
export const BOSS_BITE = 20;
export const CRATE_HALF = 6.5;
export const REWARDS = ["fireRate", "damage", "spread", "shield", "recruits"];
export const KIND = {
  runner: { radius: 3.2, bite: 1, points: 10 },
  brute: { radius: 6.5, bite: 6, points: 60 },
  boss: { radius: 16, bite: BOSS_BITE, points: 600 },
};

export const opApply = (op, n) => (op.t === "add" ? n + op.k : op.t === "sub" ? n - op.k : op.t === "mul" ? n * op.k : Math.trunc(n / op.k));
export const opGood = (op) => op.t === "add" || op.t === "mul";
export const opLabel = (op) => ({ add: "+", sub: "−", mul: "×", div: "÷" }[op.t] + op.k);

export function create(difficulty, seed) {
  return { difficulty, rng: makeRng(seed), squad: START, squadX: W / 2, targetX: W / 2, fireRateLevel: 0, damageLevel: 0, spreadLevel: 0, shields: 0,
    distance: 0, kills: 0, killPoints: 0, segments: 0, bosses: 0, gates: [], enemies: [], crates: [], bullets: [], isOver: false,
    nextSegmentAt: 30, fireTimer: 0, nextID: 0 };
}

export const score = (e) => Math.floor(e.distance / 10) + e.killPoints;
export const meters = (e) => Math.floor(e.distance / 10);
export const hasStarted = (e) => e.distance > 0;
export const boss = (e) => e.enemies.find((x) => x.kind === "boss");
export function scrollSpeed(e) { return { easy: 22, medium: 26, hard: 30 }[e.difficulty] * Math.min(1.8, 1 + e.distance / 12000); }
const hpScale = (e) => { const t = TUNING[e.difficulty]; return t.hp * (1 + e.segments * 0.12) * Math.pow(t.growth, e.segments); };
const fireInterval = (e) => 0.32 * Math.pow(0.87, e.fireRateLevel);
function volleySize(e) { const n = Math.min(e.squad, 3 + e.spreadLevel * 2); return n % 2 === 0 ? n - 1 : n; }
const volleyDamage = (e) => e.squad * (1 + 0.3 * e.damageLevel) * 0.6;
export const squadRadius = (e) => Math.min(16, 3 + Math.sqrt(e.squad) * 1.1);
/** Shooters lost to one enemy: more the further the run goes, so big Squads still feel hits. */
export const biteOf = (e, kind) => (kind === "boss" ? Math.max(BOSS_BITE, Math.ceil(e.squad / 2)) : Math.floor(KIND[kind].bite * (1 + e.segments * TUNING[e.difficulty].bite)));

export function steer(e, x) { e.targetX = Math.min(W - 4, Math.max(4, x)); }

export function tick(e, seconds) {
  if (e.isOver || seconds <= 0) return [];
  const events = [];
  const dt = Math.min(seconds, 0.05);
  const scroll = scrollSpeed(e) * dt;
  e.distance += scroll;
  const step = STEER * dt;
  e.squadX += Math.max(-step, Math.min(step, e.targetX - e.squadX));
  while (e.distance >= e.nextSegmentAt) { spawnSegment(e); e.nextSegmentAt += SEG_GAP; }
  for (const g of e.gates) {
    g.y += scroll;
    g.x += g.slide * dt;
    if (g.x < g.minX) { g.x = g.minX; g.slide = Math.abs(g.slide); }
    if (g.x > g.maxX) { g.x = g.maxX; g.slide = -Math.abs(g.slide); }
  }
  for (const c of e.crates) c.y += scroll;
  for (const en of e.enemies) {
    if (en.kind === "boss") { en.y += scroll * 0.35; en.x += (e.squadX - en.x) * Math.min(1, dt * 0.4); }
    else {
      en.y += scroll * 1.15;
      if (en.y > 40) { const pull = en.kind === "runner" ? 14 : 7; en.x += Math.max(-pull * dt, Math.min(pull * dt, e.squadX - en.x)); }
    }
  }
  fire(e, dt);
  events.push(...moveBullets(e, dt), ...passGates(e), ...collide(e));
  e.gates = e.gates.filter((g) => g.y <= H + 10);
  e.crates = e.crates.filter((c) => c.y <= H + 10);
  e.enemies = e.enemies.filter((x) => x.y <= H + 20);
  if (e.squad <= 0) { e.squad = 0; e.isOver = true; }
  return events;
}

function fire(e, dt) {
  e.fireTimer += dt;
  if (e.fireTimer < fireInterval(e) || e.squad <= 0) return;
  e.fireTimer = 0;
  const n = volleySize(e), each = volleyDamage(e) / n, fan = 4 + e.spreadLevel * 8, across = Math.min(squadRadius(e), 1.5 * n);
  for (let k = 0; k < n; k++) {
    const t = n === 1 ? 0 : (k / (n - 1)) * 2 - 1;
    e.bullets.push({ x: e.squadX + t * across, y: SQUAD_Y - squadRadius(e), dx: t * fan, damage: each });
  }
}
function moveBullets(e, dt) {
  const events = [], kept = [];
  outer: for (const b of e.bullets) {
    b.y -= BULLET_SPEED * dt;
    b.x += b.dx * dt;
    if (b.y <= -10 || b.x <= -5 || b.x >= W + 5) continue;
    for (const en of e.enemies) {
      if (en.hp <= 0) continue;
      const r = KIND[en.kind].radius + 1;
      if (Math.abs(b.x - en.x) >= r || Math.abs(b.y - en.y) >= r) continue;
      en.hp -= b.damage;
      en.hitAt = performance.now();
      if (en.hp <= 0) {
        e.kills++; e.killPoints += KIND[en.kind].points;
        if (en.kind === "boss") e.bosses++;
        events.push({ kind: "killed", enemy: en.kind, x: en.x, y: en.y });
      }
      continue outer;
    }
    for (const c of e.crates) {
      if (c.hp <= 0) continue;
      if (Math.abs(b.x - c.x) >= CRATE_HALF || Math.abs(b.y - c.y) >= CRATE_HALF) continue;
      c.hp -= b.damage;
      c.hitAt = performance.now();
      if (c.hp <= 0) { e.killPoints += 20; events.push(open(e, c)); }
      continue outer;
    }
    kept.push(b);
  }
  e.enemies = e.enemies.filter((x) => x.hp > 0);
  e.crates = e.crates.filter((c) => c.hp > 0);
  e.bullets = kept;
  return events;
}
function open(e, c) {
  if (c.reward === "fireRate") e.fireRateLevel = Math.min(e.fireRateLevel + 1, MAX_FIRE);
  else if (c.reward === "damage") e.damageLevel = Math.min(e.damageLevel + 1, MAX_DMG);
  else if (c.reward === "spread") e.spreadLevel = Math.min(e.spreadLevel + 1, MAX_SPREAD);
  else if (c.reward === "shield") e.shields++;
  else e.squad = Math.min(MAX_SQUAD, e.squad + 5);
  return { kind: "reward", reward: c.reward, x: c.x, y: c.y };
}
function passGates(e) {
  const events = [];
  for (const g of e.gates) {
    if (g.used || g.y < SQUAD_Y) continue;
    g.used = true;
    if (Math.abs(g.x - e.squadX) > g.halfWidth) continue;
    e.squad = Math.min(MAX_SQUAD, Math.max(0, opApply(g.op, e.squad)));
    events.push({ kind: "gate", op: g.op, x: g.x, y: g.y });
  }
  return events;
}
function collide(e) {
  const events = [], reach = squadRadius(e), hit = new Set();
  for (const en of e.enemies) {
    const r = KIND[en.kind].radius;
    if (Math.abs(en.y - SQUAD_Y) < r + reach * 0.6 && Math.abs(en.x - e.squadX) < r + reach) {
      hit.add(en.id);
      events.push(take(e, biteOf(e, en.kind), en.x, en.y, en.kind !== "boss"));
    }
  }
  e.enemies = e.enemies.filter((x) => !hit.has(x.id));
  const smashed = new Set();
  for (const c of e.crates) {
    if (Math.abs(c.y - SQUAD_Y) < CRATE_HALF + reach * 0.6 && Math.abs(c.x - e.squadX) < CRATE_HALF + reach) {
      smashed.add(c.id);
      events.push(take(e, Math.max(1, Math.trunc(c.hp / 8)), c.x, c.y));
    }
  }
  e.crates = e.crates.filter((c) => !smashed.has(c.id));
  return events;
}
function take(e, bite, x, y, shieldable = true) {
  if (shieldable && e.shields > 0) { e.shields--; return { kind: "shieldBlocked", x, y }; }
  const lost = Math.min(e.squad, bite);
  e.squad -= lost;
  return { kind: "lost", n: lost, x, y };
}
const newID = (e) => ++e.nextID;

function spawnSegment(e) {
  e.segments++;
  if (e.segments % PER_BOSS === 0) { spawnBoss(e); return; }
  switch (e.segments % 4) {
    case 1: spawnGates(e); break;
    case 2: spawnEnemies(e); if (rnext(e.rng) < 0.5) spawnCrates(e, 1, -45); break;
    case 3: spawnEnemies(e, true); spawnCrates(e, rrange(e.rng, 1, 2), -30); break;
    default: spawnGates(e);
  }
}
function spawnGates(e) {
  const tier = 1 + Math.floor(e.segments / 6);
  const good = randomOp(e, true, tier);
  const bad = randomOp(e, rnext(e.rng) < 0.25, tier);
  const speed = rfloat(e.rng, 14, 26) * (1 + e.segments * 0.02);
  const leftFirst = rnext(e.rng) < 0.5;
  e.gates.push({ id: newID(e), op: leftFirst ? good : bad, y: -8, x: 25, halfWidth: 15, slide: speed, minX: 15, maxX: 35, used: false });
  e.gates.push({ id: newID(e), op: leftFirst ? bad : good, y: -8, x: 75, halfWidth: 15, slide: -speed, minX: 65, maxX: 85, used: false });
}
/** How often a green Gate multiplies instead of adding. Rare: doubling is what makes a run snowball. */
const MUL_CHANCE = 0.03;
function randomOp(e, good, tier) {
  const roll = rnext(e.rng);
  if (good) {
    if (roll < MUL_CHANCE) return { t: "mul", k: 2 };
    return { t: "add", k: rrange(e.rng, 2, 5) + Math.floor(tier / 4) };
  }
  if (roll < 0.25) return { t: "div", k: 2 };
  return { t: "sub", k: rrange(e.rng, 1, 3) + tier - 1 };
}
function spawnEnemies(e, light = false) {
  const scale = hpScale(e);
  const rows = light ? 1 : rrange(e.rng, 2, 3);
  const perRow = rrange(e.rng, 3, 5) + Math.floor(e.segments / 10);
  const n = Math.min(perRow, 8);
  for (let r = 0; r < rows; r++) for (let k = 0; k < n; k++) {
    const x = 12 + k * (76 / Math.max(1, n - 1));
    const hp = 1.6 * scale;
    e.enemies.push({ id: newID(e), kind: "runner", x: x + rfloat(e.rng, -3, 3), y: -8 - r * 9, hp, maxHP: hp });
  }
  if (!light && e.segments >= 5) {
    const count = 1 + Math.floor(e.segments / 14);
    for (let i = 0; i < Math.min(count, 3); i++) {
      const hp = 14 * scale;
      e.enemies.push({ id: newID(e), kind: "brute", x: rfloat(e.rng, 15, 85), y: -24, hp, maxHP: hp });
    }
  }
}
function spawnCrates(e, count, y = -10) {
  const slots = rshuffle(e.rng, [25, 50, 75]);
  for (const x of slots.slice(0, count)) {
    const avail = REWARDS.filter((r) => (r === "fireRate" ? e.fireRateLevel < MAX_FIRE : r === "damage" ? e.damageLevel < MAX_DMG : r === "spread" ? e.spreadLevel < MAX_SPREAD : r === "shield" ? e.shields < 3 : true));
    e.crates.push({ id: newID(e), reward: rpick(e.rng, avail) ?? "recruits", x, y, hp: 6 * hpScale(e) });
  }
}
function spawnBoss(e) {
  const hp = 100 * hpScale(e) * (1 + e.bosses * 0.4);
  e.enemies.push({ id: newID(e), kind: "boss", x: W / 2, y: -20, hp, maxHP: hp });
}
