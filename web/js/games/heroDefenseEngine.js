// Hero Defense engine, shared by Bow Rider and Ice Survive: a Hero roams a
// 160 x 240 field around a Base, fights waves, and funds Pads.
import { makeRng, rnext, rint, rfloat, rshuffle } from "../core/rng.js";

export const W = 160, H = 240, BX = W / 2, BY = H / 2, BASE_R = 11, HOME_R = 22, PAD_R = 5.5;
const MAX_LEVEL = 10, BASE_MAX_LEVEL = 6, PAD_REST = 0.75, RESPAWN = 5, WAVE_SPREAD = 10, TREE_WOOD = 5, TREE_REGROW = 45, HP_KNEE = 10;
export const ENEMY = {
  raider: { radius: 2.6, hp: 14, speed: 11, dps: 4, bounty: 4, drop: "gold" },
  runner: { radius: 2.1, hp: 8, speed: 20, dps: 3, bounty: 3, drop: "gold" },
  brute: { radius: 4.2, hp: 60, speed: 7.5, dps: 9, bounty: 14, drop: "gold" },
  warlord: { radius: 6.5, hp: 260, speed: 6.5, dps: 12, bounty: 80, drop: "gold" },
  wolf: { radius: 2.3, hp: 11, speed: 15, dps: 4, bounty: 2, drop: "meat" },
  bear: { radius: 4.0, hp: 55, speed: 8, dps: 9, bounty: 5, drop: "meat" },
  greatBear: { radius: 6.5, hp: 260, speed: 6.5, dps: 12, bounty: 15, drop: "meat" },
};
export const maxLevel = (u) => (u === "base" ? BASE_MAX_LEVEL : MAX_LEVEL);

function pad(upgrade, deg, ring, level = 0, unlockAt = 0) {
  const a = (deg * Math.PI) / 180;
  return { upgrade, x: BX + Math.cos(a) * ring, y: BY + Math.sin(a) * ring, level, paid: 0, unlockAt, hp: 0, cooldown: 0, rest: 0 };
}
function startingPads(v) {
  if (v === "bowRider") return [pad("archers", -90, 26, 1), pad("catapult", -18, 26), pad("frost", 54, 26), pad("walls", 126, 26, 1), pad("hero", 198, 26)];
  const pads = [pad("tower", -90, 24, 1), pad("base", 0, 24, 1), pad("hero", 90, 24), pad("repair", 180, 24)];
  for (let k = 0; k < 8; k++) pads.push(pad(k % 2 === 0 ? "barricade" : "post", -67.5 + k * 45, 40, 0, k < 4 ? 1 : k < 6 ? 2 : 3));
  return pads;
}
function plantTrees(rng) {
  const trees = [];
  for (let tries = 0; trees.length < 28 && tries < 2000; tries++) {
    const x = rfloat(rng, 8, W - 8), y = rfloat(rng, 8, H - 8);
    if (Math.hypot(x - BX, y - BY) <= 52 || !trees.every((t) => Math.hypot(t.x - x, t.y - y) > 11)) continue;
    trees.push({ x, y, wood: TREE_WOOD, regrowIn: 0 });
  }
  return trees;
}

export function create(variant, difficulty, seed) {
  const rng = makeRng(seed);
  const e = { variant, difficulty, rng, heroX: BX, heroY: BY + 30, heroFacing: -Math.PI / 2, heroHP: 0, respawnIn: 0, baseHP: 0,
    gold: 0, wood: 0, meat: 0, carriedWood: 0, carriedMeat: 0, pads: startingPads(variant), trees: [], enemies: [], pickups: [], projectiles: [],
    wave: 0, wavesSurvived: 0, kills: 0, repairs: 0, nextWaveIn: variant === "bowRider" ? 8 : 60, isOver: false, elapsed: 0, swingTimer: 0,
    incoming: [], moveX: 0, moveY: 0, heroCooldown: 0, archerCooldown: 0, catapultCooldown: 0, dayWanderer: 0, nextID: 0 };
  e.heroHP = heroMaxHP(e);
  e.baseHP = baseMaxHP(e);
  if (variant === "iceSurvive") { e.trees = plantTrees(rng); e.dayWanderer = 12; }
  return e;
}

export const hasStarted = (e) => e.elapsed > 0;
export const score = (e) => e.wavesSurvived;
export const isHeroUp = (e) => e.respawnIn <= 0;
export const isBetweenWaves = (e) => e.incoming.length === 0 && !e.enemies.some((x) => x.inWave);
export const isNight = (e) => e.variant === "iceSurvive" && !isBetweenWaves(e);
export const carried = (e) => e.carriedWood + e.carriedMeat;
export const level = (e, u) => e.pads.find((p) => p.upgrade === u)?.level ?? 0;
export const banked = (e, r) => e[r];
const heroLevel = (e) => level(e, "hero");
export const heroMaxHP = (e) => 60 + 18 * heroLevel(e);
const heroSpeed = (e) => (e.variant === "bowRider" ? 44 + 5 * heroLevel(e) : 34 + 4 * heroLevel(e));
export const heroRange = (e) => (e.variant === "bowRider" ? 40 + 2 * heroLevel(e) : 4.5);
const heroDamage = (e) => (e.variant === "bowRider" ? 6 : 9) * (1 + 0.35 * heroLevel(e));
const heroInterval = (e) => 0.55 * Math.pow(0.9, heroLevel(e));
const chopInterval = (e) => 0.55 * Math.pow(0.88, heroLevel(e));
export const stackSize = (e) => [10, 15, 20, 30, 40, 50][Math.min(5, Math.max(0, level(e, "base") - 1))];
export const baseMaxHP = (e) => 150 + 100 * level(e, "walls") + 100 * Math.max(0, level(e, "base") - 1);
export const barricadeMaxHP = (l) => 70 * l;

export function price(e, p) {
  if (p.level >= maxLevel(p.upgrade) || p.unlockAt > level(e, "base")) return null;
  const l = p.level;
  const grow = (s) => Math.round(s * Math.pow(1.65, Math.min(l, 5)) * Math.pow(1.45, Math.max(0, l - 5)));
  switch (p.upgrade) {
    case "archers": return { resource: "gold", amount: grow(20) };
    case "catapult": return { resource: "gold", amount: grow(35) };
    case "frost": return { resource: "gold", amount: grow(30) };
    case "walls": return { resource: "gold", amount: grow(25) };
    case "hero": return e.variant === "bowRider" ? { resource: "gold", amount: grow(25) } : { resource: "meat", amount: grow(6) };
    case "tower": return { resource: "wood", amount: grow(12) };
    case "base": return { resource: "wood", amount: Math.round(25 * Math.pow(1.8, l - 1)) };
    case "barricade": return { resource: "wood", amount: grow(8) };
    case "post": return { resource: "meat", amount: grow(5) };
    case "repair": return { resource: "meat", amount: 6 + 3 * e.repairs };
  }
  return null;
}

const diffStart = (e) => ({ easy: 0.75, medium: 1, hard: 1.2 }[e.difficulty]);
const diffGrowth = (e) => ({ easy: 0.8, medium: 1, hard: 1.3 }[e.difficulty]);
function hpScale(e, n = e.wave) {
  const g = diffGrowth(e), w = Math.max(1, n);
  const lin = e.variant === "bowRider" ? 0.13 : 0.2, comp = e.variant === "bowRider" ? 0.17 : 0.16;
  return diffStart(e) * (1 + lin * g * (Math.min(w, HP_KNEE) - 1)) * Math.pow(1 + comp * g, Math.max(0, w - HP_KNEE));
}
const dpsScale = (e, n = e.wave) => 1 + 0.08 * diffGrowth(e) * (Math.max(1, n) - 1);
const bounty = (kind, n) => Math.round(ENEMY[kind].bounty * (1 + 0.04 * (Math.max(1, n) - 1)));
const countScale = (e) => ({ easy: 0.8, medium: 1, hard: 1.15 }[e.difficulty]);
export const waveBonus = (n) => 5 + 2 * n;
function roster(e, n) {
  const count = (x) => Math.round(x * countScale(e));
  const k = [];
  const add = (kind, c) => { for (let i = 0; i < c; i++) k.push(kind); };
  if (e.variant === "bowRider") {
    add("raider", count(3 + 2 * n));
    if (n >= 3) add("runner", count(n));
    if (n >= 4) add("brute", count(Math.floor(n / 3)));
    if (n % 5 === 0) k.push("warlord");
  } else {
    add("wolf", count(4 + 2 * n));
    if (n >= 2) add("bear", count(n / 2));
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
  ev.push(...bank(e), ...fund(e, dt));
  moveEnemies(e, dt);
  ev.push(...attack(e, dt), ...heroFights(e, dt));
  towerShoots(e, dt);
  postsThrow(e, dt);
  ev.push(...moveProjectiles(e, dt), ...collect(e));
  for (const t of e.trees) if (t.wood === 0) { t.regrowIn -= dt; if (t.regrowIn <= 0) { t.wood = TREE_WOOD; t.regrowIn = 0; } }
  if (e.baseHP <= 0) { e.baseHP = 0; e.isOver = true; }
  return ev;
}
function runWaves(e, dt) {
  const ev = [];
  if (isBetweenWaves(e)) {
    if (e.wave > e.wavesSurvived) {
      e.wavesSurvived = e.wave;
      if (e.variant === "bowRider") e.gold += waveBonus(e.wave);
      e.nextWaveIn = e.variant === "bowRider" ? 10 : 45;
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
  e.dayWanderer = Math.max(4, { easy: 16, medium: 12, hard: 9 }[e.difficulty] - e.wave * 0.5);
  spawn(e, "wolf", false);
}
function spawn(e, kind, inWave) {
  const t = rnext(e.rng), side = rint(e.rng, 4);
  const [x, y] = side === 0 ? [t * W, -4] : side === 1 ? [W + 4, t * H] : side === 2 ? [t * W, H + 4] : [-4, t * H];
  const hp = ENEMY[kind].hp * hpScale(e);
  e.enemies.push({ id: ++e.nextID, kind, x, y, hp, maxHP: hp, chilled: 0, inWave });
}
function moveHero(e, dt) {
  if (e.respawnIn > 0) {
    e.respawnIn -= dt;
    if (e.respawnIn <= 0) { e.respawnIn = 0; e.heroX = BX; e.heroY = BY + BASE_R + 6; e.heroHP = heroMaxHP(e); }
    return;
  }
  if (e.moveX || e.moveY) {
    e.heroX = Math.min(W - 3, Math.max(3, e.heroX + e.moveX * heroSpeed(e) * dt));
    e.heroY = Math.min(H - 3, Math.max(3, e.heroY + e.moveY * heroSpeed(e) * dt));
    e.heroFacing = Math.atan2(e.moveY, e.moveX);
    const dx = e.heroX - BX, dy = e.heroY - BY, d = Math.hypot(dx, dy), wall = BASE_R + 2.5;
    if (d < wall) { if (d > 0.01) { e.heroX = BX + (dx / d) * wall; e.heroY = BY + (dy / d) * wall; } else e.heroY = BY + wall; }
  }
  if (Math.hypot(e.heroX - BX, e.heroY - BY) < HOME_R) e.heroHP = Math.min(heroMaxHP(e), e.heroHP + 6 * dt);
}
function bank(e) {
  if (e.variant !== "iceSurvive" || !isHeroUp(e) || carried(e) <= 0 || Math.hypot(e.heroX - BX, e.heroY - BY) >= HOME_R) return [];
  const ev = { kind: "banked", wood: e.carriedWood, meat: e.carriedMeat };
  e.wood += e.carriedWood; e.meat += e.carriedMeat; e.carriedWood = 0; e.carriedMeat = 0;
  return [ev];
}
export const needsRepair = (e) => e.baseHP < baseMaxHP(e) || e.pads.some((p) => p.upgrade === "barricade" && p.level > 0 && p.hp < barricadeMaxHP(p.level));
export const padUnderHero = (e) => (isHeroUp(e) ? e.pads.find((p) => Math.hypot(p.x - e.heroX, p.y - e.heroY) < PAD_R) : null);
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
  if (p.upgrade === "walls" || p.upgrade === "base") e.baseHP = baseMaxHP(e);
  else if (p.upgrade === "hero") e.heroHP = heroMaxHP(e);
  else if (p.upgrade === "barricade") p.hp = barricadeMaxHP(p.level);
  return [{ kind: "levelUp", upgrade: p.upgrade, level: p.level }];
}
export const frostRadius = (e) => Math.min(60, 26 + 6 * level(e, "frost"));
function frostSlow(e) { const l = level(e, "frost"); return Math.min(0.6 + 0.025 * Math.max(0, l - 6), 0.25 + 0.06 * l); }
function moveEnemies(e, dt) {
  const frost = level(e, "frost"), fr = frostRadius(e);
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
  const r = ENEMY[en.kind].radius;
  if (isHeroUp(e) && Math.hypot(e.heroX - en.x, e.heroY - en.y) < 14 + r) return { kind: "hero", x: e.heroX, y: e.heroY, reach: r + 2 };
  let best = null, bestD = Infinity;
  e.pads.forEach((p, i) => {
    if (p.upgrade !== "barricade" || p.level <= 0 || p.hp <= 0) return;
    const d = Math.hypot(p.x - en.x, p.y - en.y);
    if (d < 18 && d < bestD) { best = i; bestD = d; }
  });
  if (best != null) return { kind: "barricade", i: best, x: e.pads[best].x, y: e.pads[best].y, reach: r + 3 };
  return { kind: "base", x: BX, y: BY, reach: BASE_R + r };
}
function attack(e, dt) {
  const ev = [];
  let baseDamage = 0;
  for (const en of e.enemies) {
    const t = target(e, en);
    if (Math.hypot(t.x - en.x, t.y - en.y) > t.reach + 0.5) continue;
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
    ev.push({ kind: "heroDown" });
  }
  return ev;
}
function nearest(e, x, y, range) {
  let best = null, bestD = range;
  for (const en of e.enemies) {
    if (en.hp <= 0) continue;
    const d = Math.hypot(en.x - x, en.y - y) - (e.variant === "iceSurvive" ? ENEMY[en.kind].radius : 0);
    if (d < bestD) { bestD = d; best = en; }
  }
  return best;
}
function heroFights(e, dt) {
  e.heroCooldown = Math.max(0, e.heroCooldown - dt);
  if (!isHeroUp(e) || e.heroCooldown > 0) return [];
  const t = nearest(e, e.heroX, e.heroY, heroRange(e));
  if (e.variant === "bowRider") {
    if (!t) return [];
    e.heroCooldown = heroInterval(e);
    e.projectiles.push({ kind: "arrow", x: e.heroX, y: e.heroY, targetID: t.id, tx: t.x, ty: t.y, damage: heroDamage(e) });
    return [];
  }
  if (t) {
    e.heroCooldown = heroInterval(e); e.swingTimer = 0.2;
    e.heroFacing = Math.atan2(t.y - e.heroY, t.x - e.heroX);
    t.hp -= heroDamage(e);
    t.hitAt = Date.now();
    dropFallen(e);
    return [];
  }
  return chop(e);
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
  return [{ kind: "chopped", x: best.x, y: best.y }];
}
function towerShoots(e, dt) {
  const archers = level(e, "archers") + level(e, "tower");
  e.archerCooldown = Math.max(0, e.archerCooldown - dt);
  if (archers > 0 && e.archerCooldown <= 0) {
    const t = nearest(e, BX, BY, 48 + 4 * archers);
    if (t) {
      e.archerCooldown = 0.9 * Math.pow(0.88, archers - 1);
      e.projectiles.push({ kind: e.variant === "iceSurvive" ? "spear" : "towerArrow", x: BX, y: BY - 6, targetID: t.id, tx: t.x, ty: t.y, damage: 5 * (1 + 0.4 * (archers - 1)) });
    }
  }
  const cat = level(e, "catapult");
  e.catapultCooldown = Math.max(0, e.catapultCooldown - dt);
  if (cat > 0 && e.catapultCooldown <= 0) {
    const t = nearest(e, BX, BY, 75);
    if (t) {
      e.catapultCooldown = 3.2 * Math.pow(0.92, cat - 1);
      e.projectiles.push({ kind: "stone", x: BX, y: BY, targetID: null, tx: t.x, ty: t.y, sx: BX, sy: BY, damage: 16 * (1 + 0.45 * (cat - 1)) });
    }
  }
}
function postsThrow(e, dt) {
  for (const p of e.pads) {
    if (p.upgrade !== "post" || p.level <= 0) continue;
    p.cooldown = Math.max(0, p.cooldown - dt);
    if (p.cooldown > 0) continue;
    const t = nearest(e, p.x, p.y, 30 + 3 * p.level);
    if (!t) continue;
    p.cooldown = 1.1 * Math.pow(0.9, p.level - 1);
    e.projectiles.push({ kind: "spear", x: p.x, y: p.y, targetID: t.id, tx: t.x, ty: t.y, damage: 5 * (1 + 0.4 * (p.level - 1)) });
  }
}
function moveProjectiles(e, dt) {
  const ev = [], kept = [];
  for (const p of e.projectiles) {
    if (p.targetID != null) {
      const t = e.enemies.find((x) => x.id === p.targetID && x.hp > 0);
      if (!t) continue;
      p.tx = t.x; p.ty = t.y;
    }
    const speed = p.kind === "stone" ? 70 : 150;
    const dx = p.tx - p.x, dy = p.ty - p.y, d = Math.hypot(dx, dy), s = speed * dt;
    if (d > s) { p.x += (dx / d) * s; p.y += (dy / d) * s; kept.push(p); continue; }
    if (p.kind === "stone") {
      const splash = 9 + level(e, "catapult");
      for (const en of e.enemies) if (Math.hypot(en.x - p.tx, en.y - p.ty) < splash + ENEMY[en.kind].radius) { en.hp -= p.damage; en.hitAt = Date.now(); }
      ev.push({ kind: "splash", x: p.tx, y: p.ty, r: splash });
    } else {
      const t = e.enemies.find((x) => x.id === p.targetID);
      if (t) { t.hp -= p.damage; t.hitAt = Date.now(); }
    }
  }
  e.projectiles = kept;
  ev.push(...dropFallen(e));
  return ev;
}
function dropFallen(e) {
  const ev = [];
  for (const en of e.enemies) {
    if (en.hp > 0) continue;
    e.kills++;
    e.pickups.push({ id: ++e.nextID, x: en.x, y: en.y, value: bounty(en.kind, e.wave), resource: ENEMY[en.kind].drop });
    ev.push({ kind: "killed", enemy: en.kind, x: en.x, y: en.y });
  }
  e.enemies = e.enemies.filter((x) => x.hp > 0);
  return ev;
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
