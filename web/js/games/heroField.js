// Draws the field of Bow Rider and Ice Survive: the ground, the Base, Pads,
// Trees, enemies and the Hero (a port of the iOS FieldPainter). Everything is
// drawn in field units; `px` is one pixel in those units.
import { rgb } from "./fx.js";
import { roundRect } from "../core/ui.js";
import * as P from "./sprites.js";
import * as E from "./heroDefenseEngine.js";

const TAU = Math.PI * 2;
const ICON = { archers: "🏹", camp: "🏹", catapult: "🪨", frost: "❄️", ballista: "🎯", walls: "🛡️", hero: "🐎", land: "🗺️", mine: "⛏️", tower: "🔱", sawmill: "🪵", hut: "🍖", shelter: "🛖", repair: "🔨", barricade: "🧱" };
export const NAME = { archers: "Archers", camp: "Archer Camp", catapult: "Catapult", frost: "Frost", ballista: "Ballista", walls: "Walls", hero: "Hero", land: "Clear", mine: "Gold Mine", tower: "Watchtower",
  sawmill: "Sawmill", hut: "Hunter's Hut", shelter: "Shelter", repair: "Repair", barricade: "Wall" };
/** Things that stand on their Plot once built. */
const BUILDINGS = new Set(["catapult", "frost", "ballista", "mine", "camp", "tower", "sawmill", "hut", "shelter", "barricade"]);
const ENEMY = {
  raider: [0.8, 0.25, 0.22], runner: [0.95, 0.55, 0.2], brute: [0.5, 0.2, 0.22], bowman: [0.35, 0.42, 0.25], warlord: [0.4, 0.16, 0.52],
  wolf: [0.55, 0.57, 0.62], bear: [0.45, 0.3, 0.19], greatBear: [0.92, 0.93, 0.96],
};
const WOOD = [0.6, 0.4, 0.22], BARK = [0.36, 0.22, 0.11], MEAT = [0.8, 0.28, 0.22], ORANGE = [1, 0.58, 0], YELLOW = [1, 0.84, 0.04], CYAN = [0.35, 0.78, 0.98], GREEN = [0.2, 0.78, 0.35];

const FOG = [0.8, 0.85, 0.9], FOREST = [0.16, 0.29, 0.16], STEEL = [0.7, 0.73, 0.78], GILT = [0.95, 0.76, 0.25];
const LAND = { home: [0.43, 0.67, 0.33], north: [0.33, 0.55, 0.36], east: [0.72, 0.62, 0.45], south: [0.55, 0.74, 0.36], west: [0.5, 0.56, 0.42] };
const COATS = [[0.75, 0.3, 0.3], [0.35, 0.5, 0.3], [0.8, 0.6, 0.25], [0.45, 0.35, 0.6]];

const scatter = (n) => Array.from({ length: n }, () => [Math.random(), Math.random(), Math.random()]);
/** Fixed spots over the whole field: grass tufts or snow ridges, soft patches, flowers and pebbles, and scenery. */
const TUFTS = scatter(1100), PATCHES = scatter(160), SPECKS = scatter(560), PROPS = scatter(420);
const SNOW = Array.from({ length: 60 }, () => [Math.random(), Math.random()]);

export function fieldPainter({ ice, tint: tintText, fx }) {
  const tint = P.toColor(tintText);
  let g, e, cam, s, px, time, dt, BX, BY;

  const visible = (x, y, m = 6) => x > cam.ox - m && x < cam.ox + cam.vw + m && y > cam.oy - m && y < cam.oy + cam.vh + m;
  /** True about `n` times a second. */
  const sometimes = (n) => Math.random() < n * dt;
  /** Draws in pixels at a spot on the field, so text and thin outlines stay crisp. */
  function inPixels(x, y, draw) { g.save(); g.translate(x, y); g.scale(px, px); draw(); g.restore(); }
  function text(t, x, y, size, weight, color, shadow) {
    inPixels(x, y, () => {
      g.font = `${weight} ${size * s}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
      if (shadow) { g.fillStyle = "rgba(0,0,0,.45)"; g.fillText(t, 1, 1); }
      g.fillStyle = color; g.fillText(t, 0, 0);
    });
  }
  const bar = (x, y, width, fraction, color) => inPixels(x, y, () => P.lifeBar(g, (-width / 2) * s, -0.6 * s, width * s, 1.2 * s, fraction, color));

  // MARK: Effects bookkeeping

  function watch() {
    fx.track("enemies", e.enemies, { onGone: (en) => {
      const r = E.ENEMY[en.kind].radius;
      fx.puff(en.x, en.y - r * 0.8, r * 0.6, P.css(ENEMY[en.kind]));
      if (r > 5) fx.shake(1.5, 0.35);
    } });
    fx.track("pickups", e.pickups, { onGone: (p) => {
      const c = p.resource === "meat" ? rgb(0.85, 0.3, 0.25) : rgb(1, 0.85, 0.25);
      fx.burst(p.x, p.y, c, { count: 6, speed: [6, 14], size: [0.25, 0.45], life: [0.25, 0.45], look: "spark", drag: 4 });
      fx.ring(p.x, p.y, 2.5, c, 0.3);
    } });
    fx.track("trees", e.trees.map((t, id) => ({ id, x: t.x, y: t.y, hp: t.wood })), { onHit: (t) => {
      fx.burst(t.x, t.y - 2, rgb(0.62, 0.42, 0.24), { count: 6, speed: [8, 16], size: [0.25, 0.45], life: [0.4, 0.6], look: "chunk", gravity: 40, drag: 1.5, upward: 8 });
      fx.burst(t.x, t.y - 5, "#fff", { count: 5, speed: [2, 6], size: [0.3, 0.6], life: [0.5, 0.9], gravity: 8, drag: 1 });
    } });
    fx.track("base", [{ id: 0, x: BX, y: BY, hp: e.baseHP }]);
    fx.track("hero", E.isHeroUp(e) ? [{ id: 0, x: e.heroX, y: e.heroY, hp: e.heroHP }] : [], { onGone: (t) => { fx.puff(t.x, t.y - 2, 2, tintText); fx.shake(2, 0.4); } });
    fx.track("walls", e.pads.map((p, id) => ({ id, x: p.x, y: p.y, hp: p.hp, up: p.upgrade === "barricade" && p.level > 0 })).filter((p) => p.up), { onHit: (t) => {
      fx.burst(t.x, t.y - 1, P.css(WOOD), { count: 3, speed: [6, 12], size: [0.25, 0.4], life: [0.3, 0.5], look: "chunk", gravity: 40, upward: 6 });
    }, onGone: () => {} });
  }

  // MARK: Ground

  const spots = (list, m = 6) => list.map(([x, y, k]) => [x * E.width(e), y * E.height(e), k]).filter(([x, y]) => visible(x, y, m));
  const inside = ([x1, y1, x2, y2], x, y) => x >= x1 && x <= x2 && y >= y1 && y <= y2;
  /** The Land a spot lies in, or undefined at home and in the corners. */
  const sideOf = (x, y) => (ice ? undefined : E.SIDES.find((side) => inside(E.area(e, side), x, y)));
  const isCorner = (x, y) => !ice && !inside(E.home(e), x, y) && !sideOf(x, y);
  const box = ([x1, y1, x2, y2], grow = 0) => { g.beginPath(); g.rect(x1 - grow, y1 - grow, x2 - x1 + grow * 2, y2 - y1 + grow * 2); };

  let still = null;
  /** The ground that doesn't move, drawn once onto a picture a bit larger than the screen, and again when the Hero nears its edge. */
  function stillGround() {
    const margin = 20, sharp = g.getTransform().a, key = [E.SIDES.filter((side) => E.isOpen(e, side)), ice ? E.warmth(e) : E.homeRadius(e), sharp, cam.vw, cam.vh].join();
    if (!still || still.key !== key || cam.ox < still.ox || cam.oy < still.oy || cam.ox + cam.vw > still.ox + still.vw || cam.oy + cam.vh > still.oy + still.vh) {
      const canvas = still?.canvas ?? document.createElement("canvas"), screen = g, camera = cam;
      cam = { ox: cam.ox - margin, oy: cam.oy - margin, vw: cam.vw + margin * 2, vh: cam.vh + margin * 2 };
      canvas.width = Math.ceil(cam.vw * sharp); canvas.height = Math.ceil(cam.vh * sharp);
      g = canvas.getContext("2d");
      g.scale(sharp, sharp); g.translate(-cam.ox, -cam.oy);
      paintStill();
      still = { ...cam, key, canvas, sharp };
      g = screen; cam = camera;
    }
    g.drawImage(still.canvas, still.ox, still.oy, still.canvas.width / still.sharp, still.canvas.height / still.sharp);
  }
  function paintStill() {
    const { ox, oy, vw, vh } = cam, W = E.width(e), H = E.height(e);
    g.beginPath(); g.rect(ox - 5, oy - 5, vw + 10, vh + 10); P.fill(g, ice ? [0.36, 0.46, 0.56] : FOREST);
    if (ice) { box([0, 0, W, H]); P.fill(g, [0.92, 0.95, 0.99]); }
    else {
      for (const side of E.SIDES) { box(E.area(e, side)); P.fill(g, E.isOpen(e, side) ? LAND[side] : LAND.home); }
      box(E.home(e), 0.3); P.fill(g, LAND.home);
      borders(); roads();
    }
    for (const [x, y, n] of spots(PATCHES, 18)) {
      if (isCorner(x, y)) continue;
      const land = LAND[sideOf(x, y) ?? "home"], c = ice ? (n > 0.5 ? [0.78, 0.86, 0.96] : P.WHITE) : n > 0.5 ? P.darker(land, 0.14) : P.lighter(land, 0.14), r = 8 + n * 10;
      g.save(); g.translate(x, y); g.scale(1, 0.7); P.oval(g, 0, 0, r, r); P.fillRadial(g, 0, 0, r, [[c, 0.55], [c, 0]]); g.restore();
    }
    for (const [x, y, n] of spots(SPECKS)) {
      if (ice) {
        if (n < 0.6) { P.oval(g, x, y, 0.22, 0.22); P.fill(g, P.WHITE); } else P.ball(g, x, y, 0.7, 0.45, [0.55, 0.6, 0.68]);
      } else if (n < 0.35) P.ball(g, x, y, 0.55, 0.38, [0.62, 0.6, 0.56]);
      else { P.star(g, x, y, 0.45, 0.2, 5); P.fill(g, n < 0.6 ? P.WHITE : n < 0.8 ? [1, 0.85, 0.3] : [0.95, 0.55, 0.75]); }
    }
    if (ice) {
      // The thawed circle round the Furnace.
      const w = E.warmth(e), thaw = [0.66, 0.6, 0.5];
      P.oval(g, BX, BY, w, w); P.fillRadial(g, BX, BY, w, [[thaw, 0.75], [thaw, 0.65], [thaw, 0.6], [thaw, 0.55], [thaw, 0.25]]);
    } else {
      const r = E.homeRadius(e), yard = [0.72, 0.6, 0.4];
      P.oval(g, BX, BY, r, r); P.fillRadial(g, BX, BY, r, [[yard, 0.75], [yard, 0.7], [yard, 0.65], [yard, 0]]);
    }
  }
  function ground() {
    stillGround();
    if (ice) {
      const w = E.warmth(e);
      P.oval(g, BX, BY, w, w); P.stroke(g, ORANGE, 1.4, 0.35 + 0.1 * Math.sin(time * 3)); g.setLineDash([2.4, 1.8]); P.stroke(g, ORANGE, 0.5, 0.85); g.setLineDash([]);
    } else if (E.isOpen(e, "south")) river();
    // Tufts: three blades of swaying grass, or a little drift ridge in the snow.
    const tufts = spots(TUFTS).filter(([x, y]) => sideOf(x, y) !== "east");
    for (const dark of [true, false]) {
      g.beginPath();
      for (const [x, y, k] of tufts) {
        if (k > 0.5 !== dark) continue;
        const u = 0.6 + 0.5 * k;
        if (ice) { g.moveTo(x - u * 1.2, y); g.quadraticCurveTo(x, y - u * 0.9, x + u * 1.2, y); continue; }
        const sway = Math.sin(time * 1.6 + x * 0.3) * u * 0.15;
        for (const dx of [-0.5, 0, 0.5]) { g.moveTo(x + dx * u * 0.6, y); g.lineTo(x + dx * u * 1.2 + sway, y - u * (dx === 0 ? 1.4 : 1)); }
      }
      P.stroke(g, ice ? (dark ? [0.7, 0.8, 0.92] : [0.8, 0.87, 0.95]) : dark ? [0.27, 0.5, 0.2] : [0.55, 0.78, 0.38], Math.max(px, 0.28), 1, "round");
    }
    if (E.level(e, "frost") > 0) {
      const r = E.frostRadius(e);
      P.oval(g, BX, BY, r, r); P.fillRadial(g, BX, BY, r, [[CYAN, 0], [CYAN, 0.06], [CYAN, 0.2]]);
      g.setLineDash([5 * px, 5 * px]); g.lineDashOffset = -time * 10 * px; P.stroke(g, CYAN, 1.5 * px, 0.55); g.setLineDash([]); g.lineDashOffset = 0;
    }
  }

  /** Softens the straight borders between home, the Lands and the forest. */
  function borders() {
    const strip = (x1, y1, x2, y2, dx, dy, c) => {
      const sx = dx < 0 ? x2 : x1, sy = dy < 0 ? y2 : y1;
      g.beginPath(); g.rect(x1, y1, x2 - x1, y2 - y1); P.fillLinear(g, sx, sy, sx + (dx ? dx * (x2 - x1) : 0), sy + (dy ? dy * (y2 - y1) : 0), [[c, 1], [c, 0]]);
    };
    const soft = 16, r = 14;
    for (const side of E.SIDES) {
      if (!E.isOpen(e, side)) continue;
      const [x1, y1, x2, y2] = E.area(e, side), [dx, dy] = E.DIR[side];
      const edge = (ex, ey, w, c) => strip(ex < 0 ? x2 - w : x1, ey < 0 ? y2 - w : y1, ex > 0 ? x1 + w : x2, ey > 0 ? y1 + w : y2, ex, ey, c);
      edge(dx, dy, soft, LAND.home);
      // The forest's shade, on the other three sides.
      edge(-dx, -dy, r, FOREST);
      edge(dy, dx, r, FOREST);
      edge(-dy, -dx, r, FOREST);
    }
    // Home's corners: shade once a Land beside them is open, and plain grass running under the fog until then.
    const [x1, y1, x2, y2] = E.home(e);
    for (const [x, y, a, b] of [[x1, y1, "west", "north"], [x2, y1, "east", "north"], [x1, y2, "west", "south"], [x2, y2, "east", "south"]]) {
      if (E.isOpen(e, a) || E.isOpen(e, b)) { P.oval(g, x, y, r, r); P.fillRadial(g, x, y, r, [[FOREST], [FOREST, 0]]); }
      else { g.beginPath(); g.rect(x - r, y - r, r * 2, r * 2); P.fill(g, LAND.home); }
    }
  }
  /** Dirt roads the enemies come down, from every entrance to the Base. */
  function roads() {
    const dirt = [0.72, 0.6, 0.4];
    for (const side of E.entrances(e)) {
      const [dx, dy] = E.DIR[side], far = (dx ? E.HOME_W : E.HOME_H) + (E.isOpen(e, side) ? (dx ? E.DEPTH_X : E.DEPTH_Y) : 14);
      g.beginPath();
      for (let k = 0; k <= 12; k++) { const t = (k / 12) * far, bend = Math.sin(t * 0.05 + E.SIDES.indexOf(side)) * 4 * Math.min(1, t / 40); g.lineTo(BX + dx * t + dy * bend, BY + dy * t + dx * bend); }
      g.lineJoin = "round"; P.stroke(g, P.darker(dirt, 0.15), 13, 0.5); P.stroke(g, dirt, 10.5, 0.85);
    }
  }
  const riverY = (x) => E.area(e, "south")[3] - 16 + Math.sin(x * 0.07) * 4;
  function river() {
    const [x1, , x2, y2] = E.area(e, "south");
    if (!visible(BX, y2 - 14, 110)) return;
    g.beginPath(); for (let k = 0; k <= 24; k++) { const x = x1 + (k / 24) * (x2 - x1); g.lineTo(x, riverY(x)); }
    P.stroke(g, [0.75, 0.7, 0.5], 10); P.stroke(g, [0.3, 0.6, 0.85], 8);
    g.setLineDash([4, 7]); g.lineDashOffset = -time * 4; P.stroke(g, P.WHITE, 0.5, 0.35); g.setLineDash([]); g.lineDashOffset = 0;
    const y = riverY(BX);
    P.sheenBox(g, BX - 7.5, y - 6, 15, 12, 0.8, [0.6, 0.43, 0.27], BARK, 0.4);
    for (let k = 1; k < 6; k++) { P.line(g, BX - 7.5, y - 6 + k * 2, BX + 7.5, y - 6 + k * 2); P.stroke(g, P.BLACK, 0.25, 0.3); }
  }

  /** Whether anything that matters stands near a spot, or a road runs there. */
  function isTaken(x, y) {
    if (y > E.home(e)[3] && Math.abs(y - E.height(e) + 16) < 11) return true;
    const dx = Math.abs(x - BX), dy = Math.abs(y - BY);
    return dx < 12 || dy < 12 || Math.hypot(dx, dy) < 50 || e.pads.some((p) => Math.hypot(p.x - x, p.y - y) < 13);
  }
  /** What each Land looks like. Nobody can bump into any of it. */
  function prop(x, y, k) {
    const side = sideOf(x, y);
    if (side === "east") {
      for (const [dx, dy, r] of [[0, 0, 2.6 + k * 2], [3 + k, 1, 1.7], [-2.6, 1, 1.4]]) { P.softShadow(g, x + dx, y + dy + r * 0.5, r * 1.2, r * 0.45, 0.3); P.ball(g, x + dx, y + dy, r, r * 0.8, [0.66, 0.55, 0.43], [0.38, 0.3, 0.22], px); }
    } else if (side === "west" && k < 0.55) {
      const hh = 4 + k * 9;
      P.softShadow(g, x + 1, y + 0.4, 2.6, 1, 0.3);
      roundRect(g, x - 1.3, y - hh, 2.6, hh, 0.3); P.fillLinear(g, x - 1.3, 0, x + 1.3, 0, [[P.gray(0.9)], [P.gray(0.72)], [P.gray(0.5)]]); P.stroke(g, P.gray(0.35), px);
      P.sheenBox(g, x - 2, y - 0.7, 4, 1.4, 0.2, P.gray(0.75), P.gray(0.35), px);
    } else if ((side === "south" && k < 0.75) || (!side && k < 0.45 && !isCorner(x, y))) {
      P.softShadow(g, x, y + 1, 3, 1);
      for (const [dx, dy, r] of [[-1.5, 0, 1.7], [1.5, 0.1, 1.6], [0, -1, 2]]) P.ball(g, x + dx, y + dy - 0.5, r, r, [0.3, 0.55, 0.24], [0.16, 0.34, 0.14], px);
      for (const [dx, dy] of [[-1.4, -0.8], [0.8, -1.6], [1.9, 0], [0, 0.2]]) { P.oval(g, x + dx, y + dy, 0.35, 0.35); P.fill(g, k > 0.3 ? [1, 0.23, 0.19] : P.WHITE); }
    } else tree({ x, y, wood: 3 + Math.floor(k * 5) }, -1);
  }

  /** Whether clouds still hide a spot: a closed Land, and a corner until both Lands beside it are open. */
  function isFoggy(x, y) {
    const [x1, y1, x2, y2] = E.home(e), back = 9;
    return (y < y1 - back && !E.isOpen(e, "north")) || (y > y2 + back && !E.isOpen(e, "south")) || (x < x1 - back && !E.isOpen(e, "west")) || (x > x2 + back && !E.isOpen(e, "east"));
  }
  let puff = null;
  /** Clouds over the Lands still to clear, drifting a little. */
  function fog() {
    if (!puff) {
      puff = document.createElement("canvas"); puff.width = puff.height = 128;
      const c = puff.getContext("2d"), top = P.lighter(FOG, 0.55);
      P.oval(c, 64, 64, 64, 64); P.fillRadial(c, 64, 64, 64, [[top], [P.mix(top, FOG, 0.45)], [P.mix(top, FOG, 0.9)], [FOG, 0.45], [FOG, 0]]);
    }
    const cell = 9;
    for (let row = Math.floor((cam.oy - 14) / cell); row <= (cam.oy + cam.vh + 14) / cell; row++) for (let col = Math.floor((cam.ox - 14) / cell); col <= (cam.ox + cam.vw + 14) / cell; col++) {
      const k = (((col * 73) ^ (row * 151)) & 31) / 31, x = (col + (row % 2 === 0 ? 0.5 : 0) + k * 0.5) * cell, y = (row + (1 - k) * 0.5) * cell;
      if (!isFoggy(x, y)) continue;
      const r = 11 + k * 4;
      g.drawImage(puff, x + Math.sin(time * 0.5 + k * 20) * 1.2 - r, y - r, r * 2, r * 2);
    }
  }

  // MARK: Pads

  const standsUp = (p) => BUILDINGS.has(p.upgrade) && p.level > 0;
  const names = E.BASE_NAMES[ice ? "iceSurvive" : "bowRider"];
  /** What the next level costs, on a little sign: green when there's enough. */
  function priceTag(p, y) {
    const price = E.price(e, p), wait = E.lockedUntil(e, p), left = price && price.amount - p.paid;
    const t = price ? `${left} ${price.resource}` : wait ? `Needs ${names[wait - 1]}` : "MAX";
    inPixels(p.x, y, () => {
      g.font = `800 ${2 * s}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
      const w = g.measureText(t).width + 2 * s, hh = 3 * s;
      roundRect(g, -w / 2, -hh / 2, w, hh, hh / 2);
      P.fill(g, price ? (e[price.resource] >= left ? [0.12, 0.5, 0.22] : [0.16, 0.17, 0.22]) : wait ? [0.16, 0.17, 0.22] : [0.7, 0.5, 0.1], 0.88);
      P.stroke(g, P.WHITE, 1, 0.35);
      g.fillStyle = "#fff"; g.fillText(t, 0, 0.1 * s);
    });
  }
  function paidArc(p) {
    const price = E.price(e, p);
    if (!price || p.paid <= 0) return;
    g.beginPath(); g.arc(p.x, p.y, E.PAD_R, -Math.PI / 2, -Math.PI / 2 + (TAU * p.paid) / price.amount);
    P.stroke(g, ORANGE, 8 * px, 0.5, "round"); P.stroke(g, YELLOW, 4 * px, 1, "round");
  }
  function pads() {
    for (const p of e.pads) {
      if (standsUp(p) || !E.isShown(e, p) || !visible(p.x, p.y, 10)) continue;
      const wait = E.lockedUntil(e, p), locked = wait != null, r = E.PAD_R, stone = ice ? [0.78, 0.83, 0.9] : [0.86, 0.83, 0.76];
      P.softShadow(g, p.x, p.y + 0.8, r * 1.05, r * 0.9);
      // A round stone plate with a rim.
      g.globalAlpha = locked || p.rest > 0 ? 0.55 : 1;
      P.ball(g, p.x, p.y, r, r, stone, P.gray(0.5), px);
      P.oval(g, p.x, p.y, r - 0.9, r - 0.9); P.fill(g, P.darker(stone, 0.08));
      g.globalAlpha = 1;
      if (!locked) P.stroke(g, tint, 0.35, 0.55 + 0.2 * Math.sin(time * 3 + p.x));
      g.setLineDash(locked ? [4 * px, 3 * px] : []);
      P.oval(g, p.x, p.y, r, r); P.stroke(g, locked ? P.gray(0.5) : tint, 2 * px, 0.9); g.setLineDash([]);
      paidArc(p);
      const closed = locked && p.level === 0;
      text(closed ? "🔒" : p.upgrade === "base" ? (ice ? "🔥" : "🏰") : ice && p.upgrade === "hero" ? "🚶" : ICON[p.upgrade], p.x, p.y - 0.9, 3.2, 400, "#000");
      const caption = closed ? names[wait - 1] : p.side ? E.SIDE_NAME[p.side] : p.upgrade === "base" ? names[p.level - 1] : NAME[p.upgrade] + (p.level > 0 ? ` ${p.level}` : "");
      text(caption, p.x, p.y + 2.8, caption.length > 9 ? 1.35 : 1.8, 700, "rgba(0,0,0,.75)");
      if (!closed) priceTag(p, p.y - r - 2.2);
    }
  }

  /** Something built, standing on its Plot so the Hero can still upgrade it there. */
  function built(p, index) {
    if (p.upgrade === "barricade") {
      const broken = p.hp <= 0, a = Math.atan2(p.y - BY, p.x - BX) + Math.PI / 2, ca = Math.cos(a), sa = Math.sin(a);
      const c = P.mix(WOOD, P.WHITE, fx.flash("walls", index) * 0.8);
      P.softShadow(g, p.x, p.y + 0.5, 6.5, 2, 0.3);
      for (const k of [-3, -2, -1, 0, 1, 2, 3].sort((m, n) => sa * (m - n))) {
        const x = p.x + ca * k * 1.6, y = p.y + sa * k * 1.6, hh = broken ? 1.2 : 3.2 + ((k + 7) % 3) * 0.4, w = 0.65;
        P.poly(g, [x - w, y], [x - w, y - hh], [x, y - hh - 1], [x + w, y - hh], [x + w, y]);
        P.fillLinear(g, x - w, 0, x + w, 0, [[P.lighter(c, 0.2)], [c], [P.darker(c)]]);
        P.stroke(g, BARK, px, broken ? 0.4 : 1);
      }
      // A lashing across the stakes.
      if (!broken) { P.line(g, p.x - ca * 5, p.y - sa * 5 - 1.6, p.x + ca * 5, p.y + sa * 5 - 1.6); P.stroke(g, [0.85, 0.75, 0.5], 0.3); }
      bar(p.x, p.y - 6, 9, p.hp / E.barricadeMaxHP(p.level), [0.64, 0.52, 0.37]);
    } else {
      g.save(); g.translate(p.x, p.y + 2);
      P.softShadow(g, 0.5, 0.4, 6.5, 1.8, 0.35);
      building(p, !ice || E.isWorking(e, index));
      g.restore();
    }
    const price = E.price(e, p);
    // Close by, its level and what the next one costs.
    if (E.isHeroUp(e) && Math.hypot(p.x - e.heroX, p.y - e.heroY) < 20) {
      text(`${NAME[p.upgrade]} ${p.level}`, p.x, p.y + 4, 1.8, 800, "rgba(0,0,0,.8)");
      priceTag(p, p.y - (p.upgrade === "barricade" ? 8.5 : 14));
    }
    if (price && p.paid > 0) bar(p.x, p.y + 6, 10, p.paid / price.amount, YELLOW);
    // Nobody there, or too cold to work.
    if (ice && ["tower", "sawmill", "hut"].includes(p.upgrade) && !E.isWorking(e, index)) {
      const y = p.y - 11 + Math.sin(time * 3) * 0.3;
      P.oval(g, p.x, y, 2.4, 2.4); P.fill(g, [0.2, 0.3, 0.5]);
      text(E.isWarm(e, p.x, p.y) ? "👤" : "❄️", p.x, y + 0.1, 2.6, 400, "#fff");
    }
  }

  // MARK: Buildings, drawn around the middle of their feet

  const plank = (x, y, w, h, c) => P.sheenBox(g, x, y, w, h, 0.25, c, P.darker(c, 0.55), 0.25);
  const beam = (x1, y1, x2, y2, c, w) => { P.line(g, x1, y1, x2, y2); P.stroke(g, c, w, 1, "round"); };
  const shape = (c, ...pts) => { P.poly(g, ...pts); P.fill(g, c); g.lineJoin = "round"; P.stroke(g, P.darker(c, 0.5), 0.25); };
  const dot = (x, y, r, c) => P.ball(g, x, y, r, r, c, P.darker(c, 0.5), 0.2);
  const arch = (x, y, w, h, c) => { g.beginPath(); g.moveTo(x - w, y); g.lineTo(x - w, y - h + w); g.arc(x, y - h + w, w, Math.PI, 0); g.lineTo(x + w, y); g.closePath(); P.fill(g, c); };
  function tent(x, y, size, c) {
    shape(c, [x - size, y], [x, y - size * 1.5], [x + size, y]);
    shape(P.darker(c, 0.55), [x - size * 0.35, y], [x, y - size * 0.95], [x + size * 0.35, y]);
  }
  function woodTower(x, y, h) {
    for (const d of [-1, 1]) { beam(x + d * 2.4, y, x + d * 1.6, y - h, P.darker(WOOD, 0.2), 0.7); beam(x + d * 2.2, y - h * 0.15, x - d * 1.7, y - h * 0.75, BARK, 0.4); }
    plank(x - 2.7, y - h - 1, 5.4, 1.3, WOOD); plank(x - 2.7, y - h - 2.4, 0.6, 1.6, WOOD); plank(x + 2.1, y - h - 2.4, 0.6, 1.6, WOOD);
  }
  function archer(x, y, kick) {
    P.person(g, { body: tint, head: ice ? ["furHat", [0.5, 0.36, 0.24]] : ["hood", P.darker(tint)], weapon: ice ? undefined : ["bow"] }, x, y, 4, { facing: 1, step: 0, moving: false, attack: kick, flash: 0 }, false);
    if (ice) beam(x + 0.8 + kick, y - 0.4, x + 1.8 + kick * 2, y - 5, WOOD, 0.35);
  }
  function house(x, w, h, roof, lit) {
    plank(x, -h, w, h, WOOD);
    for (let k = 1; k < 4; k++) { P.line(g, x + 0.3, (-h * k) / 4, x + w - 0.3, (-h * k) / 4); P.stroke(g, BARK, 0.18, 0.5); }
    shape(roof, [x - 0.9, -h + 0.2], [x + w * 0.3, -h - 3.2], [x + w * 0.7, -h - 3.2], [x + w + 0.9, -h + 0.2]);
    if (ice) shape(P.WHITE, [x + w * 0.08, -h - 1.6], [x + w * 0.3, -h - 3.4], [x + w * 0.7, -h - 3.4], [x + w * 0.92, -h - 1.6], [x + w * 0.6, -h - 2]);
    plank(x + w * 0.15, -h * 0.65, 1.5, 1.5, lit ? [1, 0.8, 0.4] : P.gray(0.3));
    arch(x + w * 0.68, 0, 0.9, h * 0.62, BARK);
  }
  function fire(x, y, size) {
    beam(x - size * 1.1, y, x + size * 1.1, y - size * 0.35, BARK, size * 0.4); beam(x + size * 1.1, y, x - size * 1.1, y - size * 0.35, BARK, size * 0.4);
    [[1, 0.23, 0.19], ORANGE, YELLOW].forEach((c, k) => {
      const w = size * (1 - k * 0.28), lick = Math.sin(time * (9 + k * 3)) * 0.25 * size;
      g.beginPath(); g.moveTo(x - w, y); g.quadraticCurveTo(x - 1.1 * w, y - 1.5 * w, x + lick, y - 2.7 * w); g.quadraticCurveTo(x + 1.1 * w, y - 1.5 * w, x + w, y); g.closePath(); P.fill(g, c, 0.95);
    });
  }
  /** isBusy turns its wheels and lights its windows. */
  function building(p, isBusy) {
    const l = p.level, kick = Math.max(0, 1 - p.sinceShot / 0.35);
    switch (p.upgrade) {
      case "catapult": {
        plank(-4.5, -2.6, 9, 1.6, WOOD);
        for (const x of [-3.2, 3.2]) { dot(x, -1, 1.5, P.darker(WOOD, 0.2)); dot(x, -1, 0.6, P.darker(STEEL, 0.2)); }
        beam(-2.5, -2.5, 0, -6, BARK, 0.8); beam(2.5, -2.5, 0, -6, BARK, 0.8);
        const a = -2.6 + kick * 1.5, x = Math.cos(a) * 6, y = -5.2 + Math.sin(a) * 6;
        beam(0, -5.2, x, y, P.darker(WOOD, 0.15), 0.9); dot(x, y, 1.1, p.cooldown < 1 ? P.gray(0.5) : BARK);
        break;
      }
      case "ballista": {
        plank(-1.2, -4, 2.4, 4, WOOD); plank(-3.5, -1.2, 7, 1.2, P.darker(WOOD, 0.1));
        beam(-4.5, -4.2, 4.5, -7, P.darker(WOOD, 0.15), 1.1);
        beam(1.2, -10.2, 3.4, -6.6, BARK, 0.8); beam(3.4, -6.6, 4.4, -2.8, BARK, 0.8);
        const pull = p.cooldown < 0.5 ? 1 : 0, mx = 2.6 - pull * 3.5, my = -6.4 + pull * 1.1;
        beam(1.2, -10.2, mx, my, P.WHITE, 0.2); beam(mx, my, 4.4, -2.8, P.WHITE, 0.2);
        beam(-2.5 + kick, -4.8, 6 + kick, -7.5, STEEL, 0.5);
        break;
      }
      case "frost":
        shape(P.gray(0.55), [-3, 0], [-2, -3], [2, -3], [3, 0]);
        P.oval(g, 0, -7, 6, 6); P.fillRadial(g, 0, -7, 6, [[CYAN, 0.36 + 0.12 * Math.sin(time * 3)], [CYAN, 0]]);
        shape([0.5, 0.85, 1], [0, -11.5], [2.2, -7.5], [1.2, -3], [-1.2, -3], [-2.2, -7.5]);
        shape([0.8, 0.95, 1], [0, -11.5], [0.3, -7], [-1.2, -3], [-2.2, -7.5]);
        break;
      case "mine": {
        shape([0.55, 0.48, 0.42], [-7, 0], [-5.5, -5], [-2, -8], [2.5, -7.4], [5.5, -4.5], [7, 0]);
        shape([0.66, 0.58, 0.5], [-7, 0], [-5.5, -5], [-2, -8], [-1, -4], [-3, 0]);
        arch(0, 0, 2.6, 4.8, [0.12, 0.09, 0.08]);
        plank(-3.2, -4.8, 0.9, 4.8, WOOD); plank(2.3, -4.8, 0.9, 4.8, WOOD); plank(-3.6, -5.6, 7.2, 1.1, WOOD);
        for (let k = 0; k < Math.min(6, l + 1); k++) dot(3.6 + (k % 3) * 1.1, -0.5 - Math.floor(k / 3) * 0.9, 0.7, P.GOLD);
        const t = (time * 0.35) % 2, x = (t < 1 ? t : 2 - t) * 3;
        plank(-2 - x, -1.9, 2.6, 1.5, P.darker(STEEL)); dot(-1.4 - x, -0.3, 0.45, BARK); dot(-x, -0.3, 0.45, BARK);
        break;
      }
      case "camp":
        tent(-3.4, 0, 3.2, tint); woodTower(2.6, 0, 7); archer(2.6, -7.6, kick);
        if (l >= 5) archer(0.6, 1, kick);
        break;
      case "tower": { const h = 8 + Math.min(3, l * 0.4); woodTower(0, 0, h); if (isBusy) archer(0, -h - 0.6, kick); break; }
      case "sawmill":
        house(-6, 7.5, 4.6, [0.45, 0.32, 0.24], isBusy);
        for (const [x, y] of [[2.6, 0], [5, 0], [3.8, -1.2]]) { plank(x - 1.1, y - 1.3, 2.4, 1.3, P.darker(WOOD, 0.1)); dot(x - 0.9, y - 0.65, 0.6, [0.87, 0.72, 0.5]); }
        g.save(); g.translate(3.8, -3.6); g.rotate(isBusy ? time * 9 : 0); P.star(g, 0, 0, 2, 1.55, 12); P.fill(g, STEEL); P.oval(g, 0, 0, 0.45, 0.45); P.fill(g, BARK); g.restore();
        break;
      case "hut":
        house(-5.5, 8, 4.4, [0.62, 0.32, 0.24], isBusy);
        beam(3.2, 0, 3.2, -4.4, BARK, 0.5); beam(6.6, 0, 6.6, -4.4, BARK, 0.5); beam(3, -4.2, 6.8, -4.2, BARK, 0.4);
        for (let k = 0; k < 3; k++) dot(3.9 + k * 1.05, -3.2 + Math.sin(time * 2 + k) * 0.15, 0.55, MEAT);
        break;
      case "shelter":
        if (l >= 3) house(-1, 6.5, 6, P.darker(tint, 0.2), true);
        house(-6, 7, 4.4, tint, true);
        if (l >= 5) house(2.2, 4.5, 3.4, P.lighter(tint, 0.15), true);
    }
  }

  /** Someone from the snow: shivering and waving, on the way, or at work. */
  function survivor(v) {
    const coat = COATS[Math.abs(v.id) % 4], lost = v.state === "lost", working = v.job != null && v.state === "home";
    P.person(g, { body: coat, head: ["furHat", P.darker(coat, 0.35)], weapon: working ? ["ax"] : undefined }, v.x + (lost ? Math.sin(time * 30) * 0.12 : 0), v.y + 1.5, 5,
      { facing: v.x < BX ? 1 : -1, step: time * 10 + v.id, moving: v.state === "following", attack: working ? Math.max(0, Math.sin(time * 4 + v.id)) : 0, flash: 0, chill: lost ? 0.5 : 0 });
    if (!lost) return;
    const y = v.y - 7.5 + Math.sin(time * 4) * 0.4;
    P.oval(g, v.x, y, 2, 2); P.fill(g, P.WHITE); P.stroke(g, coat, 0.4);
    text("!", v.x, y + 0.1, 3, 900, P.css(coat));
  }

  /** Arrows at the edge of the screen: to survivors, the big enemy of the wave, and a Land there's enough gold for. */
  function pointers(w, h, top) {
    const marks = e.survivors.filter((v) => v.state === "lost").map((v) => [v.x, v.y, "👋", [0.9, 0.45, 0.2]]);
    for (const en of e.enemies) if (en.kind === "warlord" || en.kind === "greatBear") marks.push([en.x, en.y, "👑", [0.55, 0.15, 0.6]]);
    const lands = e.pads.filter((p) => p.upgrade === "land" && E.isShown(e, p) && E.price(e, p) && e.gold >= E.price(e, p).amount - p.paid);
    lands.sort((a, b) => Math.hypot(a.x - e.heroX, a.y - e.heroY) - Math.hypot(b.x - e.heroX, b.y - e.heroY));
    if (lands[0]) marks.push([lands[0].x, lands[0].y, "🗺️", tint]);
    for (const [fx0, fy0, icon, c] of marks) {
      const x = (fx0 - cam.ox) * s, y = (fy0 - cam.oy) * s;
      if (x > 8 && x < w - 8 && y > 8 && y < h - 8) continue;
      const cx = Math.min(w - 26, Math.max(26, x)), cy = Math.min(h - 60, Math.max(top + 50, y)), a = Math.atan2(y - cy, x - cx);
      P.poly(g, [cx + Math.cos(a) * 25, cy + Math.sin(a) * 25], [cx + Math.cos(a + 0.6) * 15, cy + Math.sin(a + 0.6) * 15], [cx + Math.cos(a - 0.6) * 15, cy + Math.sin(a - 0.6) * 15]); P.fill(g, c);
      P.ball(g, cx, cy, 16, 16, c, P.WHITE, 2);
      g.font = "16px system-ui"; g.textAlign = "center"; g.textBaseline = "middle"; g.fillStyle = "#000"; g.fillText(icon, cx, cy + 1);
    }
  }

  // MARK: Trees

  /** A pine: a trunk and three tiers of boughs, snowy in Ice Survive. It shivers when chopped. */
  function tree(t, index) {
    const { x } = t, y = t.y + 1.5;
    if (t.wood === 0) {
      P.softShadow(g, x, y, 2, 0.8);
      P.sheenBox(g, x - 1.2, t.y, 2.4, 1.6, 0.3, [0.5, 0.33, 0.18], [0.3, 0.18, 0.08], px);
      P.oval(g, x, t.y, 1.2, 0.45); P.fill(g, [0.85, 0.7, 0.48]);
      P.oval(g, x, t.y, 0.6, 0.22); P.stroke(g, [0.6, 0.42, 0.24], 0.8 * px);
      return;
    }
    const size = 2.6 + 0.35 * t.wood, pine = ice ? [0.14, 0.38, 0.3] : [0.16, 0.42, 0.22];
    const sway = Math.sin(time * 1.3 + x) * 0.15 + Math.sin(time * 60) * fx.flash("trees", index) * 0.6;
    P.softShadow(g, x + 0.6, y, size * 0.9, size * 0.32, 0.3);
    P.sheenBox(g, x - 0.5, y - size * 0.7, 1, size * 0.7, 0.3, [0.45, 0.29, 0.16]);
    for (let k = 0; k < 3; k++) {
      const w = size * (1 - k * 0.24), base = size * (0.45 + k * 0.62), top = base + size * 0.95, bx = x + sway * k * 0.5, tx = x + sway * (k + 1), c = P.lighter(pine, 0.08 * k);
      g.beginPath(); g.moveTo(bx - w, y - base); g.quadraticCurveTo(bx, y - base + 0.6, bx + w, y - base); g.lineTo(tx, y - top); g.closePath();
      P.fillLinear(g, bx - w, 0, bx + w, 0, [[P.lighter(c, 0.15)], [c], [P.darker(c, 0.35)]]); P.stroke(g, P.darker(pine, 0.5), 0.8 * px);
      if (ice) {
        g.beginPath(); g.moveTo(tx, y - top); g.lineTo(tx - w * 0.5, y - top + size * 0.48);
        g.quadraticCurveTo(tx, y - top + size * 0.3, tx + w * 0.45, y - top + size * 0.45); g.closePath(); P.fill(g, P.WHITE, 0.95);
      }
    }
  }

  // MARK: Base

  function base() {
    const r = E.baseRadius(e), flash = fx.flash("base", 0) * 0.6, tier = E.level(e, "base");
    P.softShadow(g, BX + 1, BY + 2, r * 1.15, r * 1.05, 0.35);
    if (ice) furnace(r, flash, tier); else if (tier < 3) stockade(r, flash, tier); else keep(r, flash, tier);
    bar(BX, ice ? BY - r - 9 : BY + r + 2.5, 16, e.baseHP / E.baseMaxHP(e), ORANGE);
  }
  /** Archers stand along the wall: more of them as they level up. */
  function garrison(r, lift) {
    const n = Math.min(8, 1 + E.level(e, "archers")), since = e.pads.find((p) => p.upgrade === "archers").sinceShot;
    Array.from({ length: n }, (_, k) => ((k + 0.5) / n) * TAU).map((a) => [BX + Math.cos(a) * r * 0.9, BY + Math.sin(a) * r * 0.9]).sort((a, b) => a[1] - b[1]).forEach(([x, y]) =>
      P.person(g, { body: tint, head: ["hood", P.darker(tint)], weapon: ["bow"] }, x, y - lift, 4, { facing: x < BX ? -1 : 1, step: 0, moving: false, attack: since < 0.2 ? 1 - since / 0.2 : 0, flash: 0 }, false));
  }
  /** Bow Rider's first two Bases: tents inside a ring of stakes, then a taller ring with a wooden watchtower. */
  function stockade(r, flash, tier) {
    const c = P.mix([0.62, 0.43, 0.25], P.WHITE, flash), h = tier === 2 ? 5 : 3.5;
    P.oval(g, BX, BY, r, r); P.fill(g, [0.74, 0.62, 0.43]);
    const stakes = (from, to) => {
      for (let k = from; k < to; k++) {
        const a = (k / 30) * TAU, x = BX + Math.cos(a) * r, y = BY + Math.sin(a) * r, w = 0.95;
        P.poly(g, [x - w, y], [x - w, y - h], [x, y - h - 1.2], [x + w, y - h], [x + w, y]);
        P.fillLinear(g, x - w, 0, x + w, 0, [[P.lighter(c, 0.2)], [c], [P.darker(c, 0.35)]]); P.stroke(g, P.darker(c, 0.6), 0.8 * px);
      }
    };
    stakes(15, 30);
    tent(BX - 4.2, BY + 2.5, 3.4, tint);
    if (tier === 2) woodTower(BX + 2.4, BY + 3, 9); else tent(BX + 3.6, BY + 1.5, 2.8, [0.85, 0.75, 0.55]);
    flag(tier === 2 ? -15 : -10);
    garrison(r, tier === 2 ? 4 : 2.5);
    stakes(0, 15);
  }
  /** Bow Rider's stone Bases: a fort, a castle with corner towers, and a citadel with a second ring and golden roofs. */
  function keep(r, flash, tier) {
    const stone = P.mix([0.62, 0.62, 0.66], P.WHITE, flash), edge = P.darker(stone, 0.5), roof = tier === 5 ? GILT : tint;
    P.ball(g, BX, BY, r, r, stone, edge, 0.5);
    P.oval(g, BX, BY, r * 0.74, r * 0.74); P.fill(g, [0.6, 0.55, 0.45]); P.stroke(g, P.BLACK, 0.4, 0.25);
    for (let k = 0; k < 24; k++) { const a = (k / 24) * TAU, c = Math.cos(a) * r, d = Math.sin(a) * r; P.line(g, BX + c * 0.76, BY + d * 0.76, BX + c * 0.98, BY + d * 0.98); P.stroke(g, P.darker(stone, 0.35), 0.8 * px); }
    for (let k = 0; k < 12; k++) { const a = (k / 12) * TAU; P.sheenBox(g, BX + Math.cos(a) * r * 0.92 - 1.1, BY + Math.sin(a) * r * 0.92 - 1.1, 2.2, 2.2, 0.25, P.lighter(stone, 0.1), edge, 0.8 * px); }
    const hh = 9 + (tier - 3) * 1.5, tip = 3 - hh - 2.1 * r * 0.28;
    if (tier === 5) { P.oval(g, BX, BY, r * 0.62, r * 0.62); P.stroke(g, P.darker(stone, 0.45), 2.1); P.stroke(g, P.lighter(stone, 0.12), 1.5); }
    turret(BX, BY + 3, hh, r * 0.28, stone, roof);
    flag(tip - 4.5, tip + 0.5);
    garrison(r, 1);
    if (tier < 4) return;
    const n = tier === 5 ? 6 : 4;
    Array.from({ length: n }, (_, k) => ((k + (n === 4 ? 0.5 : 0)) / n) * TAU).map((a) => [BX + Math.cos(a) * r, BY + Math.sin(a) * r]).sort((a, b) => a[1] - b[1]).forEach(([x, y]) => turret(x, y, 8, 2.6, stone, roof));
  }
  /** A round stone tower seen from the side, with a cone roof. */
  function turret(x, y, h, w, stone, roof) {
    P.softShadow(g, x + w * 0.1, y, w * 1.2, w * 0.4, 0.35);
    roundRect(g, x - w, y - h, w * 2, h + w * 0.25, w * 0.25); P.fillLinear(g, x - w, 0, x + w, 0, [[P.lighter(stone, 0.25)], [stone], [P.darker(stone, 0.35)]]); P.stroke(g, P.darker(stone, 0.55), px);
    roundRect(g, x - w * 0.18, y - h * 0.65, w * 0.36, w * 0.9, w * 0.18); P.fill(g, [0.2, 0.18, 0.22]);
    P.poly(g, [x - w * 1.3, y - h], [x, y - h - w * 2.1], [x + w * 1.3, y - h]); P.fillLinear(g, x - w, 0, x + w, 0, [[P.lighter(roof)], [roof], [P.darker(roof, 0.35)]]); P.stroke(g, P.darker(roof, 0.55), px);
  }
  /** Ice Survive's Base: a campfire that grows into a great furnace, with a chimney for every other level. */
  function furnace(r, flash, tier) {
    P.oval(g, BX, BY, r, r); P.fill(g, [0.5, 0.46, 0.44]);
    const glow = (0.55 + 0.12 * Math.sin(time * 11) + 0.08 * Math.sin(time * 17)) * e.heat;
    P.oval(g, BX, BY, r * 2, r * 2); P.fillRadial(g, BX, BY, r * 2, [[ORANGE, glow], [ORANGE, 0]]);
    for (let k = 0; k < 18; k++) { const a = (k / 18) * TAU; P.ball(g, BX + Math.cos(a) * r, BY + Math.sin(a) * r, 1.4, 1.15, P.mix([0.62, 0.62, 0.68], P.WHITE, flash), [0.3, 0.3, 0.35], 0.8 * px); }
    const w = 3.4 + tier * 0.55, h = 5 + tier * 1.3, iron = P.mix([0.34, 0.33, 0.38], P.WHITE, flash), brick = P.mix([0.66, 0.34, 0.26], P.WHITE, flash), stacks = Math.max(1, Math.floor(tier / 2));
    g.save(); g.translate(BX, BY + 4);
    if (tier === 1) fire(0, 0, 2.4 * e.heat);
    else {
      for (let k = 0; k < stacks; k++) { const x = k * 3 - (stacks - 1) * 1.5; plank(x - 1, -h - 5, 2, 7, iron); plank(x - 1.4, -h - 5.6, 2.8, 1.2, P.lighter(iron, 0.1)); }
      plank(-w, -h, w * 2, h, tier >= 4 ? iron : brick);
      for (let y = 1.6; y < h - 0.8; y += 1.6) { P.line(g, -w + 0.3, -y, w - 0.3, -y); P.stroke(g, P.BLACK, 0.18, 0.22); }
      plank(-w - 0.6, -h - 0.9, w * 2 + 1.2, 1.5, P.lighter(iron, 0.15));
      if (tier >= 5) for (const x of [-w + 1, w - 1]) dot(x, -h + 1.3, 0.45, GILT);
      arch(0, 0, 2.2 + tier * 0.15, 4.2, [0.15, 0.08, 0.08]);
      fire(0, -0.3, (1.5 + tier * 0.1) * Math.max(0.35, e.heat));
    }
    g.restore();
    if (e.heat <= 0.5) return;
    if (tier > 1 && sometimes(4)) fx.burst(BX + (Math.floor(Math.random() * stacks) * 3 - (stacks - 1) * 1.5), BY - 2 - h, "#fff", { count: 1, speed: [0, 1], size: [1, 1.3], life: [1.2, 1.7], look: "smoke", drag: 0.6, upward: 6 });
    if (sometimes(8)) fx.burst(BX + Math.random() * 2 - 1, BY + 2, "#ff9500", { count: 1, speed: [0, 1.5], size: [0.15, 0.3], life: [0.6, 1.1], drag: 0.5, upward: 7 });
  }
  /** A pole with a flag that ripples in the wind. */
  function flag(top, foot = -1) {
    P.line(g, BX, BY + foot, BX, BY + top); P.stroke(g, [0.3, 0.22, 0.15], 0.35, 1, "round");
    const wave = (f) => Math.sin(time * 6 - f * 5) * 0.5 * f, pts = [];
    for (let k = 0; k <= 8; k++) { const f = k / 8; pts.push([BX + f * 4.8, BY + top + wave(f) + f * 0.4]); }
    for (let k = 8; k >= 0; k--) { const f = k / 8; pts.push([BX + f * 4.8, BY + top + 2.6 + wave(f) - f * 0.4]); }
    P.poly(g, ...pts); P.fillLinear(g, BX, 0, BX + 4.8, 0, [[P.darker(tint, 0.2)], [P.lighter(tint, 0.15)], [P.darker(tint, 0.1)]]); P.stroke(g, P.darker(tint, 0.5), 0.8 * px);
    P.oval(g, BX, BY + top, 0.45, 0.45); P.fill(g, [0.95, 0.8, 0.3]);
  }

  // MARK: Pickups

  function pickup(p) {
    const hover = Math.sin(time * 4 + p.id) * 0.35;
    if (p.resource === "meat") {
      // A haunch of meat on the bone.
      const r = p.value >= 5 ? 1.6 : 1.2, y = p.y - 0.5 + hover, bone = [0.97, 0.94, 0.86];
      P.softShadow(g, p.x, p.y + r * 0.7, r * 1.2, r * 0.4, 0.3);
      P.line(g, p.x, y, p.x + r * 1.3, y - r * 1.3); P.stroke(g, bone, 0.6, 1, "round");
      for (const [dx, dy] of [[0.25, -0.05], [-0.05, 0.25]]) { P.oval(g, p.x + r * (1.3 + dx), y - r * (1.3 - dy), r * 0.28, r * 0.28); P.fill(g, bone); }
      P.ball(g, p.x - r * 0.2, y + r * 0.2, r, r * 0.85, MEAT, [0.45, 0.1, 0.08], px);
      P.oval(g, p.x - r * 0.5, y - r * 0.2, r * 0.3, r * 0.17); P.fill(g, P.WHITE, 0.5);
      return;
    }
    // A coin turning: its width breathes.
    const r = p.value >= 10 ? 1.7 : 1.2, w = r * (0.55 + 0.45 * Math.abs(Math.cos(time * 3 + p.id))), y = p.y - 0.6 + hover;
    P.softShadow(g, p.x, p.y + r * 0.7, r, r * 0.35, 0.3);
    P.ball(g, p.x, y, w, r, P.GOLD, [0.65, 0.45, 0.05], px);
    P.oval(g, p.x, y, w * 0.56, r * 0.56); P.stroke(g, [0.8, 0.55, 0.1], 0.8 * px);
    P.oval(g, p.x - w * 0.3, y - r * 0.45, w * 0.2, r * 0.25); P.fill(g, P.WHITE, 0.85);
  }

  // MARK: Enemies and the Hero

  function enemy(en) {
    const { radius: r, speed } = E.ENEMY[en.kind], color = ENEMY[en.kind], m = fx.motion("enemies", en.id), moving = Math.hypot(m.dx, m.dy) > 0.01, phase = en.id * 1.7;
    // Face the way it walks; standing still, it's striking.
    const facing = Math.abs(m.dx) > 0.002 ? Math.sign(m.dx) : BX > en.x ? 1 : -1, feet = en.y + r * 0.55;
    const pose = { facing, step: (time * (8 + speed * 0.5) + phase) * (en.kind === "runner" ? 1.3 : 1), moving, attack: moving ? 0 : Math.max(0, Math.sin(time * 7 + phase)), flash: fx.flash("enemies", en.id), chill: en.chilled > 0 ? 1 : 0 };
    const person = (p, h) => P.person(g, { body: color, ...p }, en.x, feet, r * h, pose);
    const animal = (kind, belly, len) => P.animal(g, { kind, coat: color, belly }, en.x, feet, r * len, pose);
    if (en.kind === "raider") person({ legs: [0.35, 0.25, 0.2], head: ["hood", P.darker(color, 0.25)], weapon: ["sword"] }, 2.3);
    else if (en.kind === "runner") person({ legs: [0.3, 0.25, 0.22], head: ["bandana", [0.75, 0.15, 0.12]], weapon: ["dagger"], bulk: 0.85 }, 2.5);
    else if (en.kind === "brute") person({ skin: [0.72, 0.6, 0.5], legs: [0.25, 0.2, 0.2], head: ["horns", [0.45, 0.45, 0.5]], weapon: ["club"], bulk: 1.55, beard: [0.35, 0.2, 0.12] }, 2.1);
    else if (en.kind === "bowman") {
      pose.attack = moving ? 0 : Math.max(0, 1 - en.cooldown);
      person({ legs: [0.25, 0.25, 0.2], head: ["hood", P.darker(color, 0.35)], weapon: ["bow"] }, 2.6);
    } else if (en.kind === "warlord") {
      person({ skin: [0.8, 0.66, 0.55], legs: [0.2, 0.15, 0.22], head: ["crown"], weapon: ["ax"], shield: [0.55, 0.15, 0.2], cape: [0.75, 0.12, 0.18], bulk: 1.5, beard: [0.2, 0.15, 0.15] }, 2);
      aura(en, r, color);
    } else if (en.kind === "wolf") animal("wolf", [0.85, 0.86, 0.88], 2.6);
    else if (en.kind === "bear") animal("bear", P.lighter(color, 0.25), 2.4);
    else {
      animal("bear", [0.8, 0.86, 0.95], 2.4);
      P.crown(g, en.x + facing * r * 0.95, en.y - r * 1.3, r * 0.7);
      aura(en, r, [0.6, 0.85, 1]);
    }
    if (en.chilled > 0 && sometimes(3)) fx.burst(en.x + (Math.random() * 2 - 1) * r, en.y - r, rgb(0.7, 0.92, 1), { count: 1, speed: [0, 0], size: [0.3, 0.3], life: [0.6, 0.6], drag: 0, upward: 2 });
    if (en.hp < en.maxHP) bar(en.x, en.y - r * 1.75 - 1.2, Math.max(5, r * 2.2), en.hp / en.maxHP, GREEN);
  }
  /** A slow pulsing glow under a boss. */
  function aura(en, radius, color) {
    const r = radius * (1.3 + 0.1 * Math.sin(time * 4));
    P.oval(g, en.x, en.y + radius * 0.55, r, r * 0.35); P.stroke(g, color, 0.4, 0.6);
  }

  function hero() {
    const x = e.heroX, y = e.heroY, feet = y + 1.6, m = fx.motion("hero", 0), moving = Math.hypot(m.dx, m.dy) > 0.01, facing = Math.cos(e.heroFacing) >= 0 ? 1 : -1;
    // A ring under the Hero so it's easy to find in a crowd.
    const ring = ice ? 2.6 : 4.2;
    P.oval(g, x, feet, ring, ring * 0.38); P.fill(g, tint, 0.18); P.stroke(g, tint, 0.35, 0.85);
    const pose = { facing, step: time * (ice ? 11 : 14), moving, attack: e.swingTimer > 0 ? 1 - e.swingTimer / 0.2 : 0, flash: fx.flash("hero", 0) };
    if (ice) {
      stack(x, feet, 6, pose);
      P.person(g, { body: tint, legs: [0.35, 0.28, 0.22], head: ["furHat", [0.5, 0.36, 0.24]], weapon: ["ax"], bulk: 1.15, beard: [0.55, 0.33, 0.18] }, x, feet, 6, pose);
    } else {
      P.mounted(g, { coat: [0.55, 0.36, 0.2], mane: [0.2, 0.13, 0.08] },
        { body: tint, legs: [0.3, 0.26, 0.24], head: ["plume", P.lighter(tint, 0.2)], weapon: ["bow"], cape: P.darker(tint, 0.35) }, x, feet, 8, 5, pose, tint);
    }
    if (moving && sometimes(12)) fx.burst(x - facing * 1.5, feet, ice ? "#fff" : rgb(0.8, 0.72, 0.55), { count: 1, speed: [1, 3], size: [0.5, 0.7], life: [0.5, 0.5], look: "smoke", drag: 2, upward: 1 });
    bar(x, y - (ice ? 6 : 8), 8, e.heroHP / E.heroMaxHP(e), GREEN);
  }
  /** The Stack: logs and haunches strapped on the Hero's back, piling up. */
  function stack(x, y, h, pose) {
    const bob = pose.moving ? -Math.abs(Math.sin(pose.step)) * 0.05 : 0;
    g.save(); g.translate(x, y); g.scale(h * pose.facing, h);
    for (let k = 0; k < Math.min(E.carried(e), 12); k++) {
      const meat = k >= e.carriedWood, c = meat ? MEAT : [0.58, 0.38, 0.2], lx = -0.42 - (k % 2) * 0.12, ly = -0.5 - Math.floor(k / 2) * 0.1 + bob;
      P.sheenBox(g, lx, ly, 0.28, 0.12, 0.05, c, P.darker(c, 0.5), 0.02);
      if (!meat) { P.oval(g, lx + 0.03, ly + 0.06, 0.04, 0.06); P.fill(g, [0.85, 0.7, 0.48]); }
    }
    g.restore();
  }

  function standing(isScene) {
    const all = [];
    for (const en of e.enemies) if (visible(en.x, en.y, 10)) all.push([en.y, () => enemy(en)]);
    e.trees.forEach((t, i) => { if (visible(t.x, t.y, 12)) all.push([t.y + 1.5, () => tree(t, i)]); });
    for (const v of e.survivors) {
      // Whoever mans a Watchtower is up on it, once there.
      const p = e.pads[v.job];
      if (visible(v.x, v.y, 10) && !(p?.upgrade === "tower" && E.isWorking(e, v.job) && Math.hypot(v.x - p.x, v.y - p.y) < 8)) all.push([v.y, () => survivor(v)]);
    }
    if (!ice) for (const [x, y, k] of spots(PROPS, 14)) { const side = sideOf(x, y); if (isCorner(x, y) || (!isTaken(x, y) && (!side || E.isOpen(e, side)))) all.push([y + 1.5, () => prop(x, y, k)]); }
    e.pads.forEach((p, i) => { if (standsUp(p) && E.isShown(e, p) && visible(p.x, p.y, 14)) all.push([p.y, () => built(p, i)]); });
    if (E.isHeroUp(e) && !isScene) all.push([e.heroY, hero]);
    all.sort((a, b) => a[0] - b[0]).forEach(([, draw]) => draw());
  }

  // MARK: Projectiles

  function projectile(p) {
    const stone = p.kind === "stone", spear = p.kind === "spear", a = Math.atan2(p.ty - p.y, p.tx - p.x), lift = stone ? 2.5 : 0;
    if (stone) P.softShadow(g, p.x, p.y, 1.3, 0.5, 0.35);
    g.save(); g.translate(p.x, p.y - lift); g.rotate(a);
    // A fading streak behind it.
    const back = stone || !spear ? 5 : 6, c = stone ? [0.75, 0.7, 0.62] : p.kind === "enemyArrow" ? [1, 0.23, 0.19] : p.kind === "bolt" ? YELLOW : P.WHITE, w = (stone ? 1.6 : spear ? 0.9 : 0.7) / 2;
    g.beginPath(); g.rect(-back, -w, back, w * 2); P.fillLinear(g, -back, 0, 0, 0, [[c, 0], [c, 0.55]]);
    if (stone) { g.rotate(-a); P.ball(g, 0, 0, 1.4, 1.4, [0.5, 0.47, 0.44], P.gray(0.25), px); }
    else {
      const foe = p.kind === "enemyArrow", bolt = p.kind === "bolt", len = bolt ? 6 : spear ? 3.6 : 2.8, tower = p.kind === "towerArrow";
      P.line(g, -len, 0, 0, 0); P.stroke(g, foe ? [0.3, 0.1, 0.1] : spear ? [0.5, 0.33, 0.17] : tower ? P.gray(0.25) : [0.45, 0.28, 0.12], Math.max(1.2 * px, 0.35), 1, "round");
      P.poly(g, [0.7, 0], [0, 0.35], [0, -0.35]); P.fill(g, foe ? [0.9, 0.3, 0.25] : P.gray(0.83));
      if (!spear) for (const side of [-1, 1]) { P.poly(g, [-len, 0], [-len - 0.6, side * 0.45], [-len + 0.6, 0]); P.fill(g, foe ? [1, 0.23, 0.19] : tower ? P.WHITE : tint); }
    }
    g.restore();
  }

  // MARK: Night and weather, in screen space

  /** Darkness everywhere but the firelight around the Base, which flickers. It gathers over the day's last seconds. */
  function weather(w, h) {
    const dark = E.isNight(e) ? 1 : Math.max(0, 1 - e.nextWaveIn / 8) * 0.6;
    if (dark > 0) {
      const r = (E.warmth(e) + 14) * s * (1 + Math.sin(time * 9) * 0.015 + Math.sin(time * 23) * 0.01), night = [0.03, 0.05, 0.18];
      g.beginPath(); g.rect(0, 0, w, h); P.fillRadial(g, (BX - cam.ox) * s, (BY - cam.oy) * s, r, [[night, 0], [night, 0], [night, 0.55 * dark]]);
    }
    g.beginPath();
    for (const [n, m] of SNOW) {
      const x = (n * w + Math.sin(time * 0.8 + m * 40) * 12 + w) % w, y = ((time * (18 + n * 26) + m * h * 3) % (h + 10)) - 5, r = 1 + n * 1.4;
      g.moveTo(x + r, y); g.arc(x, y, r, 0, TAU);
    }
    P.fill(g, P.WHITE, E.isNight(e) ? 0.6 : 0.85);
  }

  /** Draws one frame: camera is { ox, oy, vw, vh } in field units, scale is pixels a unit, and top is how much the numbers cover. */
  return function paint(ctx, engine, camera, scale, seconds, width, height, top = 0, isScene = false) {
    g = ctx; e = engine; cam = camera; s = scale; px = 1 / s; dt = seconds; time = fx.time; BX = E.baseX(e); BY = E.baseY(e);
    if (!isScene) watch();
    const [sx, sy] = fx.offset(s);
    g.save(); g.translate(sx - cam.ox * s, sy - cam.oy * s);
    g.save(); g.scale(s, s);
    ground(); if (!isScene) pads(); base();
    for (const p of e.pickups) if (visible(p.x, p.y)) pickup(p);
    standing(isScene);
    for (const p of e.projectiles) if (visible(p.x, p.y)) projectile(p);
    g.restore();
    fx.draw(g, s);
    if (!ice) { g.save(); g.scale(s, s); fog(); g.restore(); }
    g.restore();
    if (ice) weather(width, height);
    if (!isScene) pointers(width, height, top);
  };
}
