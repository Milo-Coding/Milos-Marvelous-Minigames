// Rolling Fort engine: a fort on wheels rolls right through endless zombies,
// side-on. The Hero and the Floors' Weapons fire on their own; kills pay
// coins for Floors, Weapons and upgrades; Energy pays for a Blast or a Repair.
// Walkers stop the fort and bite the bottom Floor, flyers bite the Hero, and a
// tall Brute, every 250 m, hits the bottom two storeys. Spitters hang back and
// spit at any Floor. A Floor out of health is gone. The run ends when the Hero
// falls. Score is meters, and every run pays Scrap for permanent upgrades.
// A port of RollingFortEngine.swift.
import { makeRng, rnext, rshuffle } from "../core/rng.js";

export const W = 100, H = 130, GROUND = 120, FORT_LEFT = 4, FORT_RIGHT = 24, CART_H = 6, HERO_X = 15, FLOOR_H = 13;
export const MAX_FLOORS = 5, MAX_LEVEL = 10, ROLL_SPEED = 5, BRUTE_EVERY = 250;
export const FLOOR_PRICES = [30, 60, 110, 180, 270];
// By how many Floors already have a Weapon.
export const WEAPON_PRICES = [30, 60, 100, 160, 240];
export const ENERGY_RATES = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
export const ENERGY_PRICES = [40, 80, 140, 220, 320, 450];
export const MAX_ENERGY = 60, BLAST_COST = 30, REPAIR_COST = 20, FLYERS_FROM = 150, SPITTERS_FROM = 350;
/** How far in front of the fort a Spitter stops. */
export const SPIT_RANGE = 42;
/** The land around the road changes every so often. */
export const LAND_LENGTH = 300;
export const RULES_VERSION = 2;

/** What Scrap buys, for every run from then on. */
export const UPGRADES = [
  { id: "hero", title: "Hero Training", icon: "🧍", costs: [15, 30, 55, 90, 140], effect: (n) => `+${n * 12}% hero damage and health` },
  { id: "weapons", title: "Sharper Tools", icon: "🎯", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 8}% weapon damage` },
  { id: "floors", title: "Thick Planks", icon: "🪵", costs: [15, 30, 55, 90, 140], effect: (n) => `+${n * 10}% floor health` },
  { id: "purse", title: "Full Purse", icon: "💰", costs: [10, 20, 35, 60, 95], effect: (n) => `Start with ${n * 40} more coins` },
  { id: "battery", title: "Big Battery", icon: "🔋", costs: [10, 25, 45, 75, 115], effect: (n) => `+${n * 10}% energy, and a charged start` },
  { id: "salvage", title: "Salvage", icon: "🔨", costs: [20, 40, 70, 110, 170], effect: (n) => `+${n * 4}% coins from zombies` },
];
const perk = (e, id, each) => 1 + each * (e.perks[id] ?? 0);

export const WEAPONS = ["rifle", "flamer", "cannon", "rocket", "coil"];
export const WEAPON = {
  rifle: { name: "Rifle", range: 70, cooldown: 0.45, damage: 6, splash: 0, speed: 160, blurb: "Fast single shots" },
  flamer: { name: "Flamer", range: 24, cooldown: 0.15, damage: 2.6, splash: 0, speed: 0, blurb: "Burns everything close in front" },
  cannon: { name: "Cannon", range: 85, cooldown: 2.0, damage: 20, splash: 11, speed: 70, blurb: "Slow, big splash, ground only" },
  rocket: { name: "Rocket", range: 95, cooldown: 1.4, damage: 13, splash: 6, speed: 80, blurb: "Goes for flyers first" },
  coil: { name: "Coil", range: 45, cooldown: 1.0, damage: 9, splash: 0, speed: 0, blurb: "Zaps three at once, flyers too" },
};
export const KIND = {
  walker: { radius: 3.5, height: 9.5, reach: 1, speed: 4, hp: 20, bite: 6, coins: 10 },
  runner: { radius: 3, height: 8, reach: 1, speed: 9, hp: 12, bite: 4, coins: 8 },
  flyer: { radius: 3, height: 6, reach: 0, speed: 7, hp: 14, bite: 5, coins: 12, flies: true },
  brute: { radius: 7, height: 26, reach: 2, speed: 2.5, hp: 170, bite: 14, coins: 120 },
  spitter: { radius: 3, height: 10, reach: 0, speed: 5, hp: 18, bite: 7, coins: 14 },
};
export const levelScale = (level) => 1 + 0.35 * (level - 1);
/** A Weapon turns to gold at level 5, and fires faster. Level 10 does it again. */
export const fireRate = (level) => (level >= 10 ? 1.6 : level >= 5 ? 1.25 : 1);
const ZAP_TARGETS = 3;
export const upgradePriceAt = (level) => Math.round(25 * Math.pow(1.45, level - 1));
export const floorHP = (level) => 90 + 40 * (level - 1);
export const heroMaxHP = (e) => (100 + 40 * (e.heroLevel - 1)) * perk(e, "hero", 0.12);
export const maxHP = (e, f) => floorHP(f.level) * perk(e, "floors", 0.1);
/** The top edge of floors[i]; -1 gives the Cart's. */
export const floorTop = (i) => GROUND - CART_H - (i + 1) * FLOOR_H;
export const floorMidY = (i) => floorTop(i) + FLOOR_H / 2;

export function create(perks = {}, seed = (Math.random() * 2 ** 32) >>> 0) {
  const e = {
    rulesVersion: RULES_VERSION, perks, rng: makeRng(seed), score: 0, meters: 0, coins: 80 + 40 * (perks.purse ?? 0), energy: 6 * (perks.battery ?? 0), energyLevel: 0, heroLevel: 1, heroHP: 0, heroCooldown: 0,
    floors: [], zombies: [], shots: [], spits: [], offer: null, offerFloor: null, kills: 0, brutesBeaten: 0, rolling: true, nextID: 1,
    spawnTimer: 2, nextBrute: BRUTE_EVERY, started: false,
  };
  e.heroHP = heroMaxHP(e);
  return e;
}

export const isFinished = (e) => e.heroHP <= 0;
const isOver = isFinished;
export const hasStarted = (e) => e.started;
export const restarted = (e) => create(e.perks);
/** Scrap for the distance, and for every Brute beaten. */
export const scrap = (e) => Math.floor(e.meters / 12) + e.brutesBeaten * 3;
export const energyRate = (e) => ENERGY_RATES[e.energyLevel] * perk(e, "battery", 0.1);
export const floorCount = (e) => e.floors.length;
export const heroFeetY = (e) => floorTop(e.floors.length - 1);
export const heroMidY = (e) => heroFeetY(e) - 5;

/** Steady growth for the first 500 m, then compounding. */
export function toughness(e, meters = e.meters) {
  const stage = meters / 50;
  return (1 + 0.13 * Math.min(stage, 10)) * Math.pow(1.065, Math.max(0, stage - 10));
}

// MARK: Shop

const open = (e) => !e.offer && !isOver(e);
export const nextFloorPrice = (e) => (floorCount(e) < MAX_FLOORS ? FLOOR_PRICES[floorCount(e)] : null);
export const canBuyFloor = (e) => open(e) && nextFloorPrice(e) != null && e.coins >= nextFloorPrice(e);

export function buyFloor(e) {
  if (!canBuyFloor(e)) return;
  const price = nextFloorPrice(e);
  e.coins -= price;
  e.floors.push({ id: e.nextID++, weapon: null, level: 1, hp: floorHP(1) * perk(e, "floors", 0.1), spent: price, cooldown: 0, sinceShot: 9, zap: [] });
  e.started = true;
}

/** The price of a Weapon for a Floor; null if it already has one. */
export function weaponPrice(e, id) { const f = floorByID(e, id); return f && !f.weapon ? WEAPON_PRICES[e.floors.filter((x) => x.weapon).length] : null; }
export const canBuyWeapon = (e, id) => open(e) && weaponPrice(e, id) != null && e.coins >= weaponPrice(e, id);

export function buyWeapon(e, id) {
  if (!canBuyWeapon(e, id)) return;
  const price = weaponPrice(e, id);
  e.coins -= price;
  floorByID(e, id).spent += price;
  e.offerFloor = id;
  e.offer = rshuffle(e.rng, [...WEAPONS]).slice(0, 3);
  e.started = true;
}

export function choose(e, weapon) {
  if (!e.offer || !e.offer.includes(weapon)) return;
  floorByID(e, e.offerFloor).weapon = weapon;
  e.offer = null;
  e.offerFloor = null;
}

const floorByID = (e, id) => e.floors.find((f) => f.id === id);
export function upgradePrice(e, id) { const f = floorByID(e, id); return f && f.level < MAX_LEVEL ? upgradePriceAt(f.level) : null; }
export const canUpgrade = (e, id) => open(e) && upgradePrice(e, id) != null && e.coins >= upgradePrice(e, id);

export function upgrade(e, id) {
  if (!canUpgrade(e, id)) return;
  const f = floorByID(e, id), price = upgradePrice(e, id), before = maxHP(e, f);
  e.coins -= price;
  f.level++;
  f.spent += price;
  f.hp += maxHP(e, f) - before;
  e.started = true;
}

export function sellValue(e, id) { const f = floorByID(e, id); return f ? Math.floor(f.spent / 2) : null; }
export function sell(e, id) {
  if (!open(e)) return;
  const v = sellValue(e, id);
  if (v == null) return;
  e.floors = e.floors.filter((f) => f.id !== id);
  e.coins += v;
  e.started = true;
}

export const heroUpgradePrice = (e) => (e.heroLevel < MAX_LEVEL ? upgradePriceAt(e.heroLevel) : null);
export const canUpgradeHero = (e) => open(e) && heroUpgradePrice(e) != null && e.coins >= heroUpgradePrice(e);
export function upgradeHero(e) { if (!canUpgradeHero(e)) return; e.coins -= heroUpgradePrice(e); const before = heroMaxHP(e); e.heroLevel++; e.heroHP += heroMaxHP(e) - before; e.started = true; }

export const energyUpgradePrice = (e) => (e.energyLevel < ENERGY_PRICES.length ? ENERGY_PRICES[e.energyLevel] : null);
export const canUpgradeEnergy = (e) => open(e) && energyUpgradePrice(e) != null && e.coins >= energyUpgradePrice(e);
export function upgradeEnergy(e) { if (!canUpgradeEnergy(e)) return; e.coins -= energyUpgradePrice(e); e.energyLevel++; e.started = true; }

// MARK: Specials

export const canBlast = (e) => open(e) && e.energy >= BLAST_COST;
export const canRepair = (e) => open(e) && e.energy >= REPAIR_COST && (e.heroHP < heroMaxHP(e) || e.floors.some((f) => f.hp < maxHP(e, f)));
export const blastDamage = (e) => 60 * toughness(e);

export function blast(e) {
  if (!canBlast(e)) return [];
  e.energy -= BLAST_COST;
  e.started = true;
  const dmg = blastDamage(e);
  for (const z of e.zombies) if (z.x < W + 5) z.hp -= dmg;
  return [{ kind: "blast" }, ...reap(e)];
}

export function repair(e) {
  if (!canRepair(e)) return [];
  e.energy -= REPAIR_COST;
  e.started = true;
  for (const f of e.floors) f.hp = Math.min(maxHP(e, f), f.hp + maxHP(e, f) / 3);
  e.heroHP = Math.min(heroMaxHP(e), e.heroHP + heroMaxHP(e) / 3);
  return [{ kind: "repaired" }];
}

// MARK: Clock

export function tick(e, seconds) {
  if (isOver(e) || e.offer) return [];
  const events = [];
  let left = seconds;
  while (left > 0 && !isOver(e)) {
    const dt = Math.min(left, 0.05);
    left -= dt;
    events.push(...step(e, dt));
  }
  return events;
}

function step(e, dt) {
  const events = [];
  e.started = true;
  e.energy = Math.min(MAX_ENERGY, e.energy + energyRate(e) * dt);

  e.rolling = !e.zombies.some((z) => !KIND[z.kind].flies && z.x - KIND[z.kind].radius <= FORT_RIGHT + 0.5);
  const roll = e.rolling ? ROLL_SPEED * dt : 0;
  e.meters += roll;
  e.score = Math.floor(e.meters);

  e.spawnTimer -= dt;
  if (e.spawnTimer <= 0) {
    spawn(e);
    e.spawnTimer = Math.max(0.55, 2.4 - e.meters / 450) * (0.7 + rnext(e.rng) * 0.6);
  }
  if (e.meters >= e.nextBrute) {
    e.nextBrute += BRUTE_EVERY;
    add(e, "brute", W + 8, GROUND);
    events.push({ kind: "bruteComing" });
  }

  for (const z of e.zombies) {
    const k = KIND[z.kind];
    z.biteCooldown -= dt;
    if (k.flies) {
      const tx = HERO_X + k.radius + 3, ty = heroMidY(e);
      const dx = tx - z.x, dy = ty - z.y, d = Math.hypot(dx, dy);
      z.biting = d < 1.5;
      if (!z.biting) {
        const s = Math.min(d, (k.speed + (roll / dt) * 0.3) * dt);
        z.x += (dx / d) * s;
        z.y += (dy / d) * s;
      }
    } else if (z.kind === "spitter") {
      const front = FORT_RIGHT + SPIT_RANGE;
      z.x = Math.max(front, z.x - k.speed * dt - roll);
      z.biting = z.x <= front;
    } else {
      const front = FORT_RIGHT + k.radius;
      z.biting = z.x <= front + 0.5;
      if (!z.biting) z.x = Math.max(front, z.x - k.speed * dt - roll);
    }
    if (z.biting && z.biteCooldown <= 0) {
      z.biteCooldown = 1;
      if (z.kind === "spitter") {
        z.biteCooldown = 2.6;
        // At any storey, the Hero's included.
        const y = z.y - 3, aim = floorMidY(Math.floor(rnext(e.rng) * (e.floors.length + 1)));
        e.spits.push({ x: z.x - 2, y, vy: ((aim - y) / (SPIT_RANGE - 2)) * 40, damage: z.bite });
      }
      if (k.flies) e.heroHP -= z.bite;
      // The Hero stands one storey above the top Floor.
      for (let i = 0; i < k.reach; i++) {
        if (i < e.floors.length) e.floors[i].hp -= z.bite;
        else if (i === e.floors.length) e.heroHP -= z.bite;
      }
    }
  }

  for (const s of e.spits) {
    s.x -= 40 * dt;
    s.y += s.vy * dt;
    if (s.x > FORT_RIGHT) continue;
    // Whatever stands at that height now, or flies on past.
    const storey = Math.floor((GROUND - CART_H - s.y) / FLOOR_H);
    if (e.floors[storey]) e.floors[storey].hp -= s.damage;
    else if (storey === e.floors.length) e.heroHP -= s.damage;
    else continue;
    events.push({ kind: "splat", x: FORT_RIGHT, y: s.y });
  }
  e.spits = e.spits.filter((s) => s.x > FORT_RIGHT);

  for (let i = e.floors.length - 1; i >= 0; i--) {
    if (e.floors[i].hp <= 0) { e.floors.splice(i, 1); events.push({ kind: "floorLost", index: i }); }
  }
  if (isOver(e)) return events;

  e.floors.forEach((f, i) => {
    f.cooldown -= dt;
    f.sinceShot += dt;
    if (!f.weapon || f.cooldown > 0) return;
    const w = WEAPON[f.weapon], y = floorMidY(i), damage = w.damage * levelScale(f.level) * perk(e, "weapons", 0.08);
    if (f.weapon === "flamer") {
      const hit = e.zombies.filter((z) => z.x - FORT_RIGHT < w.range && Math.abs(z.y - y) < 14);
      if (!hit.length) return;
      for (const z of hit) z.hp -= damage;
    } else if (f.weapon === "coil") {
      // From the nearest, on to whatever is nearest to that.
      let from = { x: FORT_RIGHT + 3, y }, left = e.zombies.filter((z) => z.x - FORT_RIGHT < w.range);
      if (!left.length) return;
      f.zap = [[from.x, y]];
      while (f.zap.length <= ZAP_TARGETS && left.length) {
        const z = left.reduce((a, b) => (Math.hypot(b.x - from.x, b.y - from.y) < Math.hypot(a.x - from.x, a.y - from.y) ? b : a));
        z.hp -= damage;
        from = z;
        f.zap.push([z.x, z.y]);
        left = left.filter((q) => q !== z);
      }
    } else {
      const target = pickTarget(e, f.weapon, y);
      if (!target) return;
      fire(e, f.weapon, FORT_RIGHT, y, target, damage);
    }
    f.cooldown = w.cooldown / fireRate(f.level);
    f.sinceShot = 0;
  });
  e.heroCooldown -= dt;
  if (e.heroCooldown <= 0) {
    const target = nearest(e, heroMidY(e), 80, () => true);
    if (target) {
      fire(e, null, HERO_X + 3, heroMidY(e), target, 5 * levelScale(e.heroLevel) * perk(e, "hero", 0.12));
      e.heroCooldown = 0.6;
    }
  }

  const landed = [];
  for (const s of e.shots) {
    const z = e.zombies.find((q) => q.id === s.target);
    if (z) { s.tx = z.x; s.ty = z.y; }
    const dx = s.tx - s.x, dy = s.ty - s.y, d = Math.hypot(dx, dy), st = s.speed * dt;
    if (d <= st + 1) landed.push(s);
    else { s.x += (dx / d) * st; s.y += (dy / d) * st; }
  }
  e.shots = e.shots.filter((s) => !landed.includes(s));
  for (const s of landed) {
    if (s.splash > 0) {
      for (const z of e.zombies) {
        if (Math.hypot(z.x - s.tx, z.y - s.ty) > s.splash + KIND[z.kind].radius) continue;
        if (s.weapon === "cannon" && KIND[z.kind].flies) continue;
        z.hp -= s.damage;
      }
      events.push({ kind: "boom", x: s.tx, y: s.ty, radius: s.splash });
    } else {
      const z = e.zombies.find((q) => q.id === s.target);
      if (z) z.hp -= s.damage;
    }
  }
  events.push(...reap(e));
  return events;
}

function reap(e) {
  const events = [];
  for (const z of e.zombies) {
    if (z.hp > 0) continue;
    const pay = Math.round(KIND[z.kind].coins * perk(e, "salvage", 0.04));
    if (z.kind === "brute") e.brutesBeaten++;
    e.coins += pay;
    e.kills++;
    events.push({ kind: "killed", zombie: z.kind, x: z.x, y: z.y, coins: pay });
  }
  e.zombies = e.zombies.filter((z) => z.hp > 0);
  return events;
}

function spawn(e) {
  const r = rnext(e.rng);
  const kind = e.meters >= FLYERS_FROM && r < 0.25 ? "flyer" : e.meters >= SPITTERS_FROM && r < 0.37 ? "spitter" : e.meters >= 50 && r < 0.5 ? "runner" : "walker";
  const y = kind === "flyer" ? 25 + rnext(e.rng) * 45 : GROUND;
  add(e, kind, W + 4 + rnext(e.rng) * 6, y);
}

function add(e, kind, x, y) {
  const k = KIND[kind], t = toughness(e);
  const hp = k.hp * t;
  e.zombies.push({ id: e.nextID++, kind, x, y: k.flies ? y : GROUND - k.height / 2, hp, maxHP: hp, bite: k.bite * (1 + (t - 1) * 0.6), biteCooldown: 0.5, biting: false });
}

function nearest(e, y, range, ok) {
  let best = null, bestD = Infinity;
  for (const z of e.zombies) {
    if (z.x >= W + 2 || !ok(z)) continue;
    const d = Math.hypot(z.x - FORT_RIGHT, z.y - y);
    if (d <= range && d < bestD) { best = z; bestD = d; }
  }
  return best;
}

function pickTarget(e, weapon, y) {
  const r = WEAPON[weapon].range;
  if (weapon === "rocket") return nearest(e, y, r, (z) => KIND[z.kind].flies) ?? nearest(e, y, r, () => true);
  if (weapon === "cannon") return nearest(e, y, r, (z) => !KIND[z.kind].flies);
  return nearest(e, y, r, () => true);
}

function fire(e, weapon, x, y, z, damage) {
  const w = weapon ? WEAPON[weapon] : null;
  e.shots.push({ id: e.nextID++, weapon, x, y, target: z.id, tx: z.x, ty: z.y, damage, splash: w?.splash ?? 0, speed: w?.speed ?? 160 });
}
