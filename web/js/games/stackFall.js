// Stack Fall view: drag sideways to move, tap to turn, drag down to drop
// faster, flick down to drop at once. Arrow keys / space / C work too.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap, plural } from "../core/store.js";
import { drawBlock, blockColor } from "./blocks.js";
import * as S from "./stackFallEngine.js";

const ID = "stackFall";
const RULES = "Pieces fall into the well. Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once. Hold keeps one piece for later. Fill a row to clear it; every 10 rows the pieces fall faster. The game ends when a new piece has no room.";
const TINT = "#30b0c7";
const kc = (k) => blockColor(S.KIND_COLOR[k]);

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
    let cv, holdCv, nextCv, scoreEl, levelEl, linesEl, bestEl, cell = 20, flash = null, swipe = null;
    const persist = () => { if (!engine) return; if (engine.isOver) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onHide(() => { if (engine && !engine.isOver && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); document.removeEventListener("keydown", onKey); });

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && `${cap(pending.difficulty)} · Score ${pending.score} · Level ${S.level(pending)}`,
        startNeedsConfirmation: !!pending && S.hasStarted(pending),
        onResume: () => start(pending),
        onStart: (d) => start(S.create(d, (Math.random() * 2 ** 32) >>> 0)),
      });
    }
    function start(e) { pending = null; paused = false; isNewBest = false; ended = false; flash = null; previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    function play(fn) {
      if (!engine || engine.isOver || paused) return;
      const clr = fn(engine);
      if (clr?.rows?.length) {
        flash = { rows: clr.rows, points: clr.points, t: performance.now() };
        haptic(clr.rows.length === 4 ? [40, 30, 40, 30, 40] : 25);
      }
      if (engine.isOver) { isNewBest = bests.record(engine.score, ID, engine.difficulty); persist(); }
      hud();
    }
    function onKey(e) {
      if (!engine || paused) return;
      const k = e.key;
      if (k === "ArrowLeft") play((x) => S.move(x, -1));
      else if (k === "ArrowRight") play((x) => S.move(x, 1));
      else if (k === "ArrowUp" || k === "x") play((x) => S.rotate(x));
      else if (k === "ArrowDown") play((x) => S.softDrop(x));
      else if (k === " ") play((x) => S.hardDrop(x));
      else if (k === "c" || k === "Shift") play((x) => S.hold(x));
      else return;
      e.preventDefault();
    }
    document.addEventListener("keydown", onKey);

    function hud() {
      scoreEl.textContent = engine.score;
      levelEl.textContent = S.level(engine);
      linesEl.textContent = engine.lines;
      bestEl.textContent = Math.max(previousBest, engine.score);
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

    function draw() {
      const g = cv.ctx, e = engine;
      g.clearRect(0, 0, cv.width, cv.height);
      roundRect(g, 0, 0, cv.width, cv.height, 8);
      g.fillStyle = "rgba(120,120,128,.12)";
      g.fill();
      g.fillStyle = "rgba(120,120,128,.25)";
      for (let r = 0; r < S.ROWS; r++) for (let c = 0; c < S.COLS; c++) {
        if (e.grid[r][c] == null) g.fillRect(c * cell + cell * 0.45, r * cell + cell * 0.45, cell * 0.1, cell * 0.1);
        else drawBlock(g, c * cell + 0.5, r * cell + 0.5, cell - 1, kc(e.grid[r][c]));
      }
      if (!e.isOver) {
        const col = kc(e.active.kind);
        for (const [r, c] of S.pieceCells(S.ghost(e))) {
          if (r < 0) continue;
          roundRect(g, c * cell + 1.5, r * cell + 1.5, cell - 3, cell - 3, cell * 0.18);
          g.globalAlpha = 0.18; g.fillStyle = col; g.fill();
          g.globalAlpha = 0.7; g.strokeStyle = col; g.lineWidth = 1.5; g.stroke();
          g.globalAlpha = 1;
        }
        for (const [r, c] of S.pieceCells(e.active)) if (r >= 0) drawBlock(g, c * cell + 0.5, r * cell + 0.5, cell - 1, col);
      }
      if (flash) {
        const k = (performance.now() - flash.t) / (flash.rows.length === 4 ? 620 : 900);
        if (k >= 1) flash = null;
        else {
          g.save();
          for (const r of flash.rows) {
            g.globalAlpha = Math.max(0, 0.9 * (1 - Math.min(1, k * 2.5)));
            g.fillStyle = "#fff";
            g.fillRect(0, r * cell, cv.width, cell);
          }
          g.globalAlpha = Math.max(0, 1 - k);
          g.fillStyle = TINT;
          g.font = `900 ${cell * 1.3}px ui-rounded, system-ui`;
          g.textAlign = "center";
          g.fillText(`+${flash.points}`, cv.width / 2, cv.height / 2 - k * 30);
          g.restore();
        }
      }
      drawMini(holdCv, [e.hold], !e.canHold);
      drawMini(nextCv, S.nextKinds(e));
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !e.isOver && !paused && { label: "❚❚", onClick: () => { paused = true; render(); } },
        { label: "New Game", onClick: async () => {
          if (S.hasStarted(engine) && !engine.isOver && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const avH = window.innerHeight - 170, avW = Math.min(window.innerWidth - 32, 528) - 90;
      cell = Math.floor(Math.min(avH / S.ROWS, avW / S.COLS));
      cv = makeCanvas(cell * S.COLS, cell * S.ROWS);
      cv.canvas.style.touchAction = "none";
      holdCv = makeCanvas(64, 44);
      nextCv = makeCanvas(64, 132);
      const stat = (label, el) => h("div", { style: { textAlign: "center" } }, h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label), el);
      scoreEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 800 } });
      levelEl = h("div.mono", { style: { fontWeight: 700 } });
      linesEl = h("div.mono", { style: { fontWeight: 700 } });
      bestEl = h("div.mono", { style: { fontWeight: 700 } });
      const box = (label, c, onClick) => h("div", {
        style: { background: "rgba(120,120,128,.12)", borderRadius: "10px", padding: "6px", display: "flex", flexDirection: "column", alignItems: "center", gap: "4px", cursor: onClick ? "pointer" : "default", border: onClick ? `2px solid ${TINT}` : "none" },
        on: onClick ? { click: onClick } : undefined,
      }, h("div", { style: { fontSize: "11px", fontWeight: 700, color: "var(--text2)" } }, label), c.canvas);
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "10px" } },
        h("div.hud", stat("Score", scoreEl), stat("Level", levelEl), stat("Rows", linesEl), stat(`Best · ${cap(e.difficulty)}`, bestEl)),
        h("div", { style: { display: "flex", gap: "10px", justifyContent: "center", alignItems: "flex-start" } },
          cv.canvas,
          // As on iOS: Hold and Next share one column beside the well.
          h("div", { style: { display: "flex", flexDirection: "column", gap: "10px" } },
            box("Hold", holdCv, () => play((x) => S.hold(x))), box("Next", nextCv)))));
      hud();

      cv.canvas.addEventListener("pointerdown", (ev) => {
        swipe = { x: ev.clientX, y: ev.clientY, axis: null, cols: 0, rows: 0, t: performance.now(), lastY: ev.clientY, lastT: performance.now(), vy: 0 };
        cv.canvas.setPointerCapture(ev.pointerId);
      });
      cv.canvas.addEventListener("pointermove", (ev) => {
        if (!swipe) return;
        const dx = ev.clientX - swipe.x, dy = ev.clientY - swipe.y;
        const now = performance.now();
        swipe.vy = ((ev.clientY - swipe.lastY) / Math.max(1, now - swipe.lastT)) * 1000;
        swipe.lastY = ev.clientY; swipe.lastT = now;
        if (!swipe.axis) {
          if (Math.abs(dx) > 12 && Math.abs(dx) > Math.abs(dy)) swipe.axis = "side";
          else if (dy > 12 && dy > Math.abs(dx)) swipe.axis = "down";
        }
        if (swipe.axis === "side") {
          const target = Math.trunc(dx / (cell * 0.9));
          play((x) => { while (swipe.cols < target) { S.move(x, 1); swipe.cols++; } while (swipe.cols > target) { S.move(x, -1); swipe.cols--; } });
        } else if (swipe.axis === "down") {
          const target = Math.trunc(dy / cell);
          play((x) => { while (swipe.rows < target) { S.softDrop(x); swipe.rows++; } });
        }
      });
      cv.canvas.addEventListener("pointerup", (ev) => {
        const s = swipe;
        swipe = null;
        if (!s) return;
        if (!s.axis && Math.hypot(ev.clientX - s.x, ev.clientY - s.y) < 12) play((x) => S.rotate(x));
        else if (s.axis === "down" && s.vy > 900) play((x) => S.hardDrop(x));
      });

      if (paused && !e.isOver) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, `${cap(e.difficulty)} · Score ${e.score} · Level ${S.level(e)}`),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let sinceSave = 0;
      stop = loop((dt) => {
        if (!paused && !engine.isOver) {
          play((x) => S.tick(x, Math.min(dt, 0.1)));
          sinceSave += dt;
          if (sinceSave > 3) { sinceSave = 0; persist(); }
        }
        draw();
        if (engine.isOver && !ended) {
          ended = true;
          scoreCard(root, { title: "Game Over", score: engine.score, best: Math.max(previousBest, engine.score), isNewBest, tint: TINT,
            detail: `Level ${S.level(engine)} · ${plural(engine.lines, "row")}`, onAgain: () => start(S.create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) });
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
