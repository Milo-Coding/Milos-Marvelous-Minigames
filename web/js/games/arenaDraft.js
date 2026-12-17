// Arena Draft view: pick cards over the arena, then watch the battle.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, prefs, cap } from "../core/store.js";
import { FX, shadedCircle, shadow, healthBar, rgb } from "./fx.js";
import * as A from "./arenaDraftEngine.js";

const ID = "arenaDraft", TINT = "#ff9500", BLUE = rgb(0.25, 0.45, 0.95), RED = rgb(0.88, 0.25, 0.25);
const RULES = "Draft an army, then watch it fight. Before each Round you pick one of two cards, three times in the first Round and twice after, plus once more if you lost the last Round: a band of units, or an upgrade that makes a kind you have tougher or stronger. Your Rival drafts too; you can see its army, but not this Round's picks until the battle starts. Then the armies clash on their own. The side that's wiped out loses a heart; after 45 seconds, the side with more health left wins the Round. Armies carry over and grow from Round to Round. Take all three of your Rival's hearts to win the Match and face a stronger Rival. The run ends when you lose a Match; your score is Matches won.\n\nFootmen hold the line. Hounds are fast and come in packs. Archers shoot from the back. Shieldbearers are tough and block arrows. Bombers blow up crowds. Riders charge past the front to the archers and healers. Healers mend their allies. The Giant is huge and knocks foes back.";
const EMOJI = { footman: "⚔️", hound: "🐺", archer: "🏹", shieldbearer: "🛡️", bomber: "💣", rider: "🐎", healer: "➕", giant: "👹" };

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

    function drawFighter(g, f, t) {
      const s = scale, r = A.STATS[f.kind].radius, X = (v) => v * s;
      const col = f.side === "player" ? BLUE : RED;
      shadow(g, X(f.x), X(f.y + r * 0.7), X(r), X(r * 0.35));
      const hit = t != null && f.hitAt != null && t - f.hitAt < 0.1;
      const lunge = t != null && f.swingAt != null && t - f.swingAt < 0.15 ? 0.6 : 0;
      const dirY = f.side === "player" ? -1 : 1;
      shadedCircle(g, X(f.x), X(f.y + dirY * lunge), X(r), hit ? "#fff" : col, "rgba(0,0,0,.5)", 1);
      g.font = `${X(r * 1.15)}px system-ui`; g.textAlign = "center"; g.textBaseline = "middle";
      g.fillText(EMOJI[f.kind], X(f.x), X(f.y + dirY * lunge + 0.1));
      if (f.healedAt != null && t - f.healedAt < 0.3) { g.strokeStyle = "#5ee87a"; g.lineWidth = 2; g.beginPath(); g.arc(X(f.x), X(f.y), X(r + 0.8), 0, 7); g.stroke(); }
      if (f.hp < f.maxHP) healthBar(g, X(f.x - r), X(f.y - r - 1.6), X(r * 2), X(0.7), f.hp / f.maxHP, f.side === "player" ? "#64a0ff" : "#ff6b6b");
    }

    function draw() {
      const g = cv.ctx, e = engine, s = scale, X = (v) => v * s;
      const [shx, shy] = fx.offset(s);
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      roundRect(g, 0, 0, cv.width, cv.height, 14); g.clip();
      g.translate(shx, shy);
      const sand = g.createRadialGradient(cv.width / 2, cv.height / 2, 10, cv.width / 2, cv.height / 2, cv.height * 0.7);
      sand.addColorStop(0, rgb(0.93, 0.83, 0.62)); sand.addColorStop(1, rgb(0.8, 0.66, 0.44));
      g.fillStyle = sand; g.fillRect(-10, -10, cv.width + 20, cv.height + 20);
      g.strokeStyle = "rgba(255,255,255,.35)"; g.lineWidth = 2;
      g.beginPath(); g.moveTo(X(4), X(A.H / 2)); g.lineTo(X(A.W - 4), X(A.H / 2)); g.stroke();
      g.beginPath(); g.arc(X(A.W / 2), X(A.H / 2), X(12), 0, 7); g.stroke();
      g.fillStyle = "rgba(64,115,242,.12)"; g.fillRect(0, X(A.H * 0.68), cv.width, cv.height);
      g.fillStyle = "rgba(224,64,64,.12)"; g.fillRect(0, 0, cv.width, X(A.H * 0.32));
      const b = e.battle;
      let fighters;
      if (e.phase === "drafting") {
        const key = JSON.stringify([e.player, e.rival]);
        if (key !== previewKey) { previewKey = key; previewCache = preview(); }
        fighters = previewCache;
      } else fighters = b?.fighters ?? [];
      const t = b?.time;
      [...fighters].sort((p, q) => p.y - q.y).forEach((f) => drawFighter(g, f, t));
      if (b) {
        for (const a of b.arrows) {
          g.save(); g.translate(X(a.x), X(a.y)); g.rotate(Math.atan2(a.dy, a.dx));
          g.strokeStyle = rgb(0.4, 0.27, 0.13); g.lineWidth = X(0.25); g.beginPath(); g.moveTo(X(-1.6), 0); g.lineTo(X(1.2), 0); g.stroke();
          g.fillStyle = a.side === "player" ? BLUE : RED; g.beginPath(); g.moveTo(X(1.8), 0); g.lineTo(X(1), X(-0.4)); g.lineTo(X(1), X(0.4)); g.fill();
          g.restore();
        }
        for (const bl of b.blasts) {
          const k = bl.age / 0.45;
          g.globalAlpha = 1 - k;
          g.fillStyle = bl.big ? "rgba(255,170,40,.6)" : "rgba(255,255,255,.4)";
          g.beginPath(); g.arc(X(bl.x), X(bl.y), X(bl.radius * (0.4 + 0.6 * k)), 0, 7); g.fill();
          g.strokeStyle = bl.big ? "#ff9500" : "#fff"; g.lineWidth = 2; g.stroke();
          g.globalAlpha = 1;
        }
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

    function cardView(c, onClick) {
      const n = c.t === "units" ? Math.min(c.n, 5) : 1;
      const art = h("div", { style: { height: "110px", background: "linear-gradient(#ffdb8c,#ffb359)", display: "flex", alignItems: "center", justifyContent: "center", position: "relative" } });
      if (c.t === "units") {
        const size = c.k === "giant" ? 54 : 30;
        for (let i = 0; i < n; i++) art.append(h("div", { style: { position: "absolute", left: `calc(50% + ${(i - Math.floor(n / 2)) * size * 0.55 - size / 2}px)`, top: `calc(50% + ${(i % 2) * 10 - 5 - size / 2}px)`, width: size + "px", height: size + "px", borderRadius: "50%", background: BLUE, border: "2px solid rgba(0,0,0,.35)", display: "flex", alignItems: "center", justifyContent: "center", fontSize: size * 0.55 + "px" } }, EMOJI[c.k]));
      } else {
        art.append(h("div", { style: { width: "58px", height: "58px", borderRadius: "50%", background: BLUE, border: "2px solid rgba(0,0,0,.35)", display: "flex", alignItems: "center", justifyContent: "center", fontSize: "30px", position: "relative" } }, EMOJI[c.k],
          h("div", { style: { position: "absolute", right: "-10px", bottom: "-6px", fontSize: "24px" } }, c.t === "tougher" ? "❤️" : "💪")));
      }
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
          if (bl > lastBlasts) { fx.shake(2, 0.2); haptic(15); }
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
        draw();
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
