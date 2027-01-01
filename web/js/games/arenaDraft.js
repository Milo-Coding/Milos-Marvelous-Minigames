// Arena Draft view: pick cards over the arena, then watch the battle.
import { h, clear, makeCanvas, roundRect, haptic, reducedMotion } from "../core/ui.js";
import { plural, prefs } from "../core/store.js";
import { sound } from "../core/sound.js";
import { toyButton } from "../core/menus.js";
import { runGame } from "../core/rungame.js";
import { FX, lighten, rgb } from "./fx.js";
import * as P from "./sprites.js";
import * as A from "./arenaDraftEngine.js";

const ID = "arenaDraft", TINT = "#ed8021", BLUE = rgb(0.25, 0.45, 0.95), RED = rgb(0.88, 0.25, 0.25);
const RULES = `Draft an army, watch it fight, and climb past ten Rivals to the Champion.

• Before each Round you pick one of two cards, three times in the first Round and twice after, plus once more if you lost the last Round. A card brings units, or makes a kind you have tougher or stronger.
• Your Rival drafts too. You can see their army, but not this Round's picks until the battle starts.
• The armies fight on their own. The side that's wiped out loses a heart; after 45 seconds, the side with more health left wins the Round. Armies carry over from Round to Round.
• You both have two hearts, and three against the Champion. Lose them all and the climb is over.
• Beat a Rival and you train a kind of unit. That upgrade stays for the rest of the climb, but each Rival is tougher than the last.

Footmen hold the line. Hounds are fast and catch archers. Archers shoot from the back. Shieldbearers are tough and block arrows. Bombers blow up crowds. Riders charge past the front to the archers and healers. Healers mend their allies. The giant is huge and knocks foes back.

Beat the Champion and you've won. You can keep climbing: everyone comes back, tougher.`;
const NOTE = { footman: "Hold the line", hound: "Fast, catch archers", archer: "Shoot from the back", shieldbearer: "Tough, block arrows",
  bomber: "Blow up crowds", rider: "Charge the back row", healer: "Mend their allies", giant: "Huge, knocks foes back" };
const note = (c) => (c.t === "tougher" ? "40% more health" : c.t === "stronger" ? (c.k === "healer" ? "Mend 35% more" : "Hit 35% harder") : NOTE[c.k]);
const TEAM = { player: P.toColor(BLUE), rival: P.toColor(RED) };
const STEEL = [0.72, 0.75, 0.8], WOOD = [0.58, 0.36, 0.2];
/** The arena changes as the climb goes on: sand, grass, frost, then the Champion's marble. */
const FLOORS = [[0.93, 0.84, 0.64], [0.62, 0.76, 0.45], [0.8, 0.88, 0.95], [0.86, 0.8, 0.88]];
const PEBBLES = Array.from({ length: 90 }, () => [6 + Math.random() * (A.W - 12), 6 + Math.random() * (A.H - 12), Math.random()]);
const SHIRTS = ["#ff3b30", "#0a84ff", "#ffcc00", "#34c759", "#ff9500", "#af52de", "#ffffff", "#30b0c7"].map((c) => lighten(c, -0.42));
const SKINS = [rgb(0.83, 0.7, 0.58), rgb(0.68, 0.49, 0.36), rgb(0.43, 0.28, 0.2)];
/** Room for the crowd around the arena. */
const MARGIN = 9;

/** One unit as a little figure in its side's colors, feet at (x, y). `s` is pixels per arena unit. */
function drawUnit(g, kind, side, x, y, s, pose) {
  const team = TEAM[side], r = A.STATS[kind].radius * s, person = (p, h) => P.person(g, p, x, y, r * h, pose);
  switch (kind) {
    case "footman": return person({ body: team, head: ["helmet", STEEL], weapon: ["sword"], shield: P.darker(team, 0.2) }, 2.9);
    case "hound": return P.animal(g, { kind: "hound", coat: [0.62, 0.45, 0.3], belly: [0.9, 0.82, 0.7], collar: team }, x, y, r * 3, pose);
    case "archer": return person({ body: P.lighter(team, 0.1), legs: [0.35, 0.3, 0.22], head: ["hood", P.darker(team, 0.3)], weapon: ["bow"], bulk: 0.9 }, 3);
    case "shieldbearer": return person({ body: P.mix(STEEL, team, 0.35), head: ["helmet", P.darker(STEEL, 0.1)], towerShield: team, bulk: 1.25 }, 2.6);
    case "bomber": return person({ body: P.darker(team, 0.15), legs: [0.3, 0.26, 0.24], head: ["bandana", [0.95, 0.78, 0.3]], weapon: ["bomb"], bulk: 1.05 }, 3);
    case "rider": return P.mounted(g, { coat: [0.62, 0.42, 0.26], mane: [0.25, 0.16, 0.1] },
      { body: team, head: ["plume", P.lighter(team, 0.2)], weapon: ["spear"], cape: P.darker(team) }, x, y, r * 3.2, r * 3.2 * 0.62, pose);
    case "healer": return person({ body: P.gray(0.96), legs: P.gray(0.85), head: ["hood", team], weapon: ["staff", [0.55, 1, 0.6]], cape: P.lighter(team, 0.2), bulk: 0.95 }, 3);
    case "giant": return person({ body: P.darker(team, 0.25), skin: [0.78, 0.66, 0.52], legs: [0.4, 0.3, 0.22], head: ["horns", P.darker(STEEL, 0.2)], weapon: ["club"], bulk: 1.6, beard: [0.45, 0.28, 0.15] }, 2.5);
  }
}

/** A Rival's portrait: one of their favorite units, framed. */
function face(match, size) {
  const champion = A.isChampion(match), kind = A.rivalOn(match).favorites[0] ?? (champion ? "rider" : "archer"), low = kind === "hound" || kind === "rider";
  const c = makeCanvas(size, size);
  // Close up, so the face fills the frame.
  drawUnit(c.ctx, kind, "rival", size / 2, size * (low ? 0.95 : 1.15), size / A.STATS[kind].radius / (low ? 3.9 : 2.9), { facing: -1 });
  Object.assign(c.canvas.style, { borderRadius: size * 0.28 + "px", display: "block", boxShadow: `0 0 0 ${Math.max(2, size * 0.045)}px ${champion ? "#ffd60a" : "rgba(255,255,255,.7)"}`,
    background: champion ? "linear-gradient(#ffd60a,#ff9500)" : "linear-gradient(#fad199,#d98059)" });
  return h("div", { "aria-hidden": true, style: { position: "relative", flex: "none" } }, c.canvas, champion && h("div", { style: { position: "absolute", left: 0, right: 0, top: -size * 0.36 + "px", textAlign: "center", fontSize: size * 0.34 + "px" } }, "👑"));
}

/** The dark stone of the stands, behind everything. */
function stands() {
  const c = makeCanvas(innerWidth, innerHeight), g = c.ctx;
  g.fillStyle = "#1c1311"; g.fillRect(0, 0, c.width, c.height);
  for (let y = 0, row = 0; y < c.height; y += 30, row++) for (let x = row % 2 ? 0 : -32; x < c.width; x += 64) {
    const k = Math.abs(Math.sin(x * 12.9898 + y * 78.233) * 43758.5453) % 1;
    roundRect(g, x + 1, y + 1, 62, 28, 4); g.fillStyle = lighten("#402b26", -0.1 - k * 0.25); g.fill();
  }
  return c.canvas;
}

export default {
  mount(ctx) {
    let cv, scale = 3, fast = prefs.get(ID + ".fast", false), shown = null, overlay, footer, header, timeEl;
    const fx = new FX();
    const game = runGame(ctx, {
      id: ID, tint: TINT, rules: RULES, E: A, scene: stands, isDarkScene: true, unit: "Rival", draw: playing, newRun: () => A.create(), canLoad: (e) => e.rulesVersion === A.RULES_VERSION,
      summary: (e) => `${plural(e.score, "Rival")} beaten · ${A.rivalOn(e.match).name}, Round ${e.round}`,
      result: (e) => ({ title: A.hasWonTheClimb(e) ? "What a Climb!" : `Beaten by ${A.rivalOn(e.match).name}`, detail: `on rung ${e.match}` }),
      onTick: tick, onFrame: () => { const phase = phaseKey(); if (phase !== shown) chrome(); draw(lastDt); },
    });
    let lastDt = 0;
    const onResize = () => { if (game.engine && !game.paused && !game.isOver()) game.redraw(); };
    addEventListener("resize", onResize);
    ctx.onCleanup(() => removeEventListener("resize", onResize));
    const phaseKey = () => { const e = game.engine; return `${e.phase} ${e.match} ${e.round} ${e.picksLeft} ${e.battle?.time < 0}`; };

    function tick(dt) {
      const e = game.engine;
      lastDt = dt = Math.min(dt, 0.1);
      fx.update(dt);
      if (e.phase !== "battle") return;
      const blasts = e.battle.blasts.length;
      A.tick(e, dt * (fast ? 2 : 1));
      if (e.battle.blasts.length > blasts) { sound.play("bump"); haptic(15); }
      const b = e.battle, text = b.time < 0 ? "Get ready" : `⏱ ${Math.max(0, Math.floor(A.ROUND_LIMIT - b.time))}s`;
      if (timeEl && timeEl.textContent !== text) timeEl.textContent = text;
      if (e.phase === "battle") return;
      haptic(e.lastResult === "won" ? [20, 40, 20] : 60);
      if (!A.isFinished(e)) sound.play(A.matchWon(e) ? "win" : e.lastResult === "won" ? "star" : "bump");
      game.commit();
      if (!A.isFinished(e)) game.bankScore();
    }

    // Formation preview while drafting, from the armies as they stand.
    function preview() {
      const id = { n: 0 };
      return [...A.formation(game.engine.player, "player", id), ...A.formation(game.engine.rival, "rival", id)];
    }
    let previewCache = null, previewKey = "";

    /** The empty arena, drawn once per size: sand, the halfway line and the wooden rim. */
    let groundCv = null, groundKey = "";
    function ground() {
      const w = A.W * scale, hh = A.H * scale, s = scale, tier = Math.min(3, Math.floor(((game.engine.match - 1) % A.RIVALS.length) / 3)), SAND = FLOORS[tier], key = `${w}x${hh} ${tier}`;
      if (key === groundKey) return groundCv.canvas;
      groundKey = key;
      groundCv = makeCanvas(w, hh);
      const g = groundCv.ctx, cx = w / 2, cy = hh / 2, X = (v) => v * s;
      roundRect(g, 0, 0, w, hh, 12); g.clip();
      g.beginPath(); g.rect(0, 0, w, hh);
      P.fillRadial(g, cx, cy, Math.max(w, hh) * 0.65, [[P.lighter(SAND, 0.25)], [SAND], [P.darker(SAND, 0.12)]]);
      // Each side's half is faintly tinted in its color.
      g.beginPath(); g.rect(0, 0, w, cy); P.fillLinear(g, 0, 0, 0, cy, [[TEAM.rival, 0.13], [TEAM.rival, 0]]);
      g.beginPath(); g.rect(0, cy, w, cy); P.fillLinear(g, 0, hh, 0, cy, [[TEAM.player, 0.13], [TEAM.player, 0]]);
      // Raked arcs, pebbles and footprints.
      for (let k = 2; k <= 8; k++) { P.oval(g, cx, cy, X(k * 10), X(k * 9)); P.stroke(g, P.darker(SAND, 0.1), Math.max(1, X(0.25)), 0.2); }
      for (const [x, y, k] of PEBBLES) {
        if (k < 0.6) P.ball(g, X(x), X(y), X(0.35 + k * 0.4), X(0.25 + k * 0.3), P.darker(SAND, 0.25));
        else { P.oval(g, X(x), X(y), X(0.45), X(0.8)); P.fill(g, P.darker(SAND, 0.15), 0.5); }
      }
      P.oval(g, cx, cy, X(12), X(10)); P.stroke(g, P.WHITE, Math.max(1.5, X(0.5)), 0.45);
      g.setLineDash([8, 6]); P.line(g, X(6), cy, X(A.W - 6), cy); P.stroke(g, P.WHITE, Math.max(1.5, X(0.5)), 0.45); g.setLineDash([]);
      // The rim: planks with a dark inner shadow.
      roundRect(g, 10, 10, w - 20, hh - 20, 8); P.stroke(g, P.BLACK, 8, 0.12);
      const planks = g.createLinearGradient(0, 0, w, hh);
      planks.addColorStop(0, P.css(P.lighter(WOOD, 0.15))); planks.addColorStop(0.5, P.css(WOOD)); planks.addColorStop(1, P.css(P.darker(WOOD, 0.2)));
      roundRect(g, 4, 4, w - 8, hh - 8, 11); g.strokeStyle = planks; g.lineWidth = 8; g.stroke();
      g.beginPath();
      for (let x = 18; x < w - 10; x += 26) { g.moveTo(x, 0); g.lineTo(x, 8); g.moveTo(x, hh); g.lineTo(x, hh - 8); }
      for (let y = 18; y < hh - 10; y += 26) { g.moveTo(0, y); g.lineTo(8, y); g.moveTo(w, y); g.lineTo(w - 8, y); }
      P.stroke(g, P.darker(WOOD, 0.45), 1);
      roundRect(g, 8.5, 8.5, w - 17, hh - 17, 8); P.stroke(g, [0.85, 0.6, 0.35], 1.5);
      return groundCv.canvas;
    }
    function drawTorches(g) {
      for (const cx of [0, 1]) for (const cy of [0, 1]) {
        const x = 12 + (A.W * scale - 24) * cx, y = 12 + (A.H * scale - 24) * cy, f = 0.8 + 0.2 * Math.sin(fx.time * 13 + cx * 5 + cy * 3);
        P.oval(g, x, y, 26, 26); P.fillRadial(g, x, y, 26, [[[1, 0.58, 0], 0.45 * f], [[1, 0.58, 0], 0]]);
        P.oval(g, x, y, 4, 4); P.fill(g, [0.3, 0.2, 0.12]);
        P.oval(g, x, y, 3 * f, 3 * f); P.fill(g, [1, 0.84, 0.04]);
      }
    }

    /** Rows of people on the stands. They bob along, and jump when a Round is won. */
    function drawCrowd(g, sideways, up) {
      const s = scale, cheers = game.engine.phase === "roundOver", calm = reducedMotion(), step = 4.2;
      const person = (x, y, seed) => {
        const k = Math.abs(Math.sin(seed * 12.9898) * 43758.5453);
        if (k % 1 <= 0.12) return; // An empty seat here and there.
        const wave = Math.sin(fx.time * (cheers ? 11 : 2.2) + k), hop = calm ? 0 : cheers ? Math.max(0, wave) * 1.6 : wave * 0.25;
        roundRect(g, (x - 1.5) * s, (y - hop + 0.5) * s, 3 * s, 3 * s, s); g.fillStyle = SHIRTS[Math.floor(k) % SHIRTS.length]; g.fill();
        g.beginPath(); g.arc(x * s, (y - hop - 0.4) * s, 1.2 * s, 0, 7); g.fillStyle = SKINS[Math.floor(k / 7) % SKINS.length]; g.fill();
      };
      const row = (y, r, seed) => { let i = 0; for (let x = -sideways - 2 + (r % 2 ? step / 2 : 0); x < A.W + sideways + 2; x += step) person(x, y, seed + i++); };
      for (let r = Math.floor(up / step); r >= 0; r--) row(-4.5 - r * step, r, r * 97);
      for (let y = 0, i = 0; y < A.H; y += step, i++) for (let c = 0; c <= sideways / step; c++) { const out = 3.6 + c * step, yy = y + (c % 2 ? 2 : 0); person(-out, yy, 1000 + i * 31 + c); person(A.W + out, yy, 3000 + i * 37 + c); }
      for (let r = 0; r <= up / step; r++) row(A.H + 3.5 + r * step, r, 5000 + r * 89);
    }

    /** Hit flashes, death puffs and blasts while a battle is on. Nothing is tracked while drafting, so armies lining up don't read as deaths. */
    let watched = "";
    function watch(b) {
      const key = b ? `${game.engine.match} ${game.engine.round}` : "";
      if (key !== watched) { watched = key; fx.forget("fighters"); fx.forget("blasts"); }
      if (!b) return;
      fx.track("fighters", b.fighters, { onGone: (f) => { const r = A.STATS[f.kind].radius; fx.puff(f.x, f.y - r * 0.6, r * 0.7, f.side === "player" ? BLUE : RED); } });
      fx.track("blasts", b.blasts.map((bl) => ({ id: `${bl.x} ${bl.y}`, x: bl.x, y: bl.y, hp: 1, r: bl.radius })), { onNew: ({ x, y, r }) => {
        const big = r > 7;
        fx.ring(x, y, r * 1.2, "#fff", 0.35);
        fx.burst(x, y, "#ffbf4d", { count: big ? 14 : 8, speed: [r * 2, r * 5], size: [0.3, 0.6], life: [0.2, 0.45], look: "spark", drag: 4 });
        fx.burst(x, y, "#737373", { count: big ? 9 : 5, speed: [r * 0.5, r * 1.5], size: [r * 0.12, r * 0.2], life: [0.5, 0.9], look: "smoke", drag: 3, upward: 3 });
        fx.burst(x, y, rgb(0.75, 0.62, 0.42), { count: 6, speed: [10, 22], size: [0.3, 0.5], life: [0.35, 0.6], look: "chunk", gravity: 60, upward: 12 });
        fx.shake(big ? 2.5 : 1.2, big ? 0.3 : 0.2);
      } });
    }

    function drawFighter(g, f, battling, dt) {
      const s = scale, X = (v) => v * s, st = A.STATS[f.kind], r = st.radius, team = TEAM[f.side];
      const m = battling ? fx.motion("fighters", f.id) : { dx: 0, dy: 0 };
      const moving = Math.hypot(m.dx, m.dy) > 0.01;
      const facing = Math.abs(m.dx) > 0.004 ? Math.sign(m.dx) : f.side === "player" ? 1 : -1;
      const since = st.interval - f.cooldown;
      const attack = battling && st.interval > 0 && since >= 0 && since < 0.25 ? Math.sin((since / 0.25) * Math.PI) : 0;
      const feet = f.y + r * 0.6;
      // A ring in the team's color under each fighter.
      P.oval(g, X(f.x), X(feet), X(r * 1.05), X(r * 0.4)); P.fill(g, team, 0.25); P.stroke(g, team, Math.max(1, X(0.3)), 0.8);
      drawUnit(g, f.kind, f.side, X(f.x), X(feet), s * 1.2, { facing, step: fx.time * (moving ? 10 + st.speed * 0.4 : 2) + f.id * 1.3, moving, attack, flash: battling ? fx.flash("fighters", f.id) : 0 });
      if (battling && f.kind === "bomber" && Math.random() < dt * 10) fx.burst(f.x + facing * r * 0.9, f.y - r * 1.2, "#ffd60a", { count: 1, speed: [2, 8], size: [0.2, 0.3], life: [0.2, 0.3], look: "spark", gravity: 20, upward: 6 });
      if (battling && f.healedAt != null && game.engine.battle.time - f.healedAt < 0.3) { P.oval(g, X(f.x), X(feet), X(r * 1.3), X(r * 0.55)); P.stroke(g, [0.37, 0.91, 0.48], 2); }
      if (f.hp < f.maxHP) { const w = Math.max(4, r * 2); P.lifeBar(g, X(f.x - w / 2), X(f.y - r * 2.6 - 1.2), X(w), X(0.8), f.hp / f.maxHP, f.side === "player" ? [0.2, 0.78, 0.35] : [1, 0.58, 0]); }
    }
    function drawArrow(g, a) {
      const len = Math.hypot(a.dx, a.dy);
      if (!len) return;
      const s = scale, cx = a.dx / len, cy = a.dy / len, at = (back, side = 0) => [(a.x - cx * back - cy * side) * s, (a.y - 1.5 - cy * back + cx * side) * s];
      const tip = at(0), tail = at(3), end = at(7);
      const streak = g.createLinearGradient(...end, ...tail);
      streak.addColorStop(0, "rgba(255,255,255,0)"); streak.addColorStop(1, "rgba(255,255,255,.6)");
      P.line(g, ...end, ...tail); g.strokeStyle = streak; g.lineWidth = Math.max(1, s * 0.4); g.stroke();
      P.oval(g, a.x * s, a.y * s, 0.8 * s, 0.3 * s); P.fill(g, P.BLACK, 0.15);
      P.line(g, ...tail, ...tip); P.stroke(g, [0.4, 0.25, 0.1], Math.max(1.2, s * 0.35), 1, "round");
      P.poly(g, at(-0.8), at(0, 0.4), at(0, -0.4)); P.fill(g, P.gray(0.8));
      for (const side of [-1, 1]) { P.poly(g, tail, at(3.6, side * 0.5), at(2.3)); P.fill(g, P.WHITE); }
    }

    function draw(dt) {
      const g = cv.ctx, e = game.engine, s = scale;
      const b = e.battle;
      let fighters = b?.fighters ?? [];
      if (!b) {
        const key = JSON.stringify([e.player, e.rival]);
        if (key !== previewKey) { previewKey = key; previewCache = preview(); }
        fighters = previewCache;
      }
      watch(b);
      const [shx, shy] = fx.offset(s);
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      const ox = (cv.width - A.W * s) / 2, oy = (cv.height - A.H * s) / 2;
      g.translate(ox + shx, oy + shy);
      drawCrowd(g, ox / s, oy / s);
      g.drawImage(ground(), 0, 0, A.W * s, A.H * s);
      drawTorches(g);
      // Scorch marks on the sand under a blast.
      for (const bl of b?.blasts ?? []) {
        P.oval(g, bl.x * s, bl.y * s, bl.radius * 0.6 * s, bl.radius * 0.4 * s);
        P.fillRadial(g, bl.x * s, bl.y * s, bl.radius * 0.6 * s, [[P.BLACK, 0.3 * Math.max(0, 1 - bl.age / 0.45)], [P.BLACK, 0]]);
      }
      [...fighters].sort((p, q) => p.y - q.y).forEach((f) => drawFighter(g, f, !!b, dt));
      for (const a of b?.arrows ?? []) drawArrow(g, a);
      for (const bl of b?.blasts ?? []) {
        const t = Math.min(1, bl.age / 0.45), r = bl.radius * (0.4 + 0.6 * Math.sqrt(t)) * s;
        P.oval(g, bl.x * s, bl.y * s, r, r);
        P.fillRadial(g, bl.x * s, bl.y * s, r, [[P.WHITE, 1 - t], [[1, 0.84, 0.04], 0.9 * (1 - t)], [[1, 0.58, 0], 0.6 * (1 - t)], [[1, 0.23, 0.19], 0]]);
      }
      fx.draw(g, s);
      g.restore();
    }

    // --- Around the arena ---

    function pick(i) {
      const e = game.engine, before = e.phase;
      if (game.paused || !A.pick(e, i)) return;
      haptic(10);
      sound.play(before === "training" ? "buy" : e.phase === "battle" ? "whoosh" : "tap");
      game.commit();
    }

    function chrome() {
      const e = game.engine, rival = A.rivalOn(e.match), most = A.heartsOn(e.match), count = A.RIVALS.length, now = (e.match - 1) % count, lap = Math.floor((e.match - 1) / count);
      shown = phaseKey();
      const side = (name, hearts, color, align) => h("div", { style: { textAlign: align, minWidth: "70px", lineHeight: 1.3 } }, h("div", { style: { fontWeight: 800, color, whiteSpace: "nowrap" } }, name),
        h("div", { "aria-label": plural(hearts, "heart") }, "❤️".repeat(hearts), h("span", { style: { opacity: 0.35, filter: "grayscale(1)" } }, "❤️".repeat(most - hearts))));
      clear(header).append(
        h("div", { style: { display: "flex", alignItems: "center", gap: "10px" } }, side("You", e.playerHearts, "#8aa8ff", "left"),
          h("b", { style: { flex: 1, textAlign: "center" } }, e.phase === "training" ? "Training" : `Round ${e.round}`), side(rival.name, e.rivalHearts, "#ff9a94", "right"), face(e.match, 42)),
        // The climb: a rung for every Rival, with the crown at the end.
        h("div", { role: "img", "aria-label": `Rung ${e.match}. ${plural(e.score, "Rival")} beaten.`, style: { display: "flex", alignItems: "center", gap: "4px" } },
          lap > 0 && h("b", { style: { color: "#ffd60a", fontSize: "12px" } }, `×${lap + 1}`),
          A.RIVALS.map((_, k) => h("i", { style: { flex: 1, height: k === now ? "8px" : "5px", borderRadius: "9px", background: k < now ? "#ffd60a" : k === now ? "#fff" : "rgba(255,255,255,.2)" } })),
          h("span", { style: { fontSize: "12px", opacity: A.hasWonTheClimb(e) ? 1 : 0.5 } }, "👑")));
      const sign = (text, more) => h("div.sign", h("div", text), more && h("small", more));
      const cards = (gap) => h("div", { style: { display: "flex", gap, width: "100%", justifyContent: "center" } }, e.offer.map((c, i) => cardView(c, () => pick(i))));
      clear(overlay);
      if (e.phase === "training") overlay.append(sign("Pick What to Train", "It stays for the rest of the climb."), cards("6px"));
      else if (e.phase === "drafting") {
        if (e.round === 1 && e.picksLeft === e.picksThisRound) overlay.append(h("div.sign", { style: { display: "flex", alignItems: "center", gap: "14px", textAlign: "left" } }, face(e.match, 72),
          h("div", h("small", A.isChampion(e.match) ? "The final rung" : `Rung ${e.match}`), h("div", rival.name), h("small", rival.style))));
        overlay.append(cards("12px"));
      } else if (e.phase === "battle" && e.battle.time < 0) overlay.append(sign(`Round ${e.round}`));
      else if (e.phase === "roundOver") {
        const won = A.matchWon(e), champion = A.isChampion(e.match);
        overlay.append(sign(won ? (champion ? "Champion Beaten!" : `${rival.name} Is Beaten!`) : e.lastResult === "won" ? "Round Won!" : e.lastResult === "lost" ? "Round Lost" : "Draw",
          won && champion && "You won the climb. Keep going if you dare!"),
        h("div", { style: { width: "220px", display: "flex" } }, toyButton(won ? "↑ Keep Climbing" : "→ Next Round", () => { if (game.paused) return; A.proceed(e); game.commit(); }, { kind: "main", tint: TINT })));
      }
      clear(footer);
      timeEl = null;
      if (e.phase === "drafting") footer.append(h("b", { style: { flex: 1 } }, `Pick ${e.picksThisRound - e.picksLeft + 1} of ${e.picksThisRound}`), h("span", { style: { opacity: 0.7, fontSize: "14px" } }, `${rival.name} picks ${e.rivalPicks.length}`));
      else if (e.phase === "battle") {
        const speed = h("button.btn.small", { "aria-pressed": fast, style: { background: fast ? TINT : "rgba(255,255,255,.15)", color: "#fff", fontWeight: 800 }, on: { click: () => { fast = !fast; prefs.set(ID + ".fast", fast); chrome(); } } }, "⏩ 2×");
        footer.append((timeEl = h("b.mono", { style: { flex: 1 } }, "Get ready")), speed);
      }
    }

    /** A little canvas with one of your units on it, for a Card. */
    function badge(kind) {
      const size = kind === "giant" ? 54 : 30, w = size * 2.4, hh = size * 2.3, c = makeCanvas(w, hh);
      drawUnit(c.ctx, kind, "player", w / 2, hh * 0.92, size / (kind === "giant" ? 8 : 4.6), { facing: 1 });
      return { el: c.canvas, size, w, h: hh };
    }
    function cardView(c, onClick) {
      const n = c.t === "units" ? Math.min(c.n, 5) : 1;
      const art = h("div", { style: { height: "110px", background: "linear-gradient(#ffdb8c,#ffb359)", position: "relative" } });
      for (let i = 0; i < n; i++) {
        const b = badge(c.k);
        Object.assign(b.el.style, { position: "absolute", filter: "drop-shadow(0 1px 1px rgba(0,0,0,.2))",
          left: `calc(50% + ${(n > 1 ? (i - (n - 1) / 2) * b.size * 0.55 : 0) - b.w / 2}px)`, top: `calc(50% + ${(n > 1 ? (i % 2) * 10 - 5 : 0) - b.h / 2}px)` });
        art.append(b.el);
      }
      if (c.t !== "units") art.append(h("div", { style: { position: "absolute", left: "calc(50% + 10px)", top: "62px", fontSize: "24px" } }, c.t === "tougher" ? "❤️" : "💪"));
      return h("button.draftcard" + (A.isUpgrade(c) ? ".upgrade" : ""), { "aria-label": `${A.cardTitle(c)}. ${note(c)}`, on: { click: onClick } }, art, h("div.words", h("b", A.cardTitle(c)), h("small", note(c))));
    }

    function playing(e) {
      fx.reset();
      watched = previewKey = "";
      const w = Math.min(innerWidth, 620), hh = innerHeight - 215;
      scale = Math.max(1.5, Math.min(w / (A.W + MARGIN * 2), hh / (A.H + MARGIN * 2)));
      cv = makeCanvas(w, Math.max(hh, (A.H + MARGIN * 2) * scale));
      const bar = { color: "#fff", font: "16px ui-rounded, system-ui", alignSelf: "stretch" };
      header = h("div", { style: { ...bar, display: "flex", flexDirection: "column", gap: "7px" } });
      overlay = h("div.arenaover");
      footer = h("div", { style: { ...bar, display: "flex", alignItems: "center", height: "36px" } });
      shown = null;
      return h("div.noselect", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "center" } }, header, h("div", { style: { position: "relative", margin: "0 -16px" } }, cv.canvas, overlay), footer);
    }
  },
};
