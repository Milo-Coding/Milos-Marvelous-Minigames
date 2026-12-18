// Hero Defense view, shared by Bow Rider and Ice Survive. Drag anywhere on
// the field for a joystick; the camera follows the Hero, 100 units wide.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap, plural } from "../core/store.js";
import { FX, shadedCircle, shadow, healthBar, lighten, rgb } from "./fx.js";
import * as E from "./heroDefenseEngine.js";

const STICK = 44;
const NAME = { archers: "Archers", catapult: "Catapult", frost: "Frost", walls: "Walls", hero: "Hero", tower: "Spear Tower", base: "Base", repair: "Repair", barricade: "Wall", post: "Spear Post" };
const ICON = { archers: "🏹", catapult: "🪨", frost: "❄️", walls: "🛡️", hero: "🐎", tower: "🗼", base: "🏠", repair: "🔨", barricade: "🧱", post: "🔱" };
const ENEMY_LOOK = {
  raider: { color: rgb(0.78, 0.25, 0.22) }, runner: { color: rgb(0.92, 0.55, 0.2) }, brute: { color: rgb(0.45, 0.2, 0.18) }, warlord: { color: rgb(0.4, 0.18, 0.55) },
  wolf: { emoji: "🐺" }, bear: { emoji: "🐻" }, greatBear: { emoji: "🐻‍❄️" },
};
const RES_ICON = { gold: "🪙", wood: "🪵", meat: "🍖" };

export function heroDefense(style) {
  const { id: ID, variant, tint: TINT, rules: RULES } = style;
  const ice = variant === "iceSurvive";
  const SNOW = Array.from({ length: 70 }, () => [Math.random(), Math.random(), 0.4 + Math.random() * 0.8]);
  const DECOR = Array.from({ length: 160 }, () => [Math.random() * E.W, Math.random() * E.H, Math.random()]);
  return {
    mount(ctx) {
      const root = ctx.root;
      let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
      let cv, scale = 3, stick = null, banner = null, bannerT = 0, hudEls = {}, hurtT = 0;
      const fx = new FX();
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
          case "killed":
            fx.burst(ev.x, ev.y, ice ? rgb(0.85, 0.85, 0.9) : ENEMY_LOOK[ev.enemy].color ?? "#a33", { count: 8, speed: [6, 18], size: [0.3, 0.6], life: [0.3, 0.5], look: "chunk", gravity: 40 }); break;
          case "picked": fx.popup(`+${ev.n}`, ev.x, ev.y, true, 0.7); break;
          case "chopped": fx.burst(ev.x, ev.y, rgb(0.6, 0.42, 0.25), { count: 4, speed: [6, 14], size: [0.25, 0.45], life: [0.25, 0.45], look: "chunk", gravity: 40, upward: 8 }); break;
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

      function draw(time) {
        const g = cv.ctx, e = engine, s = scale;
        const cam = camera();
        const [shx, shy] = fx.offset(s);
        g.clearRect(0, 0, cv.width, cv.height);
        g.save();
        roundRect(g, 0, 0, cv.width, cv.height, 12); g.clip();
        g.translate(shx - cam.ox * s, shy - cam.oy * s);
        const X = (x) => x * s;
        const vis = (x, y, m = 8) => x > cam.ox - m && x < cam.ox + cam.vw + m && y > cam.oy - m && y < cam.oy + cam.vh + m;
        // Ground
        g.fillStyle = ice ? rgb(0.9, 0.93, 0.97) : rgb(0.42, 0.66, 0.3);
        g.fillRect(X(-10), X(-10), X(E.W + 20), X(E.H + 20));
        for (const [x, y, k] of DECOR) {
          if (!vis(x, y)) continue;
          g.fillStyle = ice ? `rgba(150,175,205,${0.15 + k * 0.15})` : `rgba(${k > 0.5 ? "255,255,200" : "20,70,20"},${0.08 + k * 0.1})`;
          g.beginPath(); g.ellipse(X(x), X(y), X(0.8 + k * 1.6), X(0.5 + k), 0, 0, 7); g.fill();
        }
        g.strokeStyle = "rgba(0,0,0,.25)"; g.lineWidth = 2; g.strokeRect(0, 0, X(E.W), X(E.H));
        // Yard
        g.fillStyle = ice ? "rgba(160,130,90,.18)" : "rgba(190,160,110,.35)";
        g.beginPath(); g.arc(X(E.BX), X(E.BY), X(E.HOME_R), 0, 7); g.fill();
        // Frost
        if (E.level(e, "frost") > 0) {
          g.fillStyle = "rgba(120,200,255,.12)"; g.strokeStyle = "rgba(120,200,255,.5)"; g.lineWidth = 1.5;
          g.beginPath(); g.arc(X(E.BX), X(E.BY), X(E.frostRadius(e)), 0, 7); g.fill(); g.stroke();
        }
        // Pads
        const baseLv = E.level(e, "base");
        for (const p of e.pads) {
          if (!vis(p.x, p.y, 10)) continue;
          const locked = p.unlockAt > baseLv, built = (p.upgrade === "barricade" || p.upgrade === "post") && p.level > 0;
          const r = E.PAD_R, alpha = locked || p.rest > 0 ? 0.55 : 1;
          if (!built) {
            shadow(g, X(p.x), X(p.y + 0.8), X(r * 1.05), X(r * 0.9));
            g.globalAlpha = alpha;
            shadedCircle(g, X(p.x), X(p.y), X(r), ice ? rgb(0.78, 0.83, 0.9) : rgb(0.86, 0.83, 0.76), "rgba(0,0,0,.25)", 1);
            g.globalAlpha = 1;
            g.setLineDash(locked ? [4, 3] : []);
            g.strokeStyle = locked ? "gray" : TINT; g.lineWidth = 2;
            g.beginPath(); g.arc(X(p.x), X(p.y), X(r), 0, 7); g.stroke();
            g.setLineDash([]);
            if (!locked) { const pulse = 0.5 + 0.5 * Math.sin(time * 3 + p.x); g.globalAlpha = 0.35 + 0.4 * pulse; g.lineWidth = X(0.35); g.beginPath(); g.arc(X(p.x), X(p.y), X(r - 0.9), 0, 7); g.stroke(); g.globalAlpha = 1; }
            g.font = `${X(2.8)}px system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
            g.fillText(locked ? "🔒" : ice && p.upgrade === "hero" ? "🚶" : ICON[p.upgrade], X(p.x), X(p.y - 0.8));
            g.font = `700 ${X(1.9)}px ui-rounded, system-ui`; g.fillStyle = "rgba(0,0,0,.7)";
            g.fillText(locked ? `Base ${p.unlockAt}` : p.upgrade === "repair" ? "Repair" : p.level > 0 ? `Lv ${p.level}` : p.upgrade === "barricade" || p.upgrade === "post" ? "Build" : "New", X(p.x), X(p.y + 2.8));
          } else if (p.upgrade === "barricade") {
            g.fillStyle = rgb(0.6, 0.4, 0.22); g.strokeStyle = rgb(0.36, 0.22, 0.11); g.lineWidth = 1;
            for (let k = -2; k <= 2; k++) { roundRect(g, X(p.x + k * 1.6 - 0.7), X(p.y - 3), X(1.4), X(5), X(0.5)); g.fill(); g.stroke(); }
            healthBar(g, X(p.x - 4), X(p.y - 5), X(8), X(0.9), p.hp / E.barricadeMaxHP(p.level), "#ff9500");
            g.font = `700 ${X(1.9)}px ui-rounded, system-ui`; g.fillStyle = "rgba(0,0,0,.7)"; g.textAlign = "center"; g.fillText(`Lv ${p.level}`, X(p.x), X(p.y + 4));
          } else {
            g.fillStyle = rgb(0.6, 0.4, 0.22); g.fillRect(X(p.x - 0.5), X(p.y - 4), X(1), X(6));
            shadedCircle(g, X(p.x), X(p.y - 4), X(1.6), rgb(0.55, 0.6, 0.68), "rgba(0,0,0,.4)", 1);
            g.font = `700 ${X(1.9)}px ui-rounded, system-ui`; g.fillStyle = "rgba(0,0,0,.7)"; g.textAlign = "center"; g.fillText(`Lv ${p.level}`, X(p.x), X(p.y + 3.6));
          }
          if (!locked) {
            const pr = E.price(e, p);
            if (pr && p.paid > 0) {
              g.lineCap = "round";
              g.strokeStyle = "rgba(255,149,0,.5)"; g.lineWidth = 8; g.beginPath(); g.arc(X(p.x), X(p.y), X(r), -Math.PI / 2, -Math.PI / 2 + (2 * Math.PI * p.paid) / pr.amount); g.stroke();
              g.strokeStyle = "#ffd60a"; g.lineWidth = 4; g.stroke(); g.lineCap = "butt";
            }
            const text = pr ? `${pr.amount - p.paid} ${pr.resource}` : "MAX";
            g.font = `900 ${X(2.2)}px ui-rounded, system-ui`; g.textAlign = "center";
            g.fillStyle = "rgba(0,0,0,.45)"; g.fillText(text, X(p.x) + 1, X(p.y - r - 2) + 1);
            g.fillStyle = ice ? rgb(0.2, 0.25, 0.35) : "#fff"; g.fillText(text, X(p.x), X(p.y - r - 2));
          }
        }
        // Base
        shadow(g, X(E.BX), X(E.BY + 7), X(E.BASE_R * 1.1), X(4));
        if (ice) {
          g.fillStyle = rgb(0.55, 0.36, 0.2); roundRect(g, X(E.BX - 8), X(E.BY - 4), X(16), X(11), X(1)); g.fill();
          g.fillStyle = "#fff"; g.beginPath(); g.moveTo(X(E.BX - 10), X(E.BY - 3)); g.lineTo(X(E.BX), X(E.BY - 11)); g.lineTo(X(E.BX + 10), X(E.BY - 3)); g.fill();
          g.strokeStyle = rgb(0.36, 0.22, 0.11); g.lineWidth = 1; g.stroke();
          g.fillStyle = "rgba(255,190,90,.9)"; g.fillRect(X(E.BX - 2), X(E.BY + 1), X(4), X(6));
        } else {
          const stone = rgb(0.7, 0.68, 0.62);
          g.fillStyle = stone; g.strokeStyle = "rgba(0,0,0,.35)"; g.lineWidth = 1;
          roundRect(g, X(E.BX - 9), X(E.BY - 5), X(18), X(12), X(1)); g.fill(); g.stroke();
          for (const dx of [-9, 6]) { g.fillStyle = lighten(stone, -0.08); g.fillRect(X(E.BX + dx), X(E.BY - 9), X(3), X(16)); g.strokeRect(X(E.BX + dx), X(E.BY - 9), X(3), X(16)); }
          g.fillStyle = rgb(0.35, 0.22, 0.12); roundRect(g, X(E.BX - 2.5), X(E.BY + 1), X(5), X(6), X(2)); g.fill();
          g.fillStyle = TINT; g.beginPath(); g.moveTo(X(E.BX), X(E.BY - 14)); g.lineTo(X(E.BX + 5), X(E.BY - 12.5)); g.lineTo(X(E.BX), X(E.BY - 11)); g.fill();
          g.strokeStyle = "#333"; g.beginPath(); g.moveTo(X(E.BX), X(E.BY - 14)); g.lineTo(X(E.BX), X(E.BY - 5)); g.stroke();
        }
        healthBar(g, X(E.BX - 9), X(E.BY - 16), X(18), X(1.3), e.baseHP / E.baseMaxHP(e), "#ff9500");
        // Pickups
        for (const p of e.pickups) {
          if (!vis(p.x, p.y)) continue;
          g.font = `${X(p.resource === "gold" ? 2.6 : 3)}px system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
          g.fillText(RES_ICON[p.resource], X(p.x), X(p.y + Math.sin(time * 4 + p.id) * 0.3));
        }
        // Standing things, in depth order: trees, enemies, hero.
        const standing = [];
        for (const t of e.trees) if (vis(t.x, t.y)) standing.push({ y: t.y, draw: () => drawTree(g, X, t) });
        for (const en of e.enemies) if (vis(en.x, en.y)) standing.push({ y: en.y, draw: () => drawEnemy(g, X, en, time) });
        if (E.isHeroUp(e)) standing.push({ y: e.heroY, draw: () => drawHero(g, X, e, time) });
        standing.sort((a, b) => a.y - b.y).forEach((t) => t.draw());
        // Projectiles
        for (const p of e.projectiles) {
          const a = Math.atan2(p.ty - p.y, p.tx - p.x);
          g.save(); g.translate(X(p.x), X(p.y)); g.rotate(a);
          if (p.kind === "stone") {
            const total = Math.hypot(p.tx - p.sx, p.ty - p.sy) || 1, left = Math.hypot(p.tx - p.x, p.ty - p.y);
            const lift = Math.sin(Math.PI * (1 - left / total)) * 6;
            g.rotate(-a); shadedCircle(g, 0, X(-lift), X(1.3), rgb(0.5, 0.48, 0.45), "rgba(0,0,0,.5)", 1);
          } else if (p.kind === "spear") {
            g.strokeStyle = rgb(0.55, 0.38, 0.2); g.lineWidth = X(0.35); g.beginPath(); g.moveTo(X(-2.5), 0); g.lineTo(X(1.5), 0); g.stroke();
            g.fillStyle = "#bbb"; g.beginPath(); g.moveTo(X(2.5), 0); g.lineTo(X(1.3), X(-0.5)); g.lineTo(X(1.3), X(0.5)); g.fill();
          } else {
            g.strokeStyle = rgb(0.45, 0.3, 0.15); g.lineWidth = X(0.25); g.beginPath(); g.moveTo(X(-1.8), 0); g.lineTo(X(1.4), 0); g.stroke();
            g.fillStyle = p.kind === "towerArrow" ? TINT : "#ddd"; g.beginPath(); g.moveTo(X(2), 0); g.lineTo(X(1.2), X(-0.4)); g.lineTo(X(1.2), X(0.4)); g.fill();
          }
          g.restore();
        }
        fx.draw(g, s);
        g.restore();
        // Night and snowfall, in screen space.
        if (ice) {
          const nightK = E.isNight(e) ? 1 : Math.max(0, 1 - e.nextWaveIn / 8) * 0.6;
          if (nightK > 0) {
            const hx = (E.isHeroUp(e) ? e.heroX : E.BX) - cam.ox, hy = (E.isHeroUp(e) ? e.heroY : E.BY) - cam.oy;
            const gr = g.createRadialGradient(hx * s, hy * s, s * 8, hx * s, hy * s, s * 45);
            gr.addColorStop(0, "rgba(10,20,60,0)"); gr.addColorStop(1, `rgba(10,20,60,${0.55 * nightK})`);
            g.fillStyle = gr; g.fillRect(0, 0, cv.width, cv.height);
          }
          g.fillStyle = "rgba(255,255,255,.85)";
          for (const [fx0, fy0, k] of SNOW) {
            const x = ((fx0 * cv.width + Math.sin(time * k + fy0 * 9) * 12) % cv.width + cv.width) % cv.width;
            const y = (fy0 * cv.height + time * 22 * k) % cv.height;
            g.beginPath(); g.arc(x, y, 1 + k, 0, 7); g.fill();
          }
        }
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

      function drawTree(g, X, t) {
        shadow(g, X(t.x), X(t.y + 1), X(3), X(1.2));
        if (t.wood === 0) { g.fillStyle = rgb(0.5, 0.33, 0.18); g.beginPath(); g.ellipse(X(t.x), X(t.y), X(1.4), X(0.9), 0, 0, 7); g.fill(); return; }
        g.font = `${X(7)}px system-ui`; g.textAlign = "center"; g.textBaseline = "bottom";
        g.fillText("🌲", X(t.x), X(t.y + 1.5));
        g.textBaseline = "middle";
      }
      function drawEnemy(g, X, en, time) {
        const r = E.ENEMY[en.kind].radius, look = ENEMY_LOOK[en.kind];
        const hit = Date.now() - (en.hitAt ?? 0) < 90;
        shadow(g, X(en.x), X(en.y + r * 0.8), X(r), X(r * 0.35));
        const bob = Math.sin(time * 10 + en.id) * 0.3;
        if (look.emoji) {
          g.font = `${X(r * 2.6)}px system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
          if (hit) g.filter = "brightness(2)";
          g.fillText(look.emoji, X(en.x), X(en.y + bob));
          g.filter = "none";
        } else {
          shadedCircle(g, X(en.x), X(en.y + bob), X(r), hit ? "#fff" : look.color, "rgba(0,0,0,.55)", 1);
          g.fillStyle = rgb(0.95, 0.8, 0.65); g.beginPath(); g.arc(X(en.x), X(en.y - r * 0.2 + bob), X(r * 0.45), 0, 7); g.fill();
          g.fillStyle = "#111"; for (const sx of [-1, 1]) { g.beginPath(); g.arc(X(en.x + sx * r * 0.18), X(en.y - r * 0.25 + bob), X(r * 0.08), 0, 7); g.fill(); }
          if (en.kind === "warlord") { g.fillStyle = "#ffd60a"; g.beginPath(); g.moveTo(X(en.x - r * 0.5), X(en.y - r * 0.7)); g.lineTo(X(en.x - r * 0.3), X(en.y - r * 1.2)); g.lineTo(X(en.x), X(en.y - r * 0.85)); g.lineTo(X(en.x + r * 0.3), X(en.y - r * 1.2)); g.lineTo(X(en.x + r * 0.5), X(en.y - r * 0.7)); g.fill(); }
        }
        if (en.chilled > 0) { g.strokeStyle = "rgba(120,200,255,.8)"; g.lineWidth = 1.5; g.beginPath(); g.arc(X(en.x), X(en.y), X(r + 0.6), 0, 7); g.stroke(); }
        if (en.hp < en.maxHP) healthBar(g, X(en.x - r), X(en.y - r - 2), X(r * 2), X(0.8), en.hp / en.maxHP, "#ff453a");
      }
      function drawHero(g, X, e, time) {
        const x = e.heroX, y = e.heroY, moving = !!(e.moveX || e.moveY);
        const bob = moving ? Math.abs(Math.sin(time * 12)) * 0.6 : 0;
        shadow(g, X(x), X(y + 2.2), X(3), X(1.1));
        if (ice) {
          shadedCircle(g, X(x), X(y - bob), X(2.4), rgb(0.75, 0.2, 0.18), "rgba(0,0,0,.5)", 1);
          shadedCircle(g, X(x), X(y - 2.4 - bob), X(1.4), rgb(0.96, 0.82, 0.68), "rgba(0,0,0,.4)", 1);
          g.save(); g.translate(X(x), X(y - bob)); g.rotate(e.heroFacing + (e.swingTimer > 0 ? Math.sin(e.swingTimer * 30) : 0.6));
          g.strokeStyle = rgb(0.5, 0.33, 0.18); g.lineWidth = X(0.4); g.beginPath(); g.moveTo(0, 0); g.lineTo(X(3.6), 0); g.stroke();
          g.fillStyle = "#ccc"; g.fillRect(X(3), X(-1), X(1), X(1.4)); g.restore();
          const c = E.carried(e);
          if (c > 0) { g.fillStyle = rgb(0.55, 0.36, 0.2); const n = Math.min(8, Math.ceil(c / 3)); for (let i = 0; i < n; i++) g.fillRect(X(x - 1.4), X(y - 4.8 - bob - i * 0.7), X(2.8), X(0.6)); }
        } else {
          const dir = Math.cos(e.heroFacing) >= 0 ? 1 : -1;
          g.save(); g.translate(X(x), X(y - bob)); g.scale(dir, 1);
          g.fillStyle = rgb(0.55, 0.36, 0.22); roundRect(g, X(-3), X(-1.2), X(6), X(2.6), X(1.2)); g.fill();
          g.fillRect(X(2), X(-2.6), X(1.4), X(2.2)); g.beginPath(); g.ellipse(X(3.4), X(-2.6), X(1.3), X(0.8), 0, 0, 7); g.fill();
          g.strokeStyle = rgb(0.3, 0.2, 0.12); g.lineWidth = X(0.5);
          for (const lx of [-2.2, -1, 1, 2.2]) { g.beginPath(); g.moveTo(X(lx), X(1)); g.lineTo(X(lx + Math.sin(time * 14 + lx) * (moving ? 0.6 : 0)), X(2.6)); g.stroke(); }
          shadedCircle(g, 0, X(-2.6), X(1.3), TINT, "rgba(0,0,0,.5)", 1);
          shadedCircle(g, 0, X(-4.3), X(0.9), rgb(0.96, 0.82, 0.68), "rgba(0,0,0,.4)", 1);
          g.restore();
        }
        if (e.heroHP < E.heroMaxHP(e)) healthBar(g, X(x - 3), X(y - 7), X(6), X(0.7), e.heroHP / E.heroMaxHP(e), "#34c759");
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
        let sinceSave = 0, time = 0;
        stop = loop((dt) => {
          dt = Math.min(dt, 0.1);
          time += dt;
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
          draw(time);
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
