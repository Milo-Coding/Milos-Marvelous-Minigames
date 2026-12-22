// Small standing figures drawn in code, shared by the action Minigames (a
// port of the iOS Sprites). Each is seen from the side, a little from above,
// standing on its feet. Colors here are [r, g, b], each 0 to 1.
import { roundRect } from "../core/ui.js";

const TAU = Math.PI * 2;
export const WHITE = [1, 1, 1], BLACK = [0, 0, 0], GOLD = [1, 0.8, 0.2];
const INK = [0.13, 0.1, 0.12];
export const gray = (v) => [v, v, v];
export const mix = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
export const lighter = (c, by = 0.3) => mix(c, WHITE, by);
export const darker = (c, by = 0.3) => mix(c, BLACK, by);
export const css = (c, a = 1) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${a})`;
/** An "rgb(…)" or "#rrggbb" string as [r, g, b]. */
export function toColor(s) {
  if (s[0] === "#") { const n = parseInt(s.slice(1), 16); return [(n >> 16) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255]; }
  return s.match(/[\d.]+/g).slice(0, 3).map((v) => v / 255);
}

// MARK: Painting helpers. Each fills the current path, or makes a simple one.

export function oval(g, x, y, rx, ry) { g.beginPath(); g.ellipse(x, y, Math.max(0, rx), Math.max(0, ry), 0, 0, TAU); }
export function poly(g, ...pts) { g.beginPath(); pts.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); g.closePath(); }
export function line(g, x1, y1, x2, y2) { g.beginPath(); g.moveTo(x1, y1); g.lineTo(x2, y2); }
export function fill(g, c, a = 1) { g.fillStyle = css(c, a); g.fill(); }
export function stroke(g, c, width, a = 1, cap = "butt") { g.strokeStyle = css(c, a); g.lineWidth = width; g.lineCap = cap; g.stroke(); }
/** Fills with a gradient that runs from (x1, y1) to (x2, y2); each stop is [color, alpha]. */
export function fillLinear(g, x1, y1, x2, y2, stops) { g.fillStyle = addStops(g.createLinearGradient(x1, y1, x2, y2), stops); g.fill(); }
export function fillRadial(g, x, y, r, stops) { g.fillStyle = addStops(g.createRadialGradient(x, y, 0, x, y, Math.max(0.0001, r)), stops); g.fill(); }
function addStops(grad, stops) { stops.forEach(([c, a = 1], i) => grad.addColorStop(i / (stops.length - 1), css(c, a))); return grad; }
/** Lit from the top left, like a ball. The path should fill the oval at (x, y). */
export function shaded(g, x, y, rx, ry, c, outline, width = 1) {
  fillRadial(g, x - rx * 0.3, y - ry * 0.4, Math.max(rx, ry) * 1.7, [[lighter(c, 0.35)], [c], [darker(c, 0.3)]]);
  if (outline) stroke(g, outline, width, 0.85);
}
export function ball(g, x, y, rx, ry, c, outline, width) { oval(g, x, y, rx, ry); shaded(g, x, y, rx, ry, c, outline, width); }
/** Lighter at the top (y1), darker at the bottom (y2). */
export function sheen(g, y1, y2, c, outline, width = 1) {
  fillLinear(g, 0, y1, 0, y2, [[lighter(c, 0.25)], [c], [darker(c, 0.25)]]);
  if (outline) stroke(g, outline, width, 0.85);
}
export function sheenBox(g, x, y, w, h, r, c, outline, width) { roundRect(g, x, y, w, h, r); sheen(g, y, y + h, c, outline, width); }
export function softShadow(g, x, y, rx, ry, alpha = 0.25) {
  g.save(); g.translate(x, y); g.scale(1, ry / Math.max(0.001, rx));
  oval(g, 0, 0, rx, rx); fillRadial(g, 0, 0, rx, [[BLACK, alpha], [BLACK, alpha * 0.6], [BLACK, 0]]);
  g.restore();
}
/** A rounded health bar with an outline; red when nearly empty. */
export function lifeBar(g, x, y, w, h, fraction, c) {
  const f = Math.max(0, Math.min(1, fraction)), col = f < 0.3 ? [1, 0.23, 0.19] : c;
  roundRect(g, x - 1, y - 1, w + 2, h + 2, h / 2 + 1); fill(g, BLACK, 0.55);
  if (f > 0) { roundRect(g, x, y, w * f, h, h / 2); fillLinear(g, 0, y, 0, y + h, [[lighter(col, 0.35)], [col], [darker(col, 0.15)]]); }
}
export function star(g, x, y, outer, inner, points) {
  g.beginPath();
  for (let i = 0; i < points * 2; i++) { const a = -Math.PI / 2 + (i * Math.PI) / points, r = i % 2 ? inner : outer; g.lineTo(x + Math.cos(a) * r, y + Math.sin(a) * r); }
  g.closePath();
}

// MARK: Poses

/**
 * facing: 1 right, -1 left; step: the walk cycle in radians (legs only move
 * while `moving`); attack: 0 at rest to 1 mid-strike; flash: 0 to 1, washes
 * the figure white; chill: 0 to 1, washes it ice blue.
 */
const poseOf = (p) => ({ facing: 1, step: 0, moving: false, attack: 0, flash: 0, chill: 0, ...p });
function toner(pose) {
  if (!pose.flash && !pose.chill) return (c) => c;
  return (c) => mix(mix(c, [0.6, 0.85, 1], 0.45 * pose.chill), WHITE, 0.7 * pose.flash);
}

// MARK: People

const SKIN = [0.96, 0.78, 0.62], LEGS = [0.3, 0.24, 0.22], LINE = 0.035;

/**
 * Draws a person `h` tall with their feet at (x, y). `p` says what they look
 * like: body, skin, legs, eyes, beard, cape, shield and towerShield are
 * colors; bulk is how broad they are; head is [kind, color] and weapon is
 * [kind, color], each with the kinds below.
 */
export function person(g, p, x, y, h, pose, shadow = true) {
  pose = poseOf(pose);
  const t = toner(pose), bulk = p.bulk ?? 1, w = 0.22 * bulk, skin = t(p.skin ?? SKIN), legs = p.legs ?? LEGS, ink = t(INK);
  if (shadow) softShadow(g, x, y + h * 0.01, h * 0.3 * bulk, h * 0.08);
  const swing = Math.sin(pose.step), bob = pose.moving ? -Math.abs(swing) * 0.05 : Math.sin(pose.step * 0.5) * 0.012;
  g.save();
  g.translate(x, y); g.scale(h * pose.facing, h);

  if (p.cape) {
    g.beginPath(); g.moveTo(-w * 0.6, -0.68 + bob);
    g.quadraticCurveTo(-w - 0.12, -0.45, -w - 0.14 - swing * 0.03, -0.08);
    g.lineTo(w * 0.3, -0.12); g.closePath();
    fill(g, t(darker(p.cape, 0.15))); stroke(g, ink, LINE, 0.85);
  }
  for (const side of [-1, 1]) {
    const s = pose.moving ? Math.sin(pose.step + (side > 0 ? 0 : Math.PI)) : 0, lift = Math.max(0, s) * 0.05, lx = side * w * 0.42 + s * 0.07;
    roundRect(g, lx - 0.065 * bulk, -0.32 + bob, 0.13 * bulk, 0.3 - lift, 0.05);
    fill(g, t(side > 0 ? legs : darker(legs, 0.2))); stroke(g, ink, LINE, 0.85);
    roundRect(g, lx - 0.07 * bulk, -0.08 - lift, 0.17 * bulk, 0.08, 0.035); fill(g, t(darker(legs, 0.45)));
  }
  // Body and belt.
  sheenBox(g, -w, -0.7 + bob, w * 2, 0.42, 0.13 * Math.min(1.4, bulk), t(p.body), ink, LINE);
  g.fillStyle = css(t(darker(p.body, 0.45))); g.fillRect(-w + 0.02, -0.4 + bob, w * 2 - 0.04, 0.05);
  roundRect(g, w * 0.3, -0.41 + bob, 0.07, 0.07, 0.015); fill(g, t([0.95, 0.8, 0.3]));
  // Back hand.
  oval(g, -w - 0.02, -0.45 + bob + (pose.moving ? swing * 0.04 : 0), 0.06, 0.06); fill(g, skin);

  // Head.
  const hx = 0.02, hy = -0.86 + bob, hr = 0.2, [headKind, headColor] = p.head ?? ["bare"];
  if (headKind === "hood") ball(g, hx - 0.02, hy + 0.01, hr + 0.05, hr + 0.06, t(darker(headColor, 0.15)), ink, LINE);
  ball(g, hx, hy, hr, hr, skin, ink, LINE);
  if (p.beard) {
    g.beginPath(); g.moveTo(hx - 0.1, hy + 0.08); g.quadraticCurveTo(hx + 0.08, hy + 0.36, hx + 0.2, hy + 0.02); g.closePath(); fill(g, t(p.beard));
  }
  for (const ex of [0.06, 0.15]) { oval(g, hx + ex, hy - 0.005, 0.028, 0.035); fill(g, t(p.eyes ?? INK)); }
  drawHead(g, headKind, headColor, hx, hy, hr, t, ink);

  // Weapon and shields in the front hand.
  const fx = w + 0.04, fy = -0.47 + bob - (pose.moving ? swing * 0.04 : 0);
  if (p.weapon) drawWeapon(g, p.weapon[0], p.weapon[1], fx, fy, pose.attack, t, ink);
  oval(g, fx, fy, 0.065, 0.065); fill(g, skin); stroke(g, ink, LINE * 0.7, 0.85);
  if (p.shield) {
    const sx = w * 0.25 + 0.15, sy = -0.47 + bob;
    ball(g, sx, sy, 0.15, 0.15, t(p.shield), ink, LINE); oval(g, sx, sy, 0.05, 0.05); fill(g, t(gray(0.85)));
  }
  if (p.towerShield) {
    const sx = w * 0.35, sy = -0.78 + bob;
    sheenBox(g, sx, sy, 0.26, 0.62, 0.07, t(p.towerShield), ink, LINE);
    roundRect(g, sx + 0.035, sy + 0.035, 0.19, 0.55, 0.05); stroke(g, t([0.95, 0.82, 0.4]), 0.025);
    g.beginPath(); g.moveTo(sx + 0.06, sy + 0.28); g.lineTo(sx + 0.13, sy + 0.37); g.lineTo(sx + 0.2, sy + 0.28); stroke(g, WHITE, 0.04, 0.85, "round");
  }
  g.restore();
}

function drawHead(g, kind, c, x, y, r, t, ink) {
  if (kind === "bare") {
    g.beginPath(); g.arc(x, y, r, Math.PI, (330 / 180) * Math.PI); g.closePath(); fill(g, t([0.35, 0.22, 0.14]));
  } else if (kind === "helmet") {
    g.beginPath(); g.arc(x, y - 0.07, r + 0.025, Math.PI, TAU); g.closePath(); sheen(g, y - r, y, t(c), ink, LINE);
    roundRect(g, x - r - 0.03, y - 0.1, r * 2 + 0.06, 0.055, 0.03); fill(g, t(darker(c, 0.3)));
  } else if (kind === "plume") {
    drawHead(g, "helmet", gray(0.72), x, y, r, t, ink);
    g.beginPath(); g.moveTo(x, y - r); g.quadraticCurveTo(x - 0.08, y - r - 0.2, x - 0.24, y - r + 0.04); g.quadraticCurveTo(x - 0.1, y - r - 0.04, x, y - r); fill(g, t(c));
  } else if (kind === "hood") {
    g.beginPath(); g.arc(x - 0.02, y + 0.02, r + 0.04, (160 / 180) * Math.PI, (345 / 180) * Math.PI);
    g.quadraticCurveTo(x + 0.02, y - 0.16, x - r - 0.02, y - 0.02); g.closePath(); sheen(g, y - r, y, t(c), ink, LINE);
  } else if (kind === "horns") {
    for (const s of [-1, 1]) {
      g.beginPath(); g.moveTo(x + s * 0.12, y - 0.12); g.quadraticCurveTo(x + s * 0.3, y - 0.12, x + s * 0.3, y - 0.34); g.lineTo(x + s * 0.06, y - 0.17); g.closePath();
      fill(g, t([0.95, 0.9, 0.78])); stroke(g, ink, LINE * 0.7, 0.85);
    }
    drawHead(g, "helmet", c, x, y, r, t, ink);
  } else if (kind === "furHat") {
    const w = r * 2 + 0.06;
    sheenBox(g, x - w / 2, y - r - 0.08, w, r + 0.06, 0.1, t(c), ink, LINE);
    roundRect(g, x - w / 2 - 0.02, y - 0.09, w + 0.04, 0.09, 0.045); fill(g, t([0.93, 0.9, 0.84]));
  } else if (kind === "bandana") {
    roundRect(g, x - r, y - 0.13, r * 2, 0.08, 0.03); fill(g, t(c));
    poly(g, [x - r, y - 0.11], [x - r - 0.14, y - 0.04], [x - r - 0.1, y - 0.15]); fill(g, t(c));
  } else if (kind === "crown") crown(g, x, y - r - 0.02, 0.34, t);
}

/** A gold crown with three points, `w` wide, its band centered on (x, y). */
export function crown(g, x, y, w, t = (c) => c) {
  const h = w * 0.6;
  poly(g, [x - w / 2, y + h * 0.25], [x - w / 2, y - h * 0.6], [x - w / 4, y - h * 0.15], [x, y - h * 0.8], [x + w / 4, y - h * 0.15], [x + w / 2, y - h * 0.6], [x + w / 2, y + h * 0.25]);
  sheen(g, y - h * 0.8, y + h * 0.25, t(GOLD), t([0.55, 0.35, 0.05]), w * 0.06);
  oval(g, x, y - h * 0.05 + w * 0.07, w * 0.07, w * 0.07); fill(g, t([0.9, 0.15, 0.25]));
}

function drawWeapon(g, kind, c, x, y, attack, t, ink) {
  const wood = [0.5, 0.32, 0.17], steel = [0.82, 0.85, 0.9];
  g.save();
  g.translate(x, y);
  g.rotate(-0.5 + attack * 1.9); // Raised back at rest, swung forward and down on a strike.
  if (kind === "sword" || kind === "dagger") {
    const len = kind === "sword" ? 0.42 : 0.24;
    sheenBox(g, -0.035, -len, 0.07, len, 0.03, t(steel), ink, LINE * 0.7);
    roundRect(g, -0.09, -0.03, 0.18, 0.05, 0.02); fill(g, t([0.85, 0.65, 0.2]));
  } else if (kind === "club") {
    g.beginPath(); g.moveTo(-0.03, 0.05); g.lineTo(-0.07, -0.4); g.quadraticCurveTo(0, -0.52, 0.07, -0.4); g.lineTo(0.03, 0.05); g.closePath();
    sheen(g, -0.5, 0.05, t(wood), ink, LINE);
  } else if (kind === "ax") {
    roundRect(g, -0.025, -0.45, 0.05, 0.5, 0.02); fill(g, t(wood));
    g.beginPath(); g.moveTo(0, -0.44); g.quadraticCurveTo(0.12, -0.5, 0.2, -0.48); g.quadraticCurveTo(0.25, -0.38, 0.2, -0.28); g.quadraticCurveTo(0.12, -0.3, 0, -0.32); g.closePath();
    sheen(g, -0.5, -0.28, t(steel), ink, LINE * 0.8);
  } else if (kind === "spear") {
    roundRect(g, -0.02, -0.6, 0.04, 0.75, 0.02); fill(g, t(wood));
    poly(g, [0, -0.75], [0.05, -0.6], [-0.05, -0.6]); fill(g, t(steel));
  } else if (kind === "staff") {
    roundRect(g, -0.025, -0.55, 0.05, 0.7, 0.02); fill(g, t(wood));
    oval(g, 0, -0.6, 0.14, 0.14); fillRadial(g, 0, -0.6, 0.15, [[c, 0.6], [c, 0]]);
    ball(g, 0, -0.6, 0.08, 0.08, t(c));
  } else if (kind === "bow") {
    g.beginPath(); g.moveTo(0.02, -0.3); g.quadraticCurveTo(0.26, 0, 0.02, 0.3); stroke(g, t(darker(wood, 0.1)), 0.05, 1, "round");
    g.beginPath(); g.moveTo(0.02, -0.3); g.lineTo(0.02 - attack * 0.08, 0); g.lineTo(0.02, 0.3); stroke(g, t(gray(0.95)), 0.015);
  } else if (kind === "bomb") {
    ball(g, 0.11, -0.11, 0.11, 0.11, t(gray(0.25)), ink, LINE);
    g.beginPath(); g.moveTo(0.15, -0.21); g.quadraticCurveTo(0.24, -0.22, 0.24, -0.3); stroke(g, t([0.8, 0.7, 0.5]), 0.025);
    oval(g, 0.24, -0.3, 0.04, 0.04); fill(g, [1, 0.84, 0.04]); oval(g, 0.24, -0.3, 0.025, 0.025); fill(g, WHITE);
  }
  g.restore();
}

// MARK: Animals

/**
 * Draws an animal side-on, `len` from nose to tail, with its feet at (x, y).
 * `a`: kind ("wolf", "hound", "bear" or "horse") and the colors coat, belly,
 * collar and mane.
 */
export function animal(g, a, x, y, len, pose, shadow = true) {
  pose = poseOf(pose);
  const t = toner(pose), ink = t(INK), W = 0.03, bear = a.kind === "bear", horse = a.kind === "horse", coat = t(a.coat);
  if (shadow) softShadow(g, x, y + len * 0.01, len * 0.5, len * 0.09);
  const legH = bear ? 0.2 : horse ? 0.36 : 0.26;
  const bob = pose.moving ? -Math.abs(Math.sin(pose.step)) * 0.04 : Math.sin(pose.step * 0.5) * 0.01;
  const top = -legH - (bear ? 0.34 : horse ? 0.28 : 0.22) + bob, bodyH = -top - legH + 0.06, mid = top + bodyH / 2;
  const mane = t(a.mane ?? darker(a.coat, 0.4));
  g.save();
  g.translate(x, y); g.scale(len * pose.facing, len);
  // Tail.
  const wag = Math.sin(pose.step * (pose.moving ? 1 : 0.6)) * 0.05;
  g.beginPath(); g.moveTo(-0.36, top + 0.06);
  if (horse) { g.quadraticCurveTo(-0.56, top, -0.52, top + 0.35 + wag); stroke(g, mane, 0.07, 1, "round"); }
  else if (!bear) { g.quadraticCurveTo(-0.52, top + 0.12, -0.6, top - 0.05 + wag); stroke(g, t(darker(a.coat, 0.1)), 0.08, 1, "round"); }
  // Legs: the far pair darker, then the near pair.
  for (const [pass, shade] of [[0, 0.45], [1, 0.15]]) [-0.28, 0.24].forEach((base, k) => {
    const lx = base + (pose.moving ? Math.sin(pose.step + k * Math.PI + (pass * Math.PI) / 2) * 0.08 : 0) + (pass === 0 ? 0.05 : 0);
    roundRect(g, lx - 0.045, -legH - 0.02 + bob, bear ? 0.12 : 0.09, legH + 0.02 - bob, 0.04); fill(g, t(darker(a.coat, shade)));
    if (horse) { roundRect(g, lx - 0.05, -0.05, 0.1, 0.05, 0.015); fill(g, t(gray(0.2))); }
  });
  // Body.
  ball(g, -0.01, mid, 0.39, bodyH / 2, coat, ink, W);
  if (a.belly) { oval(g, -0.01, mid + 0.02 + bodyH * 0.21, 0.29, bodyH * 0.21); fill(g, t(a.belly), 0.8); }
  // Neck, head and snout.
  let hx, hy, hr;
  if (horse) {
    poly(g, [0.2, top + 0.06], [0.36, top - 0.22], [0.48, top - 0.16], [0.38, top + 0.14]); fill(g, coat); stroke(g, ink, W, 0.85);
    hx = 0.47; hy = top - 0.2; hr = 0.1;
    roundRect(g, hx - 0.02, hy - 0.06, 0.2, 0.12, 0.05); shaded(g, hx + 0.08, hy, 0.1, 0.06, coat, ink, W);
    line(g, 0.36, top - 0.27, 0.18, top + 0.06); stroke(g, mane, 0.07, 1, "round");
  } else {
    hx = 0.4; hy = top + (bear ? 0.06 : 0); hr = bear ? 0.15 : 0.13;
    const sx = hx + hr * 0.4, sy = hy - hr * 0.1, sw = hr * (bear ? 1 : 1.3), sh = hr * 0.8;
    roundRect(g, sx, sy, sw, sh, hr * 0.35); shaded(g, sx + sw / 2, sy + sh / 2, sw / 2, sh / 2, t(mix(a.belly ?? a.coat, a.coat, 0.5)), ink, W);
    oval(g, sx + sw - 0.02, sy + 0.02, 0.03, 0.025); fill(g, ink);
  }
  for (const [dx, shade] of [[-0.06, 0.25], [0.03, 0]]) {
    if (bear) oval(g, hx + dx + 0.005, hy - hr + 0.005, 0.045, 0.045);
    else poly(g, [hx + dx - 0.04, hy - hr * 0.5], [hx + dx, hy - hr - (horse ? 0.08 : 0.12)], [hx + dx + 0.06, hy - hr * 0.6]);
    fill(g, t(darker(a.coat, shade))); stroke(g, ink, W * 0.7, 0.85);
  }
  if (!horse) ball(g, hx, hy, hr, hr, coat, ink, W);
  const ex = hx + hr * 0.25, ey = hy - hr * 0.35;
  oval(g, ex + 0.025, ey + 0.0275, 0.025, 0.0275); fill(g, ink);
  oval(g, ex + 0.021, ey + 0.017, 0.009, 0.009); fill(g, WHITE);
  if (a.collar) { roundRect(g, hx - hr * 0.9, hy + hr * 0.6, hr, 0.04, 0.02); stroke(g, t(a.collar), 0.045); }
  g.restore();
}

/** A horse with a rider in the saddle. `rider` is a person; `riderH` is how tall they are. */
export function mounted(g, horse, rider, x, y, len, riderH, pose, blanket) {
  animal(g, { kind: "horse", ...horse }, x, y, len, pose);
  const bob = pose.moving ? -Math.abs(Math.sin(pose.step)) * 0.04 : 0;
  if (blanket) {
    const t = toner(poseOf(pose));
    g.save(); g.translate(x, y); g.scale(len * pose.facing, len);
    sheenBox(g, -0.16, -0.66 + bob, 0.32, 0.16, 0.04, t(blanket), t(darker(blanket, 0.5)), 0.02);
    g.restore();
  }
  person(g, rider, x - len * 0.02 * pose.facing, y - len * (0.45 - bob), riderH, { facing: pose.facing, attack: pose.attack, flash: pose.flash }, false);
}
