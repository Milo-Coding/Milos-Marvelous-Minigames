// Gate Rush view: drag anywhere to steer; the squad fires on its own.
import { h, makeCanvas, roundRect, haptic } from "../core/ui.js";
import { plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { fullCanvas, runGame, runHeader } from "../core/rungame.js";
import { FX, rgb } from "./fx.js";
import * as P from "./sprites.js";
import * as G from "./gateRushEngine.js";

const TINT = "#247af2";
const RULES = `Lead a squad of shooters up an endless road. Drag anywhere to steer; the squad fires on its own.

• Gates change your squad. Green ones add or multiply, red ones take away or divide.
• Shooting a plus or minus gate raises its number, so a red one can turn green.
• Shoot crates open for faster fire, more damage, a wider spread, a shield or more shooters.
• Whatever reaches you takes shooters away. Chargers mark their lane in red, then rush down it.
• Every few waves a boss comes. If it reaches you it takes half the squad, and at least 20 shooters. Beat it and two power gates follow: you can take one.

The road speeds up as you go. You score for every meter and everything you shoot down, and the run ends when nobody is left.`;
const REWARD_NAME = { fireRate: "Faster Fire", damage: "More Damage", spread: "Wider Spread", shield: "Shield", recruits: "+5 Shooters" };
const REWARD_ICON = { fireRate: "⚡", damage: "🔥", spread: "↔", shield: "🛡", recruits: "👥" };
const ENEMY_COLOR = { runner: rgb(0.9, 0.3, 0.26), brute: rgb(0.62, 0.16, 0.2), boss: rgb(0.48, 0.22, 0.66), charger: rgb(0.95, 0.55, 0.12) };
const GRIT = Array.from({ length: 140 }, () => [3 + Math.random() * 94, Math.random(), Math.random()]);
/** What a stretch of road runs through, in order. */
const COUNTRY = [
  { name: "meadow", ground: [0.36, 0.62, 0.3], road: [0.35, 0.37, 0.41], curb: [0.85, 0.22, 0.2] },
  { name: "desert", ground: [0.87, 0.68, 0.42], road: [0.48, 0.4, 0.34], curb: [0.85, 0.45, 0.14] },
  { name: "snow", ground: [0.84, 0.9, 0.97], road: [0.44, 0.5, 0.6], curb: [0.2, 0.45, 0.85] },
  { name: "city", ground: [0.16, 0.17, 0.27], road: [0.2, 0.2, 0.29], curb: [0.95, 0.72, 0.1] },
];
const country = (stretch) => COUNTRY[stretch % COUNTRY.length];
/** A number from 0 to 1 that's always the same for the same place. */
const chance = (a, b) => { const x = Math.sin(a * 12.9898 + b * 78.233) * 43758.5453; return x - Math.floor(x); };

const CRATE_COLOR = rgb(0.7, 0.48, 0.25);
const COLOR = P.toColor(TINT);
/** The side of a shooter's stamp, in road units, and the ground shown beside the road. */
const SHOOTER = 7, VERGE = 8;

/** The ground, the road and what stands beside it, from y = top to bottom, scrolling with the distance run. */
function drawRoad(g, e, top, bottom, side) {
  const scroll = e.distance, far = G.stretchAt(e, top - 6), near = G.stretchAt(e, bottom), length = G.SEG_GAP * 8;
  const from = (step) => top - step + ((scroll - top) % step + step) % step;
  // A new stretch rolls in from the top while the old one leaves.
  for (let k = near; k <= Math.max(near, far); k++) {
    const c = country(k), y = k === far ? top - 6 : scroll + 50 - length * (k + 1), end = k === near ? bottom + 6 : scroll + 50 - length * k;
    g.beginPath(); g.rect(-side - 6, y, G.W + side * 2 + 12, end - y); P.fill(g, c.ground);
    g.beginPath(); g.rect(0, y, G.W, end - y); P.fillLinear(g, 0, 0, G.W, 0, [[P.darker(c.road, 0.12)], [P.lighter(c.road, 0.05)], [P.darker(c.road, 0.12)]]);
  }
  for (const x of [20, 50, 80]) { g.beginPath(); g.rect(x - 6, top - 6, 12, bottom - top + 12); P.fillLinear(g, x - 6, 0, x + 6, 0, [[P.BLACK, 0], [P.BLACK, 0.09], [P.BLACK, 0]]); }
  const hh = bottom - top + 12;
  for (const [x, y, k] of GRIT) { P.oval(g, x, ((y * hh + scroll) % hh) + top - 6, 0.25 + k * 0.25, 0.2 + k * 0.2); if (k > 0.5) P.fill(g, P.WHITE, 0.1); else P.fill(g, P.BLACK, 0.16); }
  for (let y = from(24); y < bottom; y += 24) for (const lane of [33.3, 66.6]) { roundRect(g, lane - 0.7, y, 1.4, 10, 0.5); P.fill(g, P.WHITE, 0.55); }
  for (let y = from(12), k = 0; y < bottom; y += 6, k++) {
    const c = k % 2 ? P.gray(0.96) : country(G.stretchAt(e, y + 3)).curb;
    for (const x of [-1.1, G.W - 1.5]) { g.beginPath(); g.rect(x + 0.5, y, 2.6, 6); P.fill(g, P.BLACK, 0.22); g.beginPath(); g.rect(x, y, 2.6, 6); P.fill(g, c); }
  }
  // One thing beside the road every so often, far to near.
  const gap = 13;
  for (let slot = Math.floor((scroll - top + 12) / gap); slot >= Math.ceil((scroll - bottom - 14) / gap); slot--) {
    const y = scroll - slot * gap, c = country(G.stretchAt(e, y)).name;
    // Wide windows have room for a few rows of things.
    for (let row = 0; row * 16 < side; row++) for (const edge of [-1, 1]) {
      const at = edge * (1 + row * 2), roll = chance(slot, at), room = Math.min(13, Math.max(3, side - 5 - row * 16));
      drawThing(g, c, roll, G.W / 2 + edge * (G.W / 2 + 5.5 + row * 16 + chance(slot, at + 7) * room), y + chance(slot, at + 3) * 7);
    }
  }
}

function drawThing(g, where, roll, x, y) {
  const k = 0.8 + roll * 0.5;
  const blob = (dx, dy, r, c) => { const bx = x + dx * k, by = y + dy * k, br = r * k; P.oval(g, bx, by, br, br); P.fillRadial(g, bx - br * 0.3, by - br * 0.4, br * 1.5, [[P.lighter(c, 0.3)], [c], [P.darker(c, 0.22)]]); };
  const bar = (dx, dy, hw, hh, c) => { const bx = x + (dx - hw) * k, w = hw * 2 * k; roundRect(g, bx, y + (dy - hh) * k, w, hh * 2 * k, Math.min(hw, hh) * 0.9 * k); P.fillLinear(g, bx, 0, bx + w, 0, [[P.lighter(c, 0.15)], [P.darker(c, 0.15)]]); };
  const shadow = (r) => P.softShadow(g, x + 1, y + 1.2, r * k, r * 0.5 * k, 0.3);
  const bits = (n, paint) => { for (let i = 0; i < n; i++) paint(i, chance(i, Math.trunc(roll * 999)), chance(i + 9, Math.trunc(roll * 999))); };
  if (where === "meadow") {
    if (roll < 0.45) {
      const leaf = [0.2, 0.5, 0.22];
      shadow(5); bar(0, -1.5, 0.9, 3, [0.45, 0.3, 0.18]); blob(-2, -5, 3.4, leaf); blob(2.2, -5, 3.2, leaf); blob(0, -8, 3.8, P.lighter(leaf, 0.08));
    } else bits(5, (i, a, b) => { const fx = x + a * 7 - 3.5, fy = y + b * 7 - 3.5; P.oval(g, fx, fy, 0.75, 0.75); P.fill(g, [[1, 0.84, 0.04], P.WHITE, [1, 0.5, 0.65]][i % 3]); P.oval(g, fx, fy, 0.28, 0.28); P.fill(g, [1, 0.58, 0]); });
  } else if (where === "desert") {
    const green = [0.3, 0.54, 0.32], rock = [0.72, 0.45, 0.3];
    if (roll < 0.5) { shadow(3.2); bar(0, -5, 1.3, 6, green); bar(-2.6, -5.5, 0.9, 2.2, green); bar(2.6, -7.5, 0.9, 2.2, green); bar(-1.5, -4, 1.6, 0.8, green); bar(1.5, -6, 1.6, 0.8, green); }
    else { shadow(4); blob(0, -1, 3, rock); blob(2.6, 0, 1.8, rock); }
  } else if (where === "snow") {
    if (roll < 0.6) {
      shadow(4); bar(0, -1, 0.8, 1.6, [0.4, 0.28, 0.2]);
      for (let i = 0; i < 3; i++) {
        const w = (4.4 - i * 1.1) * k, b = y - (1.5 + i * 3.2) * k;
        P.poly(g, [x - w, b], [x, b - 5 * k], [x + w, b]); P.fill(g, [0.16, 0.4, 0.38]);
        g.beginPath(); g.moveTo(x - w / 2, b - 2.5 * k); g.lineTo(x, b - 5 * k); g.lineTo(x + w / 2, b - 2.5 * k); g.quadraticCurveTo(x, b - 1.3 * k, x - w / 2, b - 2.5 * k); P.fill(g, P.WHITE);
      }
    } else blob(0, 0, 3.4, [0.93, 0.96, 1]);
  } else if (roll < 0.5) {
    // A street lamp and its pool of light.
    P.oval(g, x, y, 9, 6); P.fillRadial(g, x, y, 9, [[[1, 0.85, 0.5], 0.45], [[1, 0.85, 0.5], 0]]);
    bar(0, -5, 0.5, 6, P.gray(0.5)); blob(0, -11, 1.5, [1, 0.88, 0.55]);
  } else {
    const wall = [0.27, 0.29, 0.44];
    shadow(5); g.beginPath(); g.rect(x - 4.2, y - 11.5, 8.4, 13); P.fillLinear(g, 0, y - 11.5, 0, y + 1.5, [[P.lighter(wall, 0.1)], [P.darker(wall, 0.25)]]);
    bits(6, (i, a) => { if (a > 0.35) { g.beginPath(); g.rect(x + (i % 2 ? 1.7 : -1.7) - 0.9, y - 10.1 + Math.floor(i / 2) * 3.6, 1.8, 2.2); P.fill(g, [1, 0.85, 0.45]); } });
  }
}

/** Haze the road comes out of, in pixels. */
function drawHaze(g, e, width, clear) {
  const c = P.darker(country(G.stretchAt(e, 0)).ground, 0.65), fade = g.createLinearGradient(0, 0, 0, clear);
  fade.addColorStop(0, P.css(c, 0.95)); fade.addColorStop(0.6, P.css(c, 0.75)); fade.addColorStop(1, P.css(c, 0));
  g.fillStyle = fade; g.fillRect(0, 0, width, clear);
}

export default {
  mount(ctx) {
    let engine = null, view = null, header = null, levels = {}, unit = 3, dragStart = null, hurtT = 0;
    const fx = new FX();
    const game = runGame(ctx, {
      id: "gateRush", tint: TINT, rules: RULES, E: G, isDarkScene: true, draw: playing, newRun: () => G.create(), canLoad: (e) => e.rulesVersion === G.RULES_VERSION,
      scene: () => { const back = fullCanvas(), e = G.create(1); back.fit(); const u = back.width / (G.W + VERGE * 2), k = Math.min(u, 5); paintRoad(back, e, k); return back.canvas; },
      summary: (e) => `Score ${e.score.toLocaleString()} · Squad ${e.squad}`,
      result: (e) => ({ title: "Squad Lost", detail: `${plural(G.meters(e), "meter")} · ${plural(e.kills, "enemy", "enemies")} · ${plural(e.bosses, "boss", "bosses")}` }),
      onTick: tick, onFrame: draw,
    });
    const isOn = () => !game.paused && !game.isOver();
    const onKey = (ev) => {
      const by = { ArrowLeft: -10, ArrowRight: 10 }[ev.key];
      if (!by || !isOn()) return;
      G.steer(game.engine, game.engine.targetX + by);
      ev.preventDefault();
    };
    document.addEventListener("keydown", onKey);
    ctx.onCleanup(() => document.removeEventListener("keydown", onKey));

    function playing(e) {
      engine = e;
      fx.reset();
      dragStart = null;
      hurtT = 0;
      view = fullCanvas();
      header = runHeader(["Meters"]);
      const level = (key, icon, name, most) => {
        const fill = h("i", { style: { display: "block", height: "100%", borderRadius: "9px", background: "#ffd60a", transition: "width .2s" } });
        const el = h("div", { title: name, style: { flex: 1, display: "flex", alignItems: "center", gap: "5px", padding: "4px 9px", borderRadius: "99px", background: "rgba(0,0,0,.35)", color: "#fff", fontSize: "13px" } },
          h("span", icon), h("div", { style: { flex: 1, height: "6px", borderRadius: "9px", background: "rgba(255,255,255,.2)", overflow: "hidden" } }, fill));
        levels[key] = { el, fill, most, name };
        return el;
      };
      const c = view.canvas;
      c.addEventListener("pointerdown", (ev) => { dragStart = { x: ev.clientX, target: engine.targetX }; c.setPointerCapture?.(ev.pointerId); });
      c.addEventListener("pointermove", (ev) => { if (dragStart && isOn()) G.steer(engine, dragStart.target + ((ev.clientX - dragStart.x) / unit) * 1.3); });
      for (const end of ["pointerup", "pointercancel"]) c.addEventListener(end, () => { dragStart = null; });
      return h("div", c, h("div", { style: { position: "relative", display: "flex", flexDirection: "column", gap: "8px", pointerEvents: "none" } }, header.el,
        h("div", { style: { display: "flex", gap: "8px" } }, level("fireRateLevel", "⚡", "Fire rate", 8), level("damageLevel", "🔥", "Damage", 10), level("spreadLevel", "↔", "Spread", 4), level("shields", "🛡", "Shields", 3))));
    }

    function tick(dt) {
      let left = Math.min(dt, 0.1);
      while (left > 0 && !engine.isOver) { const step = Math.min(left, 1 / 60); for (const ev of G.tick(engine, step)) show(ev); left -= step; }
      hurtT -= dt;
      fx.update(Math.min(dt, 0.1));
      if (engine.isOver) game.commit();
    }

    function show(ev) {
      let text, good = true;
      if (ev.kind === "gate") {
        text = G.opLabel(ev.op); good = G.opGood(ev.op);
        const c = good ? "#34c759" : "#ff3b30";
        fx.burst(ev.x, ev.y, c, { count: 14, speed: [10, 30], size: [0.4, 0.8], life: [0.3, 0.6], look: "spark", drag: 3 });
        fx.ring(ev.x, ev.y, 14, c, 0.4);
        if (!good) fx.shake(2, 0.15);
        haptic(good ? 15 : [20, 30, 20]);
        sound.play(good ? "pop3" : "bump");
      } else if (ev.kind === "charged") {
        fx.ring(ev.x, ev.y, 7, G.opGood(ev.op) ? "#34c759" : "#ff9500", 0.25);
        return;
      } else if (ev.kind === "reward") {
        text = REWARD_NAME[ev.reward];
        fx.burst(ev.x, ev.y, "#ffd60a", { count: 10, speed: [10, 24], size: [0.4, 0.7], life: [0.4, 0.7], drag: 3 });
        haptic(15);
        sound.play("buy");
      } else if (ev.kind === "lost") {
        text = `−${ev.n}`; good = false; hurtT = 0.3;
        fx.burst(ev.x, ev.y, rgb(0.25, 0.55, 1), { count: Math.min(20, 4 + ev.n), speed: [8, 20], size: [0.4, 0.7], life: [0.35, 0.6], look: "chunk", gravity: 60, upward: 10 });
        fx.shake(ev.n >= 5 ? 5 : 3, 0.3);
        haptic(30);
        sound.play("bump");
      } else if (ev.kind === "shieldBlocked") {
        text = "Blocked!";
        fx.ring(ev.x, ev.y, 10, "#64d2ff", 0.45);
        sound.play("pop1");
      } else if (ev.kind === "killed") {
        if (ev.enemy === "runner") return;
        sound.play(ev.enemy === "boss" ? "star" : "pop2");
        text = `+${G.KIND[ev.enemy].points}`;
      }
      fx.popup(text, ev.x, ev.y, good);
    }

    function hud() {
      header.set(engine.score, game.shownBest(), [G.meters(engine)]);
      for (const [key, { el, fill, most, name }] of Object.entries(levels)) {
        fill.style.width = `${Math.min(1, engine[key] / most) * 100}%`;
        el.setAttribute("aria-label", `${name} ${engine[key]}`);
      }
    }

    /** Hit flashes, and what flies off when an enemy falls or a crate breaks. */
    function watch() {
      fx.track("enemies", engine.enemies, { onGone: (en) => {
        const s = G.KIND[en.kind].radius * 0.7;
        fx.puff(en.x, en.y, s, ENEMY_COLOR[en.kind]);
        if (s > 8) fx.shake(6, 0.45); else if (s > 4) fx.shake(2, 0.15);
      } });
      fx.track("crates", engine.crates, {
        onHit: (c) => fx.burst(c.x, c.y, CRATE_COLOR, { count: 1, speed: [8, 16], size: [0.4, 0.7], life: [0.3, 0.5], look: "chunk", gravity: 60, upward: 8 }),
        onGone: (c) => {
          fx.ring(c.x, c.y, 9, "#fff", 0.35);
          fx.burst(c.x, c.y, CRATE_COLOR, { count: 12, speed: [14, 30], size: [0.6, 1.2], life: [0.4, 0.7], look: "chunk", gravity: 70, upward: 14 });
          fx.burst(c.x, c.y, "#ffd60a", { count: 8, speed: [16, 30], size: [0.3, 0.5], life: [0.2, 0.4], look: "spark" });
        },
      });
    }

    /** The road with its haze, filling the window; returns where the road's corner is. */
    function paintRoad(v, e, u, [sx, sy] = [0, 0], things) {
      const g = v.ctx, left = (v.width - G.W * u) / 2;
      g.save(); g.translate(left + sx, v.top + sy); g.scale(u, u);
      drawRoad(g, e, -v.top / u, (v.height - v.top) / u, left / u);
      things?.(g);
      g.restore();
      drawHaze(g, e, v.width, v.top + 42 * u);
      return left;
    }

    /** Everything is drawn in road units; `px` is one pixel in those units. */
    function draw() {
      const e = engine, time = fx.time;
      view.fit();
      const u = unit = Math.min(view.width / (G.W + VERGE * 2), (view.height - view.top) / G.H), px = 1 / u, g = view.ctx, shake = fx.offset(u);
      watch();
      const left = paintRoad(view, e, u, shake, () => {
        for (const en of e.enemies) if (en.kind === "charger" && en.y < G.CHARGE_LINE) drawLane(g, en, time);
        for (const gt of e.gates) drawGate(g, gt, time, px);
        for (const c of e.crates) drawCrate(g, c, time);
        for (const en of e.enemies) drawEnemy(g, en, time, px);
        drawBullets(g, e);
        if (e.squad > 0) drawSquad(g, e, time);
      });
      g.save(); g.translate(left, view.top);
      fx.draw(g, u);
      const b = G.boss(e);
      if (b) P.lifeBar(g, 6 * u, 34 * u, (G.W - 12) * u, 2.8 * u, b.hp / b.maxHP, [0.69, 0.32, 0.87]);
      g.restore();
      hud();
    }

    /** The lane a Charger is about to rush down, striped in red. */
    function drawLane(g, en, time) {
      const r = G.KIND.charger.radius, red = [1, 0.23, 0.19], end = G.SQUAD_Y + 12;
      g.save();
      g.beginPath(); g.rect(en.x - r, en.y, r * 2, end - en.y); g.clip();
      P.fill(g, red, 0.16 + 0.08 * Math.sin(time * 12));
      g.beginPath();
      for (let y = en.y + ((time * 40) % 14); y < end; y += 14) { g.moveTo(en.x - r * 0.7, y); g.lineTo(en.x, y + 4); g.lineTo(en.x + r * 0.7, y); }
      g.lineJoin = "round"; P.stroke(g, red, 1.2, 0.65, "round");
      g.restore();
    }

    /** Text centered on a spot on the road, drawn in pixels so it stays crisp. */
    function label(g, t, x, y, size, weight = 900, shadow = 0.5) {
      g.save(); g.translate(x, y); g.scale(1 / unit, 1 / unit);
      g.font = `${weight} ${size * unit}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
      if (shadow) { g.fillStyle = `rgba(0,0,0,${shadow})`; g.fillText(t, 1, 1); }
      g.fillStyle = "#fff"; g.fillText(t, 0, 0);
      g.restore();
    }

    /** A glowing panel of light between two posts, green for good and red for bad. */
    function drawGate(g, gt, time, px) {
      const c = gt.prize ? [1, 0.76, 0.15] : G.gateGood(gt) ? [0.2, 0.85, 0.4] : [0.95, 0.28, 0.28], hw = gt.halfWidth, x = gt.x - hw, y = gt.y - 4, w = hw * 2, bright = P.lighter(c, 0.3);
      g.save();
      g.globalAlpha = gt.used ? 0.3 : 1;
      P.oval(g, gt.x, gt.y + 3, hw * 1.1, 4); P.fillRadial(g, gt.x, gt.y + 3, hw, [[c, 0.35], [c, 0]]);
      g.save();
      roundRect(g, x, y, w, 8, 3 * px); P.fillLinear(g, 0, y, 0, y + 8, [[c, 0.65], [c, 0.3]]); g.clip();
      // Light bands drifting across.
      for (let k = 0; k < 3; k++) { const bx = x + ((time * 7.5 + (k * w) / 3) % (w + 6)) - 3; P.poly(g, [bx, y], [bx + 1.8, y], [bx - 0.6, y + 8], [bx - 2.4, y + 8]); P.fill(g, P.WHITE, 0.22); }
      g.restore();
      roundRect(g, x, y, w, 8, 3 * px); P.stroke(g, bright, 2 * px);
      for (const post of [x, x + w]) {
        P.sheenBox(g, post - 1.4, gt.y - 5, 2.8, 10, 0.6, P.gray(0.75), P.gray(0.3), px);
        P.oval(g, post, gt.y - 5, 1.2, 1.2); P.fill(g, bright);
      }
      if (gt.prize) {
        label(g, REWARD_ICON[gt.prize], gt.x, gt.y - 9, 8, 400, 0);
        label(g, REWARD_NAME[gt.prize], gt.x, gt.y + 0.2, 4.4, 900, 0.4);
      } else {
        // A dot for every time shooting has raised it.
        for (let k = 0; k < gt.charge; k++) { P.oval(g, gt.x + (k - 2.5) * 3, gt.y + 6.5, 0.9, 0.9); P.fill(g, [1, 0.84, 0.04]); }
        label(g, G.opLabel(gt.op), gt.x, gt.y + 0.3, 6.5, 900, 0.35);
      }
      g.restore();
    }

    function drawCrate(g, c, time) {
      const s = G.CRATE_HALF, x = c.x - s, y = c.y - s, dark = [0.42, 0.27, 0.13], wood = P.mix([0.72, 0.5, 0.27], P.WHITE, fx.flash("crates", c.id) * 0.7), frame = P.darker(wood), a = x + 0.9, b = y + 0.9, w = s * 2 - 1.8;
      P.softShadow(g, c.x + 0.8, c.y + s * 0.9, s * 1.1, 2, 0.4);
      P.sheenBox(g, x, y, s * 2, s * 2, 1.2, wood, dark, 0.5);
      for (const k of [1, 2]) { P.line(g, x + 1, y + (s * 2 * k) / 3, x + s * 2 - 1, y + (s * 2 * k) / 3); P.stroke(g, dark, 0.3, 0.5); }
      roundRect(g, a, b, w, w, 1); P.stroke(g, frame, 0.9);
      P.line(g, a, b + w, a + w, b); P.stroke(g, frame, 0.9);
      for (const nx of [a, a + w]) for (const ny of [b, b + w]) { P.oval(g, nx, ny, 0.3, 0.3); P.fill(g, P.gray(0.85)); }
      // The reward, on a bright badge.
      const r = 3.3 + 0.5 + 0.5 * Math.sin(time * 5 + c.id);
      P.oval(g, c.x, c.y - 1, r, r); P.fill(g, COLOR, 0.25);
      P.ball(g, c.x, c.y - 1, 3.3, 3.3, COLOR, P.WHITE, 0.35);
      label(g, REWARD_ICON[c.reward], c.x, c.y - 0.8, 3.6, 400, 0);
      label(g, String(Math.ceil(c.hp)), c.x, c.y + 4, 3.2);
    }

    /** Enemies walk down the road toward the squad, seen from the front. */
    function drawEnemy(g, en, time, px) {
      const r = G.KIND[en.kind].radius, boss = en.kind === "boss", ink = [0.15, 0.08, 0.12], flash = fx.flash("enemies", en.id) * 0.85;
      const body = P.mix(P.toColor(ENEMY_COLOR[en.kind]), P.WHITE, flash), step = time * (en.kind === "runner" ? 14 : en.kind === "brute" ? 8 : en.kind === "charger" ? (en.y < G.CHARGE_LINE ? 6 : 26) : 5) + en.id;
      const x = en.x, y = en.y - Math.abs(Math.sin(step)) * r * 0.08, sides = [-1, 1];
      P.softShadow(g, x, en.y + r * 0.85, r * 0.95, r * 0.28, 0.4);
      for (const s of sides) { P.oval(g, x + s * r * 0.42, en.y + r * (0.78 - Math.max(0, -s * Math.sin(step)) * 0.15), r * 0.22, r * 0.14); P.fill(g, P.darker(body, 0.4)); }
      for (const s of sides) { P.oval(g, x + s * r * 0.95, y + r * (0.1 - s * Math.sin(step) * 0.12), r * 0.2, r * 0.3); P.fill(g, P.darker(body, 0.2)); P.stroke(g, ink, Math.max(px, 0.25), 0.7); }
      for (const s of sides) {
        g.beginPath(); g.moveTo(x + s * r * 0.35, y - r * 0.6); g.quadraticCurveTo(x + s * r * 0.75, y - r * 0.6, x + s * r * 0.8, y - r * 1.15); g.lineTo(x + s * r * 0.6, y - r * 0.55); g.closePath();
        P.fill(g, P.mix(boss ? [1, 0.82, 0.3] : [0.95, 0.9, 0.78], P.WHITE, flash)); P.stroke(g, ink, Math.max(0.8 * px, 0.2), 0.6);
      }
      P.ball(g, x, y, r, r * 0.92, body, ink, Math.max(px, 0.35));
      P.oval(g, x, y + r * 0.35, r * 0.55, r * 0.35); P.fill(g, P.lighter(body, 0.25), 0.6);
      // Angry eyes, glowing for the Boss.
      const ey = y - r * 0.2;
      for (const s of sides) {
        P.oval(g, x + s * r * 0.32, ey, r * 0.2, r * 0.22); P.fill(g, boss ? [1, 0.95, 0.5] : P.WHITE);
        P.oval(g, x + s * r * 0.28, ey + r * 0.04, r * 0.09, r * 0.11); P.fill(g, ink);
        P.line(g, x + s * r * 0.55, ey - r * 0.3, x + s * r * 0.12, ey - r * 0.16); P.stroke(g, ink, Math.max(px, r * 0.1), 1, "round");
      }
      // Mouth with fangs.
      g.beginPath(); g.moveTo(x - r * 0.3, y + r * 0.15); g.quadraticCurveTo(x, y + r * 0.42, x + r * 0.3, y + r * 0.15); g.closePath(); P.fill(g, ink);
      for (const s of sides) { P.poly(g, [x + s * r * 0.2, y + r * 0.17], [x + s * r * 0.12, y + r * 0.32], [x + s * r * 0.06, y + r * 0.18]); P.fill(g, P.WHITE); }
      if (boss) P.crown(g, x, y - r * 0.95, r * 0.7);
      if (en.kind !== "runner") label(g, String(Math.ceil(en.hp)), x, y + r * 0.62, boss ? 5 : 3.4);
    }

    /** Glowing tracers with a fading streak behind. */
    function drawBullets(g, e) {
      const yellow = [1, 0.84, 0.04];
      for (const b of e.bullets) {
        g.beginPath(); g.rect(b.x - 0.55, b.y - 1.2, 1.1, 6.2); P.fillLinear(g, 0, b.y - 1.2, 0, b.y + 5, [[yellow, 0.6], [yellow, 0]]);
        P.oval(g, b.x, b.y, 1.3, 2); P.fill(g, [1, 0.58, 0], 0.35);
        P.oval(g, b.x, b.y, 0.45, 1.3); P.fill(g, [1, 0.97, 0.75]);
      }
    }

    /** One shooter from behind, about 3 units tall and centered on (0, 0). Drawn once, then stamped. */
    let shooterCv = null, shooterKey = "";
    function shooter() {
      const hurt = hurtT > 0, key = `${unit} ${hurt}`;
      if (key === shooterKey) return shooterCv;
      shooterKey = key;
      shooterCv = makeCanvas(SHOOTER * unit, SHOOTER * unit).canvas;
      const g = shooterCv.getContext("2d"), blue = hurt ? [1, 0.42, 0.42] : [0.25, 0.55, 1], ink = [0.08, 0.12, 0.25], line = Math.max(0.6 / unit, 0.18);
      g.translate((SHOOTER / 2) * unit, (SHOOTER / 2) * unit); g.scale(unit, unit);
      roundRect(g, -1.15, -1.05, 2.3, 2.1, 0.6); P.shaded(g, 0, 0, 1.15, 1.05, blue, ink, line);
      roundRect(g, -0.6, -0.45, 1.2, 1.1, 0.2); P.fill(g, P.darker(blue, 0.35));
      roundRect(g, 0.53, -2.3, 0.44, 1.8, 0.1); P.fill(g, P.gray(0.2));
      P.ball(g, 0, -1.35, 0.85, 0.8, hurt ? [0.75, 0.25, 0.25] : [0.2, 0.38, 0.75], ink, line);
      P.oval(g, -0.25, -1.6, 0.25, 0.15); P.fill(g, P.WHITE, 0.6);
      return shooterCv;
    }

    /** The squad: little helmeted shooters packed in a sunflower around the center, each stepping and firing in turn. */
    function drawSquad(g, e, time) {
      const R = G.squadRadius(e), shown = Math.min(e.squad, 80), size = SHOOTER * (1.25 + 0.75 / Math.max(1, shown / 6)) /* a few are drawn larger than many */, X = e.squadX, Y = G.SQUAD_Y, spots = [], stamp = shooter();
      for (let k = 0; k < shown; k++) { const a = k * 2.39996, d = (R / Math.sqrt(shown)) * Math.sqrt(k + 0.5); spots.push([X + Math.cos(a) * d, Y + Math.sin(a) * d * 0.7, k]); }
      spots.sort((a, b) => a[1] - b[1]);
      g.save(); g.translate(X, Y + 1.5); g.scale(1, 0.7); P.oval(g, 0, 0, R + 2, R + 2); P.fillRadial(g, 0, 0, R + 2, [[COLOR, 0.3], [COLOR, 0]]); g.restore();
      for (const [x, y] of spots) { P.oval(g, x, y + 1.6, 1.4, 0.5); P.fill(g, P.BLACK, 0.3); }
      const firing = e.fireTimer < 0.06, volley = Math.floor(time * 8);
      for (const [x, y, k] of spots) {
        const step = time * 12 + k * 0.9, bob = Math.abs(Math.sin(step)) * 0.3;
        for (const s of [-1, 1]) { const lift = Math.max(0, -s * Math.sin(step)) * 0.44; roundRect(g, x + s * 0.56 - 0.4, y + 0.7, 0.8, 1.35 - lift, 0.25); P.fill(g, [0.2, 0.22, 0.3]); }
        if (firing && (k * 7 + volley) % 3 === 0) { P.star(g, x + 0.94, y - 3.2 - bob, 1.2, 0.45, 4); P.fill(g, [1, 0.9, 0.4], 0.9); }
        g.drawImage(stamp, x - size / 2, y - size / 2 - bob, size, size);
      }
      if (e.shields > 0) {
        // A shimmering dome around the squad.
        const rx = R + 3, k = (R * 0.7 + 3) / rx, cyan = [0.39, 0.82, 1];
        g.save(); g.translate(X, Y); g.scale(1, k);
        P.oval(g, 0, 0, rx, rx); P.fillRadial(g, 0, 0, rx, [[cyan, 0], [cyan, 0.12], [cyan, 0.35]]); P.stroke(g, cyan, 0.6, 0.85);
        g.setLineDash([3, 5]); g.lineDashOffset = time * 5; P.stroke(g, P.WHITE, 0.4, 0.6);
        g.restore();
      }
      const ly = Y + R * 0.7 + 5;
      roundRect(g, X - 6, ly - 3.2, 12, 6.4, 3.2); P.fill(g, P.BLACK, 0.35);
      label(g, String(e.squad), X, ly + 0.2, 5, 900, 0);
    }
  },
};
