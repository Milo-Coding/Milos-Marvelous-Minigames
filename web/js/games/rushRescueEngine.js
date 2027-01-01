// Rush Rescue engine: drive vehicles off a grid into Bays; a line of
// passengers boards parked vehicles of their color.
import { makeRng, rnext, rint, rpick } from "../core/rng.js";
import { levelDifficulty, levelSeed, ramp, isChallenge } from "../core/levels.js";

export const STEP = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
const DIRS = ["up", "down", "left", "right"];
export const canLose = true;

/** What a level's board is made of. The same numbers as RushRescueEngine.Config. */
export function config(level) {
  const d = levelDifficulty(level), challenge = isChallenge(level), size = ramp(level, 5, 9);
  // Cars only at first; vans come next, then buses.
  const bus = d < 0.2 ? 0 : 0.35 * d, van = level < 4 ? 0 : 0.2 + 0.2 * d;
  return {
    size, bays: (level <= 20 ? 5 : 4) - (challenge ? 1 : 0), colors: ramp(level, 3, 6),
    vehicles: Math.round(size * size * 0.25), mix: [1 - van - bus, van, bus],
    // How many Bays the generator's own play leaves free.
    slack: challenge ? 0 : d < 0.2 ? 2 : 1,
  };
}

export const cellsOf = (v) => [...Array(v.length)].map((_, k) => [v.row + k * STEP[v.direction][0], v.col + k * STEP[v.direction][1]]);
export const seats = (v) => v.length * 2;

export function raw(level, size, bays, vehicles, line) {
  return { level, size, vehicles: vehicles.map((v) => ({ ...v })), bays: Array(bays).fill(null), line: [...line], rescued: 0, taps: 0, parkings: 0, timesFull: 0,
    totalVehicles: vehicles.length, totalPassengers: line.length, startVehicles: vehicles.map((v) => ({ ...v })), startLine: [...line] };
}

export function blocker(e, v) {
  const occ = new Map();
  for (const o of e.vehicles) if (o.id !== v.id) for (const [r, c] of cellsOf(o)) occ.set(r * e.size + c, o);
  let [r, c] = cellsOf(v)[v.length - 1];
  const [dr, dc] = STEP[v.direction];
  for (;;) {
    r += dr; c += dc;
    if (r < 0 || r >= e.size || c < 0 || c >= e.size) return null;
    const o = occ.get(r * e.size + c);
    if (o) return o;
  }
}
function boardSolvable(e) {
  const t = { ...e, vehicles: [...e.vehicles] };
  while (t.vehicles.length) {
    const free = t.vehicles.find((v) => !blocker(t, v));
    if (!free) return false;
    t.vehicles = t.vehicles.filter((v) => v.id !== free.id);
  }
  return true;
}
function generateBoard(c, rng) {
  const placed = [];
  for (let attempts = 0; placed.length < c.vehicles && attempts < c.vehicles * 300; attempts++) {
    const roll = rnext(rng);
    const length = roll < c.mix[0] ? 2 : roll < c.mix[0] + c.mix[1] ? 3 : 4;
    const color = placed.length < c.colors ? placed.length : rint(rng, c.colors);
    const v = { id: placed.length, row: rint(rng, c.size), col: rint(rng, c.size), length, direction: rpick(rng, DIRS), color };
    const cells = cellsOf(v);
    if (!cells.every(([r, cc]) => r >= 0 && r < c.size && cc >= 0 && cc < c.size)) continue;
    const taken = new Set(placed.flatMap((p) => cellsOf(p).map(([r, cc]) => r * c.size + cc)));
    if (cells.some(([r, cc]) => taken.has(r * c.size + cc))) continue;
    if (boardSolvable(raw(1, c.size, 1, [...placed, v], []))) placed.push(v);
  }
  return placed;
}
function escapeOrder(vehicles, size, rng) {
  const e = raw(1, size, 1, vehicles, []);
  const order = [];
  for (;;) {
    const free = e.vehicles.filter((v) => !blocker(e, v));
    if (!free.length) break;
    const f = rpick(rng, free);
    order.push(f);
    e.vehicles = e.vehicles.filter((v) => v.id !== f.id);
  }
  return order;
}
function makeLine(order, maxParked, rng) {
  const parked = [], line = [];
  let next = 0;
  while (next < order.length || parked.length) {
    const canPark = next < order.length && parked.length < Math.max(maxParked, 1);
    if (canPark && (!parked.length || rint(rng, 3) > 0)) { parked.push({ color: order[next].color, left: seats(order[next]) }); next++; continue; }
    const color = rpick(rng, parked).color;
    const i = parked.findIndex((p) => p.color === color);
    line.push(color);
    if (--parked[i].left === 0) parked.splice(i, 1);
  }
  return line;
}

export function create(level) {
  const c = config(level), rng = makeRng(levelSeed(level, "rushRescue"));
  // Deal a handful, rank them by how simple players fare, and take the one as
  // far down the list as the level is hard.
  const deals = [];
  while (deals.length < 16) {
    const vehicles = generateBoard(c, rng);
    const order = escapeOrder(vehicles, c.size, rng);
    const game = raw(level, c.size, c.bays, vehicles, makeLine(order, c.bays - c.slack, rng));
    if (plays(copy(game), order.map((v) => v.id))) deals.push([trickiness(game, rng), game]);
  }
  deals.sort((a, b) => a[0] - b[0]);
  return deals[Math.floor(levelDifficulty(level) * (deals.length - 1))][1];
}
export const restarted = (e) => raw(e.level, e.size, e.bays.length, e.startVehicles, e.startLine);
const copy = (e) => ({ ...e, vehicles: [...e.vehicles], bays: e.bays.map((b) => b && { ...b }), line: [...e.line] });

/**
 * How badly simple play goes, 0 (can't go wrong) and up. One player always
 * taps the free Vehicle the line needs soonest; ten tap any free one.
 */
function trickiness(game, rng) {
  const play = (pick) => {
    const e = copy(game);
    settle(e);
    while (!isFinished(e) && e.bays.includes(null)) {
      const free = e.vehicles.filter((v) => !blocker(e, v));
      if (!free.length) break;
      tap(e, pick(free, e).id);
      settle(e);
    }
    return e;
  };
  const need = (e, v) => { const i = e.line.indexOf(v.color); return i < 0 ? 999 : i; };
  const matcher = play((free, e) => free.reduce((a, b) => (need(e, b) < need(e, a) ? b : a)));
  let wins = 0;
  for (let i = 0; i < 10; i++) if (isWon(play((free) => rpick(rng, free)))) wins++;
  return (isWon(matcher) ? Math.min(matcher.timesFull, 4) : 5) + (10 - wins) / 10;
}

export const isWon = (e) => !e.line.length && !e.vehicles.length && e.bays.every((b) => b == null);
export function boardingBay(e) {
  if (!e.line.length) return null;
  let best = null;
  e.bays.forEach((b, i) => { if (b && b.vehicle.color === e.line[0] && (best == null || b.order < e.bays[best].order)) best = i; });
  return best;
}
export const isStuck = (e) => e.line.length > 0 && e.bays.every((b) => b != null) && boardingBay(e) == null;
export const isLost = (e) => !isWon(e) && isStuck(e);
export const isFinished = (e) => isWon(e) || isLost(e);
/** 3 if the Bays never filled up, 2 if they did once or twice. Clearing a Challenge earns all 3. */
export const starsOf = (e) => (isChallenge(e.level) || !e.timesFull ? 3 : e.timesFull <= 2 ? 2 : 1);
export const hasStarted = (e) => e.taps > 0;
const canBoard = (e) => boardingBay(e) != null;

/** Whether tapping in this order wins without a wiggle or a Bump. */
export function plays(e, order) {
  settle(e);
  for (const id of order) { if (tap(e, id).kind !== "escaped") return false; settle(e); }
  return isWon(e);
}
export function tap(e, id) {
  const v = e.vehicles.find((x) => x.id === id);
  if (isFinished(e) || !v) return { kind: "ignored" };
  e.taps++;
  const b = blocker(e, v);
  if (b) return { kind: "bumped", into: b.id };
  const bay = e.bays.findIndex((x) => x == null);
  if (bay < 0) return { kind: "noBay" };
  e.vehicles = e.vehicles.filter((x) => x.id !== id);
  e.parkings++;
  e.bays[bay] = { vehicle: v, aboard: 0, order: e.parkings };
  // Full only counts once everyone who can board has.
  const later = copy(e);
  settle(later);
  if (!later.bays.includes(null)) e.timesFull++;
  return { kind: "escaped", bay };
}
export function board(e) {
  if (!canBoard(e)) return null;
  const bay = boardingBay(e), p = e.bays[bay];
  const color = e.line.shift();
  e.rescued++;
  p.aboard++;
  const departed = p.aboard >= seats(p.vehicle);
  if (departed) e.bays[bay] = null;
  return { bay, color, departed, vehicle: p.vehicle };
}
export function settle(e) { while (board(e)) {} }
