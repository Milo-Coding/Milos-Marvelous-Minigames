// Draws the field of Bow Rider and Ice Survive: the ground, the Base, Pads,
// Trees, enemies and the Hero (a port of the iOS FieldPainter). Everything is
// drawn in field units; `px` is one pixel in those units.
import { rgb } from "./fx.js";
import { roundRect } from "../core/ui.js";
import * as P from "./sprites.js";
import * as E from "./heroDefenseEngine.js";

const TAU = Math.PI * 2, { BX, BY } = E;
const ICON = { archers: "🏹", catapult: "🪨", frost: "❄️", walls: "🛡️", hero: "🐎", tower: "🗼", base: "🏠", repair: "🔨", barricade: "🧱", post: "🔱" };
const ENEMY = {
  raider: [0.8, 0.25, 0.22], runner: [0.95, 0.55, 0.2], brute: [0.5, 0.2, 0.22], warlord: [0.4, 0.16, 0.52],
  wolf: [0.55, 0.57, 0.62], bear: [0.45, 0.3, 0.19], greatBear: [0.92, 0.93, 0.96],
};
const WOOD = [0.6, 0.4, 0.22], BARK = [0.36, 0.22, 0.11], MEAT = [0.8, 0.28, 0.22], ORANGE = [1, 0.58, 0], YELLOW = [1, 0.84, 0.04], CYAN = [0.35, 0.78, 0.98], GREEN = [0.2, 0.78, 0.35];

const scatter = (n) => Array.from({ length: n }, () => [Math.random() * E.W, Math.random() * E.H, Math.random()]);
/** Fixed spots, so the ground shows movement: grass tufts or snow ridges, soft patches, and flowers, pebbles and glints. */
const TUFTS = scatter(520), PATCHES = scatter(70), SPECKS = scatter(260);
const SNOW = Array.from({ length: 60 }, () => [Math.random(), Math.random()]);

export function fieldPainter({ ice, tint: tintText, fx }) {
  const tint = P.toColor(tintText);
  let g, e, cam, s, px, time, dt;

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

  /** The ground that never changes, drawn once per scale: patches, flowers and pebbles, and the trodden yard. */
  let still = null, stillScale = 0;
  function stillGround() {
    if (stillScale === s) return still;
    stillScale = s;
    const live = g, k = s * Math.min(2, window.devicePixelRatio || 1);
    still = document.createElement("canvas"); still.width = Math.round(E.W * k); still.height = Math.round(E.H * k);
    g = still.getContext("2d"); g.scale(k, k);
    g.beginPath(); g.rect(0, 0, E.W, E.H); P.fill(g, ice ? [0.92, 0.95, 0.99] : [0.43, 0.67, 0.33]);
    for (const [x, y, n] of PATCHES) {
      const r = 8 + n * 10, c = ice ? (n > 0.5 ? [0.78, 0.86, 0.96] : P.WHITE) : n > 0.5 ? [0.36, 0.58, 0.27] : [0.52, 0.74, 0.38];
      g.save(); g.translate(x, y); g.scale(1, 0.7); P.oval(g, 0, 0, r, r); P.fillRadial(g, 0, 0, r, [[c, 0.55], [c, 0]]); g.restore();
    }
    for (const [x, y, n] of SPECKS) {
      if (ice) {
        if (n < 0.6) { P.oval(g, x, y, 0.22, 0.22); P.fill(g, P.WHITE); } else P.ball(g, x, y, 0.7, 0.45, [0.55, 0.6, 0.68]);
      } else if (n < 0.35) P.ball(g, x, y, 0.55, 0.38, [0.62, 0.6, 0.56]);
      else {
        P.star(g, x, y, 0.45, 0.2, 5); P.fill(g, n < 0.6 ? P.WHITE : n < 0.8 ? [1, 0.85, 0.3] : [0.95, 0.55, 0.75]);
        P.oval(g, x, y, 0.15, 0.15); P.fill(g, [0.95, 0.7, 0.2]);
      }
    }
    // A trodden yard around the Base.
    const yard = ice ? [0.72, 0.74, 0.8] : [0.72, 0.6, 0.4];
    P.oval(g, BX, BY, E.HOME_R, E.HOME_R); P.fillRadial(g, BX, BY, E.HOME_R, [[yard, 0.75], [yard, 0.7], [yard, 0.65], [yard, 0.6], [yard, 0]]);
    g.beginPath(); g.rect(0, 0, E.W, E.H); P.stroke(g, P.BLACK, 3, 0.18); P.stroke(g, P.BLACK, 2 * px, 0.3);
    g = live;
    return still;
  }

  function ground() {
    const { ox, oy, vw, vh } = cam;
    g.beginPath(); g.rect(ox - 5, oy - 5, vw + 10, vh + 10); P.fill(g, ice ? [0.36, 0.46, 0.56] : [0.16, 0.29, 0.16]);
    g.drawImage(stillGround(), 0, 0, E.W, E.H);
    // Tufts: three blades of swaying grass, or a little drift ridge in the snow.
    for (const dark of [true, false]) {
      g.beginPath();
      for (const [x, y, k] of TUFTS) {
        if (k > 0.5 !== dark || !visible(x, y)) continue;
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

  // MARK: Pads

  const standsUp = (p) => (p.upgrade === "barricade" || p.upgrade === "post") && p.level > 0;
  function priceTag(p, y) {
    const price = E.price(e, p);
    text(price ? `${price.amount - p.paid} ${price.resource}` : "MAX", p.x, y, 2.2, 900, ice ? rgb(0.2, 0.25, 0.35) : "#fff", true);
  }
  function paidArc(p) {
    const price = E.price(e, p);
    if (!price || p.paid <= 0) return;
    g.beginPath(); g.arc(p.x, p.y, E.PAD_R, -Math.PI / 2, -Math.PI / 2 + (TAU * p.paid) / price.amount);
    P.stroke(g, ORANGE, 8 * px, 0.5, "round"); P.stroke(g, YELLOW, 4 * px, 1, "round");
  }
  function pads() {
    for (const p of e.pads) {
      if (standsUp(p) || !visible(p.x, p.y, 10)) continue;
      const locked = p.unlockAt > E.level(e, "base"), r = E.PAD_R, stone = ice ? [0.78, 0.83, 0.9] : [0.86, 0.83, 0.76];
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
      text(locked ? "🔒" : ice && p.upgrade === "hero" ? "🚶" : ICON[p.upgrade], p.x, p.y - 0.8, 2.8, 400, "#000");
      const caption = locked ? `Base ${p.unlockAt}` : p.upgrade === "repair" ? "Repair" : p.level > 0 ? `Lv ${p.level}` : p.upgrade === "barricade" || p.upgrade === "post" ? "Build" : "New";
      text(caption, p.x, p.y + 2.8, 1.9, 700, "rgba(0,0,0,.7)");
      if (!locked) priceTag(p, p.y - r - 2);
    }
  }

  /** A built Barricade (a short wall of stakes) or Spear Post, still open to upgrades. */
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
      // A wooden platform with crossed spears.
      P.softShadow(g, p.x, p.y + 0.6, 3.8, 1.6, 0.3);
      P.sheenBox(g, p.x - 3.2, p.y - 2.8, 6.4, 3.2, 0.6, WOOD, BARK, 1.2 * px);
      for (const side of [-1, 1]) {
        P.line(g, p.x - side * 2.4, p.y - 1, p.x + side * 2.2, p.y - 7); P.stroke(g, BARK, 0.4, 1, "round");
        P.oval(g, p.x + side * 2.2, p.y - 7, 0.5, 0.5); P.fill(g, P.gray(0.85));
      }
      P.ball(g, p.x, p.y - 3.2, 1.1, 1.1, tint, P.WHITE, px);
    }
    paidArc(p);
    text(`Lv ${p.level}`, p.x, p.y + 2.2, 1.8, 700, P.css(BARK));
    priceTag(p, p.y - 8.5);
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
    const r = E.BASE_R, flash = fx.flash("base", 0) * 0.6;
    P.softShadow(g, BX + 1, BY + 2, r * 1.15, r * 1.05, 0.35);
    if (ice) camp(r, flash); else keep(r, flash);
    bar(BX, BY - r - 3, 16, e.baseHP / E.baseMaxHP(e), ORANGE);
  }
  /** A cone seen from above, lit from the top left. */
  function cone(x, y, r, sides, tip, c, contrast, edge) {
    for (let k = 0; k < sides; k++) {
      const a = (k / sides) * TAU, b = ((k + 1) / sides) * TAU, lit = Math.cos((a + b) / 2 + 2.3);
      P.poly(g, [x, y - tip], [x + Math.cos(a) * r, y + Math.sin(a) * r], [x + Math.cos(b) * r, y + Math.sin(b) * r]);
      P.fill(g, P.mix(c, lit > 0 ? P.WHITE : P.BLACK, Math.abs(lit) * contrast));
      if (edge) P.stroke(g, edge, 0.6 * px);
    }
  }
  /** Bow Rider's Base: a round stone keep with battlements and a roofed tower. */
  function keep(r, flash) {
    const stone = P.mix([0.62, 0.62, 0.66], P.WHITE, flash), edge = P.darker(stone, 0.5);
    P.ball(g, BX, BY, r, r, stone, edge, 0.5);
    P.oval(g, BX, BY, r * 0.74, r * 0.74); P.fill(g, [0.6, 0.55, 0.45]); P.stroke(g, P.BLACK, 0.4, 0.25);
    for (let k = 0; k < 24; k++) { const a = (k / 24) * TAU, c = Math.cos(a) * r, d = Math.sin(a) * r; P.line(g, BX + c * 0.76, BY + d * 0.76, BX + c * 0.98, BY + d * 0.98); P.stroke(g, P.darker(stone, 0.35), 0.8 * px); }
    for (let k = 0; k < 12; k++) { const a = (k / 12) * TAU; P.sheenBox(g, BX + Math.cos(a) * r * 0.92 - 1.1, BY + Math.sin(a) * r * 0.92 - 1.1, 2.2, 2.2, 0.25, P.lighter(stone, 0.1), edge, 0.8 * px); }
    P.ball(g, BX, BY, r * 0.42, r * 0.42, P.lighter(stone, 0.1), edge, px);
    cone(BX, BY, r * 0.36, 8, 1, tint, 0.3);
    flag(-9);
  }
  /** Ice Survive's Base: a ring of upright logs around a hide tent and a fire. */
  function camp(r, flash) {
    const log = P.mix([0.6, 0.42, 0.25], P.WHITE, flash), x = BX + r * 0.35, y = BY + r * 0.3;
    P.oval(g, BX, BY, r, r); P.fill(g, [0.82, 0.84, 0.88]);
    const glow = 0.65 + 0.15 * Math.sin(time * 11) + 0.1 * Math.sin(time * 17);
    P.oval(g, x, y, r * 0.9, r * 0.9); P.fillRadial(g, x, y, r * 0.9, [[ORANGE, glow], [ORANGE, 0]]);
    cone(BX - r * 0.2, BY - r * 0.1, r * 0.45, 6, 1.2, [0.78, 0.62, 0.42], 0.25, [0.45, 0.32, 0.2]);
    for (const a of [0.4, -0.4]) { const c = Math.cos(a) * 1.6, d = Math.sin(a) * 0.6; P.line(g, x - c, y - d, x + c, y + d); P.stroke(g, [0.4, 0.25, 0.12], 0.7, 1, "round"); }
    [[1, 0.23, 0.19], ORANGE, YELLOW].forEach((c, k) => {
      const w = 1 - k * 0.28, lick = Math.sin(time * (9 + k * 3)) * 0.25;
      g.beginPath(); g.moveTo(x - 1.1 * w, y); g.quadraticCurveTo(x - 1.1 * w, y - 1.6 * w, x + lick, y - 2.8 * w); g.quadraticCurveTo(x + 1.1 * w, y - 1.6 * w, x + 1.1 * w, y); g.closePath(); P.fill(g, c, 0.95);
    });
    if (sometimes(8)) fx.burst(x + Math.random() - 0.5, y - 1.5, "#ff9500", { count: 1, speed: [0, 1.5], size: [0.15, 0.3], life: [0.6, 1.1], drag: 0.5, upward: 6 });
    // The palisade: snowy log ends round the edge.
    for (let k = 0; k < 22; k++) {
      const a = (k / 22) * TAU, lx = BX + Math.cos(a) * r * 0.95, ly = BY + Math.sin(a) * r * 0.95;
      P.ball(g, lx, ly, 1.25, 1.25, log, P.darker(log, 0.55), 0.8 * px);
      P.oval(g, lx, ly, 0.55, 0.55); P.stroke(g, P.darker(log), 0.6 * px);
      P.oval(g, lx, ly - 0.8, 0.88, 0.44); P.fill(g, P.WHITE, 0.85);
    }
    flag(-8);
  }
  /** A pole with a flag that ripples in the wind. */
  function flag(top) {
    P.line(g, BX, BY - 1, BX, BY + top); P.stroke(g, [0.3, 0.22, 0.15], 0.35, 1, "round");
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
    else if (en.kind === "warlord") {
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

  function standing() {
    const all = [];
    for (const en of e.enemies) if (visible(en.x, en.y, 10)) all.push([en.y, () => enemy(en)]);
    e.trees.forEach((t, i) => { if (visible(t.x, t.y, 12)) all.push([t.y + 1.5, () => tree(t, i)]); });
    e.pads.forEach((p, i) => { if (standsUp(p) && visible(p.x, p.y, 12)) all.push([p.y, () => built(p, i)]); });
    if (E.isHeroUp(e)) all.push([e.heroY, hero]);
    all.sort((a, b) => a[0] - b[0]).forEach(([, draw]) => draw());
  }

  // MARK: Projectiles

  function projectile(p) {
    const stone = p.kind === "stone", spear = p.kind === "spear", a = Math.atan2(p.ty - p.y, p.tx - p.x), lift = stone ? 2.5 : 0;
    if (stone) P.softShadow(g, p.x, p.y, 1.3, 0.5, 0.35);
    g.save(); g.translate(p.x, p.y - lift); g.rotate(a);
    // A fading streak behind it.
    const back = stone || !spear ? 5 : 6, c = stone ? [0.75, 0.7, 0.62] : P.WHITE, w = (stone ? 1.6 : spear ? 0.9 : 0.7) / 2;
    g.beginPath(); g.rect(-back, -w, back, w * 2); P.fillLinear(g, -back, 0, 0, 0, [[c, 0], [c, 0.55]]);
    if (stone) { g.rotate(-a); P.ball(g, 0, 0, 1.4, 1.4, [0.5, 0.47, 0.44], P.gray(0.25), px); }
    else {
      const len = spear ? 3.6 : 2.8, tower = p.kind === "towerArrow";
      P.line(g, -len, 0, 0, 0); P.stroke(g, spear ? [0.5, 0.33, 0.17] : tower ? P.gray(0.25) : [0.45, 0.28, 0.12], Math.max(1.2 * px, 0.35), 1, "round");
      P.poly(g, [0.7, 0], [0, 0.35], [0, -0.35]); P.fill(g, P.gray(0.83));
      if (!spear) for (const side of [-1, 1]) { P.poly(g, [-len, 0], [-len - 0.6, side * 0.45], [-len + 0.6, 0]); P.fill(g, tower ? P.WHITE : tint); }
    }
    g.restore();
  }

  // MARK: Night and weather, in screen space

  /** Darkness everywhere but the firelight around the Base, which flickers. It gathers over the day's last seconds. */
  function weather(w, h) {
    const dark = E.isNight(e) ? 1 : Math.max(0, 1 - e.nextWaveIn / 8) * 0.6;
    if (dark > 0) {
      const r = (E.HOME_R + 20) * s * (1 + Math.sin(time * 9) * 0.015 + Math.sin(time * 23) * 0.01), night = [0.03, 0.05, 0.18];
      g.beginPath(); g.rect(0, 0, w, h); P.fillRadial(g, (BX - cam.ox) * s, (BY - cam.oy) * s, r, [[night, 0], [night, 0], [night, 0.48 * dark]]);
    }
    g.beginPath();
    for (const [n, m] of SNOW) {
      const x = (n * w + Math.sin(time * 0.8 + m * 40) * 12 + w) % w, y = ((time * (18 + n * 26) + m * h * 3) % (h + 10)) - 5, r = 1 + n * 1.4;
      g.moveTo(x + r, y); g.arc(x, y, r, 0, TAU);
    }
    P.fill(g, P.WHITE, E.isNight(e) ? 0.6 : 0.85);
  }

  /** Draws one frame: `camera` is { ox, oy, vw, vh } in field units, `scale` is pixels a unit. */
  return function paint(ctx, engine, camera, scale, seconds, width, height) {
    g = ctx; e = engine; cam = camera; s = scale; px = 1 / s; dt = seconds; time = fx.time;
    watch();
    const [sx, sy] = fx.offset(s);
    g.save(); g.translate(sx - cam.ox * s, sy - cam.oy * s);
    g.save(); g.scale(s, s);
    ground(); pads(); base();
    for (const p of e.pickups) if (visible(p.x, p.y)) pickup(p);
    standing();
    for (const p of e.projectiles) if (visible(p.x, p.y)) projectile(p);
    g.restore();
    fx.draw(g, s);
    g.restore();
    if (ice) weather(width, height);
  };
}
