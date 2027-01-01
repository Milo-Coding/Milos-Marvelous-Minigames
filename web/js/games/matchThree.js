// Match Three: plays back the engine's steps so swaps, clears and falls animate.
import { pauseAction } from "../core/menus.js";
import { h, clear, confirmDestructive, dialog, overlayCard, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import { SIZE, MODES, create, applySwap, areAdjacent, didWin, isFinished } from "./matchThreeEngine.js";

const ID = "matchThree";
const COLORS = ["#ff3b30", "#007aff", "#34c759", "#ffcc00", "#af52de", "#ff9500"];
const NAMES = ["Red circle", "Blue diamond", "Green triangle", "Yellow square", "Purple hexagon", "Orange star"];
const SHAPES = [
  '<circle cx="50" cy="50" r="42"/>',
  '<path d="M50 4 L94 50 L50 96 L6 50Z"/>',
  '<path d="M50 8 L95 88 L5 88Z"/>',
  '<rect x="10" y="10" width="80" height="80" rx="10"/>',
  '<path d="M50 4 L90 27 L90 73 L50 96 L10 73 L10 27Z"/>',
  '<path d="M50 4 L62 37 L97 38 L69 59 L79 93 L50 73 L21 93 L31 59 L3 38 L38 37Z"/>',
];
const MARKS = { rowClearer: "⟷", columnClearer: "↕", bomb: "✸" };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function gemSVG(g) {
  if (g.special === "colorClearer") {
    return `<div style="width:100%;height:100%;border-radius:50%;background:conic-gradient(${COLORS.join(",")},${COLORS[0]});padding:3px"><div style="width:100%;height:100%;border-radius:50%;background:rgba(255,255,255,.9);display:flex;align-items:center;justify-content:center;font-size:130%">✨</div></div>`;
  }
  const col = COLORS[g.kind];
  const mark = MARKS[g.special] ? `<div style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:900;font-size:110%;text-shadow:0 0 2px #000">${MARKS[g.special]}</div>` : "";
  const ring = g.special === "bomb" ? `box-shadow:0 0 0 2.5px #fff, 0 0 8px ${col};border-radius:50%;` : "";
  return `<div style="position:relative;width:100%;height:100%;${ring}"><svg viewBox="0 0 100 100" width="100%" height="100%" style="filter:drop-shadow(0 1px 1px rgba(0,0,0,.25))"><defs><linearGradient id="g${g.kind}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${col}" stop-opacity=".75"/><stop offset="1" stop-color="${col}"/></linearGradient></defs><g fill="url(#g${g.kind})">${SHAPES[g.kind]}</g></svg>${mark}</div>`;
}

const RULES = `Swap two neighboring gems to line up three or more of a kind. They clear, and the gems above fall. If the fall makes another match, that's a Cascade, and each one multiplies its points.

Bigger matches make Powerups: a Row Clearer, a Column Clearer, a Bomb or a Color Clearer. Match one to set it off.

Reach the target score before you run out of moves, or play Unlimited with no target at all.`;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID);
    let cells = [], displayedScore = 0, animating = false, runEnded = false, selected = null;
    let boardEl = null, cs = 0, gemEls = new Map(), scoreEl, movesEl, barEl, calloutEl, blastLayer;

    const persist = () => {
      if (!engine) return;
      if (isFinished(engine) || runEnded) saves.delete(ID);
      else saves.save(ID, engine);
    };
    ctx.onCleanup(persist);
    ctx.onHide(persist);

    const needsConfirm = () => !runEnded && !!(engine ?? pending) && !isFinished(engine ?? pending) && (engine ?? pending).playedCount > 0;

    async function newGame(mode) {
      if (needsConfirm() && !(await confirmDestructive("Abandon current game?", `Start New ${cap(mode)} Game`, "Your current score and moves will be lost."))) return;
      pending = null;
      const seed = (Math.random() * 2 ** 32) >>> 0;
      start(mode === "unlimited" ? create("easy", seed, true) : create(mode, seed));
      persist();
    }
    function start(e) {
      engine = e; cells = e.board.slice(); displayedScore = e.score; selected = null; animating = false; runEnded = false;
      render();
    }

    const movesText = (n) => (n === 1 ? "1 move" : `${n} moves`);
    function picker() {
      ctx.setActions([]);
      const summary = (s) => s.unlimited ? `Unlimited · ${s.score.toLocaleString()} pts · ${movesText(s.playedCount)}`
        : `${cap(s.difficulty)} · ${s.score.toLocaleString()} pts · ${s.movesLeft} moves left`;
      const btn = (mode, title, detail) => h("button.btn.prominent", {
        style: { width: "240px", padding: "10px", background: mode === "unlimited" ? "#af52de" : "" },
        on: { click: () => newGame(mode) },
      }, h("div", title), h("div", { style: { fontSize: "12px", fontWeight: 400 } }, detail));
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "16px", paddingTop: "30px" } },
        h("div", { style: { fontSize: "56px" } }, "💎"),
        pending ? [h("button.btn.prominent", { style: { background: "var(--green)", width: "240px", padding: "10px" }, on: { click: () => { const p = pending; pending = null; start(p); } } },
          h("div", "Resume"), h("div", { style: { fontSize: "12px", fontWeight: 400 } }, summary(pending))),
        h("div", { style: { color: "var(--text2)", fontSize: "15px" } }, "or start a new game")]
          : h("div", { style: { fontSize: "22px", fontWeight: 700 } }, "Choose a mode"),
        ["easy", "medium", "hard"].map((d) => btn(d, cap(d), `${MODES[d].target.toLocaleString()} points in ${MODES[d].moves} moves`)),
        btn("unlimited", "Unlimited", "No move limit, no target")));
    }

    function hud() {
      const e = engine;
      scoreEl.textContent = displayedScore;
      movesEl.textContent = e.unlimited ? e.playedCount : e.movesLeft;
      if (barEl) barEl.style.width = Math.min(1, displayedScore / MODES[e.difficulty].target) * 100 + "%";
    }

    function placeGems(board, { fresh = false } = {}) {
      const seen = new Set();
      board.forEach((g, i) => {
        if (!g) return;
        seen.add(g.id);
        const x = (i % SIZE) * cs, y = Math.floor(i / SIZE) * cs;
        let el = gemEls.get(g.id);
        if (!el) {
          el = h("div", { style: { position: "absolute", left: 0, top: 0, width: cs + "px", height: cs + "px", padding: "6px", transition: "transform .3s ease-in-out, opacity .3s", cursor: "pointer" } });
          el.dataset.sp = "";
          el.style.transform = `translate(${x}px, ${fresh ? y : y - cs * 2}px)`;
          el.style.opacity = fresh ? 1 : 0;
          boardEl.append(el);
          gemEls.set(g.id, el);
          el.getBoundingClientRect();
        }
        if (el.dataset.sp !== String(g.special) || el.dataset.kind !== String(g.kind)) {
          el.innerHTML = gemSVG(g);
          el.dataset.sp = String(g.special);
          el.dataset.kind = String(g.kind);
          el.setAttribute("aria-label", g.special === "colorClearer" ? "Color clearer" : NAMES[g.kind] + (g.special ? ", " + g.special : ""));
        }
        el.dataset.index = i;
        el.style.transform = `translate(${x}px, ${y}px)`;
        el.style.opacity = 1;
        el.style.background = selected === i ? "rgba(255,255,255,.35)" : "";
        el.style.borderRadius = "8px";
        el.firstChild.style.transform = selected === i ? "scale(1.15)" : "";
        el.firstChild.style.transition = "transform .2s";
      });
      for (const [id, el] of gemEls) {
        if (seen.has(id)) continue;
        gemEls.delete(id);
        el.style.transform += " scale(0.1)";
        el.style.opacity = 0;
        setTimeout(() => el.remove(), 300);
      }
    }

    function showBlasts(blasts) {
      clear(blastLayer);
      const board = cs * SIZE;
      for (const [k, sp] of Object.entries(blasts || {})) {
        const i = +k, r = Math.floor(i / SIZE), c = i % SIZE;
        let el;
        const beam = "linear-gradient(90deg, rgba(255,255,255,.2), #fff, #ffd60a, #fff, rgba(255,255,255,.2))";
        if (sp === "rowClearer") el = h("div", { style: { position: "absolute", left: 0, top: r * cs + cs * 0.15 + "px", width: board + "px", height: cs * 0.7 + "px", borderRadius: "99px", background: beam, boxShadow: "0 0 12px #ffd60a" } });
        else if (sp === "columnClearer") el = h("div", { style: { position: "absolute", top: 0, left: c * cs + cs * 0.15 + "px", height: board + "px", width: cs * 0.7 + "px", borderRadius: "99px", background: beam.replace("90deg", "180deg"), boxShadow: "0 0 12px #ffd60a" } });
        else if (sp === "bomb") el = h("div", { style: { position: "absolute", left: (c - 1) * cs + "px", top: (r - 1) * cs + "px", width: cs * 3 + "px", height: cs * 3 + "px", borderRadius: cs * 0.4 + "px", background: "radial-gradient(#fff, #ffd60a, rgba(255,149,0,0) 70%)" } });
        else el = h("div", { style: { position: "absolute", left: (c - 1) * cs + "px", top: (r - 1) * cs + "px", width: cs * 3 + "px", height: cs * 3 + "px", borderRadius: "50%", border: "6px solid", borderImage: "none", boxShadow: `0 0 0 6px ${COLORS[0]}, 0 0 0 12px ${COLORS[1]}`, opacity: 0.8 } });
        el.animate([{ transform: "scale(.2)", opacity: 0.4 }, { transform: "scale(1)", opacity: 0.9 }], { duration: 180, fill: "forwards" });
        blastLayer.append(el);
      }
    }

    function callout(n) {
      calloutEl.textContent = `Cascade ×${n}!`;
      calloutEl.style.fontSize = 30 + Math.min(n, 6) * 3 + "px";
      calloutEl.style.display = "block";
      calloutEl.animate([{ transform: "translateX(-50%) scale(.4)", opacity: 0 }, { transform: "translateX(-50%) scale(1.1)", opacity: 1 }, { transform: "translateX(-50%) scale(1)" }], { duration: 300 });
      clearTimeout(calloutEl._t);
      calloutEl._t = setTimeout(() => { calloutEl.style.display = "none"; }, 1200);
      haptic(20 + n * 10);
    }

    async function swap(a, b) {
      if (animating || runEnded || !engine || isFinished(engine)) return;
      selected = null;
      animating = true;
      const steps = applySwap(engine, a, b);
      if (!steps) {
        const t = cells.slice();
        [t[a], t[b]] = [t[b], t[a]];
        haptic(40);
        placeGems(t); await sleep(170); placeGems(cells); await sleep(170);
        animating = false;
        return;
      }
      persist();
      for (const st of steps) {
        cells = st.board;
        displayedScore = st.score;
        placeGems(cells);
        showBlasts(st.blasts);
        hud();
        if (st.kind === "clear") { haptic(8); if (st.cascade >= 2) callout(st.cascade); }
        await sleep(st.kind === "fall" ? 320 : st.blasts && Object.keys(st.blasts).length ? 380 : 220);
      }
      clear(blastLayer);
      animating = false;
      render();
    }

    function tap(i) {
      if (animating || runEnded) return;
      if (selected == null) selected = i;
      else if (selected === i) selected = null;
      else if (areAdjacent(selected, i)) { const s = selected; selected = null; swap(s, i); return; }
      else selected = i;
      placeGems(cells);
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !isFinished(e) && !runEnded && pauseAction({
          tint: "#af52de", canPause: () => !animating && !isFinished(engine) && !runEnded, summary: () => `Score ${engine.score.toLocaleString()}`, rules: RULES,
          onRestart: () => newGame(engine.unlimited ? "unlimited" : engine.difficulty, true), restartLosesRun: true,
        }),
        e.unlimited && !runEnded && { label: "End", onClick: async () => {
          if (animating) return;
          if (await confirmDestructive("End this game?", "End Game", "You'll see your final score. The game can't be resumed afterwards.")) {
            runEnded = true; selected = null; saves.delete(ID); render();
          }
        } },
        { label: "New Game", onClick: async () => {
          const m = await dialog("New Game", null, [...["easy", "medium", "hard"].map((d) => ({ label: cap(d), value: d })), { label: "Unlimited", value: "unlimited" }]);
          if (m) newGame(m);
        } },
      ].filter(Boolean));
      const side = Math.min(window.innerWidth - 32, 528, window.innerHeight - 250);
      cs = side / SIZE;
      gemEls = new Map();
      scoreEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } });
      movesEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } });
      barEl = e.unlimited ? null : h("div", { style: { height: "100%", background: "var(--accent)", borderRadius: "99px", transition: "width .3s" } });
      boardEl = h("div", { style: { position: "relative", width: side + "px", height: side + "px", background: "var(--fill)", borderRadius: "12px", overflow: "hidden", touchAction: "none" } });
      blastLayer = h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none", zIndex: 2 } });
      boardEl.append(blastLayer);
      calloutEl = h("div", { style: { display: "none", position: "absolute", left: "50%", top: "-58px", transform: "translateX(-50%)", zIndex: 5, padding: "8px 18px", borderRadius: "99px", background: "linear-gradient(#ffb340,#ff9500)", color: "#fff", fontWeight: 900, whiteSpace: "nowrap", boxShadow: "0 4px 12px rgba(0,0,0,.3)", pointerEvents: "none", fontFamily: "ui-rounded, system-ui" } });
      // Tap or swipe on a gem.
      let down = null;
      boardEl.addEventListener("pointerdown", (ev) => {
        const r = boardEl.getBoundingClientRect();
        const c = Math.floor((ev.clientX - r.left) / cs), rr = Math.floor((ev.clientY - r.top) / cs);
        if (c < 0 || c >= SIZE || rr < 0 || rr >= SIZE) return;
        down = { i: rr * SIZE + c, x: ev.clientX, y: ev.clientY, moved: false };
      });
      boardEl.addEventListener("pointermove", (ev) => {
        if (!down || down.moved) return;
        const dx = ev.clientX - down.x, dy = ev.clientY - down.y;
        if (Math.hypot(dx, dy) < cs * 0.3) return;
        down.moved = true;
        const i = down.i, r = Math.floor(i / SIZE), c = i % SIZE;
        let t = null;
        if (Math.abs(dx) > Math.abs(dy)) t = dx > 0 ? (c < SIZE - 1 ? i + 1 : null) : (c > 0 ? i - 1 : null);
        else t = dy > 0 ? (r < SIZE - 1 ? i + SIZE : null) : (r > 0 ? i - SIZE : null);
        if (t != null) swap(i, t);
      });
      boardEl.addEventListener("pointerup", () => { if (down && !down.moved) tap(down.i); down = null; });
      boardEl.addEventListener("pointercancel", () => { down = null; });

      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } },
        h("div.hud",
          h("div", h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Score"), scoreEl),
          e.unlimited && h("div", { style: { fontSize: "12px", fontWeight: 700, padding: "4px 10px", borderRadius: "99px", background: "rgba(175,82,222,.15)", color: "#af52de" } }, "Unlimited"),
          h("div", { style: { textAlign: "right" } }, h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, e.unlimited ? "Moves Played" : "Moves Left"), movesEl)),
        !e.unlimited && h("div", h("div", { style: { fontSize: "12px", marginBottom: "4px" } }, `Target ${MODES[e.difficulty].target.toLocaleString()}`),
          h("div", { style: { height: "6px", background: "var(--fill2)", borderRadius: "99px" } }, barEl)),
        h("div", { style: { position: "relative", alignSelf: "center" } }, calloutEl, boardEl)));
      hud();
      placeGems(cells, { fresh: true });

      if (runEnded) {
        overlayCard(root, h("h2", "Game Over"),
          h("div.mono", { style: { fontSize: "22px", fontWeight: 700 } }, `${e.score.toLocaleString()} points`),
          h("p", `${movesText(e.playedCount)} played`),
          h("button.btn.prominent", { style: { background: "#af52de" }, on: { click: () => newGame("unlimited") } }, "Play Again"),
          h("button.btn", { on: { click: () => { engine = null; pending = null; runEnded = false; render(); } } }, "Change Mode")).classList.add("clear");
      } else if (isFinished(e)) {
        const win = didWin(e);
        overlayCard(root, h("h2", win ? "You Win!" : "Out of Moves"),
          h("p", `${cap(e.difficulty)} · ${e.score.toLocaleString()} / ${MODES[e.difficulty].target.toLocaleString()}`),
          win && h("button.btn.prominent", { style: { background: "#af52de" }, on: { click: () => { engine.unlimited = true; persist(); render(); } } }, "Keep Playing"),
          win && h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Same board, no move limit"),
          h("button.btn", { on: { click: () => newGame(e.difficulty) } }, "Play Again")).classList.add("clear");
      }
    }

    function render() { if (engine) playing(); else picker(); }
    render();
  },
};
