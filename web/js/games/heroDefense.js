// Hero Defense view, shared by Bow Rider and Ice Survive. Drag anywhere on
// the field for a joystick; the camera follows the Hero, 100 units wide.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap, plural } from "../core/store.js";
import { FX, rgb } from "./fx.js";
import { fieldPainter } from "./heroField.js";
import * as E from "./heroDefenseEngine.js";

const STICK = 44;
const NAME = { archers: "Archers", catapult: "Catapult", frost: "Frost", walls: "Walls", hero: "Hero", tower: "Spear Tower", base: "Base", repair: "Repair", barricade: "Wall", post: "Spear Post" };
export function heroDefense(style) {
  const { id: ID, variant, tint: TINT, rules: RULES } = style;
  const ice = variant === "iceSurvive";
  return {
    mount(ctx) {
      const root = ctx.root;
      let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
      let cv, scale = 3, stick = null, banner = null, bannerT = 0, hudEls = {}, hurtT = 0;
      const fx = new FX(), paintField = fieldPainter({ ice, tint: TINT, fx });
      const persist = () => { if (!engine) return; if (engine.isOver) saves.delete(ID); else saves.save(ID, engine); };
      ctx.onHide(() => { if (engine && !engine.isOver && !paused) { paused = true; stick = null; render(); } persist(); });
      ctx.onCleanup(() => { stop?.(); persist(); document.removeEventListener("keydown", onKey); document.removeEventListener("keyup", onKey); });
      const keys = new Set();
      function onKey(ev) {
        if (!engine || paused) return;
        const k = { ArrowLeft: "l", ArrowRight: "r", ArrowUp: "u", ArrowDown: "d", a: "l", d: "r", w: "u", s: "d" }[ev.key];
        if (!k) return;
        ev.preventDefault();
        if (ev.type === "keydown") keys.add(k); else keys.delete(k);
        if (!stick) E.move(engine, (keys.has("r") ? 1 : 0) - (keys.has("l") ? 1 : 0), (keys.has("d") ? 1 : 0) - (keys.has("u") ? 1 : 0));
      }
      document.addEventListener("keydown", onKey);
      document.addEventListener("keyup", onKey);

      const summary = (e) => (ice ? `${cap(e.difficulty)} · Night ${e.wave} · ${e.wood} wood · ${e.meat} meat` : `${cap(e.difficulty)} · Wave ${e.wave} · ${e.gold} gold`);
      function setup() {
        ctx.setActions([]);
        stop?.(); stop = null;
        puzzleSetup(root, {
          gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
          savedSummary: pending && summary(pending),
          startNeedsConfirmation: !!pending && E.hasStarted(pending),
          onResume: () => start(pending),
          onStart: (d) => start(E.create(variant, d, (Math.random() * 2 ** 32) >>> 0)),
        });
      }
      function start(e) { pending = null; paused = false; isNewBest = false; ended = false; banner = null; stick = null; fx.reset(); previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }
      const show = (t) => { banner = t; bannerT = 2; };

      function handle(ev) {
        switch (ev.kind) {
          case "waveStarted": show(ice ? (ev.wave % 5 === 0 ? `Night ${ev.wave}: the Great Bear is out!` : `Night ${ev.wave} falls`) : ev.wave % 5 === 0 ? `Wave ${ev.wave}: a Warlord comes!` : `Wave ${ev.wave}`); break;
          case "waveCleared": show(ice ? `Dawn! Night ${ev.wave} survived` : `Wave ${ev.wave} cleared!`); haptic([20, 40, 20]); break;
          case "levelUp":
            show(ev.upgrade === "barricade" || ev.upgrade === "post" ? `${NAME[ev.upgrade]} ${ev.level === 1 ? "built" : `level ${ev.level}`}` : `${NAME[ev.upgrade]} level ${ev.level}`);
            haptic([20, 40, 20]); break;
          case "repaired": show("Repaired"); haptic(20); break;
          case "heroDown": show(ice ? "Hero down! What it carried is lost" : "Hero down! Back in 5 seconds"); hurtT = 0.3; haptic(40); break;
          case "baseHit": hurtT = 0.2; fx.shake(3); haptic(10); break;
          case "banked": show([ev.wood > 0 && `+${ev.wood} wood`, ev.meat > 0 && `+${ev.meat} meat`].filter(Boolean).join(" · ")); break;
          case "stackFull": if (!banner) show("Stack full: head home"); break;
          case "splash":
            fx.ring(ev.x, ev.y, 10, "rgba(255,255,255,.9)", 0.35);
            fx.burst(ev.x, ev.y, rgb(0.72, 0.64, 0.5), { count: 10, speed: [6, 16], size: [0.8, 1.4], life: [0.4, 0.7], look: "smoke", drag: 4 });
            fx.burst(ev.x, ev.y, rgb(0.45, 0.42, 0.4), { count: 6, speed: [10, 22], size: [0.3, 0.5], life: [0.3, 0.5], look: "chunk", gravity: 50, upward: 10 });
            fx.shake(1.5, 0.15); break;
          case "picked": fx.popup(`+${ev.n}`, ev.x, ev.y, true, 0.7); break;
        }
      }

      function hud() {
        const e = engine;
        const best = Math.max(previousBest, E.score(e));
        if (ice) {
          hudEls.a.textContent = e.wavesSurvived;
          hudEls.bLabel.textContent = E.isNight(e) ? "Night" : "Day";
          hudEls.b.textContent = E.isNight(e) ? e.wave : `Dark in ${Math.ceil(e.nextWaveIn)}s`;
          hudEls.wood.textContent = `🪵 ${e.wood}`; hudEls.meat.textContent = `🍖 ${e.meat}`;
          hudEls.stack.textContent = `📦 ${E.carried(e)}/${E.stackSize(e)}`;
          hudEls.stack.style.color = E.carried(e) >= E.stackSize(e) ? "var(--orange)" : "var(--text2)";
        } else {
          hudEls.a.textContent = e.wavesSurvived;
          hudEls.b.textContent = E.isBetweenWaves(e) ? `${e.wave + 1} in ${Math.ceil(e.nextWaveIn)}s` : e.wave;
          hudEls.gold.textContent = e.gold;
        }
        hudEls.best.textContent = best;
        const bar = (el, v, max, color) => { const f = Math.max(0, v) / max; el.style.width = f * 100 + "%"; el.style.background = f < 0.3 ? "#ff3b30" : color; };
        bar(hudEls.baseBar, e.baseHP, E.baseMaxHP(e), "#ff9500");
        bar(hudEls.heroBar, e.heroHP, E.heroMaxHP(e), "#34c759");
      }

      function camera() {
        const vw = cv.width / scale, vh = cv.height / scale;
        const clamp = (v, view, field) => (view >= field ? (field - view) / 2 : Math.min(Math.max(0, v - view / 2), field - view));
        const fx_ = E.isHeroUp(engine) ? engine.heroX : E.BX, fy = E.isHeroUp(engine) ? engine.heroY : E.BY;
        return { ox: clamp(fx_, vw, E.W), oy: clamp(fy, vh, E.H), vw, vh };
      }

      function draw(dt) {
        const g = cv.ctx, e = engine;
        g.clearRect(0, 0, cv.width, cv.height);
        g.save();
        roundRect(g, 0, 0, cv.width, cv.height, 12); g.clip();
        paintField(g, e, camera(), scale, dt, cv.width, cv.height);
        g.restore();
        if (hurtT > 0) { g.fillStyle = `rgba(255,0,0,${hurtT * 0.5})`; g.fillRect(0, 0, cv.width, cv.height); }
        // Banner, respawn, joystick
        g.textAlign = "center"; g.textBaseline = "middle";
        if (banner) {
          g.font = "800 16px system-ui"; const w = g.measureText(banner).width + 28;
          g.globalAlpha = Math.min(1, bannerT * 3);
          roundRect(g, (cv.width - w) / 2, 10, w, 34, 17); g.fillStyle = "rgba(30,30,35,.75)"; g.fill();
          g.fillStyle = "#fff"; g.fillText(banner, cv.width / 2, 28); g.globalAlpha = 1;
        }
        if (!E.isHeroUp(e)) {
          g.font = "800 24px system-ui"; g.lineWidth = 3; g.strokeStyle = "rgba(0,0,0,.5)";
          const t = `Back in ${Math.ceil(e.respawnIn)}`; g.strokeText(t, cv.width / 2, cv.height / 2); g.fillStyle = "#fff"; g.fillText(t, cv.width / 2, cv.height / 2);
        }
        if (stick) {
          g.fillStyle = "rgba(255,255,255,.18)"; g.strokeStyle = "rgba(255,255,255,.5)"; g.lineWidth = 2;
          g.beginPath(); g.arc(stick.sx, stick.sy, STICK, 0, 7); g.fill(); g.stroke();
          g.fillStyle = "rgba(255,255,255,.7)"; g.beginPath(); g.arc(stick.sx + stick.dx, stick.sy + stick.dy, 18, 0, 7); g.fill();
        }
      }

      function playing() {
        const e = engine;
        ctx.setActions([
          !e.isOver && !paused && { label: "❚❚", onClick: () => { paused = true; stick = null; persist(); render(); } },
          { label: "New Game", onClick: async () => {
            if (E.hasStarted(engine) && !engine.isOver && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
            saves.delete(ID); engine = null; render();
          } },
        ].filter(Boolean));
        const w = Math.min(window.innerWidth - 32, 560), hgt = Math.max(260, window.innerHeight - (ice ? 230 : 205));
        cv = makeCanvas(w, hgt);
        scale = w / 100;
        cv.canvas.style.touchAction = "none";
        const stat = (label, key, big) => { hudEls[key] = h("div.mono", { style: { fontSize: big ? "26px" : "18px", fontWeight: 800 } }); hudEls[key + "Label"] = h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label); return h("div", { style: { textAlign: big ? "left" : "center" } }, hudEls[key + "Label"], hudEls[key]); };
        const meter = (icon, key) => h("div", { style: { display: "flex", alignItems: "center", gap: "6px", flex: 1 } }, h("span", icon),
          h("div", { style: { flex: 1, height: "6px", borderRadius: "3px", background: "rgba(120,120,128,.25)", overflow: "hidden" } }, (hudEls[key] = h("div", { style: { height: "100%" } }))));
        clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "stretch", width: w + "px", margin: "0 auto" } },
          ice ? h("div.hud", { style: { alignItems: "flex-end" } }, stat("Nights", "a", true), stat("Day", "b"), stat(`Best · ${cap(e.difficulty)}`, "best"))
            : h("div.hud", { style: { alignItems: "flex-end" } }, stat("Waves", "a", true), stat("Wave", "b"), stat("Gold", "gold"), stat(`Best · ${cap(e.difficulty)}`, "best")),
          ice && h("div", { style: { display: "flex", gap: "16px", fontWeight: 700, fontSize: "14px" } }, (hudEls.wood = h("span.mono")), (hudEls.meat = h("span.mono")), h("span", { style: { flex: 1 } }), (hudEls.stack = h("span.mono"))),
          h("div", { style: { display: "flex", gap: "12px" } }, meter("🏰", "baseBar"), meter(ice ? "🚶" : "🏇", "heroBar")),
          cv.canvas));
        hud();
        const pt = (ev) => { const r = cv.canvas.getBoundingClientRect(); return [ev.clientX - r.left, ev.clientY - r.top]; };
        cv.canvas.addEventListener("pointerdown", (ev) => {
          if (paused || engine.isOver) return;
          const [x, y] = pt(ev);
          stick = { sx: x, sy: y, dx: 0, dy: 0 };
          cv.canvas.setPointerCapture?.(ev.pointerId);
        });
        cv.canvas.addEventListener("pointermove", (ev) => {
          if (!stick) return;
          const [x, y] = pt(ev);
          let dx = x - stick.sx, dy = y - stick.sy;
          const len = Math.hypot(dx, dy);
          if (len > STICK) { dx = (dx / len) * STICK; dy = (dy / len) * STICK; }
          stick.dx = dx; stick.dy = dy;
          if (len < 6) E.move(engine, 0, 0); else E.move(engine, dx / STICK, dy / STICK);
        });
        const release = () => { stick = null; if (engine) E.move(engine, 0, 0); };
        cv.canvas.addEventListener("pointerup", release);
        cv.canvas.addEventListener("pointercancel", release);

        if (paused && !e.isOver) {
          root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
            h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
            h("div", { style: { color: "var(--text2)" } }, summary(e)),
            h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
            h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
        }
        stop?.();
        let sinceSave = 0;
        stop = loop((dt) => {
          dt = Math.min(dt, 0.1);
          if (!paused && !engine.isOver) {
            for (const ev of E.tick(engine, dt)) handle(ev);
            if (engine.isOver) { isNewBest = bests.record(E.score(engine), ID, engine.difficulty); stick = null; persist(); haptic([60, 40, 60]); }
            sinceSave += dt;
            if (sinceSave > 5) { sinceSave = 0; persist(); }
            hud();
          }
          bannerT -= dt; if (bannerT <= 0) banner = null;
          hurtT = Math.max(0, hurtT - dt);
          fx.update(dt);
          draw(dt);
          if (engine.isOver && !ended) {
            ended = true;
            setTimeout(() => scoreCard(root, { title: "The Base Fell", score: E.score(engine), best: Math.max(previousBest, E.score(engine)), isNewBest, tint: TINT,
              detail: ice ? `${plural(engine.wavesSurvived, "night")} survived · ${plural(engine.kills, "animal")}` : `${plural(engine.wavesSurvived, "wave")} survived · ${plural(engine.kills, "enemy", "enemies")}`,
              onAgain: () => start(E.create(variant, engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) }), 400);
          }
        });
      }

      function render() { if (engine) playing(); else setup(); }
      render();
    },
  };
}
