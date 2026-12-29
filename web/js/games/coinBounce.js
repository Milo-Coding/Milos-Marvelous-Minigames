// Coin Bounce view: coins bounce in a steel drum and pay when they hit a Pad.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, cap, clockText } from "../core/store.js";
import { randomSeed } from "../core/rng.js";
import { FX, lighten } from "./fx.js";
import * as C from "./coinBounceEngine.js";

const ID = "coinBounce", TINT = "#2f9e44";
const RULES = "Coins drop off the belt into the drum. Every time one hits a striped pad it's thrown back up and pays you: copper $1, gold $3, emerald $9, sapphire $27, ruby $81, diamond $243. Spend the cash as you go. Add Coin drops in another copper coin, up to 12. Merge turns two coins of your lowest matching kind into one of the next, worth three times as much, and makes room for more. Add Pad puts a pad on another wall, up to 5. Everything costs more each time you buy it. Spending never sets you back: earn the goal in all, before time runs out. A coin that hops out rides the belt again.";
const COLORS = ["#b5713a", "#ffc821", "#2fc46b", "#3d8bff", "#ef3f5b", "#a9ecff"];

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, stop = null, cv, back, unit = 3, els = {};
    let trails = new Map(), padHit = [];
    const fx = new FX();
    const persist = () => { if (!engine) return; if (C.isOver(engine)) saves.delete(ID); else saves.save(ID, engine); };
    const pause = () => { if (engine && !C.isOver(engine) && !paused) { paused = true; persist(); render(); } };
    ctx.onHide(() => { pause(); persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); removeEventListener("resize", onResize); });
    const onResize = () => { if (engine && !C.isOver(engine)) render(); };
    addEventListener("resize", onResize);
    const summary = (e) => `${cap(e.difficulty)} · $${e.earned}/$${C.goal(e)} · ${clockText(e.timeLeft)} left`;

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES, savedSummary: pending && summary(pending),
        startNeedsConfirmation: !!pending && C.hasStarted(pending),
        // Resume paused, so the player has a moment to get ready.
        onResume: () => start(pending, true),
        onStart: (d) => start(C.create(d, randomSeed())),
      });
    }
    function start(e, asPaused = false) { pending = null; paused = asPaused; fx.reset(); trails = new Map(); padHit = []; engine = e; persist(); render(); }

    // --- Buying ---

    function buy(kind) {
      if (paused || C.isOver(engine)) return;
      if (kind === "merge") {
        const m = C.merge(engine);
        if (!m) return;
        const color = COLORS[m.coin.tier];
        trails.delete(m.coin.id);
        fx.burst(m.x, m.y, color, { count: 8, speed: [15, 40], size: [0.5, 0.9], life: [0.25, 0.5], look: "spark" });
        fx.burst(m.coin.x, m.coin.y, color, { count: 16, speed: [20, 55], size: [0.5, 1], life: [0.3, 0.6], look: "spark" });
        fx.ring(m.coin.x, m.coin.y, 12, color, 0.45);
        fx.popup(C.NAMES[m.coin.tier] + "!", m.coin.x, m.coin.y - 4);
      } else if (kind === "pad") {
        if (!C.buyPad(engine)) return;
        padHit[engine.pads - 1] = fx.time;
        const { a, b } = C.WALLS[C.PAD_WALLS[engine.pads - 1]].pad;
        fx.ring((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 14, "#ffc821", 0.45);
      } else if (!C.buyCoin(engine)) return;
      haptic(15);
      persist();
      hud();
    }

    // --- Drawing, in field units ---

    const poly = (g, pts) => { g.beginPath(); pts.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); };

    /** The wall behind, the drum and the machine never change, so they're drawn once. */
    function drawBack() {
      const c = makeCanvas(C.W * unit, C.H * unit), g = c.ctx;
      g.scale(unit, unit);
      const sky = g.createLinearGradient(0, 0, C.W, 0);
      sky.addColorStop(0, "#14203f"); sky.addColorStop(0.5, "#2c4a86"); sky.addColorStop(1, "#14203f");
      g.fillStyle = sky; g.fillRect(0, 0, C.W, C.H);
      for (const [x, y, w, hh] of [[60, 3, 34, 16], [66, 68, 14, 15], [18, 84, 14, 22], [4, 112, 18, 20], [80, 114, 16, 18], [22, 3, 14, 7]]) {
        roundRect(g, x, y, w, hh, 1); g.fillStyle = "rgba(8,14,34,.22)"; g.fill();
        g.lineWidth = 0.4; g.strokeStyle = "rgba(6,10,26,.6)"; g.stroke();
        g.fillStyle = "rgba(150,180,235,.28)";
        for (const [rx, ry] of [[x + 1.6, y + 1.6], [x + w - 1.6, y + 1.6], [x + 1.6, y + hh - 1.6], [x + w - 1.6, y + hh - 1.6]]) { g.beginPath(); g.arc(rx, ry, 0.5, 0, 7); g.fill(); }
      }
      return c.canvas;
    }

    let front;
    function drawFront() {
      const c = makeCanvas(C.W * unit, C.H * unit), g = c.ctx;
      g.scale(unit, unit);
      // The drum: plates just outside the line the coins bounce off.
      const T = 6, D = C.DRUM, outer = D.map(([x, y], i) => {
        const n = [C.WALLS[i - 1]?.n, C.WALLS[i]?.n].filter(Boolean), sx = n.reduce((s, v) => s + v[0], 0), sy = n.reduce((s, v) => s + v[1], 0);
        const k = n.length === 1 ? 1 : 2 / (sx * sx + sy * sy);
        return [x - sx * k * T, y - sy * k * T];
      });
      g.lineJoin = "round";
      C.WALLS.forEach((w, i) => {
        poly(g, [D[i], D[i + 1], outer[i + 1], outer[i]]); g.closePath();
        // Lit from above: faces turned up are brighter.
        const lit = 0.5 - w.n[1] * 0.12 + (i === 0 || i === 6 ? 0.22 : 0);
        g.fillStyle = `rgb(${lit * 225},${lit * 245},${lit * 262})`; g.fill();
        g.lineWidth = 0.7; g.strokeStyle = "#1b2433"; g.stroke();
        const mx = (D[i][0] + D[i + 1][0] + outer[i][0] + outer[i + 1][0]) / 4, my = (D[i][1] + D[i + 1][1] + outer[i][1] + outer[i + 1][1]) / 4;
        g.save(); g.translate(mx, my); g.rotate(Math.atan2(w.b[1] - w.a[1], w.b[0] - w.a[0]));
        g.fillStyle = "#1e2836";
        if (i % 2) for (let k = -2; k <= 2; k++) g.fillRect(k * 1.3 - 0.3, -1.5, 0.6, 3);
        else for (const x of [-7, 7]) { g.beginPath(); g.arc(x, 0, 0.9, 0, 7); g.fill(); }
        g.restore();
      });
      poly(g, D); g.lineWidth = 1; g.strokeStyle = "rgba(215,232,250,.75)"; g.stroke();
      // The machine at the head of the belt.
      roundRect(g, 5, 10, 9, 9, 1.2); g.fillStyle = "#56657a"; g.fill(); g.lineWidth = 0.6; g.strokeStyle = "#1b2433"; g.stroke();
      g.fillStyle = "#ffc821"; poly(g, [[10.2, 11.5], [7.4, 15], [9.3, 15], [8.6, 17.8], [11.6, 14], [9.7, 14]]); g.closePath(); g.fill();
      roundRect(g, 2.5, 18, 15, 15, 1.4); g.fillStyle = "#8997a9"; g.fill(); g.stroke();
      g.fillStyle = "#64748a"; g.fillRect(3, 24.5, 14, 0.7);
      ["#ef3f5b", "#ffc821", "#2fc46b"].forEach((k, i) => { g.fillStyle = k; g.beginPath(); g.arc(6.5 + i * 3.4, 21.4, 0.9, 0, 7); g.fill(); });
      g.fillStyle = "#1e2836"; for (let k = 0; k < 5; k++) g.fillRect(5.6 + k * 1.9, 26.8, 0.8, 4);
      g.fillStyle = "#ffc821"; g.fillRect(16.3, 22, 1.8, 10);
      return c.canvas;
    }

    function drawBelt(g, time) {
      const y = C.BELT.y, x0 = 18, x1 = C.BELT.to;
      roundRect(g, x0 - 2, y, x1 - x0 + 2, 5, 2.4); g.fillStyle = "#39465a"; g.fill(); g.lineWidth = 0.6; g.strokeStyle = "#161d2a"; g.stroke();
      g.save(); g.clip();
      g.fillStyle = "#77869b";
      const shift = (time * C.BELT.speed) % 4;
      for (let x = x0 - 4 + shift; x < x1 + 4; x += 4) { g.fillRect(x, y, 2, 1.1); g.fillRect(x1 + x0 - x, y + 3.9, 2, 1.1); }
      g.restore();
      g.fillStyle = "#ffc821"; for (const x of [23, 31, 39]) { g.beginPath(); g.arc(x, y + 2.5, 0.6, 0, 7); g.fill(); }
    }

    function drawPad(g, k, time) {
      const { n, pad: { a, b } } = C.WALLS[C.PAD_WALLS[k]], since = time - (padHit[k] ?? -9);
      const dip = since < 0.18 ? Math.sin((since / 0.18) * Math.PI) * 1.3 : 0, len = Math.hypot(b[0] - a[0], b[1] - a[1]), R = C.PAD_RADIUS;
      g.save();
      g.translate((a[0] + b[0]) / 2 - n[0] * dip, (a[1] + b[1]) / 2 - n[1] * dip);
      g.rotate(Math.atan2(b[1] - a[1], b[0] - a[0]));
      g.fillStyle = "#2b3546"; g.fillRect(-1.6, 0, 3.2, 2.6);
      roundRect(g, -len / 2 - R, -R, len + 2 * R, 2 * R, 0.8);
      g.fillStyle = "#232323"; g.fill();
      g.save(); g.clip();
      g.fillStyle = since < 0.18 ? "#fff2a8" : "#ffc821";
      for (let x = -len / 2 - 4; x < len / 2 + 4; x += 6) { poly(g, [[x, R], [x + 3, R], [x + 5, -R], [x + 2, -R]]); g.closePath(); g.fill(); }
      g.fillStyle = "rgba(255,255,255,.3)"; g.fillRect(-len / 2 - R, -R, len + 2 * R, 0.6);
      g.restore();
      roundRect(g, -len / 2 - R, -R, len + 2 * R, 2 * R, 0.8); g.lineWidth = 0.5; g.strokeStyle = "#111723"; g.stroke();
      g.restore();
    }

    /** A coin tumbling as it flies; each kind above gold has its own mark. */
    function drawCoin(g, c, time) {
      const r = C.radiusOf(c.tier), flying = c.state !== "belt", color = COLORS[c.tier];
      const turn = flying ? time * 7 + c.id * 1.7 : 0, face = flying ? Math.cos(turn) : 1, w = Math.max(0.28, Math.abs(face));
      g.save();
      g.translate(c.x, c.y); if (flying) g.rotate(time * 1.6 + c.id);
      const rim = r * (1 - w) * 0.16;
      g.lineWidth = 0.55; g.strokeStyle = "#1c1410";
      g.beginPath(); g.ellipse(rim, 0, r * w, r, 0, 0, 7); g.fillStyle = lighten(color, -0.4); g.fill(); g.stroke();
      g.beginPath(); g.ellipse(-rim, 0, r * w, r, 0, 0, 7); g.fillStyle = color; g.fill(); g.stroke();
      g.scale(w, 1);
      g.beginPath(); g.arc(-rim / w, 0, r * 0.7, 0, 7); g.lineWidth = 0.5; g.strokeStyle = lighten(color, -0.3); g.stroke();
      g.fillStyle = lighten(color, 0.55);
      coinMark(g, c.tier, -rim / w, r * 0.42);
      g.restore();
    }
    function coinMark(g, tier, x, r) {
      g.beginPath();
      if (tier === 0) g.arc(x, 0, r * 0.7, 0, 7);
      else { // 2 to 6 points: more for a rarer coin.
        const points = tier === 1 ? 4 : tier + 1;
        for (let i = 0; i < points * 2; i++) { const a = (i * Math.PI) / points - Math.PI / 2, d = i % 2 ? r * 0.5 : r * 1.15; g.lineTo(x + Math.cos(a) * d, Math.sin(a) * d); }
        g.closePath();
      }
      g.fill();
    }

    function drawTrails(g) {
      const live = new Set();
      for (const c of engine.coins) {
        if (c.state !== "drum") { trails.delete(c.id); continue; }
        live.add(c.id);
        const t = trails.get(c.id) ?? [];
        if (!paused && !C.isOver(engine)) { t.push([c.x, c.y]); if (t.length > 14) t.shift(); }
        trails.set(c.id, t);
        g.strokeStyle = COLORS[c.tier]; g.lineCap = "round";
        for (let i = 1; i < t.length; i++) {
          g.globalAlpha = (i / t.length) * 0.4; g.lineWidth = (i / t.length) * 2;
          g.beginPath(); g.moveTo(...t[i - 1]); g.lineTo(...t[i]); g.stroke();
        }
      }
      g.globalAlpha = 1;
      for (const id of trails.keys()) if (!live.has(id)) trails.delete(id);
    }

    function draw() {
      const g = cv.ctx, time = fx.time, e = engine;
      g.drawImage(back, 0, 0, cv.width, cv.height);
      g.save(); g.scale(unit, unit);
      drawTrails(g);
      for (const c of e.coins) if (c.state === "belt" || c.state === "loose") drawCoin(g, c, time);
      drawBelt(g, time);
      for (let k = 0; k < e.pads; k++) drawPad(g, k, time);
      for (const c of e.coins) if (c.state === "drum") drawCoin(g, c, time);
      g.restore();
      g.drawImage(front, 0, 0, cv.width, cv.height);
      fx.draw(g, unit);
    }

    // --- Screen ---

    const icon = (kind, tier = 0) => ({
      pad: '<svg viewBox="0 0 48 26" width="48" height="26"><rect x="4" y="9" width="32" height="7" rx="2" fill="#232323" stroke="#111"/><path d="M8 16l4-7h5l-4 7zM18 16l4-7h5l-4 7zM28 16l4-7h3v2l-3 5z" fill="#ffc821"/><path d="M41 13v10M36 18h10" stroke="#fff" stroke-width="3"/></svg>',
      coin: `<svg viewBox="0 0 48 26" width="48" height="26"><circle cx="20" cy="13" r="10" fill="${COLORS[0]}" stroke="#1c1410"/><circle cx="20" cy="13" r="5" fill="#e0a878"/><path d="M38 9v10M33 14h10" stroke="#fff" stroke-width="3"/></svg>`,
      merge: `<svg viewBox="0 0 54 26" width="54" height="26"><circle cx="9" cy="13" r="7" fill="${COLORS[tier]}" stroke="#1c1410"/><circle cx="21" cy="13" r="7" fill="${COLORS[tier]}" stroke="#1c1410"/><path d="M30 13h6M33 9l4 4-4 4" stroke="#fff" stroke-width="2.5" fill="none"/><circle cx="46" cy="13" r="7" fill="${COLORS[tier + 1]}" stroke="#1c1410"/></svg>`,
    })[kind];

    function shopButton(kind, title) {
      const price = h("div.mono", { style: { borderRadius: "7px", padding: "5px 0", fontWeight: 900, fontSize: "18px", color: "#fff" } });
      const pic = h("div", { style: { height: "34px", display: "flex", alignItems: "center", justifyContent: "center" }, html: icon(kind) });
      const btn = h("button", { style: { flex: 1, border: "2px solid #1b2433", borderRadius: "10px", padding: "0 6px 6px", overflow: "hidden", cursor: "pointer", color: "#fff", touchAction: "manipulation" }, on: { click: () => buy(kind) } },
        h("div", { style: { fontSize: "13px", fontWeight: 800, padding: "4px 0", margin: "0 -6px", background: "rgba(20,28,60,.45)" } }, title),
        pic, price);
      els[kind] = { btn, price, title, pic, tier: 0 };
      return btn;
    }

    function set(el, text) { if (el.textContent !== text) el.textContent = text; }
    function hud() {
      const e = engine;
      set(els.time, clockText(e.timeLeft)); els.time.style.color = e.timeLeft < 20 ? "var(--red)" : "";
      set(els.goal, `$${Math.min(e.earned, C.goal(e))} / $${C.goal(e)}`);
      els.bar.style.width = Math.min(100, (e.earned / C.goal(e)) * 100) + "%";
      set(els.cash, "$" + e.cash);
      const shop = (kind, can, price, full) => {
        const { btn, price: p, title } = els[kind];
        set(p, full ?? "$" + price);
        if (btn.disabled === can || !btn.style.background) {
          btn.disabled = !can;
          btn.style.background = can ? "#7f9be0" : "#7d8593";
          p.style.background = can ? "#2f9e44" : "#59616e";
        }
        const label = `${title}, ${full ?? "$" + price}`;
        if (btn.getAttribute("aria-label") !== label) btn.setAttribute("aria-label", label);
      };
      shop("pad", C.canBuyPad(e), C.padPrice(e), C.padsFull(e) ? "Max" : null);
      shop("coin", C.canBuyCoin(e), C.coinPrice(e), C.coinsFull(e) ? "Full" : null);
      shop("merge", C.canMerge(e), C.mergePrice(e), C.mergeTier(e) < 0 ? "No pair" : null);
      const tier = Math.max(0, C.mergeTier(e));
      if (els.merge.tier !== tier) { els.merge.tier = tier; els.merge.pic.innerHTML = icon("merge", tier); }
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !C.isOver(e) && !paused && { label: "❚❚", onClick: pause },
        { label: "New Game", onClick: async () => {
          pause();
          if (C.hasStarted(engine) && !C.isOver(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      unit = Math.max(1.5, Math.min(Math.min(window.innerWidth - 32, 480) / C.W, (window.innerHeight - 250) / C.H));
      cv = makeCanvas(C.W * unit, C.H * unit);
      cv.canvas.style.borderRadius = "12px";
      back = drawBack(); front = drawFront();
      const wide = { width: Math.max(cv.width, Math.min(320, window.innerWidth - 32)) + "px" };
      const small = { fontSize: "11px", color: "var(--text2)" }, big = { fontSize: "20px", fontWeight: 800 };
      els = { time: h("div.mono", { style: big }), goal: h("div.mono", { style: { fontSize: "13px", fontWeight: 800 } }),
        bar: h("div", { style: { height: "100%", background: "#ffc821", borderRadius: "99px" } }), cash: h("div.mono", { style: { ...big, color: TINT } }) };
      clear(root).append(h("div.noselect", { style: { display: "flex", flexDirection: "column", gap: "10px", alignItems: "center" } },
        h("div", { style: { ...wide, display: "flex", gap: "16px", alignItems: "center" } },
          h("div", { style: { minWidth: "56px" } }, h("div", { style: small }, "Time"), els.time),
          h("div", { style: { flex: 1, textAlign: "center" } }, h("div", { style: small }, "Goal"), els.goal,
            h("div", { style: { height: "7px", background: "var(--fill2)", borderRadius: "99px", overflow: "hidden", marginTop: "2px" } }, els.bar)),
          h("div", { style: { minWidth: "56px", textAlign: "right" } }, h("div", { style: small }, "Cash"), els.cash)),
        cv.canvas,
        h("div", { style: { ...wide, display: "flex", gap: "8px" } }, shopButton("pad", "Add Pad"), shopButton("coin", "Add Coin"), shopButton("merge", "Merge"))));
      hud();
      if (paused && !C.isOver(e)) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, summary(e)),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let sinceSave = 0, ended = false;
      stop = loop((dt) => {
        if (!paused && !C.isOver(engine)) {
          for (const ev of C.tick(engine, dt)) {
            padHit[ev.pad] = fx.time;
            fx.popup("+$" + ev.amount, ev.x, ev.y - 3);
            fx.burst(ev.x, ev.y, "#ffe27a", { count: 4, speed: [15, 35], size: [0.4, 0.7], life: [0.15, 0.3], look: "spark" });
          }
          sinceSave += dt;
          if (sinceSave > 5 || C.isOver(engine)) { sinceSave = 0; persist(); }
          hud();
        }
        if (!paused) fx.update(dt);
        draw();
        if (C.isOver(engine) && !ended) { ended = true; endCard(); }
      });
    }

    function endCard() {
      const e = engine, won = C.isWon(e);
      haptic(won ? [20, 40, 20] : 60);
      ctx.setActions([{ label: "New Game", onClick: () => { engine = null; render(); } }]);
      overlayCard(root,
        h("div", { style: { fontSize: "48px" } }, won ? "🪙" : "⏱"),
        h("h2", won ? "Goal Reached!" : "Time's Up"),
        h("p", won ? `${cap(e.difficulty)} · ${clockText(e.timeLeft)} to spare` : `$${e.earned} of $${C.goal(e)} earned`),
        h("button.btn.prominent", { style: { background: TINT }, on: { click: () => start(C.create(e.difficulty, randomSeed())) } }, "Play Again"),
        h("button.btn", { on: { click: () => { engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
