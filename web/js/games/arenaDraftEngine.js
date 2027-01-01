// Arena Draft engine: draft cards into an army, then watch it fight the
// Rival's on a 100 x 160 arena. A climb past ten Rivals to the Champion, one
// Match each; losing one ends it.
import { makeRng, rnext, rpick, rshuffle } from "../core/rng.js";

export const W = 100, H = 160, RULES_VERSION = 2, ROUND_LIMIT = 45, STEP = 1 / 30, COUNTDOWN = 1.5, MAX_UPGRADE = 3;
export const KINDS = ["footman", "hound", "archer", "shieldbearer", "bomber", "rider", "healer", "giant"];
const S = (hp, damage, interval, reach, speed, radius, perCard) => ({ hp, damage, interval, reach, speed, radius, perCard });
export const STATS = {
  footman: S(70, 9, 1.0, 1, 10, 2.2, 4), hound: S(26, 6, 0.6, 0.8, 18, 1.7, 6), archer: S(28, 8, 1.3, 38, 9, 2.0, 3),
  shieldbearer: S(150, 6, 1.3, 1, 7, 2.7, 3), bomber: S(35, 50, 0, 1, 12, 2.0, 2), rider: S(80, 12, 0.9, 1, 20, 2.7, 2),
  healer: S(30, 9, 1.0, 24, 9, 2.0, 2), giant: S(480, 28, 1.7, 1.5, 6, 4.5, 1),
};
export const NAME = { footman: "Footmen", hound: "Hounds", archer: "Archers", shieldbearer: "Shieldbearers", bomber: "Bombers", rider: "Riders", healer: "Healers", giant: "Giant" };
const isFront = (k) => ["footman", "shieldbearer", "giant", "hound"].includes(k);
const isBack = (k) => k === "archer" || k === "healer";
const COUNTERS = {
  "hound>archer": 1, "hound>healer": 1, "archer>giant": 1, "archer>footman": 0.6, "archer>rider": 0.4, "shieldbearer>archer": 1, "shieldbearer>hound": 0.5,
  "bomber>hound": 1, "bomber>footman": 0.7, "bomber>archer": 0.5, "rider>archer": 1, "rider>healer": 1, "rider>bomber": 0.6,
  "giant>footman": 1, "giant>hound": 0.7, "giant>shieldbearer": 0.6, "footman>rider": 0.7, "footman>bomber": 0.6, "footman>hound": 0.4,
};
const counters = (a, b) => COUNTERS[`${a}>${b}`] ?? 0;

/** draft: loose takes any card, sensible keeps an army that works together, sharp also picks what beats yours. */
const R = (name, style, favorites, draft) => ({ name, style, favorites, draft });
export const RIVALS = [
  R("Pip", "First day on the job", ["footman"], "loose"),
  R("Bramble", "Lets the hounds out", ["hound"], "loose"),
  R("Sir Tumble", "Hides behind shields", ["shieldbearer", "footman"], "loose"),
  R("Fennel", "Makes it rain arrows", ["archer", "shieldbearer"], "sensible"),
  R("Old Marrow", "Patches everyone up", ["healer", "footman"], "sensible"),
  R("Sparks", "Short fuse", ["bomber", "hound"], "sensible"),
  R("Lady Canter", "Always charges first", ["rider"], "sensible"),
  R("Boulder", "Bigger is better", ["giant", "healer"], "sensible"),
  R("The Magpie", "Takes what beats you", [], "sharp"),
  R("Iron Wren", "Shields, arrows, no mistakes", ["shieldbearer", "archer", "giant"], "sharp"),
  R("Queen Aurel", "The Champion", [], "sharp"),
];
export const rivalOn = (match) => RIVALS[(match - 1) % RIVALS.length];
export const isChampion = (match) => match % RIVALS.length === 0;
/** Most Matches are best of three Rounds; the Champion takes three wins. */
export const heartsOn = (match) => (isChampion(match) ? 3 : 2);

// Cards: { t: "units", k, n } | { t: "tougher", k } | { t: "stronger", k }
export const isUpgrade = (c) => c.t !== "units";
const sameCard = (a, b) => a.t === b.t && a.k === b.k && a.n === b.n;
export function cardTitle(c) {
  if (c.t === "units") return `+${c.n} ${c.n === 1 && c.k === "giant" ? "Giant" : NAME[c.k]}`;
  return `${c.t === "tougher" ? "Tougher" : "Stronger"} ${NAME[c.k]}`;
}

const newArmy = () => ({ counts: {}, tough: {}, strong: {}, vigor: 1 });
export const count = (a, k) => a.counts[k] ?? 0;
function applyCard(a, c) {
  if (c.t === "units") a.counts[c.k] = count(a, c.k) + c.n;
  else if (c.t === "tougher") a.tough[c.k] = Math.min(MAX_UPGRADE, (a.tough[c.k] ?? 0) + 1);
  else a.strong[c.k] = Math.min(MAX_UPGRADE, (a.strong[c.k] ?? 0) + 1);
}
const maxHP = (a, k) => STATS[k].hp * (1 + 0.4 * (a.tough[k] ?? 0)) * a.vigor;
const power = (a, k) => 1 + 0.35 * (a.strong[k] ?? 0);
const cards = (a, k) => count(a, k) / STATS[k].perCard;
const totalCards = (a) => KINDS.reduce((s, k) => s + cards(a, k), 0);
export const armyTotal = (a) => KINDS.reduce((s, k) => s + count(a, k), 0);

export function create(seed = (Math.random() * 2 ** 32) >>> 0) {
  const e = { rulesVersion: RULES_VERSION, rng: makeRng(seed), score: 0, match: 1, round: 1, playerHearts: heartsOn(1), rivalHearts: heartsOn(1), training: newArmy(),
    player: newArmy(), rival: newArmy(), rivalPicks: [], offer: [], picksLeft: 0, picksThisRound: 0, phase: "drafting", battle: null, lastResult: null, clock: 0 };
  startDraft(e);
  return e;
}
export const isFinished = (e) => e.phase === "runOver";
export const restarted = () => create();
export const hasStarted = (e) => e.match > 1 || e.round > 1 || e.picksLeft < e.picksThisRound;
/** The Champion is beaten, and tougher versions of everyone come next. */
export const hasWonTheClimb = (e) => e.score >= RIVALS.length;
export const matchWon = (e) => e.phase === "roundOver" && e.rivalHearts === 0;
const picksFor = (round, lostLast) => (round === 1 ? 3 : 2) + (lostLast ? 1 : 0);
/** Each Rival's units are hardier than the last's. */
const rivalVigor = (e) => 0.34 * Math.pow(1.13, e.match - 1);

function startDraft(e, last = null) {
  e.phase = "drafting";
  e.battle = null;
  e.picksThisRound = picksFor(e.round, last === "lost");
  e.picksLeft = e.picksThisRound;
  e.rival.vigor = rivalVigor(e);
  const planned = JSON.parse(JSON.stringify(e.rival));
  e.rivalPicks = [];
  for (let i = 0; i < picksFor(e.round, last === "won"); i++) {
    const card = rivalChoice(e, makeOffer(e, planned, rivalOn(e.match).favorites), planned);
    applyCard(planned, card);
    e.rivalPicks.push(card);
  }
  e.offer = makeOffer(e, e.player);
}
/** A Rival's favorites come up more often. */
function makeOffer(e, army, favorites = []) {
  const out = [];
  while (out.length < 2) {
    const upgradable = KINDS.filter((k) => count(army, k) > 0 && ((army.tough[k] ?? 0) < MAX_UPGRADE || (army.strong[k] ?? 0) < MAX_UPGRADE));
    let card;
    if (upgradable.length && rnext(e.rng) < 0.25) {
      const k = rpick(e.rng, upgradable);
      if ((army.tough[k] ?? 0) >= MAX_UPGRADE) card = { t: "stronger", k };
      else if ((army.strong[k] ?? 0) >= MAX_UPGRADE) card = { t: "tougher", k };
      else card = { t: rnext(e.rng) < 0.5 ? "tougher" : "stronger", k };
    } else {
      const k = rpick(e.rng, favorites.length && rnext(e.rng) < 0.6 ? favorites : KINDS);
      card = { t: "units", k, n: STATS[k].perCard };
    }
    if (!out.some((c) => sameCard(c, card))) out.push(card);
  }
  return out;
}
function rivalChoice(e, offer, own) {
  const { draft } = rivalOn(e.match);
  return draft === "loose" ? rpick(e.rng, offer) : bestCard(offer, own, draft === "sharp" ? e.player : null);
}
export function bestCard(offer, own, enemy) {
  let best = offer[0], bv = -Infinity;
  for (const c of offer) { const v = value(c, own, enemy); if (v > bv) { bv = v; best = c; } }
  return best;
}
function value(c, own, enemy) {
  const k = c.k;
  let v;
  if (isUpgrade(c)) v = 0.4 * cards(own, k);
  else {
    v = 1;
    const total = Math.max(totalCards(own), 1);
    const front = KINDS.filter(isFront).reduce((s, x) => s + cards(own, x), 0) / total;
    if (isFront(k) && front < 0.45) v += 0.4;
    if (isBack(k) && front >= 0.45) v += 0.3;
    if (k === "healer" && cards(own, "healer") >= 2) v -= 0.6;
  }
  if (enemy && totalCards(enemy) > 0) {
    const counter = KINDS.reduce((s, x) => s + cards(enemy, x) * counters(k, x), 0) / totalCards(enemy);
    v += isUpgrade(c) ? counter * 0.4 * cards(own, k) : counter;
  }
  return v;
}

export function pick(e, i) {
  if (!["drafting", "training"].includes(e.phase) || !e.offer[i]) return false;
  if (e.phase === "training") { applyCard(e.training, e.offer[i]); startMatch(e); return true; }
  applyCard(e.player, e.offer[i]);
  e.picksLeft--;
  if (e.picksLeft > 0) e.offer = makeOffer(e, e.player);
  else {
    e.offer = [];
    for (const c of e.rivalPicks) applyCard(e.rival, c);
    e.rivalPicks = [];
    startBattle(e);
  }
  return true;
}
function startBattle(e) {
  const id = { n: 0 };
  e.battle = { fighters: [...formation(e.player, "player", id), ...formation(e.rival, "rival", id)], arrows: [], blasts: [], time: -COUNTDOWN, nextID: id.n, result: null };
  e.clock = 0;
  e.phase = "battle";
}
/** Moves on from a finished Round: the next Round's draft, or what to train before the next Rival when the Match was won. */
export function proceed(e) {
  if (e.phase !== "roundOver") return;
  const last = e.lastResult;
  e.lastResult = null;
  if (e.rivalHearts > 0) { e.round++; startDraft(e, last); return; }
  e.match++;
  e.battle = null;
  e.player = copy(e.training);
  e.rival = newArmy();
  e.offer = trainingOffer(e);
  if (e.offer.length) e.phase = "training"; else startMatch(e);
}
const copy = (x) => JSON.parse(JSON.stringify(x));
/** Three upgrades for different kinds, out of those with room to grow. */
function trainingOffer(e) {
  const full = (k, t) => (e.training[t][k] ?? 0) >= MAX_UPGRADE;
  return rshuffle(e.rng, KINDS.filter((k) => !full(k, "tough") || !full(k, "strong"))).slice(0, 3)
    .map((k) => ({ t: full(k, "tough") ? "stronger" : full(k, "strong") || rnext(e.rng) < 0.5 ? "tougher" : "stronger", k }));
}
function startMatch(e) {
  e.round = 1;
  e.playerHearts = e.rivalHearts = heartsOn(e.match);
  e.player = copy(e.training);
  e.rival = newArmy();
  startDraft(e);
}

export function formation(army, side, id = { n: 0 }) {
  const out = [];
  const add = (k, x, y) => {
    const yy = side === "player" ? y : H - y, hp = maxHP(army, k);
    out.push({ id: id.n++, kind: k, side, x, y: Math.min(Math.max(yy, 3), H - 3), hp, maxHP: hp, power: power(army, k), cooldown: 0 });
  };
  let y = 116;
  for (const k of ["giant", "shieldbearer", "footman", "hound", "archer", "healer"]) {
    if (!count(army, k)) continue;
    const gap = STATS[k].radius * 2 + 1.4, perRow = Math.floor(72 / gap) + 1;
    let left = count(army, k);
    while (left > 0) {
      const n = Math.min(left, perRow), row = (n - 1) * gap;
      for (let i = 0; i < n; i++) add(k, 50 - row / 2 + i * gap, y);
      left -= n; y += gap;
    }
  }
  let wing = 0;
  for (const k of ["rider", "bomber"]) for (let i = 0; i < count(army, k); i++) { add(k, wing % 2 === 0 ? 7 : 93, 116 + Math.floor(wing / 2) * 6); wing++; }
  return out;
}

export function tick(e, seconds) {
  if (e.phase !== "battle" || !e.battle) return;
  e.clock += seconds;
  while (e.clock >= STEP && e.phase === "battle") { e.clock -= STEP; stepBattle(e); }
}
const alive = (b, side) => b.fighters.filter((f) => f.side === side).length;
const health = (b, side) => b.fighters.filter((f) => f.side === side).reduce((s, f) => s + f.hp, 0);
function stepBattle(e) {
  const b = e.battle;
  b.time += STEP;
  for (const x of b.blasts) x.age += STEP;
  b.blasts = b.blasts.filter((x) => x.age <= 0.45);
  if (b.time > 0) { act(b); fly(b); spread(b); b.fighters = b.fighters.filter((f) => f.hp > 0); }
  const p = alive(b, "player"), r = alive(b, "rival");
  if (p === 0 || r === 0 || b.time >= ROUND_LIMIT) {
    let result;
    if (p === 0 && r === 0) result = "draw";
    else if (p === 0) result = "lost";
    else if (r === 0) result = "won";
    else { const ph = health(b, "player"), rh = health(b, "rival"); result = ph > rh ? "won" : ph < rh ? "lost" : "draw"; }
    b.result = result;
    e.lastResult = result;
    if (result === "won") e.rivalHearts--;
    else if (result === "lost") e.playerHearts--;
    if (e.playerHearts === 0) e.phase = "runOver";
    else { if (e.rivalHearts === 0) e.score++; e.phase = "roundOver"; }
  }
}
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
function moveToward(f, t, step) { const dx = t.x - f.x, dy = t.y - f.y, d = Math.hypot(dx, dy); if (d <= 0.001) return; const m = Math.min(step, d); f.x += (dx / d) * m; f.y += (dy / d) * m; }
function moveFrom(f, t, step) { const dx = f.x - t.x, dy = f.y - t.y, d = Math.hypot(dx, dy); if (d <= 0.001) { f.y += t.side === "player" ? -step : step; return; } f.x += (dx / d) * step; f.y += (dy / d) * step; }

function act(b) {
  const F = b.fighters;
  for (let i = 0; i < F.length; i++) {
    if (F[i].hp <= 0) continue;
    const me = { ...F[i] }, s = STATS[me.kind];
    F[i].cooldown -= STEP;
    const foes = F.filter((f) => f.side !== me.side && f.hp > 0);
    if (!foes.length) continue;
    const nearest = (among) => among.reduce((best, f) => (!best || dist(me, f) < dist(me, best) ? f : best), null);
    let t = nearest(foes);
    if (me.kind === "rider") { const soft = nearest(foes.filter((f) => ["archer", "healer", "bomber"].includes(f.kind))); if (soft) t = soft; }
    const target = { ...t };
    const d = dist(me, target);
    if (me.kind === "healer") {
      if (F.some((f) => f.side === me.side && f.kind !== "healer" && f.hp > 0)) {
        if (d < 20) moveFrom(F[i], target, s.speed * STEP);
        else if (d > 28) moveToward(F[i], target, s.speed * STEP);
        if (F[i].cooldown <= 0) {
          let hurt = null;
          for (const f of F) if (f.side === me.side && f.hp > 0 && f.hp < f.maxHP && dist(me, f) <= s.reach && (!hurt || f.maxHP - f.hp > hurt.maxHP - hurt.hp)) hurt = f;
          if (hurt) { hurt.hp = Math.min(hurt.maxHP, hurt.hp + s.damage * me.power); hurt.healedAt = b.time; F[i].cooldown = s.interval; }
        }
        continue;
      }
      if (d > s.radius + STATS[target.kind].radius + 1) moveToward(F[i], target, s.speed * STEP);
      else if (F[i].cooldown <= 0) { t.hp -= 3; F[i].cooldown = s.interval; }
      continue;
    }
    const reach = s.reach + s.radius + STATS[target.kind].radius;
    if (d > reach) { moveToward(F[i], target, s.speed * STEP); continue; }
    if (F[i].cooldown > 0) continue;
    F[i].cooldown = s.interval;
    F[i].swingAt = b.time;
    const damage = s.damage * me.power;
    if (me.kind === "archer") b.arrows.push({ x: me.x, y: me.y, dx: 0, dy: 0, target: target.id, damage, side: me.side });
    else if (me.kind === "bomber") {
      const radius = 9;
      for (const f of F) if (f.side !== me.side && dist(me, f) <= radius) { f.hp -= damage; f.hitAt = b.time; }
      F[i].hp = 0;
      b.blasts.push({ x: me.x, y: me.y, radius, age: 0, big: true });
    } else if (me.kind === "giant") {
      t.hp -= damage; t.hitAt = b.time;
      for (const f of F) if (f !== t && f.side !== me.side && dist(target, f) <= 6) { f.hp -= damage * 0.5; f.hitAt = b.time; moveFrom(f, me, 5); }
      moveFrom(t, me, 5);
      b.blasts.push({ x: target.x, y: target.y, radius: 6, age: 0 });
    } else { t.hp -= damage; t.hitAt = b.time; }
  }
}
function fly(b) {
  const speed = 70 * STEP, keep = [];
  for (const a of b.arrows) {
    const t = b.fighters.find((f) => f.id === a.target && f.hp > 0);
    if (!t) continue;
    const dx = t.x - a.x, dy = t.y - a.y, d = Math.hypot(dx, dy);
    if (d <= speed + 1) { t.hp -= t.kind === "shieldbearer" ? a.damage * 0.3 : a.damage; t.hitAt = b.time; continue; }
    a.dx = dx / d; a.dy = dy / d; a.x += a.dx * speed; a.y += a.dy * speed;
    keep.push(a);
  }
  b.arrows = keep;
}
function spread(b) {
  const F = b.fighters, n = F.length;
  for (let i = 0; i < n; i++) {
    if (F[i].hp <= 0) continue;
    for (let j = i + 1; j < n; j++) {
      if (F[j].hp <= 0) continue;
      const ri = STATS[F[i].kind].radius, rj = STATS[F[j].kind].radius;
      let dx = F[j].x - F[i].x, dy = F[j].y - F[i].y;
      const d = Math.hypot(dx, dy), overlap = ri + rj - d;
      if (overlap <= 0) continue;
      if (d < 0.001) { const a = (F[i].id * 37 + F[j].id) * 0.7; dx = Math.cos(a); dy = Math.sin(a); } else { dx /= d; dy /= d; }
      const wi = (rj * rj) / (ri * ri + rj * rj), push = Math.min(overlap, 2) * 0.5;
      F[i].x -= dx * push * wi * 2; F[i].y -= dy * push * wi * 2;
      F[j].x += dx * push * (1 - wi) * 2; F[j].y += dy * push * (1 - wi) * 2;
    }
  }
  for (const f of F) { const r = STATS[f.kind].radius; f.x = Math.min(Math.max(f.x, r), W - r); f.y = Math.min(Math.max(f.y, r), H - r); }
}
