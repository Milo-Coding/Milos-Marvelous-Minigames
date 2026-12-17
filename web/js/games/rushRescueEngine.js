// Rush Rescue engine: drive vehicles off a grid into Bays; a line of
// passengers boards parked vehicles of their color.
import { makeRng, rnext, rint, rpick } from "../core/rng.js";

export const HEARTS = 3;
export const STEP = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
const DIRS = ["up", "down", "left", "right"];
const CONFIG = {
  easy: { size: 6, bays: 5, colors: 3, vehicles: 10, mix: [0.8, 0.2, 0], slack: 2 },
  medium: { size: 7, bays: 5, colors: 4, vehicles: 13, mix: [0.45, 0.35, 0.2], slack: 1 },
  hard: { size: 8, bays: 4, colors: 5, vehicles: 16, mix: [0.3, 0.4, 0.3], slack: 0 },
};

export const cellsOf = (v) => [...Array(v.length)].map((_, k) => [v.row + k * STEP[v.direction][0], v.col + k * STEP[v.direction][1]]);
export const seats = (v) => v.length * 2;

function raw(difficulty, size, bays, vehicles, line) {
  return { difficulty, size, vehicles: vehicles.map((v) => ({ ...v })), bays: Array(bays).fill(null), line: [...line], rescued: 0, hearts: HEARTS, taps: 0, parkings: 0,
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
    if (boardSolvable(raw("easy", c.size, 1, [...placed, v], []))) placed.push(v);
  }
  return placed;
}
function escapeOrder(vehicles, size, rng) {
  const e = raw("easy", size, 1, vehicles, []);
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
    if (canPark && (!parked.length || rnext(rng) < 0.5)) { parked.push({ color: order[next].color, left: seats(order[next]) }); next++; continue; }
    const color = rpick(rng, parked).color;
    const i = parked.findIndex((p) => p.color === color);
    line.push(color);
    if (--parked[i].left === 0) parked.splice(i, 1);
  }
  return line;
}

export function create(difficulty, seed) {
  const c = CONFIG[difficulty], rng = makeRng(seed);
  for (;;) {
    const vehicles = generateBoard(c, rng);
    const order = escapeOrder(vehicles, c.size, rng);
    const line = makeLine(order, c.bays - c.slack, rng);
    const trial = raw(difficulty, c.size, c.bays, vehicles, line);
    if (plays(trial, order.map((v) => v.id))) return raw(difficulty, c.size, c.bays, vehicles, line);
  }
}

export const isWon = (e) => !e.line.length && !e.vehicles.length && e.bays.every((b) => b == null);
export function boardingBay(e) {
  if (!e.line.length) return null;
  let best = null;
  e.bays.forEach((b, i) => { if (b && b.vehicle.color === e.line[0] && (best == null || b.order < e.bays[best].order)) best = i; });
  return best;
}
export const isStuck = (e) => e.line.length > 0 && e.bays.every((b) => b != null) && boardingBay(e) == null;
export const isLost = (e) => !isWon(e) && (e.hearts <= 0 || isStuck(e));
export const isFinished = (e) => isWon(e) || isLost(e);
export const hasStarted = (e) => e.taps > 0;
const canBoard = (e) => e.hearts > 0 && boardingBay(e) != null;

function plays(e, order) {
  settle(e);
  for (const id of order) { if (tap(e, id).kind !== "escaped") return false; settle(e); }
  return isWon(e);
}
export function tap(e, id) {
  const v = e.vehicles.find((x) => x.id === id);
  if (isFinished(e) || !v) return { kind: "ignored" };
  e.taps++;
  const b = blocker(e, v);
  if (b) { e.hearts--; return { kind: "bumped", into: b.id }; }
  const bay = e.bays.findIndex((x) => x == null);
  if (bay < 0) return { kind: "noBay" };
  e.vehicles = e.vehicles.filter((x) => x.id !== id);
  e.parkings++;
  e.bays[bay] = { vehicle: v, aboard: 0, order: e.parkings };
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
function settle(e) { while (board(e)) {} }
export function restart(e) {
  e.vehicles = e.startVehicles.map((v) => ({ ...v }));
  e.line = [...e.startLine];
  e.bays = Array(e.bays.length).fill(null);
  e.rescued = 0; e.hearts = HEARTS; e.taps = 0; e.parkings = 0;
}
