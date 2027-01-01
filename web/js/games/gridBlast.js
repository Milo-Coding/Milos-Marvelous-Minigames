// Grid Blast view: one canvas holds the grid, the Tray and the dragged piece.
import { h, makeCanvas, roundRect, haptic, isDark } from "../core/ui.js";
import { plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { runGame, runHeader } from "../core/rungame.js";
import { popupText } from "../core/well.js";
import { blockColor, drawBlock, toyRoom } from "./blocks.js";
import * as G from "./gridBlastEngine.js";

const { SIZE, TRAY, fits, fitsAnywhere, wouldClear } = G;
const TINT = "#5c57e6";
const RULES = `Drag a piece from the tray onto the grid. Fill a whole row or column and it clears.

• Pieces never turn.
• Clear with one placement after another to build a Streak. It multiplies every clear.
• Clearing several lines at once pays far more than one by one.
• Once all three pieces are placed, you get three more.
• The game ends when none of them fit.

The pieces are picked at random, and the mix never changes during a game.`;

export default {
  mount(ctx) {
    let cv, header, streakEl, drag = null, burst = null, boardX, boardY, cell, trayY, traySlot;
    const game = runGame(ctx, {
      id: "gridBlast", tint: TINT, rules: RULES, E: G, draw, scene: () => toyRoom(TINT), newRun: () => G.create(),
      // Saves from Easy and Hard had another mix of pieces.
      canLoad: (e) => !e.difficulty || e.difficulty === "medium",
      summary: (e) => `Score ${e.score.toLocaleString()}`,
      result: (e) => ({ title: "No Room Left", detail: plural(e.linesCleared, "line") }),
      isSettled: () => !burst, onLeave: () => { drag = null; burst = null; }, onFrame: drawBoard,
    });

    const lift = () => cell * 1.2;
    function pieceOrigin(p, fx, fy) { return [fx - (p.width * cell) / 2, fy - lift() - p.height * cell]; }
    function target() {
      if (!drag) return null;
      const p = game.engine.tray[drag.index];
      const [ox, oy] = pieceOrigin(p, drag.x, drag.y);
      const r = Math.round((oy - boardY) / cell), c = Math.round((ox - boardX) / cell);
      return fits(game.engine, p, r, c) ? [r, c] : null;
    }

    function drawBoard() {
      const g = cv.ctx, W = cv.width, H = cv.height, e = game.engine;
      g.clearRect(0, 0, W, H);
      // The toy's plastic frame, and the tray below.
      const side = cell * SIZE, slab = (pad, r, dy, color) => { roundRect(g, boardX - pad, boardY - pad + dy, side + pad * 2, side + pad * 2, r); g.fillStyle = color; g.fill(); };
      slab(9, 20, 5, "#232057");
      slab(9, 20, 0, TINT);
      slab(2, 12, 0, "#17143d");
      roundRect(g, 0, trayY, W, H - trayY, 24);
      g.fillStyle = isDark() ? "rgba(70,70,90,.6)" : "rgba(255,255,255,.65)";
      g.fill();
      const t = target();
      const p = drag && e.tray[drag.index];
      const ghost = new Set(t ? p.cells.map(([r, c]) => (t[0] + r) * SIZE + t[1] + c) : []);
      const lit = t ? wouldClear(e, p, t[0], t[1]) : { rows: [], cols: [] };
      for (let r = 0; r < SIZE; r++) for (let c = 0; c < SIZE; c++) {
        const x = boardX + c * cell + 1, y = boardY + r * cell + 1, k = r * SIZE + c;
        const isLit = lit.rows.includes(r) || lit.cols.includes(c);
        if (e.grid[r][c] != null) drawBlock(g, x, y, cell - 2, isLit && p ? blockColor(p.color) : blockColor(e.grid[r][c]));
        else if (ghost.has(k)) drawBlock(g, x, y, cell - 2, blockColor(p.color), isLit ? 0.85 : 0.4);
        else { roundRect(g, x, y, cell - 2, cell - 2, cell * 0.18); g.fillStyle = "rgba(255,255,255,.07)"; g.fill(); }
      }
      if (burst) {
        const k = Math.min(1, (performance.now() - burst.t) / 400);
        for (const [idx, col] of burst.cells) {
          const s = (cell - 2) * (1 + 0.5 * k), x = boardX + (idx % SIZE) * cell + 1 - (s - cell + 2) / 2, y = boardY + Math.floor(idx / SIZE) * cell + 1 - (s - cell + 2) / 2;
          drawBlock(g, x, y, s, blockColor(col ?? 0), 1 - k);
        }
        const tk = (performance.now() - burst.t) / 900;
        const mid = boardX + side / 2;
        if (burst.lines >= 2) popupText(g, `${burst.lines} Lines!`, mid, boardY + side / 2 - cell, cell * 0.8, tk);
        popupText(g, `+${burst.points}${burst.streak >= 2 ? `  ×${burst.streak}` : ""}`, mid, boardY + side / 2, cell * 0.85, tk);
        if (tk >= 1) burst = null;
      }
      // Tray
      const small = cell * 0.55;
      e.tray.forEach((tp, i) => {
        if (!tp || drag?.index === i) return;
        const cx = traySlot * (i + 0.5), cy = (trayY + H) / 2;
        const dim = !fitsAnywhere(e, tp);
        for (const [r, c] of tp.cells) drawBlock(g, cx - (tp.width * small) / 2 + c * small, cy - (tp.height * small) / 2 + r * small, small - 1, blockColor(tp.color), dim ? 0.35 : 1);
      });
      if (p) {
        const [ox, oy] = pieceOrigin(p, drag.x, drag.y);
        g.save();
        g.shadowColor = "rgba(0,0,0,.25)"; g.shadowBlur = 8; g.shadowOffsetY = 6;
        for (const [r, c] of p.cells) drawBlock(g, ox + c * cell + 1, oy + r * cell + 1, cell - 2, blockColor(p.color));
        g.restore();
      }
    }

    function hud() {
      const e = game.engine;
      header.set(e.score, game.shownBest());
      streakEl.textContent = e.streak ? `🔥 Streak ×${e.streak}` : "No Streak";
      streakEl.classList.toggle("on", e.streak > 0);
      streakEl.style.transform = `scale(${1 + 0.04 * Math.min(e.streak, 6)})`;
      cv.canvas.classList.toggle("over", game.isOver());
    }

    function drop() {
      if (!drag) return;
      const e = game.engine, t = target(), i = drag.index;
      drag = null;
      const res = t && G.place(e, i, t[0], t[1]);
      if (!res) return;
      haptic(res.lines ? 30 : 8);
      if (res.lines) {
        burst = { t: performance.now(), cells: [...res.cleared], points: res.points, lines: res.lines, streak: e.streak };
        sound.pop(e.streak + res.lines - 1);
      } else sound.play("bump");
      game.commit();
      hud();
    }

    function draw() {
      const W = Math.min(window.innerWidth - 32, 528);
      cell = Math.min((W - 18) / SIZE, (window.innerHeight - 250) / (SIZE + 3));
      boardX = (W - cell * SIZE) / 2;
      boardY = 9;
      trayY = boardY + cell * SIZE + 30;
      traySlot = W / TRAY;
      cv = makeCanvas(W, trayY + cell * 3);
      cv.canvas.style.touchAction = "none";
      header = runHeader();
      streakEl = h("div.streak");
      const pt = (ev) => { const r = cv.canvas.getBoundingClientRect(); return [ev.clientX - r.left, ev.clientY - r.top]; };
      cv.canvas.addEventListener("pointerdown", (ev) => {
        const [x, y] = pt(ev), i = Math.min(TRAY - 1, Math.floor(x / traySlot));
        if (game.isOver() || game.paused || y < trayY - 10 || !game.engine.tray[i]) return;
        drag = { index: i, x, y };
        try { cv.canvas.setPointerCapture(ev.pointerId); } catch {}
        haptic(5);
        sound.play("tap");
      });
      cv.canvas.addEventListener("pointermove", (ev) => { if (drag) [drag.x, drag.y] = pt(ev); });
      cv.canvas.addEventListener("pointerup", drop);
      cv.canvas.addEventListener("pointercancel", () => { drag = null; });
      const el = h("div", { style: { display: "flex", flexDirection: "column", gap: "14px", alignItems: "center" } }, header.el, streakEl, cv.canvas);
      hud();
      return el;
    }
  },
};
