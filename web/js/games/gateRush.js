// Gate Rush view: drag anywhere to steer; the squad fires on its own.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap } from "../core/store.js";
import { FX, shadedCircle, shadow, healthBar, lighten, rgb } from "./fx.js";
import * as G from "./gateRushEngine.js";

const ID = "gateRush", TINT = "#0a84ff";
const RULES = "Lead a squad of shooters up an endless road. Drag anywhere to steer left and right; the squad fires on its own. Sliding gates add to, take from, multiply or divide your squad: aim for the green ones. Shoot crates open for upgrades: faster fire, more damage, wider spread, a shield or more shooters. Enemies that reach you take shooters away, and every few waves a boss comes: if it reaches you, it takes half your squad, and at least 20 shooters. The run ends when your squad is gone. Score is meters run plus points for what you shoot down. Harder difficulties scroll faster and have tougher enemies.";
const REWARD_NAME = { fireRate: "Faster Fire", damage: "More Damage", spread: "Wider Spread", shield: "Shield", recruits: "+5 Shooters" };
const REWARD_ICON = { fireRate: "⚡", damage: "🔥", spread: "↔", shield: "🛡", recruits: "👥" };
const ENEMY_COLOR = { runner: rgb(0.9, 0.3, 0.26), brute: rgb(0.62, 0.16, 0.2), boss: rgb(0.48, 0.22, 0.66) };
const GRIT = Array.from({ length: 140 }, () => [3 + Math.random() * 94, Math.random() * G.H, Math.random()]);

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
        fx.burst(ev.x, ev.y, ENEMY_COLOR[ev.enemy], { count: ev.enemy === "runner" ? 6 : 18, speed: [8, 24], size: [0.4, 0.8], life: [0.3, 0.6], look: "chunk", gravity: 40 });
        if (ev.enemy === "runner") return;
        if (ev.enemy === "boss") fx.shake(5, 0.4);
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

    function draw() {
      const g = cv.ctx, e = engine, u = unit;
      const [sx, sy] = fx.offset(u);
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      roundRect(g, 0, 0, cv.width, cv.height, 10); g.clip();
      g.translate(sx, sy);
      const P = (x) => x * u;
      // Road
      const asphalt = rgb(0.31, 0.33, 0.38);
      const grad = g.createLinearGradient(0, 0, 0, cv.height);
      grad.addColorStop(0, lighten(asphalt, -0.25)); grad.addColorStop(1, lighten(asphalt, 0.05));
      g.fillStyle = grad; g.fillRect(-10, -10, cv.width + 20, cv.height + 20);
      const wrap = (y) => { const hh = G.H + 10; return ((((y + e.distance) % hh) + hh) % hh) - 5; };
      for (const [x, y, k] of GRIT) { g.fillStyle = k > 0.5 ? "rgba(255,255,255,.08)" : "rgba(0,0,0,.15)"; g.beginPath(); g.ellipse(P(x), P(wrap(y)), P(0.25 + k * 0.25), P(0.2 + k * 0.2), 0, 0, 7); g.fill(); }
      const dash = 24, off = e.distance % dash;
      g.fillStyle = "rgba(255,255,255,.55)";
      for (const lane of [33.3, 66.6]) for (let y = off - dash; y < G.H; y += dash) g.fillRect(P(lane - 0.5), P(y), P(1), P(dash * 0.5));
      for (let y = (e.distance % 8) - 8; y < G.H; y += 8) for (const x of [0, G.W - 2]) {
        g.fillStyle = Math.floor((y - e.distance) / 8) % 2 === 0 ? rgb(0.85, 0.22, 0.2) : rgb(0.95, 0.95, 0.95);
        g.fillRect(P(x), P(y), P(2), P(4)); g.fillStyle = rgb(0.95, 0.95, 0.95); g.fillRect(P(x), P(y + 4), P(2), P(4));
      }
      // Gates
      for (const gt of e.gates) {
        const good = G.opGood(gt.op), c = good ? rgb(0.2, 0.85, 0.4) : rgb(0.95, 0.28, 0.28);
        const x = P(gt.x - gt.halfWidth), y = P(gt.y - 4), w = P(gt.halfWidth * 2), hh = P(8);
        g.globalAlpha = gt.used ? 0.35 : 1;
        roundRect(g, x, y, w, hh, P(1.5));
        g.fillStyle = c.replace("rgb", "rgba").replace(")", ",.35)"); g.fill();
        g.lineWidth = P(0.8); g.strokeStyle = c; g.stroke();
        g.fillStyle = lighten(c, -0.2); g.fillRect(x - P(1), y - P(1), P(2), hh + P(2)); g.fillRect(x + w - P(1), y - P(1), P(2), hh + P(2));
        g.fillStyle = "#fff"; g.font = `900 ${P(5)}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
        g.fillText(G.opLabel(gt.op), P(gt.x), P(gt.y + 0.3));
        g.globalAlpha = 1;
      }
      // Crates
      const now = performance.now();
      for (const c of e.crates) {
        const s = G.CRATE_HALF, x = P(c.x - s), y = P(c.y - s), w = P(s * 2);
        shadow(g, P(c.x), P(c.y + s), P(s), P(1.5));
        roundRect(g, x, y, w, w, P(1)); g.fillStyle = now - (c.hitAt ?? 0) < 80 ? "#fff" : rgb(0.72, 0.5, 0.27); g.fill();
        g.strokeStyle = rgb(0.42, 0.27, 0.13); g.lineWidth = P(0.6); g.stroke();
        g.beginPath(); g.moveTo(x, y); g.lineTo(x + w, y + w); g.moveTo(x + w, y); g.lineTo(x, y + w); g.globalAlpha = 0.35; g.stroke(); g.globalAlpha = 1;
        g.font = `${P(5)}px system-ui`; g.textAlign = "center"; g.textBaseline = "middle"; g.fillText(REWARD_ICON[c.reward], P(c.x), P(c.y - 1));
        g.font = `900 ${P(3.2)}px ui-rounded, system-ui`; g.fillStyle = "#fff"; g.fillText(String(Math.ceil(c.hp)), P(c.x), P(c.y + s + 2.5));
      }
      // Enemies
      for (const en of e.enemies) {
        const r = G.KIND[en.kind].radius, col = now - (en.hitAt ?? 0) < 70 ? "#fff" : ENEMY_COLOR[en.kind];
        const bob = Math.sin(now / 120 + en.id) * 0.4;
        shadow(g, P(en.x), P(en.y + r * 0.9), P(r * 0.9), P(r * 0.3));
        // Horns
        g.fillStyle = en.kind === "boss" ? rgb(1, 0.82, 0.3) : rgb(0.95, 0.9, 0.78);
        for (const s of [-1, 1]) { g.beginPath(); g.moveTo(P(en.x + s * r * 0.45), P(en.y - r * 0.6 + bob)); g.lineTo(P(en.x + s * r * 0.85), P(en.y - r * 1.25 + bob)); g.lineTo(P(en.x + s * r * 0.15), P(en.y - r * 0.8 + bob)); g.fill(); }
        shadedCircle(g, P(en.x), P(en.y + bob), P(r), col, rgb(0.15, 0.08, 0.12), Math.max(0.6, P(0.25)));
        g.fillStyle = en.kind === "boss" ? rgb(1, 0.95, 0.5) : "#fff";
        for (const s of [-1, 1]) { g.beginPath(); g.ellipse(P(en.x + s * r * 0.35), P(en.y - r * 0.15 + bob), P(r * 0.22), P(r * 0.26), 0, 0, 7); g.fill(); }
        g.fillStyle = "#111";
        for (const s of [-1, 1]) { g.beginPath(); g.arc(P(en.x + s * r * 0.33), P(en.y - r * 0.05 + bob), P(r * 0.11), 0, 7); g.fill(); }
        if (en.kind !== "runner") {
          healthBar(g, P(en.x - r), P(en.y - r - 3), P(r * 2), P(1.4), en.hp / en.maxHP, en.kind === "boss" ? "#bf5af2" : "#ff453a");
          g.font = `900 ${P(en.kind === "boss" ? 5 : 3.2)}px ui-rounded, system-ui`; g.fillStyle = "#fff"; g.textAlign = "center"; g.textBaseline = "middle";
          g.fillText(String(Math.ceil(en.hp)), P(en.x), P(en.y + r * 0.5 + bob));
        }
      }
      // Bullets
      g.fillStyle = rgb(1, 0.97, 0.75); g.shadowColor = "rgba(255,220,80,.9)"; g.shadowBlur = P(1.2);
      for (const b of e.bullets) { g.beginPath(); g.ellipse(P(b.x), P(b.y), P(0.6), P(1.4), 0, 0, 7); g.fill(); }
      g.shadowBlur = 0;
      // Squad
      if (e.squad > 0) {
        const R = G.squadRadius(e), shown = Math.min(e.squad, 40);
        shadow(g, P(e.squadX), P(G.SQUAD_Y + R * 0.8), P(R * 1.05), P(R * 0.35));
        if (e.shields > 0) { g.strokeStyle = "rgba(100,210,255,.7)"; g.lineWidth = P(0.8); g.beginPath(); g.arc(P(e.squadX), P(G.SQUAD_Y), P(R + 2), 0, 7); g.stroke(); }
        const s = Math.max(1.1, Math.min(2.4, R / Math.sqrt(shown) * 0.9));
        for (let i = 0; i < shown; i++) {
          const a = i * 2.39996, d = Math.sqrt(i / shown) * (R - s);
          const x = e.squadX + Math.cos(a) * d, y = G.SQUAD_Y + Math.sin(a) * d * 0.8 + Math.sin(now / 90 + i) * 0.2;
          shadedCircle(g, P(x), P(y), P(s), hurtT > 0 ? "#ff6b6b" : rgb(0.25, 0.55, 1), rgb(0.08, 0.12, 0.25), Math.max(0.5, P(0.18)));
        }
        g.font = `900 ${P(5)}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
        g.lineWidth = 3; g.strokeStyle = "rgba(0,0,0,.6)"; g.strokeText(String(e.squad), P(e.squadX), P(G.SQUAD_Y + R + 5));
        g.fillStyle = "#fff"; g.fillText(String(e.squad), P(e.squadX), P(G.SQUAD_Y + R + 5));
      }
      fx.draw(g, u);
      const b = G.boss(e);
      if (b) healthBar(g, P(10), P(3), P(80), P(2.4), b.hp / b.maxHP, "#bf5af2");
      g.restore();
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
