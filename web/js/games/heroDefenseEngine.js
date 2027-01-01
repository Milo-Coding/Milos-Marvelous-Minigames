// The rules behind Bow Rider and Ice Survive: a Hero roams a field around a
// Base, fights waves, and spends what it gathers at Pads. The same rules as
// HeroDefenseEngine.swift, so change both together.
import { makeRng, rnext, rint, rfloat, rshuffle } from "../core/rng.js";

export const RULES_VERSION = 2, PAD_R = 5.5, MAX_LEVEL = 10;
const PAD_REST = 0.75, RESPAWN = 5, WAVE_SPREAD = 10, TREE_WOOD = 5, TREE_REGROW = 45, HP_KNEE = 10;
/** Bow Rider's home land, half its size, and how deep each Land around it is. */
export const HOME_W = 76, HOME_H = 96, DEPTH_X = 72, DEPTH_Y = 82;
export const SIDES = ["north", "east", "south", "west"];
export const SIDE_NAME = { north: "Pine Hills", east: "Old Quarry", south: "River Meadow", west: "Lost Ruins" };
export const DIR = { north: [0, -1], east: [1, 0], south: [0, 1], west: [-1, 0] };
/** What the Base is called at each of its levels. */
export const BASE_NAMES = {
  bowRider: ["Camp", "Outpost", "Fort", "Castle", "Citadel"],
  iceSurvive: ["Campfire", "Stove", "Furnace", "Great Furnace", "Blast Furnace", "Heart of Fire"],
};
/** What Renown and Embers buy, for every run from then on. */
export const UPGRADES = {
  bowRider: [
    { id: "hero", title: "Bow Practice", icon: "🎯", costs: [20, 35, 60, 95, 145], effect: (n) => `+${n * 10}% hero damage` },
    { id: "horse", title: "Fine Horse", icon: "🐎", costs: [10, 25, 45, 75, 115], effect: (n) => `+${n * 4}% speed, +${n * 10}% hero health` },
    { id: "weapons", title: "Fletchers", icon: "🏹", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 8}% damage from the base and camps` },
    { id: "base", title: "Masons", icon: "🧱", costs: [15, 30, 55, 90, 140], effect: (n) => `+${n * 10}% base health` },
    { id: "start", title: "War Chest", icon: "💰", costs: [10, 20, 35, 60, 95], effect: (n) => `Start with ${n * 30} gold` },
    { id: "income", title: "Good Trade", icon: "⚖️", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 5}% gold from everything` },
  ],
  iceSurvive: [
    { id: "hero", title: "Sharp Ax", icon: "🪓", costs: [20, 35, 60, 95, 145], effect: (n) => `+${n * 10}% ax damage, +${n * 5}% chopping` },
    { id: "horse", title: "Warm Furs", icon: "🧥", costs: [10, 25, 45, 75, 115], effect: (n) => `+${n * 12}% hero health, less hurt by cold` },
    { id: "weapons", title: "Long Spears", icon: "🔱", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 10}% watchtower damage` },
    { id: "base", title: "Firebricks", icon: "🧱", costs: [15, 30, 55, 90, 140], effect: (n) => `+${n * 10}% furnace health, -${n * 6}% wood burned` },
    { id: "start", title: "Supplies", icon: "📦", costs: [10, 20, 35, 60, 95], effect: (n) => `Start with ${n * 10} wood and ${n * 4} meat` },
    { id: "income", title: "Strong Backs", icon: "💪", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 8}% from workers, carry ${n} more` },
  ],
};
const perk = (e, id, each) => 1 + each * (e.perks[id] ?? 0);
const isRider = (e) => e.variant === "bowRider";
export const ENEMY = {
  raider: { radius: 2.6, hp: 14, speed: 11, dps: 3, bounty: 4, drop: "gold" },
  runner: { radius: 2.1, hp: 8, speed: 20, dps: 2.5, bounty: 3, drop: "gold" },
  brute: { radius: 4.2, hp: 60, speed: 7.5, dps: 8, bounty: 14, drop: "gold" },
  bowman: { radius: 2.4, hp: 16, speed: 11, dps: 4, bounty: 6, drop: "gold", range: 24 },
  warlord: { radius: 6.5, hp: 260, speed: 6.5, dps: 12, bounty: 80, drop: "gold" },
  wolf: { radius: 2.3, hp: 11, speed: 15, dps: 4, bounty: 2, drop: "meat" },
  bear: { radius: 4.0, hp: 55, speed: 8, dps: 9, bounty: 5, drop: "meat" },
  greatBear: { radius: 6.5, hp: 260, speed: 6.5, dps: 12, bounty: 15, drop: "meat" },
};
const maxLevel = (e, u) => (u === "base" ? BASE_NAMES[e.variant].length : u === "shelter" ? 5 : u === "land" ? 1 : MAX_LEVEL);

function startingPads(v) {
  const bx = fieldWidth(v) / 2, by = fieldHeight(v) / 2;
  const make = (upgrade, x, y, level = 0, unlockAt = 0, side = null) => ({ upgrade, x, y, level, unlockAt, side, paid: 0, hp: 0, cooldown: 0, rest: 0, sinceShot: 9, made: 0 });
  const at = (u, deg, ring, level, unlockAt) => { const a = (deg * Math.PI) / 180; return make(u, bx + Math.cos(a) * ring, by + Math.sin(a) * ring, level, unlockAt); };
  if (v === "bowRider") {
    // The Archers and Walls start at level 1, so the Base isn't defenseless.
    const pads = [at("archers", -90, 32, 1), at("catapult", -45, 32, 0, 2), at("walls", 0, 32, 1), at("frost", 45, 32, 0, 3), at("base", 90, 32, 1),
      at("ballista", 135, 32, 0, 4), at("hero", 180, 32), at("catapult", 225, 32, 0, 5)];
    for (const side of SIDES) {
      const [dx, dy] = DIR[side], edge = dx ? HOME_W : HOME_H, depth = dx ? DEPTH_X : DEPTH_Y;
      pads.push(make("land", bx + dx * (edge - 12), by + dy * (edge - 12), 0, 2, side),
        make("mine", bx + dx * (edge + depth * 0.5) - dy * 24, by + dy * (edge + depth * 0.5) + dx * 24, 0, 0, side),
        make("camp", bx + dx * (edge + depth * 0.4) + dy * 22, by + dy * (edge + depth * 0.4) - dx * 22, 0, 0, side));
    }
    return pads;
  }
  const pads = [at("base", 90, 24, 1), at("hero", 150, 24), at("repair", 30, 24), at("tower", -90, 26, 1), at("sawmill", -30, 26), at("hut", 210, 26, 0, 2),
    at("shelter", 180, 41, 0, 2), at("tower", 60, 41, 0, 2), at("tower", 120, 41, 0, 3), at("sawmill", -60, 41, 0, 3), at("hut", 240, 41, 0, 4), at("tower", 0, 41, 0, 4)];
  // Walls stand further out, toward the cold.
  [-90, 90, 0, 180, -45, 135, 45, 225].forEach((deg, k) => pads.push(at("barricade", deg, 56, 0, Math.floor(k / 2) + 1)));
  return pads;
}
function plantTrees(rng) {
  const trees = [], w = fieldWidth("iceSurvive"), hh = fieldHeight("iceSurvive");
  for (let tries = 0; trees.length < 40 && tries < 3000; tries++) {
    const x = rfloat(rng, 8, w - 8), y = rfloat(rng, 8, hh - 8);
    if (Math.hypot(x - w / 2, y - hh / 2) <= 65 || !trees.every((t) => Math.hypot(t.x - x, t.y - y) > 11)) continue;
    trees.push({ x, y, wood: TREE_WOOD, regrowIn: 0 });
  }
  return trees;
}

export function create(variant, perks = {}, seed = (Math.random() * 2 ** 32) >>> 0) {
  const rng = makeRng(seed), bow = variant === "bowRider", supplies = perks.start ?? 0;
  const e = { rulesVersion: RULES_VERSION, variant, perks: { ...perks }, rng, score: 0, heroX: fieldWidth(variant) / 2, heroY: fieldHeight(variant) / 2 + 20, heroFacing: -Math.PI / 2, heroHP: 0,
    respawnIn: 0, baseHP: 0, gold: bow ? 30 * supplies : 0, wood: bow ? 0 : 10 * supplies, meat: bow ? 0 : 4 * supplies, carriedWood: 0, carriedMeat: 0,
    pads: startingPads(variant), trees: [], enemies: [], pickups: [], projectiles: [], survivors: [], heat: 1, isFireOut: false, burned: 0, sinceNoRoom: 9,
    wave: 0, wavesSurvived: 0, kills: 0, repairs: 0, nextWaveIn: bow ? 8 : 50, isOver: false, elapsed: 0, swingTimer: 0,
    incoming: [], moveX: 0, moveY: 0, heroCooldown: 0, dayWanderer: 12, nextID: 0 };
  e.heroHP = heroMaxHP(e);
  e.baseHP = baseMaxHP(e);
  if (!bow) {
    e.trees = plantTrees(rng);
    e.survivors = [{ id: -1, x: baseX(e) - 12, y: baseY(e) - 14, state: "home", job: null }];
    assignJobs(e);
    strand(e);
  }
  return e;
}
export const restarted = (e) => create(e.variant, e.perks);
export const isFinished = (e) => e.isOver;
/** What the run pays for permanent upgrades. */
export const reward = (e) => Math.floor((e.wavesSurvived * (e.wavesSurvived + 11)) / 2);

// MARK: The field

const fieldWidth = (v) => (v === "bowRider" ? (HOME_W + DEPTH_X) * 2 : 190);
const fieldHeight = (v) => (v === "bowRider" ? (HOME_H + DEPTH_Y) * 2 : 250);
export const width = (e) => fieldWidth(e.variant), height = (e) => fieldHeight(e.variant);
export const baseX = (e) => width(e) / 2, baseY = (e) => height(e) / 2;
/** Enemies stop here to attack. It widens as the Base grows. */
export const baseRadius = (e) => { const l = level(e, "base") - 1; return isRider(e) ? [9, 11, 13, 15.5, 18][l] : 8 + 0.5 * l; };
/** Inside this the Hero heals fast and, in Ice Survive, banks its Stack. */
export const homeRadius = (e) => (isRider(e) ? baseRadius(e) + 11 : 22);
/** Areas are [minX, minY, maxX, maxY]. */
export const home = (e) => (isRider(e) ? [DEPTH_X, DEPTH_Y, width(e) - DEPTH_X, height(e) - DEPTH_Y] : [0, 0, width(e), height(e)]);
export function area(e, side) {
  const [x1, y1, x2, y2] = home(e);
  return { north: [x1, 0, x2, y1], east: [x2, y1, width(e), y2], south: [x1, y2, x2, height(e)], west: [0, y1, x1, y2] }[side];
}
export const isOpen = (e, side) => e.pads.some((p) => p.upgrade === "land" && p.side === side && p.level > 0);
const openLands = (e) => e.pads.reduce((n, p) => n + (p.upgrade === "land" && p.level > 0 ? 1 : 0), 0);
/** Where enemies come in: always north and south, and every open Land. */
export const entrances = (e) => SIDES.filter((s) => s === "north" || s === "south" || isOpen(e, s));
/** The nearest spot to (x, y) that the Hero can stand on. */
function clamped(e, x, y) {
  const edge = 3, reach = 6, areas = [home(e)];
  // An open Land reaches a little into home, so the border is open.
  if (isRider(e)) for (const side of SIDES) if (isOpen(e, side)) {
    const [x1, y1, x2, y2] = area(e, side), [dx, dy] = DIR[side];
    areas.push([x1 - (dx > 0 ? reach : 0), y1 - (dy > 0 ? reach : 0), x2 + (dx < 0 ? reach : 0), y2 + (dy < 0 ? reach : 0)]);
  }
  let best = null, bestD = Infinity;
  for (const [x1, y1, x2, y2] of areas) {
    const at = [Math.min(x2 - edge, Math.max(x1 + edge, x)), Math.min(y2 - edge, Math.max(y1 + edge, y))], d = Math.hypot(at[0] - x, at[1] - y);
    if (d < bestD) { best = at; bestD = d; }
  }
  return best;
}

export const hasStarted = (e) => e.elapsed > 0;
export const isHeroUp = (e) => e.respawnIn <= 0;
export const isBetweenWaves = (e) => e.incoming.length === 0 && !e.enemies.some((x) => x.inWave);
export const isNight = (e) => e.variant === "iceSurvive" && !isBetweenWaves(e);
export const carried = (e) => e.carriedWood + e.carriedMeat;
export const level = (e, u) => e.pads.find((p) => p.upgrade === u)?.level ?? 0;
export const heroMaxHP = (e) => (60 + 18 * level(e, "hero")) * perk(e, "horse", isRider(e) ? 0.1 : 0.12);
const heroSpeed = (e) => (isRider(e) ? (46 + 3.5 * level(e, "hero")) * perk(e, "horse", 0.04) : 36 + 2.5 * level(e, "hero"));
export const heroRange = (e) => (isRider(e) ? 40 + 2 * level(e, "hero") : 4.5);
const heroDamage = (e) => (isRider(e) ? 6 : 9) * (1 + 0.35 * level(e, "hero")) * perk(e, "hero", 0.1);
const heroInterval = (e) => 0.55 * Math.pow(0.92, level(e, "hero"));
/** How many enemies one shot or swing hits: one more at levels 4 and 8. */
const heroTargets = (e) => 1 + (level(e, "hero") >= 4) + (level(e, "hero") >= 8);
const chopInterval = (e) => (0.5 * Math.pow(0.9, level(e, "hero"))) / perk(e, "hero", 0.05);
export const stackSize = (e) => [10, 15, 20, 28, 38, 50][level(e, "base") - 1] + (e.perks.income ?? 0);
export const baseMaxHP = (e) => { const l = level(e, "base") - 1; return (isRider(e) ? 220 + 130 * l + 80 * level(e, "walls") : 170 + 130 * l) * perk(e, "base", 0.1); };
export const barricadeMaxHP = (l) => 70 * l;
const growth = (l, each) => 1 + each * (l - 1);

// MARK: Warmth (Ice Survive)

/** How far the Furnace keeps the cold away. */
export const warmth = (e) => [34, 46, 52, 58, 64, 70][level(e, "base") - 1] * e.heat;
export const isWarm = (e, x, y) => isRider(e) || Math.hypot(x - baseX(e), y - baseY(e)) <= warmth(e);
/** Wood the Furnace burns each second of the night. */
const burnRate = (e) => (0.16 + 0.1 * level(e, "base")) * (1 - 0.06 * (e.perks.base ?? 0));
/** How many survivors can live here, and how many do or are on their way. */
export const room = (e) => 2 + 2 * level(e, "shelter");
export const population = (e) => e.survivors.filter((s) => s.state !== "lost").length;
const jobs = (p) => (p.level <= 0 ? 0 : p.upgrade === "tower" ? 1 : p.upgrade === "sawmill" || p.upgrade === "hut" ? Math.min(3, Math.floor((p.level + 2) / 2)) : 0);
const workers = (e, i) => e.survivors.filter((s) => s.state === "home" && s.job === i).length;
/** Workers stop when the cold reaches them. */
export const isWorking = (e, i) => workers(e, i) > 0 && isWarm(e, e.pads[i].x, e.pads[i].y);
const output = (e, p) => (p.upgrade === "sawmill" ? 0.2 : 0.045) * growth(p.level, 0.3) * perk(e, "income", 0.08);
const mineRate = (e, l) => 0.7 * growth(l, 0.55) * perk(e, "income", 0.05);

// MARK: Prices

/** The Base level a Plot waits for, or null if it's open now. */
export function lockedUntil(e, p) {
  const base = level(e, "base"), most = maxLevel(e, p.upgrade);
  // Each Base level past the first lets one more Land be cleared.
  if (p.upgrade === "land" && p.level === 0 && openLands(e) >= base - 1) return openLands(e) + 2;
  if (p.unlockAt > base) return p.unlockAt;
  const cap = ["base", "land", "repair"].includes(p.upgrade) ? most : Math.min(most, 2 * base + 1);
  return p.level >= cap && p.level < most ? base + 1 : null;
}
/** Whether there's anything at this Pad yet: what's in a Land stays hidden
 *  until its fog clears, and the fog's own Pad goes with it. */
export const isShown = (e, p) => !p.side || (p.upgrade === "land" ? p.level === 0 : isOpen(e, p.side));
export function price(e, p) {
  if (p.level >= maxLevel(e, p.upgrade) || lockedUntil(e, p) != null || !isShown(e, p)) return null;
  const l = p.level, bow = isRider(e);
  // Each of the first 6 levels costs 1.65x the last; levels 7-10, 1.45x.
  const grow = (s) => Math.round(s * Math.pow(1.65, Math.min(l, 5)) * Math.pow(1.45, Math.max(0, l - 5)));
  const gold = (amount) => ({ resource: "gold", amount }), wood = (amount) => ({ resource: "wood", amount }), meat = (amount) => ({ resource: "meat", amount });
  switch (p.upgrade) {
    case "base": return bow ? gold([70, 190, 450, 1000][l - 1]) : wood([30, 65, 130, 240, 420][l - 1]);
    case "hero": return bow ? gold(grow(25)) : meat(grow(7));
    case "land": return gold([60, 140, 300, 600][openLands(e)]);
    case "repair": return meat(6 + 3 * e.repairs);
    default: {
      const start = { archers: 20, walls: 22, catapult: 35, frost: 30, ballista: 45, mine: 40, camp: 22, tower: 12, sawmill: 15, hut: 20, shelter: 20, barricade: 8 }[p.upgrade];
      return bow ? gold(grow(start)) : wood(grow(start));
    }
  }
}

// MARK: Waves

function hpScale(e) {
  const w = Math.max(1, e.wave);
  return (1 + (isRider(e) ? 0.12 : 0.18) * (Math.min(w, HP_KNEE) - 1)) * Math.pow(1 + (isRider(e) ? 0.15 : 0.16), Math.max(0, w - HP_KNEE));
}
const dpsScale = (e) => 1 + 0.08 * (Math.max(1, e.wave) - 1);
const bounty = (kind, n) => Math.round(ENEMY[kind].bounty * (1 + 0.04 * (Math.max(1, n) - 1)));
function roster(e, n) {
  // Every open Land brings a few more.
  const more = 1 + 0.08 * openLands(e), k = [];
  const add = (kind, c) => { for (let i = Math.round(c * more); i > 0; i--) k.push(kind); };
  if (isRider(e)) {
    add("raider", 3 + 1.8 * n);
    if (n >= 3) add("runner", n);
    if (n >= 4) add("brute", Math.floor(n / 3));
    if (n >= 6) add("bowman", (n - 2) / 3);
    if (n % 5 === 0) k.push("warlord");
  } else {
    add("wolf", 4 + 2 * n);
    if (n >= 2) add("bear", n / 2);
    if (n % 5 === 0) k.push("greatBear");
  }
  return k;
}

export function move(e, dx, dy) {
  const len = Math.hypot(dx, dy);
  if (len > 1) { e.moveX = dx / len; e.moveY = dy / len; } else { e.moveX = dx; e.moveY = dy; }
}

export function tick(e, seconds) {
  if (e.isOver || seconds <= 0) return [];
  const events = [];
  let left = Math.min(seconds, 0.25);
  while (left > 0) {
    const dt = Math.min(left, 1 / 30);
    left -= dt;
    events.push(...step(e, dt));
    if (e.isOver) break;
  }
  return events;
}
function step(e, dt) {
  const ev = [];
  e.elapsed += dt;
  e.swingTimer = Math.max(0, e.swingTimer - dt);
  ev.push(...runWaves(e, dt));
  moveHero(e, dt);
  if (!isRider(e)) ev.push(...burn(e, dt), ...moveSurvivors(e, dt));
  ev.push(...bank(e), ...fund(e, dt));
  moveEnemies(e, dt);
  ev.push(...attack(e, dt), ...heroFights(e, dt));
  defend(e, dt);
  ev.push(...produce(e, dt));
  ev.push(...moveProjectiles(e, dt), ...collect(e));
  for (const t of e.trees) if (t.wood === 0) { t.regrowIn -= dt; if (t.regrowIn <= 0) { t.wood = TREE_WOOD; t.regrowIn = 0; } }
  if (e.baseHP <= 0) { e.baseHP = 0; e.isOver = true; }
  return ev;
}
function runWaves(e, dt) {
  const ev = [];
  if (isBetweenWaves(e)) {
    if (e.wave > e.wavesSurvived) {
      e.wavesSurvived = e.score = e.wave;
      if (isRider(e)) e.gold += 5 + 2 * e.wave; else strand(e);
      e.nextWaveIn = isRider(e) ? 10 : 36;
      ev.push({ kind: "waveCleared", wave: e.wave });
    }
    e.nextWaveIn -= dt;
    if (e.variant === "iceSurvive") wanderIn(e, dt);
    if (e.nextWaveIn <= 0) {
      e.wave++;
      const kinds = rshuffle(e.rng, roster(e, e.wave));
      e.incoming = kinds.map((kind, i) => ({ kind, at: (i / Math.max(1, kinds.length)) * WAVE_SPREAD }));
      ev.push({ kind: "waveStarted", wave: e.wave });
    }
    return ev;
  }
  for (const i of e.incoming) i.at -= dt;
  while (e.incoming.length && e.incoming[0].at <= 0) spawn(e, e.incoming.shift().kind, true);
  return ev;
}
function wanderIn(e, dt) {
  e.dayWanderer -= dt;
  if (e.dayWanderer > 0) return;
  e.dayWanderer = Math.max(5, 13 - e.wave * 0.4);
  spawn(e, "wolf", false);
}
function spawn(e, kind, inWave) {
  const t = rnext(e.rng), W = width(e), H = height(e);
  let x, y;
  if (isRider(e)) {
    // Out of the fog, or from the far edge of an open Land.
    const ways = entrances(e), side = ways[rint(e.rng, ways.length)], [dx, dy] = DIR[side];
    const out = (dx ? HOME_W : HOME_H) + (isOpen(e, side) ? (dx ? DEPTH_X : DEPTH_Y) : 0) + 3, along = (t - 0.5) * 90;
    x = baseX(e) + dx * out + dy * along;
    y = baseY(e) + dy * out + dx * along;
  } else {
    // Anywhere along the edge of the field.
    [x, y] = [[t * W, -4], [W + 4, t * H], [t * W, H + 4], [-4, t * H]][rint(e.rng, 4)];
  }
  const hp = ENEMY[kind].hp * hpScale(e);
  e.enemies.push({ id: ++e.nextID, kind, x, y, hp, maxHP: hp, chilled: 0, cooldown: 1, inWave });
}
function moveHero(e, dt) {
  const BX = baseX(e), BY = baseY(e), R = baseRadius(e);
  if (e.respawnIn > 0) {
    e.respawnIn -= dt;
    if (e.respawnIn <= 0) { e.respawnIn = 0; e.heroX = BX; e.heroY = BY + R + 6; e.heroHP = heroMaxHP(e); }
    return;
  }
  if (e.moveX || e.moveY) {
    [e.heroX, e.heroY] = clamped(e, e.heroX + e.moveX * heroSpeed(e) * dt, e.heroY + e.moveY * heroSpeed(e) * dt);
    e.heroFacing = Math.atan2(e.moveY, e.moveX);
    // Go around the Base's walls, not through them.
    const dx = e.heroX - BX, dy = e.heroY - BY, d = Math.hypot(dx, dy), wall = R + 2.5;
    if (d < wall) { if (d > 0.01) { e.heroX = BX + (dx / d) * wall; e.heroY = BY + (dy / d) * wall; } else e.heroY = BY + wall; }
  }
  if (Math.hypot(e.heroX - BX, e.heroY - BY) < homeRadius(e)) e.heroHP = Math.min(heroMaxHP(e), e.heroHP + 6 * dt);
  else if (!isRider(e) && isWarm(e, e.heroX, e.heroY)) e.heroHP = Math.min(heroMaxHP(e), e.heroHP + 2 * dt);
  // The cold bites, but never kills by itself.
  else if (isNight(e)) e.heroHP = Math.max(Math.min(e.heroHP, 5), e.heroHP - (1.5 * dt) / perk(e, "horse", 0.12));
}
function bank(e) {
  if (e.variant !== "iceSurvive" || !isHeroUp(e) || carried(e) <= 0 || Math.hypot(e.heroX - baseX(e), e.heroY - baseY(e)) >= homeRadius(e)) return [];
  const ev = { kind: "banked", wood: e.carriedWood, meat: e.carriedMeat };
  e.wood += e.carriedWood; e.meat += e.carriedMeat; e.carriedWood = 0; e.carriedMeat = 0;
  return [ev];
}
export const needsRepair = (e) => e.baseHP < baseMaxHP(e) || e.pads.some((p) => p.upgrade === "barricade" && p.level > 0 && p.hp < barricadeMaxHP(p.level));
export const padUnderHero = (e) => (isHeroUp(e) ? e.pads.find((p) => isShown(e, p) && Math.hypot(p.x - e.heroX, p.y - e.heroY) < PAD_R) : null);
function fund(e, dt) {
  for (const p of e.pads) if (p.rest > 0) p.rest = Math.max(0, p.rest - dt);
  const p = padUnderHero(e);
  if (!p || p.rest > 0) return [];
  const pr = price(e, p);
  if (!pr) return [];
  if (p.upgrade === "repair" && !needsRepair(e)) return [];
  const have = e[pr.resource];
  if (have <= 0) return [];
  const rate = Math.max(25, pr.amount / 1.5);
  const pour = Math.min(have, pr.amount - p.paid, Math.max(1, Math.round(rate * dt)));
  e[pr.resource] -= pour;
  p.paid += pour;
  if (p.paid < pr.amount) return [];
  p.paid = 0;
  p.rest = PAD_REST;
  if (p.upgrade === "repair") {
    e.repairs++;
    e.baseHP = Math.min(baseMaxHP(e), e.baseHP + 0.35 * baseMaxHP(e));
    for (const b of e.pads) if (b.upgrade === "barricade" && b.level > 0) b.hp = Math.min(barricadeMaxHP(b.level), b.hp + barricadeMaxHP(b.level) / 2);
    return [{ kind: "repaired" }];
  }
  p.level++;
  assignJobs(e);
  if (p.upgrade === "land") return [{ kind: "cleared", side: p.side }];
  if (p.upgrade === "walls" || p.upgrade === "base") e.baseHP = baseMaxHP(e);
  else if (p.upgrade === "hero") e.heroHP = heroMaxHP(e);
  else if (p.upgrade === "barricade") p.hp = barricadeMaxHP(p.level);
  return [{ kind: "levelUp", upgrade: p.upgrade, level: p.level }];
}
export const frostRadius = (e) => Math.min(66, 32 + 6 * level(e, "frost"));
function frostSlow(e) { const l = level(e, "frost"); return Math.min(0.6 + 0.025 * Math.max(0, l - 6), 0.25 + 0.06 * l); }
function moveEnemies(e, dt) {
  const BX = baseX(e), BY = baseY(e), frost = level(e, "frost"), fr = frostRadius(e);
  for (const en of e.enemies) {
    if (frost > 0 && Math.hypot(en.x - BX, en.y - BY) < fr) en.chilled = 0.5;
    en.chilled = Math.max(0, en.chilled - dt);
    const slow = en.chilled > 0 ? 1 - frostSlow(e) : 1;
    const t = target(e, en);
    const dx = t.x - en.x, dy = t.y - en.y, d = Math.hypot(dx, dy);
    if (d > t.reach) { const s = Math.min(d - t.reach, ENEMY[en.kind].speed * slow * dt); en.x += (dx / d) * s; en.y += (dy / d) * s; }
  }
}
function target(e, en) {
  const { radius: r, range = 0 } = ENEMY[en.kind];
  if (isHeroUp(e) && Math.hypot(e.heroX - en.x, e.heroY - en.y) < 14 + r + range / 3) return { kind: "hero", x: e.heroX, y: e.heroY, reach: r + 2 + range / 2 };
  let best = null, bestD = Infinity;
  e.pads.forEach((p, i) => {
    if (p.upgrade !== "barricade" || p.level <= 0 || p.hp <= 0) return;
    const d = Math.hypot(p.x - en.x, p.y - en.y);
    if (d < 18 && d < bestD) { best = i; bestD = d; }
  });
  if (best != null) return { kind: "barricade", i: best, x: e.pads[best].x, y: e.pads[best].y, reach: r + 3 };
  return { kind: "base", x: baseX(e), y: baseY(e), reach: baseRadius(e) + r + range };
}
function attack(e, dt) {
  const ev = [];
  let baseDamage = 0;
  for (const en of e.enemies) {
    const t = target(e, en);
    if (Math.hypot(t.x - en.x, t.y - en.y) > t.reach + 0.5) continue;
    if (en.kind === "bowman") {
      en.cooldown -= dt;
      if (en.cooldown > 0) continue;
      en.cooldown = 1.5;
      // At where its target stands now: a moving Hero can dodge it.
      e.projectiles.push({ kind: "enemyArrow", x: en.x, y: en.y - 2, targetID: null, tx: t.x, ty: t.y, damage: ENEMY.bowman.dps * dpsScale(e) * 1.5 });
      continue;
    }
    const dmg = ENEMY[en.kind].dps * dpsScale(e) * dt;
    if (t.kind === "base") baseDamage += dmg;
    else if (t.kind === "hero") e.heroHP -= dmg;
    else e.pads[t.i].hp = Math.max(0, e.pads[t.i].hp - dmg);
  }
  if (baseDamage > 0) {
    const before = e.baseHP;
    e.baseHP -= baseDamage;
    if (Math.trunc(before / 10) !== Math.trunc(e.baseHP / 10)) ev.push({ kind: "baseHit" });
  }
  if (isHeroUp(e) && e.heroHP <= 0) {
    e.heroHP = 0; e.respawnIn = RESPAWN; e.carriedWood = 0; e.carriedMeat = 0;
    for (const s of e.survivors) if (s.state === "following") s.state = "lost";
    ev.push({ kind: "heroDown" });
  }
  return ev;
}
function nearestFew(e, n, x, y, range) {
  const near = [];
  for (const en of e.enemies) {
    const d = Math.hypot(en.x - x, en.y - y) - (isRider(e) ? 0 : ENEMY[en.kind].radius);
    if (en.hp > 0 && d < range) near.push([d, en]);
  }
  return near.sort((a, b) => a[0] - b[0]).slice(0, n).map(([, en]) => en);
}
const nearest = (e, x, y, range) => nearestFew(e, 1, x, y, range)[0];
function heroFights(e, dt) {
  e.heroCooldown = Math.max(0, e.heroCooldown - dt);
  if (!isHeroUp(e) || e.heroCooldown > 0) return [];
  const targets = nearestFew(e, heroTargets(e), e.heroX, e.heroY, heroRange(e));
  if (!targets.length) return isRider(e) ? [] : chop(e);
  e.heroCooldown = heroInterval(e);
  e.swingTimer = 0.2;
  if (isRider(e)) for (const t of targets) e.projectiles.push({ kind: "arrow", x: e.heroX, y: e.heroY, targetID: t.id, tx: t.x, ty: t.y, damage: heroDamage(e) });
  else {
    e.heroFacing = Math.atan2(targets[0].y - e.heroY, targets[0].x - e.heroX);
    for (const t of targets) t.hp -= heroDamage(e);
    dropFallen(e);
  }
  return [];
}
function chop(e) {
  let best = null, bestD = Infinity;
  for (const t of e.trees) { const d = Math.hypot(t.x - e.heroX, t.y - e.heroY); if (t.wood > 0 && d < 6.5 && d < bestD) { best = t; bestD = d; } }
  if (!best) return [];
  if (carried(e) >= stackSize(e)) { e.heroCooldown = 1; return [{ kind: "stackFull" }]; }
  e.heroCooldown = chopInterval(e); e.swingTimer = 0.2;
  e.heroFacing = Math.atan2(best.y - e.heroY, best.x - e.heroX);
  best.wood--; e.carriedWood++;
  if (best.wood === 0) best.regrowIn = TREE_REGROW;
  return [];
}
/** Everything built that shoots: from the Base's own walls, or from where it
 *  stands. A Watchtower needs its survivor, and the warmth. */
function defend(e, dt) {
  const power = perk(e, "weapons", isRider(e) ? 0.08 : 0.1), BX = baseX(e), BY = baseY(e);
  e.pads.forEach((p, i) => {
    if (p.level <= 0) return;
    p.cooldown = Math.max(0, p.cooldown - dt);
    p.sinceShot += dt;
    if (p.cooldown > 0) return;
    const l = p.level;
    let kind, t, every, damage;
    if (p.upgrade === "archers") { kind = "towerArrow"; t = nearest(e, BX, BY, 52 + 3 * l); every = 0.9 * Math.pow(0.9, l - 1); damage = 5 * growth(l, 0.4); }
    else if (p.upgrade === "camp") { kind = "towerArrow"; t = nearest(e, p.x, p.y, 36 + 2 * l); every = Math.pow(0.92, l - 1); damage = 5 * growth(l, 0.4); }
    else if (p.upgrade === "catapult") { kind = "stone"; t = nearest(e, BX, BY, 78); every = 3.2 * Math.pow(0.94, l - 1); damage = 16 * growth(l, 0.45); }
    else if (p.upgrade === "ballista") {
      kind = "bolt"; every = 2.6 * Math.pow(0.94, l - 1); damage = 42 * growth(l, 0.45);
      for (const en of e.enemies) if (en.hp > 0 && Math.hypot(en.x - BX, en.y - BY) < 100 && (!t || en.hp > t.hp)) t = en;
    } else if (p.upgrade === "tower" && isWorking(e, i)) { kind = "spear"; t = nearest(e, p.x, p.y, 36 + 2 * l); every = 0.95 * Math.pow(0.91, l - 1); damage = 5.5 * growth(l, 0.4); }
    if (!t) return;
    p.cooldown = every;
    p.sinceShot = 0;
    const own = p.upgrade !== "archers";
    e.projectiles.push({ kind, x: own ? p.x : BX, y: own ? p.y - 5 : BY - 6, targetID: kind === "stone" ? null : t.id, tx: t.x, ty: t.y, damage: damage * power });
  });
}
/** Mines pay gold, and workers bring wood and meat straight to the stores. */
function produce(e, dt) {
  const ev = [];
  e.pads.forEach((p, i) => {
    if (p.level <= 0) return;
    let resource, batch = 1;
    if (p.upgrade === "mine") { resource = "gold"; batch = 4 * mineRate(e, p.level); p.made += mineRate(e, p.level) * dt; }
    else if ((p.upgrade === "sawmill" || p.upgrade === "hut") && isWorking(e, i)) { resource = p.upgrade === "sawmill" ? "wood" : "meat"; p.made += output(e, p) * workers(e, i) * dt; }
    else return;
    const n = Math.floor(p.made);
    if (n < Math.ceil(batch)) return;
    p.made -= n;
    e[resource] += n;
    ev.push({ kind: "earned", resource, n, x: p.x, y: p.y });
  });
  return ev;
}

// MARK: Survivors and the fire

/** At night the Furnace burns wood. Without any, its warmth fades. */
function burn(e, dt) {
  if (!isNight(e)) { e.heat = Math.min(1, e.heat + dt / 6); e.isFireOut = false; return []; }
  e.burned += burnRate(e) * dt;
  if (e.burned >= 1 && e.wood > 0) { e.burned--; e.wood--; }
  if (e.wood > 0 || e.burned < 1) {
    e.heat = Math.min(1, e.heat + dt / 6);
    if (e.heat === 1) e.isFireOut = false;
    return [];
  }
  e.burned = 1;
  e.heat = Math.max(0.4, e.heat - dt / 18);
  if (e.isFireOut || e.heat >= 0.8) return [];
  e.isFireOut = true;
  return [{ kind: "fireOut" }];
}
/** New survivors turn up in the snow, never more than 3 at once. */
function strand(e) {
  for (let n = e.wave > 0 && e.wave % 3 === 0 ? 2 : 1; n > 0; n--) {
    if (e.survivors.filter((s) => s.state === "lost").length >= 3) return;
    const a = rfloat(e.rng, 0, 2 * Math.PI), far = rfloat(e.rng, 74, 84);
    e.survivors.push({ id: ++e.nextID, x: Math.min(width(e) - 8, Math.max(8, baseX(e) + Math.cos(a) * far)), y: baseY(e) + Math.sin(a) * far, state: "lost", job: null });
  }
}
function moveSurvivors(e, dt) {
  const ev = [], BX = baseX(e), BY = baseY(e);
  e.sinceNoRoom += dt;
  let following = 0;
  const placed = {};
  e.survivors.forEach((s, i) => {
    const walk = (x, y, stop, speed) => {
      const d = Math.hypot(x - s.x, y - s.y);
      if (d <= stop) return;
      const step = Math.min(d - stop, speed * dt);
      s.x += ((x - s.x) / d) * step; s.y += ((y - s.y) / d) * step;
    };
    if (s.state === "lost") {
      if (!isHeroUp(e) || Math.hypot(s.x - e.heroX, s.y - e.heroY) >= 7) return;
      if (population(e) < room(e)) s.state = "following";
      else if (e.sinceNoRoom > 4) { e.sinceNoRoom = 0; ev.push({ kind: "noRoom" }); }
    } else if (s.state === "following") {
      walk(e.heroX, e.heroY, 4 + 3 * following++, heroSpeed(e));
      if (Math.hypot(s.x - BX, s.y - BY) < Math.max(24, warmth(e) - 6)) { s.state = "home"; assignJobs(e); ev.push({ kind: "rescued" }); }
    } else {
      // At its job, or by the fire. Workers stand side by side.
      const p = e.pads[s.job];
      if (p && isWarm(e, p.x, p.y)) {
        const place = placed[s.job] ?? 0;
        placed[s.job] = place + 1;
        walk(p.x + place * 4 - 4, p.y + 4, 0.3, 14);
      } else { const a = i * 2.4, r = baseRadius(e) + 5; walk(BX + Math.cos(a) * r, BY + Math.sin(a) * r, 0.3, 14); }
    }
  });
  return ev;
}
/** Everyone home gets a job: Watchtowers first, then the emptiest Sawmill or Hut. */
function assignJobs(e) {
  const towers = [], work = [];
  e.pads.forEach((p, i) => { if (p.upgrade === "tower" && jobs(p)) towers.push(i); });
  for (let k = 0; k < 3; k++) e.pads.forEach((p, i) => { if (p.upgrade !== "tower" && jobs(p) > k) work.push(i); });
  // The first tower, then a worker, then the other towers.
  const queue = [...towers.slice(0, 1), ...work.slice(0, 1), ...towers.slice(1), ...work.slice(1)];
  for (const s of e.survivors) if (s.state === "home") s.job = queue.shift() ?? null;
}
function moveProjectiles(e, dt) {
  const ev = [], kept = [];
  for (const p of e.projectiles) {
    if (p.targetID != null) {
      const t = e.enemies.find((x) => x.id === p.targetID && x.hp > 0);
      if (!t) continue;
      p.tx = t.x; p.ty = t.y;
    }
    const speed = p.kind === "stone" ? 70 : p.kind === "enemyArrow" ? 65 : 150;
    const dx = p.tx - p.x, dy = p.ty - p.y, d = Math.hypot(dx, dy), s = speed * dt;
    if (d > s) { p.x += (dx / d) * s; p.y += (dy / d) * s; kept.push(p); continue; }
    if (p.kind === "stone") {
      const splash = 9 + 0.7 * level(e, "catapult");
      for (const en of e.enemies) if (Math.hypot(en.x - p.tx, en.y - p.ty) < splash + ENEMY[en.kind].radius) { en.hp -= p.damage; }
      ev.push({ kind: "splash", x: p.tx, y: p.ty });
    } else if (p.kind === "enemyArrow") {
      if (isHeroUp(e) && Math.hypot(e.heroX - p.tx, e.heroY - p.ty) < 3.5) e.heroHP -= p.damage;
      else if (Math.hypot(baseX(e) - p.tx, baseY(e) - p.ty) < baseRadius(e)) { e.baseHP -= p.damage; ev.push({ kind: "baseHit" }); }
    } else {
      const t = e.enemies.find((x) => x.id === p.targetID);
      if (t) { t.hp -= p.damage; }
    }
  }
  e.projectiles = kept;
  dropFallen(e);
  return ev;
}
function dropFallen(e) {
  for (const en of e.enemies) {
    if (en.hp > 0) continue;
    e.kills++;
    e.pickups.push({ id: ++e.nextID, x: en.x, y: en.y, value: Math.max(1, Math.round(bounty(en.kind, e.wave) * (isRider(e) ? perk(e, "income", 0.05) : 1))), resource: ENEMY[en.kind].drop });
  }
  e.enemies = e.enemies.filter((x) => x.hp > 0);
}
function collect(e) {
  if (!isHeroUp(e)) return [];
  const ev = [], kept = [], dt = 1 / 30;
  for (const p of e.pickups) {
    const room = p.resource === "gold" ? Infinity : stackSize(e) - carried(e);
    const dx = e.heroX - p.x, dy = e.heroY - p.y, d = Math.hypot(dx, dy);
    if (room > 0 && d < 3.5) {
      const take = Math.min(room, p.value);
      if (p.resource === "gold") e.gold += take; else if (p.resource === "meat") e.carriedMeat += take; else e.carriedWood += take;
      ev.push({ kind: "picked", resource: p.resource, n: take, x: p.x, y: p.y });
      p.value -= take;
      if (p.value === 0) continue;
      ev.push({ kind: "stackFull" });
    } else if (room > 0 && d < 14) {
      const s = Math.min(d, 70 * dt);
      p.x += (dx / d) * s; p.y += (dy / d) * s;
    }
    kept.push(p);
  }
  e.pickups = kept;
  return ev;
}
