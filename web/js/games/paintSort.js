// Paint Sort: pour paint between vials until each holds one color. A pour moves
// the whole top run onto the same color or into an empty vial, as much as fits.
import { pauseAction } from "../core/menus.js";
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import { makeRng, rshuffle } from "../core/rng.js";

const ID = "paintSort", CAP = 4;
const CONFIG = { easy: { colors: 5, empty: 2 }, medium: { colors: 8, empty: 2 }, hard: { colors: 11, empty: 2 } };
const PAINTS = [[0.90, 0.18, 0.20], [1.00, 0.55, 0.10], [0.98, 0.84, 0.15], [0.55, 0.85, 0.20], [0.08, 0.50, 0.25], [0.25, 0.82, 0.90],
  [0.15, 0.42, 0.95], [0.20, 0.15, 0.55], [0.62, 0.30, 0.85], [0.98, 0.50, 0.75], [0.50, 0.30, 0.15], [0.55, 0.55, 0.58]]
  .map(([r, g, b]) => `rgb(${r * 255},${g * 255},${b * 255})`);
const RULES = "Tap a vial, then tap another to pour into it. Paint only pours onto the same color or into an empty vial, and a vial holds 4 layers. Sort every color into its own vial.";
const LAYER = 34, WIDTH = 44;

const uniform = (v) => v.every((x) => x === v[0]);
const isDone = (v) => v.length === 0 || (v.length === CAP && uniform(v));
function canPourV(vials, f, t) {
  if (f === t || !vials[f] || !vials[t]) return false;
  const top = vials[f].at(-1);
  if (top == null || vials[t].length >= CAP) return false;
  return vials[t].length === 0 || vials[t].at(-1) === top;
}
function applyPour(vials, f, t) {
  const top = vials[f].at(-1);
  let run = 0;
  for (let i = vials[f].length - 1; i >= 0 && vials[f][i] === top; i--) run++;
  const moved = Math.min(run, CAP - vials[t].length);
  vials[f].length -= moved;
  for (let i = 0; i < moved; i++) vials[t].push(top);
  return moved;
}

function solvable(start, budget = 200000) {
  const seen = new Set();
  let nodes = 0;
  const key = (v) => v.map((x) => x.join(",")).sort().join("|");
  const search = (v) => {
    if (v.every(isDone)) return true;
    if (++nodes >= budget) return false;
    const k = key(v);
    if (seen.has(k)) return false;
    seen.add(k);
    const moves = [];
    v.forEach((src, f) => {
      if (!src.length || isDone(src)) return;
      const uni = uniform(src);
      let triedEmpty = false;
      v.forEach((dst, t) => {
        if (!canPourV(v, f, t)) return;
        if (!dst.length) { if (uni || triedEmpty) return; triedEmpty = true; }
        moves.push([f, t, (dst.length ? 2 : 0) + (uni ? 1 : 0)]);
      });
    });
    moves.sort((a, b) => b[2] - a[2]);
    for (const [f, t] of moves) {
      const next = v.map((x) => x.slice());
      applyPour(next, f, t);
      if (search(next)) return true;
    }
    return false;
  };
  return search(start);
}

function create(difficulty, seed) {
  const rng = makeRng(seed);
  const c = CONFIG[difficulty];
  for (;;) {
    const layers = [];
    for (let k = 0; k < c.colors; k++) for (let i = 0; i < CAP; i++) layers.push(k);
    let vials;
    do {
      rshuffle(rng, layers);
      vials = [...Array(c.colors)].map((_, i) => layers.slice(i * CAP, (i + 1) * CAP));
    } while (vials.some(uniform));
    vials.push(...[...Array(c.empty)].map(() => []));
    if (solvable(vials)) return { difficulty, vials, moveCount: 0, history: [], start: vials.map((v) => v.slice()) };
  }
}

const isWon = (e) => e.vials.every(isDone);
const hasMove = (e) => e.vials.some((_, f) => e.vials.some((_, t) => canPourV(e.vials, f, t)));
const sorted = (e) => e.vials.filter((v) => v.length === CAP && uniform(v)).length;
const colorCount = (e) => new Set(e.vials.flat()).size;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), selected = null, pouring = false;
    const persist = () => { if (!engine) return; if (isWon(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onCleanup(persist);

    function setup() {
      ctx.setActions([]);
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && `${cap(pending.difficulty)} · ${sorted(pending)}/${colorCount(pending)} sorted`,
        startNeedsConfirmation: !!pending && pending.moveCount > 0 && !isWon(pending),
        onResume: () => { engine = pending; pending = null; selected = null; render(); },
        onStart: (d) => { pending = null; newGame(d); },
      });
    }
    function newGame(d) {
      clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Mixing paint…"));
      setTimeout(() => { engine = create(d, (Math.random() * 2 ** 32) >>> 0); selected = null; persist(); render(); }, 30);
    }

    function vialEl(layers, highlighted) {
      const v = h("div", { style: {
        position: "relative", width: WIDTH + "px", height: LAYER * CAP + 12 + "px", border: `2.5px solid ${highlighted ? "var(--accent)" : "rgba(128,128,128,.6)"}`,
        borderTop: "none", borderRadius: `0 0 ${WIDTH / 2}px ${WIDTH / 2}px`, overflow: "hidden", background: "rgba(128,128,128,.08)",
        display: "flex", flexDirection: "column-reverse", flex: "none",
      } });
      layers.forEach((c, i) => v.append(h("div", { style: {
        height: LAYER + "px", flex: "none", background: `linear-gradient(90deg, ${PAINTS[c]}, color-mix(in srgb, ${PAINTS[c]} 80%, white) 40%, ${PAINTS[c]})`,
        borderTop: i === layers.length - 1 ? "2px solid rgba(255,255,255,.35)" : "none",
      } })));
      return v;
    }

    let vialEls = [];
    async function tap(i) {
      if (pouring || isWon(engine)) return;
      if (selected == null) { if (engine.vials[i].length) { selected = i; haptic(5); } drawBoard(); return; }
      if (selected === i) { selected = null; drawBoard(); return; }
      if (!canPourV(engine.vials, selected, i)) { selected = engine.vials[i].length ? i : null; drawBoard(); return; }
      const f = selected, t = i;
      selected = null;
      pouring = true;
      const a = vialEls[f].getBoundingClientRect(), b = vialEls[t].getBoundingClientRect();
      const dir = b.left >= a.left ? 1 : -1;
      const dx = b.left + b.width / 2 - dir * a.width * 0.75 - (a.left + a.width / 2), dy = b.top - a.height * 0.32 - (a.top + a.height / 2) + a.height / 2 - 0;
      const el = vialEls[f];
      el.style.zIndex = 5;
      await el.animate([
        { transform: "translate(0, -18px)" },
        { transform: `translate(${dx}px, ${dy}px) rotate(${dir * 65}deg)` },
        { transform: `translate(${dx}px, ${dy}px) rotate(${dir * 82}deg)` },
      ], { duration: 500, easing: "ease-in-out", fill: "forwards" }).finished;
      engine.history.push(engine.vials.map((v) => v.slice()));
      if (engine.history.length > 200) engine.history.shift();
      const before = sorted(engine);
      applyPour(engine.vials, f, t);
      engine.moveCount++;
      if (sorted(engine) > before) haptic(30);
      persist();
      drawBoard();
      const nel = vialEls[f];
      await nel.animate([{ transform: `translate(${dx}px, ${dy}px) rotate(${dir * 82}deg)` }, { transform: "translate(0,0)" }], { duration: 300, easing: "ease-out" }).finished;
      pouring = false;
      drawBoard();
      if (isWon(engine)) winCard();
    }

    let boardEl, sortedEl, footerEl;
    function drawBoard() {
      const e = engine;
      sortedEl.textContent = `${sorted(e)}/${colorCount(e)}`;
      // As on iOS (up to 7 a row, else two rows), but never wider than the screen.
      const n = e.vials.length;
      const fits = Math.max(1, Math.floor((Math.min(window.innerWidth, 560) - 32 + 12) / (WIDTH + 8 + 12)));
      const rows = Math.max(n <= 7 ? 1 : 2, Math.ceil(n / fits));
      const perRow = Math.ceil(n / rows);
      clear(boardEl);
      vialEls = [];
      for (let s = 0; s < n; s += perRow) {
        const row = h("div", { style: { display: "flex", gap: "12px", justifyContent: "center" } });
        for (let i = s; i < Math.min(n, s + perRow); i++) {
          const el = vialEl(e.vials[i], selected === i);
          el.style.transition = "transform .25s";
          if (selected === i) el.style.transform = "translateY(-18px)";
          const wrap = h("div", { role: "button", "aria-label": `Vial ${i + 1}`, style: { cursor: "pointer", padding: "4px" }, on: { click: () => tap(i) } }, el);
          vialEls.push(el);
          row.append(wrap);
        }
        boardEl.append(row);
      }
      clear(footerEl);
      if (!isWon(e) && !hasMove(e) && !pouring) {
        footerEl.append(h("div", { style: { background: "var(--fill)", borderRadius: "16px", padding: "14px", display: "flex", flexDirection: "column", alignItems: "center", gap: "8px" } },
          h("div", { style: { fontWeight: 600 } }, "No moves left"),
          h("div.toolbar-row", h("button.btn.prominent", { style: { background: "#af52de" }, on: { click: undo } }, "↩︎ Undo"),
            h("button.btn.prominent", { style: { background: "#af52de" }, on: { click: restart } }, "⟲ Restart"))));
      } else {
        footerEl.append(h("div.toolbar-row", { style: { gap: "24px" } },
          h("button.btn", { style: { color: "#af52de" }, disabled: !e.history.length || isWon(e) || pouring, on: { click: undo } }, "↩︎ Undo"),
          h("button.btn", { style: { color: "#af52de" }, disabled: !e.moveCount, on: { click: restart } }, "⟲ Restart")));
      }
    }
    function undo() { if (!engine.history.length || pouring) return; engine.vials = engine.history.pop(); engine.moveCount++; selected = null; persist(); drawBoard(); }
    function restart() { engine.vials = engine.start.map((v) => v.slice()); engine.history = []; engine.moveCount = 0; selected = null; persist(); drawBoard(); }
    function winCard() {
      const e = engine;
      overlayCard(root, h("h2", "All Sorted!"), h("p", `${cap(e.difficulty)} · ${colorCount(e)} colors`),
        h("button.btn.prominent", { style: { background: "#af52de" }, on: { click: () => newGame(e.difficulty) } }, "Play Again"),
        h("button.btn", { on: { click: () => { engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
    }

    function playing() {
      const e = engine;
      ctx.setActions([!isWon(e) && pauseAction({
        tint: "#e0488b", canPause: () => !!engine && !isWon(engine), summary: () => `${sorted(engine)} of ${colorCount(engine)} sorted`, rules: RULES, onRestart: () => { restart(); },
      }), { label: "New Game", onClick: async () => {
        if (e.moveCount > 0 && !isWon(e) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
        saves.delete(ID); engine = null; render();
      } }].filter(Boolean));
      sortedEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } });
      boardEl = h("div", { style: { display: "flex", flexDirection: "column", gap: "28px", paddingTop: "24px" } });
      footerEl = h("div");
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", minHeight: "calc(100dvh - 90px)" } },
        h("div.hud", h("div", h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Sorted"), sortedEl), h("div", { style: { color: "var(--text2)" } }, cap(e.difficulty))),
        h("div", { style: { flex: 1, display: "flex", alignItems: "center", justifyContent: "center" } }, boardEl), footerEl));
      drawBoard();
      if (isWon(e)) winCard();
    }
    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
