// The screen of Bow Rider and Ice Survive. Drag anywhere on the field for a
// joystick, or use the arrow keys; the camera follows the Hero.
import { h, haptic } from "../core/ui.js";
import { plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { upgrades } from "../core/upgrades.js";
import { workshop } from "../core/workshop.js";
import { fullCanvas, runGame, runHeader } from "../core/rungame.js";
import { FX, rgb } from "./fx.js";
import { NAME, fieldPainter } from "./heroField.js";
import * as E from "./heroDefenseEngine.js";

/** How far a drag goes to move at full speed, in points. */
const STICK = 44;
const KEYS = { ArrowLeft: "l", ArrowRight: "r", ArrowUp: "u", ArrowDown: "d", a: "l", d: "r", w: "u", s: "d" };

export function heroDefense({ id: ID, tint: TINT, rules, currency, icon, shop }) {
  const ice = ID === "iceSurvive", names = E.BASE_NAMES[ID], word = ice ? "Night" : "Wave";
  return {
    mount(ctx) {
      let view = null, els = {}, header = null, stick = null, banner = 0, headerBottom = 150;
      const fx = new FX(), paint = fieldPainter({ ice, tint: TINT, fx }), keys = new Set();
      const game = runGame(ctx, {
        id: ID, tint: TINT, rules, E, isDarkScene: true, isCompact: true, unit: ice ? "night" : "wave", startButton: `🔨 ${shop}`,
        draw: playing, newRun: () => E.create(ID, upgrades.load(ID).levels), canLoad: (e) => e.rulesVersion === E.RULES_VERSION,
        options: (redraw) => workshop(ID, E.UPGRADES[ID], { title: shop, currency, icon, tint: TINT }, redraw),
        scene: () => {
          const back = fullCanvas(), e = E.create(ID, {}, 1);
          back.fit();
          const { scale, camera } = place(e, back, 0);
          paint(back.ctx, e, camera, scale, 0, back.width, back.height, 0, true);
          // Snow is too bright for the title: dusk falls on the start screen.
          if (ice) { back.ctx.fillStyle = "rgba(15,25,61,.5)"; back.ctx.fillRect(0, 0, back.width, back.height); }
          return back.canvas;
        },
        summary: (e) => `${word} ${Math.max(1, e.wave)} · ${names[E.level(e, "base") - 1]}`,
        result: (e) => ({ title: "The Base Fell", detail: `${ice ? plural(e.kills, "animal") : plural(e.kills, "enemy", "enemies")} · +${E.reward(e)} ${currency}` }),
        onRunEnd: (e) => upgrades.earn(ID, E.reward(e)), onTick: tick, onFrame: draw,
      });

      function onKey(ev) {
        const k = KEYS[ev.key];
        if (!k || !game.engine || game.paused || game.isOver()) return;
        ev.preventDefault();
        if (ev.type === "keydown") keys.add(k); else keys.delete(k);
      }
      for (const type of ["keydown", "keyup"]) document.addEventListener(type, onKey);
      ctx.onCleanup(() => { for (const type of ["keydown", "keyup"]) document.removeEventListener(type, onKey); });

      function show(text) {
        els.banner.textContent = text;
        els.banner.style.opacity = 1;
        banner = 2.2;
      }
      function handle(ev) {
        switch (ev.kind) {
          case "waveStarted": show(ev.wave % 5 ? (ice ? `Night ${ev.wave} falls` : `Wave ${ev.wave}`) : ice ? `Night ${ev.wave}: the Great Bear is out!` : `Wave ${ev.wave}: a Warlord comes!`); sound.play("whoosh"); break;
          case "waveCleared": show(ice ? `Dawn! Night ${ev.wave} survived` : `Wave ${ev.wave} cleared!`); haptic([20, 40, 20]); sound.play("star"); break;
          case "levelUp": {
            const isBase = ev.upgrade === "base";
            show(isBase ? `${names[ev.level - 1]} built! New plots are open` : `${NAME[ev.upgrade]} ${ev.level === 1 ? "ready" : `level ${ev.level}`}`);
            haptic([20, 40, 20]);
            sound.play(isBase ? "win" : "buy");
            if (isBase) celebrate();
            break;
          }
          case "cleared": show(`${E.SIDE_NAME[ev.side]} cleared! Watch its road`); haptic([20, 40, 20]); sound.play("win"); break;
          case "earned": fx.popup(`+${ev.n}`, ev.x, ev.y - 9, true, 0.9); break;
          case "rescued": show("Survivor rescued!"); haptic([20, 40, 20]); sound.play("star"); break;
          case "noRoom": show("No room: build a Shelter first"); break;
          case "fireOut": show("The fire is dying! Bring wood"); haptic(40); sound.play("bump"); break;
          case "repaired": show("Repaired"); haptic(20); sound.play("pop3"); break;
          case "heroDown": show(ice ? "Hero down! What it carried is lost" : "Hero down! Back in 5 seconds"); haptic(40); sound.play("bump"); break;
          case "baseHit": fx.shake(3); haptic(10); break;
          case "banked": show([ev.wood > 0 && `+${ev.wood} wood`, ev.meat > 0 && `+${ev.meat} meat`].filter(Boolean).join(" · ")); sound.play("pop2"); break;
          case "stackFull": if (banner <= 0) show("Stack full: head home"); break;
          case "splash":
            fx.ring(ev.x, ev.y, 10, "rgba(255,255,255,.9)", 0.35);
            fx.burst(ev.x, ev.y, rgb(0.72, 0.64, 0.5), { count: 10, speed: [6, 16], size: [0.8, 1.4], life: [0.4, 0.7], look: "smoke", drag: 4 });
            fx.burst(ev.x, ev.y, rgb(0.45, 0.42, 0.4), { count: 6, speed: [10, 22], size: [0.3, 0.5], life: [0.3, 0.5], look: "chunk", gravity: 50, upward: 10 });
            fx.shake(1.5, 0.15);
        }
      }
      /** Dust and a ring all around a Base that just grew. */
      function celebrate() {
        const e = game.engine, x = E.baseX(e), y = E.baseY(e), r = E.baseRadius(e);
        for (let k = 0; k < 10; k++) fx.burst(x + Math.cos(k * 0.628) * r, y + Math.sin(k * 0.628) * r, "#fff", { count: 4, speed: [4, 12], size: [0.9, 1.6], life: [0.5, 0.9], look: "smoke", drag: 3 });
        fx.ring(x, y, r * 2.4, "#ffd60a", 0.7);
      }

      function tick(dt) {
        const e = game.engine;
        // Read afresh each time, so a finger lifted while paused can't leave the Hero walking.
        if (stick) { const len = Math.hypot(stick.dx, stick.dy); E.move(e, len < 6 ? 0 : stick.dx / STICK, len < 6 ? 0 : stick.dy / STICK); }
        else E.move(e, keys.has("r") - keys.has("l"), keys.has("d") - keys.has("u"));
        for (const ev of E.tick(e, Math.min(dt, 0.1))) handle(ev);
        fx.update(Math.min(dt, 0.1));
        banner -= dt;
        if (banner <= 0) els.banner.style.opacity = 0;
        hud();
        if (e.isOver) { stick = null; haptic([60, 40, 60]); game.commit(); }
      }

      function hud() {
        const e = game.engine, between = E.isBetweenWaves(e), next = `${Math.max(0, Math.ceil(e.nextWaveIn))}s`;
        header.set(e.score, game.shownBest(), ice ? [e.wood, e.meat, `${E.carried(e)}/${E.stackSize(e)}`] : [e.gold.toLocaleString()]);
        els.clock.textContent = `${ice ? (E.isNight(e) ? "🌙" : "☀️") : between ? "⏳" : "🚩"} ${between ? next : `${word} ${e.wave}`}`;
        const meter = (el, v, most, color) => { const f = Math.max(0, Math.min(1, v / most)); el.style.width = `max(24px, ${f * 100}%)`; el.style.background = f < 0.3 ? "#ff453a" : color; };
        meter(els.base, e.baseHP, E.baseMaxHP(e), "#ff9f0a");
        meter(els.hero, e.heroHP, E.heroMaxHP(e), "#30d158");
        els.back.textContent = E.isHeroUp(e) || e.isOver ? "" : `Back in ${Math.ceil(e.respawnIn)}`;
      }

      function playing() {
        view = fullCanvas();
        header = runHeader(ice ? ["Wood", "Meat", "Carrying"] : ["Gold"]);
        fx.reset(); stick = null; banner = 0; keys.clear();
        const meter = (key, label, emoji) => h("div.meter", { "aria-label": label }, (els[key] = h("i")), h("span", emoji));
        els.top = h("div.herotop", header.el, h("div.meters", meter("base", "Base health", ice ? "🔥" : "🏰"), meter("hero", "Hero health", ice ? "🚶" : "🏇"), (els.clock = h("b.mono"))), (els.banner = h("div.banner", { role: "status" })));
        els.back = h("div.heroback");
        const { canvas } = view;
        canvas.setAttribute("aria-label", "Field. Drag anywhere, or use the arrow keys, to move the hero.");
        canvas.addEventListener("pointerdown", (ev) => {
          if (game.paused || game.isOver()) return;
          stick = { x: ev.clientX, y: ev.clientY, dx: 0, dy: 0 };
          canvas.setPointerCapture?.(ev.pointerId);
        });
        canvas.addEventListener("pointermove", (ev) => {
          if (!stick) return;
          const dx = ev.clientX - stick.x, dy = ev.clientY - stick.y, k = Math.min(1, STICK / Math.max(1, Math.hypot(dx, dy)));
          stick.dx = dx * k; stick.dy = dy * k;
        });
        for (const type of ["pointerup", "pointercancel"]) canvas.addEventListener(type, () => { stick = null; });
        hud();
        requestAnimationFrame(() => { headerBottom = els.top.querySelector(".meters").getBoundingClientRect().bottom; });
        return h("div", canvas, els.top, els.back);
      }

      /** At least 100 units across and 130 tall, centered on the Hero, and hardly past the edge of the field. */
      function place(e, { width, height }, covered) {
        const scale = Math.min(width / 100, height / 130), vw = width / scale, vh = height / scale, up = E.isHeroUp(e), top = covered / scale;
        const clamp = (v, size, field, before = 0, after = 0) => (size >= field + before + after ? (field - size) / 2 : Math.min(Math.max(-before, v), field + after - size));
        const x = up ? e.heroX : E.baseX(e), y = up ? e.heroY : E.baseY(e);
        return { scale, camera: { vw, vh, ox: clamp(x - vw / 2, vw, E.width(e)), oy: clamp(y - (vh + top) / 2, vh, E.height(e), top, 8) } };
      }
      function draw() {
        const e = game.engine, g = view.ctx;
        view.fit();
        const { scale, camera } = place(e, view, headerBottom);
        paint(g, e, camera, scale, 1 / 60, view.width, view.height, headerBottom);
        // Shade up top, so the numbers there stay readable.
        const shade = g.createLinearGradient(0, 0, 0, headerBottom + 20);
        shade.addColorStop(0, "rgba(0,0,0,.55)"); shade.addColorStop(0.6, "rgba(0,0,0,.35)"); shade.addColorStop(1, "rgba(0,0,0,0)");
        g.fillStyle = shade; g.fillRect(0, 0, view.width, headerBottom + 20);
        if (!stick) return;
        g.beginPath(); g.arc(stick.x, stick.y, STICK, 0, 7); g.fillStyle = "rgba(0,0,0,.15)"; g.fill(); g.strokeStyle = "rgba(255,255,255,.6)"; g.lineWidth = 3; g.stroke();
        g.beginPath(); g.arc(stick.x + stick.dx, stick.y + stick.dy, 17, 0, 7); g.fillStyle = "rgba(255,255,255,.75)"; g.fill();
      }
    },
  };
}
