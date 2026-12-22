// Arena Draft view: pick cards over the arena, then watch the battle.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, prefs, cap } from "../core/store.js";
import { FX, rgb } from "./fx.js";
import * as P from "./sprites.js";
import * as A from "./arenaDraftEngine.js";

const ID = "arenaDraft", TINT = "#ff9500", BLUE = rgb(0.25, 0.45, 0.95), RED = rgb(0.88, 0.25, 0.25);
const RULES = "Draft an army, then watch it fight. Before each Round you pick one of two cards, three times in the first Round and twice after, plus once more if you lost the last Round: a band of units, or an upgrade that makes a kind you have tougher or stronger. Your Rival drafts too; you can see its army, but not this Round's picks until the battle starts. Then the armies clash on their own. The side that's wiped out loses a heart; after 45 seconds, the side with more health left wins the Round. Armies carry over and grow from Round to Round. Take all three of your Rival's hearts to win the Match and face a stronger Rival. The run ends when you lose a Match; your score is Matches won.\n\nFootmen hold the line. Hounds are fast and come in packs. Archers shoot from the back. Shieldbearers are tough and block arrows. Bombers blow up crowds. Riders charge past the front to the archers and healers. Healers mend their allies. The Giant is huge and knocks foes back.";
const TEAM = { player: P.toColor(BLUE), rival: P.toColor(RED) };
const STEEL = [0.72, 0.75, 0.8], SAND = [0.93, 0.84, 0.64], WOOD = [0.58, 0.36, 0.2];
const PEBBLES = Array.from({ length: 90 }, () => [6 + Math.random() * (A.W - 12), 6 + Math.random() * (A.H - 12), Math.random()]);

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

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
    let cv, scale = 3, fast = prefs.get(ID + ".fast", false), shownPhase = null, overlayEl, footerEl, headerEl;
    const fx = new FX();
    const persist = () => { if (!engine) return; if (A.isOver(engine)) saves.delete(ID); else saves.save(ID, A.savable(engine)); };
    ctx.onHide(() => { if (engine && engine.phase === "battle" && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); });

    const summary = (e) => `${cap(e.difficulty)} · ${e.matchesWon} won · Match ${e.match}, Round ${e.round}`;
    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && summary(pending),
        startNeedsConfirmation: !!pending && A.hasStarted(pending),
        onResume: () => start(pending),
        onStart: (d) => start(A.create(d, (Math.random() * 2 ** 32) >>> 0)),
      });
    }
    function start(e) { pending = null; paused = false; isNewBest = false; ended = false; shownPhase = null; fx.reset(); previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    // Formation preview while drafting, from the armies as they stand.
    function preview() {
      const id = { n: 0 };
      return [...A.formation(engine.player, "player", id), ...A.formation(engine.rival, "rival", id)];
    }
    let previewCache = null, previewKey = "";

    /** The empty arena, drawn once per size: sand, the halfway line and the wooden rim. */
    let groundCv = null, groundKey = "";
    function ground() {
      const w = cv.width, hh = cv.height, s = scale, key = `${w}x${hh}`;
      if (key === groundKey) return groundCv.canvas;
      groundKey = key;
      groundCv = makeCanvas(w, hh);
      const g = groundCv.ctx, cx = w / 2, cy = hh / 2, X = (v) => v * s;
      g.beginPath(); g.rect(0, 0, w, hh);
      P.fillRadial(g, cx, cy, Math.max(w, hh) * 0.65, [[P.lighter(SAND, 0.25)], [SAND], [P.darker(SAND, 0.12)]]);
      // Each side's half is faintly tinted in its color.
      g.beginPath(); g.rect(0, 0, w, cy); P.fillLinear(g, 0, 0, 0, cy, [[TEAM.rival, 0.13], [TEAM.rival, 0]]);
      g.beginPath(); g.rect(0, cy, w, cy); P.fillLinear(g, 0, hh, 0, cy, [[TEAM.player, 0.13], [TEAM.player, 0]]);
      // Raked arcs, pebbles and footprints.
      for (let k = 2; k <= 8; k++) { P.oval(g, cx, cy, X(k * 10), X(k * 9)); P.stroke(g, P.darker(SAND, 0.1), Math.max(1, X(0.25)), 0.2); }
      for (const [x, y, k] of PEBBLES) {
        if (k < 0.6) P.ball(g, X(x), X(y), X(0.35 + k * 0.4), X(0.25 + k * 0.3), [0.72, 0.64, 0.52]);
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
        const x = 12 + (cv.width - 24) * cx, y = 12 + (cv.height - 24) * cy, f = 0.8 + 0.2 * Math.sin(fx.time * 13 + cx * 5 + cy * 3);
        P.oval(g, x, y, 26, 26); P.fillRadial(g, x, y, 26, [[[1, 0.58, 0], 0.45 * f], [[1, 0.58, 0], 0]]);
        P.oval(g, x, y, 4, 4); P.fill(g, [0.3, 0.2, 0.12]);
        P.oval(g, x, y, 3 * f, 3 * f); P.fill(g, [1, 0.84, 0.04]);
      }
    }

    /** Hit flashes, death puffs and blasts while a battle is on. Nothing is tracked while drafting, so armies lining up don't read as deaths. */
    let watched = "";
    function watch(b) {
      const key = b ? `${engine.match} ${engine.round}` : "";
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
      if (battling && f.healedAt != null && engine.battle.time - f.healedAt < 0.3) { P.oval(g, X(f.x), X(feet), X(r * 1.3), X(r * 0.55)); P.stroke(g, [0.37, 0.91, 0.48], 2); }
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
      const g = cv.ctx, e = engine, s = scale;
      const b = e.phase !== "drafting" ? e.battle : null;
      let fighters = b?.fighters ?? [];
      if (e.phase === "drafting") {
        const key = JSON.stringify([e.player, e.rival]);
        if (key !== previewKey) { previewKey = key; previewCache = preview(); }
        fighters = previewCache;
      }
      watch(b);
      const [shx, shy] = fx.offset(s);
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      roundRect(g, 0, 0, cv.width, cv.height, 14); g.clip();
      g.translate(shx, shy);
      g.drawImage(ground(), 0, 0, cv.width, cv.height);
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

    function updateChrome() {
      const e = engine;
      const hearts = (n) => "❤️".repeat(n) + "🤍".repeat(A.HEARTS - n);
      clear(headerEl).append(
        h("div", { style: { display: "flex", alignItems: "center" } },
          h("div", h("div", { style: { fontWeight: 700, color: BLUE } }, "You"), h("div", hearts(e.playerHearts))),
          h("div", { style: { flex: 1, textAlign: "center" } }, h("div", { style: { fontWeight: 700 } }, `Match ${e.match}`), h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, `Round ${e.round}`)),
          h("div", { style: { textAlign: "right" } }, h("div", { style: { fontWeight: 700, color: RED } }, "Rival"), h("div", hearts(e.rivalHearts)))),
        h("div", { style: { display: "flex", fontSize: "14px" } }, h("b.mono", `Won ${e.matchesWon}`), h("span", { style: { flex: 1 } }),
          h("span.mono", { style: { color: "var(--text2)" } }, `Best · ${cap(e.difficulty)} ${Math.max(previousBest, A.score(e))}`)));
      clear(overlayEl);
      overlayEl.style.pointerEvents = "none";
      const banner = (text) => h("div", { style: { fontSize: "34px", fontWeight: 900, color: "#fff", textShadow: "0 2px 4px rgba(0,0,0,.5)", background: "rgba(0,0,0,.25)", padding: "6px 20px", borderRadius: "99px" } }, text);
      if (e.phase === "drafting") {
        overlayEl.style.pointerEvents = "auto";
        overlayEl.append(h("div", { style: { display: "flex", gap: "12px", padding: "0 24px" } }, ...e.offer.map((c, i) => cardView(c, () => { if (A.pick(engine, i)) { haptic(10); persist(); updateChrome(); } }))));
      } else if (e.phase === "battle" && e.battle?.time < 0) overlayEl.append(banner(`Round ${e.round}`));
      else if (e.phase === "roundOver") {
        overlayEl.style.pointerEvents = "auto";
        const title = A.matchWon(e) ? "Match won!" : e.lastResult === "won" ? "Round won!" : e.lastResult === "lost" ? "Round lost" : "Draw";
        overlayEl.append(h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "14px" } }, banner(title),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { A.proceed(engine); persist(); updateChrome(); } } }, A.matchWon(e) ? "Next Rival" : "Next Round")));
      }
      clear(footerEl);
      if (e.phase === "drafting") footerEl.append(h("b", `Pick ${e.picksThisRound - e.picksLeft + 1} of ${e.picksThisRound}`), h("span", { style: { flex: 1 } }), h("span", { style: { color: "var(--text2)", fontSize: "14px" } }, `Rival is drafting ${e.rivalPicks.length}`));
      else if (e.phase === "battle") {
        footerEl.append((footerEl.timeEl = h("b.mono")), h("span", { style: { flex: 1 } }),
          h("button.btn.small", { style: fast ? { background: TINT, color: "#fff" } : {}, on: { click: () => { fast = !fast; prefs.set(ID + ".fast", fast); updateChrome(); } } }, "⏩ 2×"));
        updateTime();
      }
      ctx.setActions([
        e.phase === "battle" && !paused && { label: "❚❚", onClick: () => { paused = true; render(); } },
        { label: "New Game", onClick: async () => {
          if (A.hasStarted(engine) && !A.isOver(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      shownPhase = e.phase + (e.battle?.time < 0 ? "-count" : "");
    }
    function updateTime() {
      const b = engine.battle;
      if (footerEl.timeEl && b) footerEl.timeEl.textContent = b.time < 0 ? "Get ready" : `${Math.max(0, Math.floor(A.ROUND_LIMIT - b.time))}s left`;
    }

    /** A little canvas with one of your units on it, for a Card. */
    function badge(kind) {
      const size = kind === "giant" ? 54 : 30, w = size * 1.4, hh = size * 2.1, c = makeCanvas(w, hh);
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
      return h("button", { style: { flex: 1, maxWidth: "160px", padding: 0, border: "3px solid rgb(191,107,51)", borderRadius: "16px", overflow: "hidden", boxShadow: "0 3px 6px rgba(0,0,0,.25)", cursor: "pointer", background: "none" }, on: { click: onClick } },
        art, h("div", { style: { minHeight: "56px", background: "rgb(237,128,64)", color: "#fff", fontWeight: 900, fontSize: "16px", whiteSpace: "pre-line", display: "flex", alignItems: "center", justifyContent: "center", textShadow: "0 1px 1px rgba(0,0,0,.35)", padding: "0 6px" } }, A.cardTitle(c)));
    }

    function playing() {
      const e = engine;
      const avW = Math.min(window.innerWidth - 32, 520), avH = window.innerHeight - 230;
      scale = Math.min(avW / A.W, avH / A.H);
      cv = makeCanvas(A.W * scale, A.H * scale);
      headerEl = h("div", { style: { display: "flex", flexDirection: "column", gap: "6px", width: cv.width + "px" } });
      overlayEl = h("div", { style: { position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center" } });
      footerEl = h("div", { style: { display: "flex", alignItems: "center", height: "34px", width: cv.width + "px" } });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "10px", alignItems: "center" } },
        headerEl, h("div", { style: { position: "relative" } }, cv.canvas, overlayEl), footerEl));
      updateChrome();
      if (paused && e.phase === "battle") {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, summary(e)),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let lastBlasts = 0;
      stop = loop((dt) => {
        dt = Math.min(dt, 0.1);
        if (!paused && engine.phase === "battle") {
          const before = engine.phase;
          A.tick(engine, dt * (fast ? 2 : 1));
          const bl = engine.battle?.blasts.filter((x) => x.big && x.age < 0.05).length ?? 0;
          if (bl > lastBlasts) haptic(15);
          lastBlasts = bl;
          if (engine.phase !== before) {
            if (engine.lastResult === "won") haptic([20, 40, 20]); else if (engine.lastResult === "lost") haptic(60);
            if (A.isOver(engine)) isNewBest = bests.record(A.score(engine), ID, engine.difficulty);
            persist();
          }
          updateTime();
        }
        const phaseKey = engine.phase + (engine.battle?.time < 0 ? "-count" : "");
        if (phaseKey !== shownPhase) updateChrome();
        fx.update(dt);
        draw(dt);
        if (A.isOver(engine) && !ended) {
          ended = true;
          setTimeout(() => scoreCard(root, { title: "Run Over", score: A.score(engine), best: Math.max(previousBest, A.score(engine)), isNewBest, tint: TINT,
            detail: A.score(engine) === 1 ? "1 Match won" : `${A.score(engine)} Matches won`, onAgain: () => start(A.create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) }), 600);
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
