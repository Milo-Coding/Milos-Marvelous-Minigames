// Paint Sort view: tap a vial, then another to pour into it.
import { h, clear, haptic } from "../core/ui.js";
import { plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { markSVG } from "../core/marks.js";
import { levelGame, moveStars, undoRestart } from "../core/levelgame.js";
import * as P from "./paintSortEngine.js";

const TINT = "#db4d8c";
const PAINTS = [[0.90, 0.18, 0.20], [1.00, 0.55, 0.10], [0.98, 0.84, 0.15], [0.55, 0.85, 0.20], [0.08, 0.50, 0.25], [0.25, 0.82, 0.90],
  [0.15, 0.42, 0.95], [0.20, 0.15, 0.55], [0.62, 0.30, 0.85], [0.98, 0.50, 0.75], [0.50, 0.30, 0.15], [0.55, 0.55, 0.58]]
  .map(([r, g, b]) => `rgb(${r * 255},${g * 255},${b * 255})`);
const RULES = `Tap a vial, then tap another to pour into it. Paint only pours onto the same color or into an empty vial, and a vial holds 4 layers. Sort every color into its own vial.

Later on, some layers start hidden. A hidden layer shows once it reaches the top, and stays shown.

Fewer pours earn more stars. Undo is free, but the pours you take back still count.

Every fifth level is a Challenge, where you only see the top of every vial.`;
const LAYER = 34, WIDTH = 40, GAP = 4, PAD = 2;

export default {
  mount(ctx) {
    let selected = null, pouring = false, vialEls = [], boardEl, hudEl, footerEl;
    const game = levelGame(ctx, {
      id: "paintSort", tint: TINT, rules: RULES, hasColorMarks: true, E: P, draw,
      summary: (e) => `${P.sorted(e)}/${P.colorCount(e)} sorted · ${plural(e.moveCount, "pour")}`,
      result: (e) => ({ title: "All Sorted!", detail: plural(e.moveCount, "pour") + (P.starsOf(e) === 3 ? "" : ` · 3 stars takes ${P.starLimits(e)[0]}`) }),
      isSettled: () => !pouring,
    });

    function vialEl(layers, hidden, highlighted) {
      const v = h("div", { style: {
        position: "relative", width: WIDTH + "px", height: LAYER * P.CAP + 12 + "px", border: `2.5px solid ${highlighted ? TINT : "rgba(128,128,128,.6)"}`,
        borderTop: "none", borderRadius: `0 0 ${WIDTH / 2}px ${WIDTH / 2}px`, overflow: "hidden", background: "rgba(128,128,128,.12)",
        display: "flex", flexDirection: "column-reverse", flex: "none", boxSizing: "border-box",
      } });
      layers.forEach((c, i) => {
        const paint = i < hidden ? "#6b6b6b" : PAINTS[c];
        v.append(h("div", { html: i < hidden ? "<b>?</b>" : markSVG(c, 15, "rgba(255,255,255,.88)"), style: {
          height: LAYER + "px", flex: "none", background: `linear-gradient(90deg, ${paint}, color-mix(in srgb, ${paint} 80%, white) 40%, ${paint})`,
          display: "flex", alignItems: "center", justifyContent: "center", color: "rgba(255,255,255,.6)", filter: "none",
        } }));
      });
      return v;
    }

    async function tap(i) {
      const e = game.engine;
      if (pouring || game.paused || game.isOver()) return;
      sound.play("tap");
      if (selected == null || selected === i || !P.canPour(e, selected, i)) {
        selected = selected !== i && e.vials[i].length ? i : null;
        if (selected != null) haptic(5);
        drawBoard();
        return;
      }
      const f = selected;
      selected = null;
      pouring = true;
      const a = vialEls[f].getBoundingClientRect(), b = vialEls[i].getBoundingClientRect();
      const dir = b.left >= a.left ? 1 : -1;
      const over = `translate(${b.left + b.width / 2 - dir * a.width * 0.75 - (a.left + a.width / 2)}px, ${b.top - a.height * 0.32 - a.top}px)`;
      vialEls[f].style.zIndex = 5;
      await vialEls[f].animate([{ transform: "translate(0, -18px)" }, { transform: `${over} rotate(${dir * 65}deg)` }, { transform: `${over} rotate(${dir * 82}deg)` }],
        { duration: 500, easing: "ease-in-out", fill: "forwards" }).finished;
      // The player may have left, or started over, meanwhile.
      if (game.engine !== e) return;
      sound.play("pour");
      const before = P.sorted(e);
      P.pour(e, f, i);
      if (P.sorted(e) > before) { haptic(30); sound.pop(P.sorted(e)); }
      drawBoard();
      game.commit();
      await vialEls[f].animate([{ transform: `${over} rotate(${dir * 82}deg)` }, { transform: "translate(0,0)" }], { duration: 300, easing: "ease-out" }).finished;
      if (game.engine !== e) return;
      pouring = false;
      drawBoard();
    }

    function drawBoard() {
      const e = game.engine, n = e.vials.length;
      clear(hudEl).append(h("div", h("div.mono", { style: { fontSize: "28px", fontWeight: 800, lineHeight: 1.1 } }, `${P.sorted(e)}/${P.colorCount(e)}`), h("div", { style: { fontSize: "14px", color: "var(--text2)" } }, "Sorted")),
        moveStars("Pours", e.moveCount, P.starsOf(e), P.starLimits(e)));
      // Up to 7 a row, else two rows, but never wider than the screen.
      const fits = Math.max(1, Math.floor((Math.min(window.innerWidth, 560) - 32 - 10 + GAP) / (WIDTH + 2 * PAD + GAP)));
      const perRow = Math.ceil(n / Math.max(n <= 7 ? 1 : 2, Math.ceil(n / fits)));
      clear(boardEl);
      vialEls = [];
      for (let s = 0; s < n; s += perRow) {
        // Every row stands on a wooden shelf.
        const row = h("div", { style: { display: "flex", gap: GAP + "px", justifyContent: "center", alignSelf: "center", position: "relative", padding: "0 5px 6px" } },
          h("div", { style: { position: "absolute", left: 0, right: 0, bottom: "-9px", height: "18px", borderRadius: "4px", background: "linear-gradient(#cfa57c 0 5px, #b8804d 5px, #85592f)", boxShadow: "0 4px 6px rgba(0,0,0,.25)" } }));
        for (let i = s; i < Math.min(n, s + perRow); i++) {
          const el = vialEl(e.vials[i], e.hidden[i], selected === i);
          el.style.transition = "transform .25s";
          if (selected === i) el.style.transform = "translateY(-18px)";
          vialEls.push(el);
          row.append(h("div", { role: "button", "aria-label": `Vial ${i + 1}, ${e.vials[i].length ? plural(e.vials[i].length, "layer") : "empty"}`, style: { cursor: "pointer", padding: PAD + "px", position: "relative", display: "flex" }, on: { click: () => tap(i) } }, el));
        }
        boardEl.append(row);
      }
      const stuck = P.isStuck(e) && !pouring;
      clear(footerEl).append(...[stuck && h("b", { style: { textAlign: "center" } }, "No pours left. Undo a few, or start over."),
        undoRestart({ tint: TINT, main: stuck, canUndo: P.canUndo(e) && !pouring, canRestart: P.hasStarted(e), onUndo: undo, onRestart: game.restart })].filter(Boolean));
    }
    function undo() {
      if (pouring) return;
      sound.play("tap");
      P.undo(game.engine);
      selected = null;
      game.commit();
      drawBoard();
    }

    function draw() {
      selected = null;
      pouring = false;
      hudEl = h("div.hud");
      boardEl = h("div", { style: { display: "flex", flexDirection: "column", gap: "34px", paddingTop: "24px" } });
      footerEl = h("div", { style: { display: "flex", flexDirection: "column", gap: "10px" } });
      drawBoard();
      return h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", minHeight: "calc(100dvh - 90px)" } },
        hudEl, h("div", { style: { flex: 1, display: "flex", alignItems: "center", justifyContent: "center" } }, boardEl), footerEl);
    }
  },
};
