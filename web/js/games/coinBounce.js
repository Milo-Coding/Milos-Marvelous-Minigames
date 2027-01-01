// Coin Bounce view: coins bounce in a steel drum and pay when they hit a Pad.
import { h, makeCanvas, roundRect, haptic, reducedMotion } from "../core/ui.js";
import { clockText, plural, times } from "../core/store.js";
import { sound } from "../core/sound.js";
import { runGame } from "../core/rungame.js";
import { FX, lighten } from "./fx.js";
import * as C from "./coinBounceEngine.js";

const TINT = "#f28019", ID = "coinBounce";
const money = (n) => "$" + n.toLocaleString();
/** Short enough for a button: $12.3K. */
const short = (n) => (n < 1e4 ? money(n) : n < 1e6 ? `$${+(n / 1e3).toFixed(1)}K` : `$${+(n / 1e6).toFixed(1)}M`);
const RULES = `Earn ${money(C.GOAL)} as fast as you can. Your Best is your fastest time.

• Coins drop into the drum. Every time one hits a pad it's thrown back up and pays you. Each kind pays three times the one before: copper $1, gold $3, emerald $9, then sapphire, ruby, diamond, opal and sunstone.
• Add Coin drops in another, up to ${C.MAX_COINS}. Every ${C.LUCKY_EVERY}th one is a lucky coin with a clover on it: it's always worth as much as your best coin.
• Merge turns two coins of your lowest matching kind into one of the next.
• Better Press makes every new coin one kind better, and brings old ones up to it.
• Polish makes all your pads pay more.
• Add Pad puts a pad on another wall, up to ${C.MAX_PADS}, and you choose its kind. Double pays twice. Spark lights the coin, so the next other pad it hits pays three times. Jackpot pays fifteen times on every tenth hit.

Prices rise each time you buy, but spending never sets you back: everything you ever earned counts toward the goal.`;
const COLORS = ["#b5713a", "#ffc821", "#2fc46b", "#3d8bff", "#ef3f5b", "#a9ecff", "#fab3f2", "#ff801a"];
const STEPS = ["$10", "$100", "$1K", "$10K", "$100K", "$1M"];
const PAD_NOTE = { double: "Pays ×2", spark: "Next ×3", jackpot: "10th ×15" };
/** The steel cabinet around the game. */
const CABINET = "repeating-linear-gradient(rgba(255,255,255,.035) 0 1px, transparent 1px 4px), linear-gradient(135deg, #33384d, #1c1f2e 50%, #2b2e40)";

/** A coin centered on the origin, narrowed by w as it turns. Each kind has its own mark, so they can be told apart without the color. */
function coinFace(g, tier, isLucky, w) {
  const r = C.radiusOf(tier), color = COLORS[tier], rim = r * (1 - w) * 0.16;
  g.lineWidth = 0.55; g.strokeStyle = "#1c1410";
  g.beginPath(); g.ellipse(rim, 0, r * w, r, 0, 0, 7); g.fillStyle = lighten(color, -0.4); g.fill(); g.stroke();
  g.beginPath(); g.ellipse(-rim, 0, r * w, r, 0, 0, 7); g.fillStyle = color; g.fill(); g.stroke();
  g.save();
  g.translate(-rim, 0); g.scale(w, 1);
  g.beginPath(); g.arc(0, 0, r * 0.7, 0, 7); g.lineWidth = 0.5; g.strokeStyle = lighten(color, -0.3); g.stroke();
  g.fillStyle = isLucky ? "#0d6b29" : lighten(color, 0.55);
  g.beginPath();
  if (isLucky) for (const x of [-1, 1]) for (const y of [-1, 1]) { g.moveTo(x * 0.24 * r, y * 0.24 * r); g.arc(x * 0.24 * r, y * 0.24 * r, r * 0.25, 0, 7); } // A four-leaf clover.
  else if (tier === 0) g.arc(0, 0, r * 0.3, 0, 7);
  else { // More points for a rarer coin.
    const points = tier === 1 ? 4 : tier + 1;
    for (let i = 0; i < points * 2; i++) { const a = (i * Math.PI) / points - Math.PI / 2, d = r * (i % 2 ? 0.21 : 0.48); g.lineTo(Math.cos(a) * d, Math.sin(a) * d); }
    g.closePath();
  }
  g.fill();
  g.restore();
}

/** A Pad seen from its front, centered on the origin. Each kind has its own mark as well as its color. */
function padFace(g, pad, length, r, isHit) {
  const box = () => roundRect(g, -length / 2, -r, length, 2 * r, r * 0.6);
  const glow = (color) => {
    g.globalAlpha = isHit ? 0.6 : 0.3; g.fillStyle = color; roundRect(g, -length / 2 - 1.2, -r - 1.2, length + 2.4, 2 * r + 2.4, r); g.fill(); g.globalAlpha = 1;
    const c = isHit ? lighten(color, 0.6) : color, f = g.createLinearGradient(0, -r, 0, r);
    f.addColorStop(0, lighten(c, 0.25)); f.addColorStop(1, lighten(c, -0.25));
    box(); g.fillStyle = f; g.fill();
  };
  if (pad.kind === "double") {
    glow("#2199f2");
    g.fillStyle = "#fff"; g.font = `900 ${r * 1.7}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
    for (const x of [-0.3, 0, 0.3]) g.fillText("×2", x * length, r * 0.1);
  } else if (pad.kind === "spark") {
    glow("#9e4df2");
    g.fillStyle = "#ffd60a";
    for (let x = -0.36; x < 0.37; x += 0.18) { g.beginPath(); for (const [bx, by] of [[0.35, -0.75], [-0.5, 0.15], [-0.05, 0.15], [-0.3, 0.8], [0.55, -0.15], [0.08, -0.15]]) g.lineTo(x * length + bx * r, by * r); g.fill(); }
  } else if (pad.kind === "jackpot") {
    glow("#d92433");
    for (let k = 0; k < C.JACKPOT_HITS; k++) { // One light comes on with every hit.
      g.beginPath(); g.arc(((k + 0.5) / C.JACKPOT_HITS - 0.5) * (length - r), 0, r * 0.45, 0, 7);
      g.fillStyle = k < pad.hits || isHit ? "#ffe659" : "rgba(0,0,0,.45)"; g.fill();
    }
  } else {
    box(); g.fillStyle = "#232323"; g.fill();
    g.save(); g.clip();
    g.fillStyle = isHit ? "#fff2a8" : "#ffc821";
    const p = r * 4.3;
    for (let x = -length / 2 - p; x < length / 2 + p; x += p) { g.beginPath(); g.moveTo(x, r); g.lineTo(x + p / 2, r); g.lineTo(x + p / 2 + r * 1.4, -r); g.lineTo(x + r * 1.4, -r); g.fill(); }
    g.restore();
  }
  box(); g.lineWidth = r * 0.35; g.strokeStyle = "#111723"; g.stroke();
}

/** A small picture of its own, drawn around its center in units of `scale` pixels. */
function picture(width, height, scale, paint) {
  const c = makeCanvas(width, height);
  c.ctx.translate(width / 2, height / 2); c.ctx.scale(scale, scale);
  paint(c.ctx);
  return c.canvas;
}
const coinPicture = (tier, size, isLucky = false) => picture(size, size, size / 2 / (C.radiusOf(tier) + 0.4), (g) => coinFace(g, tier, isLucky, 1));
const padPicture = (kind) => picture(46, 16, 46 / 26, (g) => padFace(g, { kind, hits: 6 }, 22, 2.6, false));

export default {
  mount(ctx) {
    let engine = null, cv, back, front, marquee, unit = 3, els = {}, shop, picksPad = false, trails = new Map(), padHit = [], sinceSound = 0, lights = -1;
    const fx = new FX();
    const game = runGame(ctx, {
      id: ID, tint: TINT, rules: RULES, E: C, scene: CABINET, isDarkScene: true, draw: playing, newRun: () => C.create(), canLoad: (e) => e.rulesVersion === C.RULES_VERSION,
      summary: (e) => `${money(e.earned)} · ${clockText(e.seconds)}`,
      result: (e) => ({ title: "You Made It!", detail: `${plural(e.coinsBought + C.START_COINS, "coin")} · ${plural(e.merges, "merge")}` }),
      onTick: tick, onFrame: () => draw(),
    });
    const onResize = () => { if (engine && game.engine === engine && !game.paused) game.redraw(); };
    addEventListener("resize", onResize);
    ctx.onCleanup(() => removeEventListener("resize", onResize));

    function tick(dt) {
      sinceSound += dt;
      for (const ev of C.tick(engine, Math.min(dt, 0.1))) {
        padHit[ev.pad] = fx.time;
        fx.popup("+" + money(ev.amount), ev.x, ev.y - 3, true, ev.isBig ? 1.3 : 0.9);
        fx.burst(ev.x, ev.y, "#ffe27a", { count: ev.isBig ? 14 : 4, speed: [15, 35], size: [0.4, 0.7], life: [0.15, 0.3], look: "spark" });
        const pad = engine.pads[ev.pad];
        if (ev.isBig && pad.kind === "jackpot" && pad.hits === 0) { fx.ring(ev.x, ev.y, 18, "#ffd60a", 0.5); haptic([20, 30, 20]); sound.play("star"); }
        else if (sinceSound > 0.16) { sinceSound = 0; sound.pop(ev.pad + 1); } // Many coins at once would only make noise.
      }
      fx.update(dt);
      if (C.isFinished(engine)) game.commit();
      hud();
    }

    // --- Buying ---

    function buy(kind, padKind) {
      if (game.paused || game.isOver()) return;
      const e = engine;
      if (kind === "merge") {
        const m = C.merge(e);
        if (!m) return;
        const color = COLORS[m.coin.tier];
        trails.delete(m.coin.id);
        fx.burst(m.x, m.y, color, { count: 8, speed: [15, 40], size: [0.5, 0.9], life: [0.25, 0.5], look: "spark" });
        fx.burst(m.coin.x, m.coin.y, color, { count: 16, speed: [20, 55], size: [0.5, 1], life: [0.3, 0.6], look: "spark" });
        fx.ring(m.coin.x, m.coin.y, 12, color, 0.45);
        fx.popup(C.NAMES[m.coin.tier] + "!", m.coin.x, m.coin.y - 4);
      } else if (kind === "pad") {
        if (!padKind) { picksPad = true; drawShop(); return; }
        if (!C.buyPad(e, padKind)) return;
        padHit[e.pads.length - 1] = fx.time;
        const { a, b } = C.WALLS[C.PAD_WALLS[e.pads.length - 1]].pad;
        fx.ring((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 14, "#ffc821", 0.45);
        picksPad = false;
        drawShop();
      } else if (kind === "polish") {
        if (!C.polishPads(e)) return;
        e.pads.forEach((_, k) => { const { a, b } = C.WALLS[C.PAD_WALLS[k]].pad; fx.burst((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, "#fff", { count: 8, speed: [10, 30], size: [0.5, 0.9], life: [0.3, 0.6], look: "spark" }); });
      } else if (kind === "press") {
        if (!C.improvePress(e)) return;
        fx.ring(10, 24, 16, COLORS[e.press], 0.5);
        fx.popup(C.NAMES[e.press] + "!", 22, 16);
      } else if (!C.buyCoin(e)) return;
      haptic(15);
      sound.play("buy");
      game.commit();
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
      const { n, pad: { a, b } } = C.WALLS[C.PAD_WALLS[k]], since = time - (padHit[k] ?? -9), R = C.PAD_RADIUS;
      const dip = since < 0.18 ? Math.sin((since / 0.18) * Math.PI) * 1.3 : 0, len = Math.hypot(b[0] - a[0], b[1] - a[1]);
      g.save();
      g.translate((a[0] + b[0]) / 2 - n[0] * dip, (a[1] + b[1]) / 2 - n[1] * dip);
      g.rotate(Math.atan2(b[1] - a[1], b[0] - a[0]));
      g.fillStyle = "#2b3546"; g.fillRect(-1.6, 0, 3.2, 2.6);
      padFace(g, engine.pads[k], len + 2 * R, R, since < 0.18);
      g.fillStyle = "rgba(255,255,255,.9)"; // A gem for every polish.
      for (let i = 0; i < engine.polish; i++) { g.beginPath(); g.arc((i - (engine.polish - 1) / 2) * 1.9, R + 0.9, 0.5, 0, 7); g.fill(); }
      g.restore();
    }

    /** A coin, tumbling once it's off the belt, and glowing when a Spark Pad lit it. */
    function drawCoin(g, c, time) {
      const flying = c.state !== "belt", squash = flying ? Math.max(0.28, Math.abs(Math.cos(time * 7 + c.id * 1.7))) : 1;
      g.save();
      g.translate(c.x, c.y); if (flying) g.rotate(time * 1.6 + c.id);
      if (c.litBy != null) { const glow = g.createRadialGradient(0, 0, 2, 0, 0, 8); glow.addColorStop(0, "#d999ff"); glow.addColorStop(1, "rgba(217,153,255,0)"); g.fillStyle = glow; g.fillRect(-8, -8, 16, 16); }
      coinFace(g, C.tierOf(engine, c), c.isLucky, squash);
      g.restore();
    }

    function drawTrails(g) {
      const live = new Set();
      for (const c of engine.coins) {
        if (c.state !== "drum") { trails.delete(c.id); continue; }
        live.add(c.id);
        const t = trails.get(c.id) ?? [];
        if (!game.paused && !game.isOver()) { t.push([c.x, c.y]); if (t.length > 14) t.shift(); }
        trails.set(c.id, t);
        g.strokeStyle = COLORS[C.tierOf(engine, c)]; g.lineCap = "round";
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
      drawMarquee(time);
      g.drawImage(back, 0, 0, cv.width, cv.height);
      g.save(); g.scale(unit, unit);
      drawTrails(g);
      for (const c of e.coins) if (c.state === "belt" || c.state === "loose") drawCoin(g, c, time);
      drawBelt(g, time);
      for (let k = 0; k < e.pads.length; k++) drawPad(g, k, time);
      for (const c of e.coins) if (c.state === "drum") drawCoin(g, c, time);
      g.restore();
      g.drawImage(front, 0, 0, cv.width, cv.height);
      fx.draw(g, unit);
    }

    /** Light bulbs chasing one another around the drum's window. */
    function drawMarquee(time) {
      const now = reducedMotion() ? 0 : Math.floor(time * 7);
      if (now === lights) return;
      lights = now;
      const g = marquee.ctx, w = marquee.width, hh = marquee.height, x0 = 4, y0 = 4, x1 = w - 4, y1 = hh - 4, around = 2 * (x1 - x0 + y1 - y0), count = Math.round(around / 66) * 3;
      g.clearRect(0, 0, w, hh);
      const f = g.createLinearGradient(0, 0, 0, hh); f.addColorStop(0, "#d94d29"); f.addColorStop(1, "#8c1a24");
      roundRect(g, 0, 0, w, hh, 12); g.fillStyle = f; g.fill();
      for (let k = 0; k < count; k++) {
        let d = (k / count) * around, x = x0, y = y0;
        if (d < x1 - x0) x += d; else if ((d -= x1 - x0) < y1 - y0) { x = x1; y += d; } else if ((d -= y1 - y0) < x1 - x0) { x = x1 - d; y = y1; } else y = y1 - (d - (x1 - x0));
        const isOn = reducedMotion() || (k + 300 - (now % 3)) % 3 === 0;
        if (isOn) { g.beginPath(); g.arc(x, y, 6, 0, 7); g.fillStyle = "rgba(255,214,10,.25)"; g.fill(); }
        g.beginPath(); g.arc(x, y, 2.5, 0, 7); g.fillStyle = isOn ? "#fff2a6" : "#9e5c1a"; g.fill();
      }
    }

    // --- Screen ---

    function shopButton(kind, title, pictures, onClick = () => buy(kind)) {
      const price = h("b.mono"), pic = h("span.pic");
      const btn = h("button.arcade", { on: { click: onClick } }, h("small", title), h("div", pic, price));
      els[kind] = { btn, price, title, pic, pictures, shown: null };
      return btn;
    }
    function drawShop() {
      if (picksPad) {
        shop.replaceChildren(h("div.keys", { style: { alignItems: "center", height: "34px" } }, h("b", { style: { flex: 1 } }, `Pick a Pad · ${short(C.price.pad(engine))}`), h("button.linkbtn", { on: { click: () => { picksPad = false; drawShop(); } } }, "Cancel")),
          h("div.keys", C.PAD_KINDS.map((k) => h("button.arcade", { on: { click: () => buy("pad", k) } }, h("small", k[0].toUpperCase() + k.slice(1)), padPicture(k), h("b", { style: { fontSize: "15px" } }, PAD_NOTE[k])))));
        return;
      }
      shop.replaceChildren(
        h("div.keys", shopButton("coin", "Add Coin", (e) => [`${e.press} ${C.luckyNext(e)}`, () => [coinPicture(e.press, 28, C.luckyNext(e))]]),
          shopButton("merge", "Merge", (e) => { const t = C.mergeTier(e) < 0 ? e.press : C.mergeTier(e); return [t, () => [coinPicture(t, 22), coinPicture(t, 22), h("span", "→"), coinPicture(t + 1, 26)]]; })),
        h("div.keys.small", shopButton("pad", "Add Pad", () => ["", () => [padPicture("plain")]]), shopButton("polish", "Polish", () => ["", () => ["✨"]]),
          shopButton("press", "Better Press", (e) => [e.press, () => [coinPicture(e.press + 1, 24)]])));
      hud();
    }

    const set = (el, text) => { if (el.textContent !== text) el.textContent = text; };
    function hud() {
      const e = engine, FULL = { pad: "Max", coin: "Full", merge: "No Pair", polish: "Max", press: "Max" }, done = Math.log10(Math.max(1, e.earned));
      set(els.cash, money(e.cash));
      set(els.time, "⏱ " + clockText(e.seconds));
      els.bars.forEach((b, k) => { const w = Math.min(1, Math.max(0, done - k)); b.style.width = w * 100 + "%"; b.parentNode.nextSibling.style.color = w >= 1 ? "#ffd60a" : ""; });
      if (picksPad) return;
      for (const kind of Object.keys(FULL)) {
        const b = els[kind], cost = C.price[kind](e), text = cost == null ? FULL[kind] : short(cost), [key, paint] = b.pictures(e);
        set(b.price, text);
        b.btn.disabled = !C.canBuy(e, kind);
        if (b.label !== text) b.btn.setAttribute("aria-label", `${b.title}, ${b.label = text}`);
        if (b.shown !== key) { b.shown = key; b.pic.replaceChildren(...paint()); }
      }
    }

    function playing(e) {
      if (engine !== e) { engine = e; fx.reset(); trails = new Map(); padHit = []; picksPad = false; }
      lights = -1;
      unit = Math.max(1.5, Math.min(Math.min(innerWidth - 32, 520) / C.W, (innerHeight - 376) / C.H));
      cv = makeCanvas(C.W * unit, C.H * unit);
      cv.canvas.style.borderRadius = "8px";
      marquee = makeCanvas(cv.width + 16, cv.height + 16);
      cv.canvas.style.position = "absolute"; cv.canvas.style.left = cv.canvas.style.top = "8px";
      back = drawBack(); front = drawFront();
      els = { cash: h("div.mono", { style: { flex: 1, fontSize: "32px", fontWeight: 800, color: "#73f280" } }), time: h("div.mono", { style: { fontSize: "19px", fontWeight: 700 } }), bars: STEPS.map(() => h("i")) };
      const best = times.fastest(ID);
      shop = h("div.shop");
      const el = h("div.coinbounce.noselect", { style: { width: Math.max(marquee.width, Math.min(343, innerWidth - 32)) + "px" } },
        h("div", { style: { display: "flex", alignItems: "baseline", gap: "12px" } }, els.cash, els.time, best && h("div.mono", { style: { color: "#ff9f0a", fontWeight: 700 } }, `👑 ${clockText(best)}`)),
        // Each light is ten times the one before, so the bar moves from the first dollar to the last.
        h("div.goal", els.bars.map((b, k) => h("div", h("div", b), h("small", STEPS[k])))),
        h("div", { style: { position: "relative", alignSelf: "center", width: marquee.width + "px", height: marquee.height + "px" } }, marquee.canvas, cv.canvas), shop);
      drawShop();
      return el;
    }
  },
};
