// Stack Fall view: the Well on a canvas, with Hold and Next beside it.
import { h, makeCanvas, roundRect, haptic, reducedMotion } from "../core/ui.js";
import { prefs, plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { runGame, runHeader, speedPicker } from "../core/rungame.js";
import { popupText, wellKeys, wellTouch } from "../core/well.js";
import { blockColor, drawBlock, toyRoom } from "./blocks.js";
import * as S from "./stackFallEngine.js";

const TINT = "#0d94a8", SPEED = "stackFall.speed";
const CLEARS = [null, null, "Double!", "Triple!", "Four at Once!"];
const RULES = `Pieces fall into the well. Fill a whole row and it clears.

• Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once.
• Hold keeps one piece for later.
• Every 10 rows the pieces fall a level faster, and every clear pays more.
• Clearing several rows at once pays far more than one by one.
• The game ends when a new piece has no room.

You can start at a higher speed. It all counts toward the same Best.`;
const kc = (k) => blockColor(S.KIND_COLOR[k]);

export default {
  mount(ctx) {
    let cv, holdCv, nextCv, header, board, cell = 20, flash = null;
    const game = runGame(ctx, {
      id: "stackFall", tint: TINT, rules: RULES, E: S, draw, scene: () => toyRoom(TINT),
      newRun: () => S.create(prefs.get(SPEED, 1)), options: () => speedPicker(SPEED, TINT), canLoad: (e) => e.startLevel > 0,
      summary: (e) => `Score ${e.score.toLocaleString()} · Level ${S.level(e)}`,
      result: (e) => ({ title: "Stacked Up!", detail: `Level ${S.level(e)} · ${plural(e.lines, "row")}` }),
      isSettled: () => !flash, onLeave: () => { flash = null; },
      onTick: (dt) => play((e) => S.tick(e, dt)), onFrame: drawBoard,
    });
    const drop = () => { sound.play("whoosh"); play((e) => S.hardDrop(e)); };
    const hold = () => { sound.play("tap"); play((e) => { S.hold(e); }); };
    wellKeys(ctx, { S, play, drop, hold, isOn: () => !game.paused && !game.isOver() });

    function play(fn) {
      const e = game.engine;
      if (game.isOver() || game.paused) return;
      const locked = e.locked, level = S.level(e), clr = fn(e);
      if (clr?.rows?.length) {
        const n = clr.rows.length;
        flash = { rows: clr.rows, points: clr.points, t: performance.now() };
        haptic(n === 4 ? [40, 30, 40, 30, 40] : 25);
        sound.pop(n + 1);
        if (S.level(e) > level) sound.play("star");
        if (n === 4 && !reducedMotion()) board.animate([0, 7, 0, 7, 0, 7, 0].map((y) => ({ transform: `translateY(${y}px)` })), { duration: 300 });
      } else if (e.locked > locked) sound.play("tap");
      if (e.locked > locked || e.isOver) game.commit();
      hud();
    }

    function hud() {
      const e = game.engine;
      header.set(e.score, game.shownBest(), [S.level(e), e.lines]);
      board.classList.toggle("over", e.isOver);
    }

    function drawMini(c, kinds, dim = false) {
      const g = c.ctx;
      g.clearRect(0, 0, c.width, c.height);
      const s = Math.min(c.width / 4.5, 14);
      kinds.forEach((k, i) => {
        if (k == null) return;
        const cells = S.kindCells(k, 0);
        const minR = Math.min(...cells.map((x) => x[0])), maxR = Math.max(...cells.map((x) => x[0]));
        const minC = Math.min(...cells.map((x) => x[1])), maxC = Math.max(...cells.map((x) => x[1]));
        const w = (maxC - minC + 1) * s, hh = (maxR - minR + 1) * s;
        const ox = (c.width - w) / 2, oy = i * s * 3 + (s * 3 - hh) / 2;
        for (const [r, cc] of cells) drawBlock(g, ox + (cc - minC) * s, oy + (r - minR) * s, s - 1, kc(k), dim ? 0.35 : 1);
      });
    }

    function drawBoard() {
      const g = cv.ctx, e = game.engine;
      g.clearRect(0, 0, cv.width, cv.height);
      g.fillStyle = "rgba(255,255,255,.2)";
      for (let r = 0; r < S.ROWS; r++) for (let c = 0; c < S.COLS; c++) {
        if (e.grid[r][c] == null) g.fillRect(c * cell + cell * 0.45, r * cell + cell * 0.45, cell * 0.1, cell * 0.1);
      }
      for (let r = 0; r < S.ROWS; r++) for (let c = 0; c < S.COLS; c++) if (e.grid[r][c] != null) drawBlock(g, c * cell, r * cell, cell, kc(e.grid[r][c]));
      if (!e.isOver) {
        const col = kc(e.active.kind);
        for (const [r, c] of S.pieceCells(S.ghost(e))) {
          if (r < 0) continue;
          roundRect(g, c * cell + 1.5, r * cell + 1.5, cell - 3, cell - 3, cell * 0.18);
          g.globalAlpha = 0.18; g.fillStyle = col; g.fill();
          g.globalAlpha = 0.7; g.strokeStyle = col; g.lineWidth = 1.5; g.stroke();
          g.globalAlpha = 1;
        }
        for (const [r, c] of S.pieceCells(e.active)) if (r >= 0) drawBlock(g, c * cell, r * cell, cell, col);
      }
      if (flash) {
        const k = (performance.now() - flash.t) / 900, name = CLEARS[flash.rows.length];
        if (k >= 1) flash = null;
        else {
          g.fillStyle = `rgba(255,255,255,${Math.max(0, 0.9 * (1 - k * 2.5))})`;
          for (const r of flash.rows) g.fillRect(0, r * cell, cv.width, cell);
          if (name) popupText(g, name, cv.width / 2, cv.height / 2 - cell * 1.6, cell * 1.2, k);
          popupText(g, `+${flash.points}`, cv.width / 2, cv.height / 2, cell * 1.4, k);
        }
      }
      drawMini(holdCv, [e.hold], !e.canHold);
      drawMini(nextCv, S.nextKinds(e));
      holdCv.canvas.parentElement.classList.toggle("used", !e.canHold);
    }

    function draw() {
      cell = Math.floor(Math.min((window.innerHeight - 160) / S.ROWS, (Math.min(window.innerWidth, 560) - 138) / S.COLS));
      cv = makeCanvas(cell * S.COLS, cell * S.ROWS);
      holdCv = makeCanvas(60, 44);
      nextCv = makeCanvas(60, 132);
      header = runHeader(["Level", "Rows"]);
      wellTouch(cv.canvas, { S, cell, play, drop });
      board = h("div", { style: { padding: "8px", borderRadius: "16px", background: `linear-gradient(#121a33, #121a33) padding-box, linear-gradient(color-mix(in srgb, ${TINT}, white 30%), ${TINT}) border-box`, border: "6px solid transparent", boxShadow: `0 5px 0 color-mix(in srgb, ${TINT}, black 35%)` } }, cv.canvas);
      const el = h("div.wellgame", header.el, h("div.wellrow", board, h("div.wellside",
        h("button.wellbox", { "aria-label": "Hold", style: { border: `3px solid ${TINT}` }, on: { click: hold } }, h("b", "Hold"), holdCv.canvas), h("div.wellbox", h("b", "Next"), nextCv.canvas))));
      hud();
      return el;
    }
  },
};
