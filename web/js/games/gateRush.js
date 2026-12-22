// Gate Rush view: drag anywhere to steer; the squad fires on its own.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap } from "../core/store.js";
import { FX, rgb } from "./fx.js";
import * as P from "./sprites.js";
import * as G from "./gateRushEngine.js";

const ID = "gateRush", TINT = "#0a84ff";
const RULES = "Lead a squad of shooters up an endless road. Drag anywhere to steer left and right; the squad fires on its own. Sliding gates add to, take from, multiply or divide your squad: aim for the green ones. Shoot crates open for upgrades: faster fire, more damage, wider spread, a shield or more shooters. Enemies that reach you take shooters away, and every few waves a boss comes: if it reaches you, it takes half your squad, and at least 20 shooters. The run ends when your squad is gone. Score is meters run plus points for what you shoot down. Harder difficulties scroll faster and have tougher enemies.";
const REWARD_NAME = { fireRate: "Faster Fire", damage: "More Damage", spread: "Wider Spread", shield: "Shield", recruits: "+5 Shooters" };
const REWARD_ICON = { fireRate: "⚡", damage: "🔥", spread: "↔", shield: "🛡", recruits: "👥" };
const ENEMY_COLOR = { runner: rgb(0.9, 0.3, 0.26), brute: rgb(0.62, 0.16, 0.2), boss: rgb(0.48, 0.22, 0.66) };
const GRIT = Array.from({ length: 140 }, () => [3 + Math.random() * 94, Math.random() * G.H, Math.random()]);

const CRATE_COLOR = rgb(0.7, 0.48, 0.25);
const COLOR = P.toColor(TINT);
/** The side of a shooter's stamp, in road units. */
const SHOOTER = 7;

export default {
  mount(ctx) {
    bests.resetIfRulesChanged?.(ID, G.RULES_VERSION); // "?." in case an older store.js is still cached
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
    let cv, unit = 3, hudEls = {}, dragStart = null, hurtT = 0;
    const fx = new FX();
    const persist = () => { if (!engine) return; if (engine.isOver) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onHide(() => { if (engine && !engine.isOver && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); document.removeEventListener("keydown", onKey); });
    function onKey(ev) {
      if (!engine || paused || engine.isOver) return;
      if (ev.key === "ArrowLeft") G.steer(engine, engine.targetX - 10);
      else if (ev.key === "ArrowRight") G.steer(engine, engine.targetX + 10);
      else return;
      ev.preventDefault();
    }
    document.addEventListener("keydown", onKey);

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && `${cap(pending.difficulty)} · Score ${G.score(pending)} · Squad ${pending.squad}`,
        startNeedsConfirmation: !!pending && G.hasStarted(pending),
        onResume: () => start(pending),
        onStart: (d) => start(G.create(d, (Math.random() * 2 ** 32) >>> 0)),
      });
    }
    function start(e) { pending = null; paused = false; isNewBest = false; ended = false; fx.reset(); previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    function show(ev) {
      let text, good;
      if (ev.kind === "gate") {
        text = G.opLabel(ev.op); good = G.opGood(ev.op);
        const c = good ? "#34c759" : "#ff3b30";
        fx.burst(ev.x, ev.y, c, { count: 14, speed: [10, 30], size: [0.4, 0.8], life: [0.3, 0.6], look: "spark", drag: 3 });
        fx.ring(ev.x, ev.y, 14, c, 0.4);
        if (!good) fx.shake(2, 0.15);
        haptic(good ? 15 : [20, 30, 20]);
      } else if (ev.kind === "reward") {
        text = REWARD_NAME[ev.reward]; good = true;
        fx.burst(ev.x, ev.y, "#ffd60a", { count: 10, speed: [10, 24], size: [0.4, 0.7], life: [0.4, 0.7], drag: 3 });
        haptic(15);
      } else if (ev.kind === "lost") {
        text = `−${ev.n}`; good = false; hurtT = 0.3;
        fx.burst(ev.x, ev.y, rgb(0.25, 0.55, 1), { count: Math.min(20, 4 + ev.n), speed: [8, 20], size: [0.4, 0.7], life: [0.35, 0.6], look: "chunk", gravity: 60, upward: 10 });
        fx.shake(ev.n >= 5 ? 5 : 3, 0.3);
        haptic(30);
      } else if (ev.kind === "shieldBlocked") {
        text = "Blocked!"; good = true;
        fx.ring(ev.x, ev.y, 10, "#64d2ff", 0.45);
      } else if (ev.kind === "killed") {
        if (ev.enemy === "runner") return;
        text = `+${G.KIND[ev.enemy].points}`; good = true;
      }
      fx.popup(text, ev.x, ev.y, good);
    }

    function hud() {
      const e = engine;
      hudEls.score.textContent = G.score(e); hudEls.squad.textContent = e.squad; hudEls.meters.textContent = G.meters(e);
      hudEls.best.textContent = Math.max(previousBest, G.score(e));
      for (const [k, v] of [["fire", e.fireRateLevel], ["dmg", e.damageLevel], ["spread", e.spreadLevel], ["shield", e.shields]]) {
        hudEls[k].lastChild.textContent = v;
        hudEls[k].style.color = v > 0 ? TINT : "var(--text2)";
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

    /** Everything is drawn in road units; `px` is one pixel in those units. */
    function draw() {
      const g = cv.ctx, e = engine, u = unit, px = 1 / u, time = fx.time, [sx, sy] = fx.offset(u);
      watch();
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      roundRect(g, 0, 0, cv.width, cv.height, 10); g.clip();
      g.translate(sx, sy);
      g.save(); g.scale(u, u);
      drawRoad(g, e);
      for (const gt of e.gates) drawGate(g, gt, time, px);
      for (const c of e.crates) drawCrate(g, c, time);
      for (const en of e.enemies) drawEnemy(g, en, time, px);
      drawBullets(g, e);
      if (e.squad > 0) drawSquad(g, e, time);
      g.restore();
      fx.draw(g, u);
      const b = G.boss(e);
      if (b) P.lifeBar(g, 6 * u, 3 * u, (G.W - 12) * u, 2.4 * u, b.hp / b.maxHP, [0.69, 0.32, 0.87]);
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

    /** Asphalt with grit, curbs, worn tire tracks and lane marks, scrolling with the distance run. */
    function drawRoad(g, e) {
      const asphalt = [0.31, 0.33, 0.38], hh = G.H + 10, wrap = (y) => ((((y + e.distance) % hh) + hh) % hh) - 5;
      g.beginPath(); g.rect(-5, -5, G.W + 10, G.H + 10); P.fillLinear(g, 0, 0, 0, G.H, [[P.darker(asphalt, 0.25)], [asphalt], [P.lighter(asphalt, 0.05)]]);
      for (const x of [20, 50, 80]) { g.beginPath(); g.rect(x - 6, 0, 12, G.H); P.fillLinear(g, x - 6, 0, x + 6, 0, [[P.BLACK, 0], [P.BLACK, 0.08], [P.BLACK, 0]]); }
      for (const [x, y, k] of GRIT) { P.oval(g, x, wrap(y), 0.25 + k * 0.25, 0.2 + k * 0.2); if (k > 0.5) P.fill(g, P.WHITE, 0.08); else P.fill(g, P.BLACK, 0.15); }
      for (const lane of [33.3, 66.6]) for (let y = (e.distance % 24) - 24; y < G.H; y += 24) { roundRect(g, lane - 0.7, y, 1.4, 10, 0.5); P.fill(g, P.WHITE, 0.5); }
      for (const x of [0, G.W - 2.4]) for (let y = (e.distance % 12) - 12, k = 0; y < G.H; y += 6, k++) { g.beginPath(); g.rect(x, y, 2.4, 6); P.fill(g, k % 2 ? P.gray(0.95) : [0.85, 0.22, 0.2]); }
      // Things fade in from the distance.
      g.beginPath(); g.rect(-5, -5, G.W + 10, G.H * 0.18 + 5); P.fillLinear(g, 0, 0, 0, G.H * 0.18, [[P.BLACK, 0.35], [P.BLACK, 0]]);
    }

    /** A glowing panel of light between two posts, green for good and red for bad. */
    function drawGate(g, gt, time, px) {
      const c = G.opGood(gt.op) ? [0.2, 0.85, 0.4] : [0.95, 0.28, 0.28], hw = gt.halfWidth, x = gt.x - hw, y = gt.y - 4, w = hw * 2, bright = P.lighter(c, 0.3);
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
      label(g, G.opLabel(gt.op), gt.x, gt.y + 0.3, 6.5, 900, 0.35);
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
      const body = P.mix(P.toColor(ENEMY_COLOR[en.kind]), P.WHITE, flash), step = time * (en.kind === "runner" ? 14 : en.kind === "brute" ? 8 : 5) + en.id;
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
      g.translate((SHOOTER / 2) * unit, (SHOOTER / 2) * unit); g.scale(unit * 1.25, unit * 1.25); // A little larger than their spacing, so they read as people.
      roundRect(g, -1.15, -1.05, 2.3, 2.1, 0.6); P.shaded(g, 0, 0, 1.15, 1.05, blue, ink, line);
      roundRect(g, -0.6, -0.45, 1.2, 1.1, 0.2); P.fill(g, P.darker(blue, 0.35));
      roundRect(g, 0.53, -2.3, 0.44, 1.8, 0.1); P.fill(g, P.gray(0.2));
      P.ball(g, 0, -1.35, 0.85, 0.8, hurt ? [0.75, 0.25, 0.25] : [0.2, 0.38, 0.75], ink, line);
      P.oval(g, -0.25, -1.6, 0.25, 0.15); P.fill(g, P.WHITE, 0.6);
      return shooterCv;
    }

    /** The squad: little helmeted shooters packed in a sunflower around the center, each stepping and firing in turn. */
    function drawSquad(g, e, time) {
      const R = G.squadRadius(e), shown = Math.min(e.squad, 80), X = e.squadX, Y = G.SQUAD_Y, spots = [], stamp = shooter();
      for (let k = 0; k < shown; k++) { const a = k * 2.39996, d = (R / Math.sqrt(shown)) * Math.sqrt(k + 0.5); spots.push([X + Math.cos(a) * d, Y + Math.sin(a) * d * 0.7, k]); }
      spots.sort((a, b) => a[1] - b[1]);
      g.save(); g.translate(X, Y + 1.5); g.scale(1, 0.7); P.oval(g, 0, 0, R + 2, R + 2); P.fillRadial(g, 0, 0, R + 2, [[COLOR, 0.3], [COLOR, 0]]); g.restore();
      for (const [x, y] of spots) { P.oval(g, x, y + 1.6, 1.4, 0.5); P.fill(g, P.BLACK, 0.3); }
      const firing = e.fireTimer < 0.06, volley = Math.floor(time * 8);
      for (const [x, y, k] of spots) {
        const step = time * 12 + k * 0.9, bob = Math.abs(Math.sin(step)) * 0.3;
        for (const s of [-1, 1]) { const lift = Math.max(0, -s * Math.sin(step)) * 0.44; roundRect(g, x + s * 0.56 - 0.4, y + 0.7, 0.8, 1.35 - lift, 0.25); P.fill(g, [0.2, 0.22, 0.3]); }
        if (firing && (k * 7 + volley) % 3 === 0) { P.star(g, x + 0.94, y - 3.2 - bob, 1.2, 0.45, 4); P.fill(g, [1, 0.9, 0.4], 0.9); }
        g.drawImage(stamp, x - SHOOTER / 2, y - SHOOTER / 2 - bob, SHOOTER, SHOOTER);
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

    function playing() {
      const e = engine;
      ctx.setActions([
        !e.isOver && !paused && { label: "❚❚", onClick: () => { paused = true; render(); } },
        { label: "New Game", onClick: async () => {
          if (G.hasStarted(engine) && !engine.isOver && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const maxW = Math.min(window.innerWidth - 32, 480), maxH = window.innerHeight - 190;
      unit = Math.min(maxW / G.W, maxH / G.H);
      cv = makeCanvas(G.W * unit, G.H * unit);
      cv.canvas.style.touchAction = "none";
      const stat = (label, key, big) => { hudEls[key] = h("div.mono", { style: { fontSize: big ? "26px" : "18px", fontWeight: 800 } }); return h("div", { style: { textAlign: big ? "left" : "center" } }, h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label), hudEls[key]); };
      const lvl = (icon, key, name) => (hudEls[key] = h("span", { title: name, style: { fontWeight: 700 } }, icon + " ", h("span.mono", "0")));
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "center" } },
        h("div.hud", { style: { width: cv.width + "px", alignItems: "flex-end" } }, stat("Score", "score", true), stat("Squad", "squad"), stat("Meters", "meters"), stat(`Best · ${cap(e.difficulty)}`, "best")),
        h("div", { style: { display: "flex", gap: "14px", width: cv.width + "px", fontSize: "14px" } }, lvl("⚡", "fire", "Fire rate"), lvl("🔥", "dmg", "Damage"), lvl("↔", "spread", "Spread"), lvl("🛡", "shield", "Shields")),
        cv.canvas));
      hud();
      cv.canvas.addEventListener("pointerdown", (ev) => { dragStart = { x: ev.clientX, target: engine.targetX }; cv.canvas.setPointerCapture?.(ev.pointerId); });
      cv.canvas.addEventListener("pointermove", (ev) => {
        if (!dragStart || paused || engine.isOver) return;
        G.steer(engine, dragStart.target + ((ev.clientX - dragStart.x) / unit) * 1.3);
      });
      const end = () => { dragStart = null; };
      cv.canvas.addEventListener("pointerup", end);
      cv.canvas.addEventListener("pointercancel", end);

      if (paused && !e.isOver) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, `${cap(e.difficulty)} · Score ${G.score(e)} · Squad ${e.squad}`),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let sinceSave = 0;
      stop = loop((dt) => {
        if (!paused && !engine.isOver) {
          dt = Math.min(dt, 0.1);
          let left = dt;
          while (left > 0) { const step = Math.min(left, 0.05); for (const ev of G.tick(engine, step)) show(ev); left -= step; }
          hurtT -= dt;
          if (engine.isOver) { isNewBest = bests.record(G.score(engine), ID, engine.difficulty); persist(); }
          sinceSave += dt;
          if (sinceSave > 5) { sinceSave = 0; persist(); }
          hud();
        }
        fx.update(Math.min(dt, 0.1));
        draw();
        if (engine.isOver && !ended) {
          ended = true;
          setTimeout(() => scoreCard(root, { title: "Squad Lost", score: G.score(engine), best: Math.max(previousBest, G.score(engine)), isNewBest, tint: TINT,
            detail: `${G.meters(engine)} m · ${engine.kills} enemies · ${engine.bosses} bosses`, onAgain: () => start(G.create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) }), 500);
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
