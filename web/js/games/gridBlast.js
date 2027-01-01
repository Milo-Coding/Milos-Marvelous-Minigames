// Grid Blast: drag pieces from the Tray onto an 8x8 grid; full rows and
// columns clear. Pieces never turn. Ends when nothing in the Tray fits.
import { pauseAction } from "../core/menus.js";
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, cap, plural } from "../core/store.js";
import { makeRng, rnext, rint } from "../core/rng.js";
import { drawBlock, blockColor } from "./blocks.js";

const ID = "gridBlast", SIZE = 8, TRAY = 3;
const RULES = "Drag a piece from the tray onto the grid. Fill a whole row or column to clear it. Clear with placement after placement to build a Streak that multiplies your points. Once all three pieces are placed you get three more; the game ends when none of them fit.";

function piece(cells, color) {
  const minR = Math.min(...cells.map((c) => c[0])), minC = Math.min(...cells.map((c) => c[1]));
  const cs = cells.map(([r, c]) => [r - minR, c - minC]).sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  return { cells: cs, color, width: Math.max(...cs.map((c) => c[1])) + 1, height: Math.max(...cs.map((c) => c[0])) + 1 };
}
const fromRows = (rows, color) => piece(rows.flatMap((line, r) => [...line].map((ch, c) => (ch === "X" ? [r, c] : null)).filter(Boolean)), color);
const turned = (p) => piece(p.cells.map(([r, c]) => [c, p.height - 1 - r]), p.color);
const same = (a, b) => JSON.stringify(a.cells) === JSON.stringify(b.cells);
function family(name, rows, color, turns = true) {
  const all = [fromRows(rows, color)];
  if (turns) for (let i = 0; i < 3; i++) { const n = turned(all.at(-1)); if (!all.some((x) => same(x, n))) all.push(n); }
  return { name, turns: all, cellCount: all[0].cells.length };
}
const FAMILIES = [
  family("dot", ["X"], 0), family("line2", ["XX"], 1), family("line3", ["XXX"], 2), family("line4", ["XXXX"], 3),
  family("line5", ["XXXXX"], 4), family("square2", ["XX", "XX"], 5, false), family("square3", ["XXX", "XXX", "XXX"], 6, false),
  family("smallL", ["X.", "XX"], 7), family("L", ["X.", "X.", "XX"], 8), family("J", [".X", ".X", "XX"], 9),
  family("bigL", ["X..", "X..", "XXX"], 10), family("T", ["XXX", ".X."], 11), family("S", [".XX", "XX."], 1), family("Z", ["XX.", ".XX"], 3),
];
function weight(f, d) {
  const big = ["line5", "square3", "bigL"].includes(f.name);
  if (d === "easy") return big ? 0.3 : ["S", "Z"].includes(f.name) ? 0.5 : f.cellCount <= 3 ? 3 : 1.2;
  if (d === "medium") return f.cellCount === 1 ? 0.6 : 1;
  return big ? 2.2 : f.cellCount <= 2 ? 0.5 : 1;
}

function fits(e, p, r0, c0) {
  return p.cells.every(([r, c]) => r0 + r >= 0 && r0 + r < SIZE && c0 + c >= 0 && c0 + c < SIZE && e.grid[r0 + r][c0 + c] == null);
}
function fitsAnywhere(e, p) {
  for (let r = 0; r <= SIZE - p.height; r++) for (let c = 0; c <= SIZE - p.width; c++) if (fits(e, p, r, c)) return true;
  return false;
}
const hasMove = (e) => e.tray.some((p) => p && fitsAnywhere(e, p));
function wouldClear(e, p, r0, c0) {
  if (!fits(e, p, r0, c0)) return { rows: [], cols: [] };
  const f = e.grid.map((row) => row.map((x) => x != null));
  for (const [r, c] of p.cells) f[r0 + r][c0 + c] = true;
  return { rows: [...Array(SIZE).keys()].filter((r) => f[r].every(Boolean)), cols: [...Array(SIZE).keys()].filter((c) => f.every((row) => row[c])) };
}
function randomPiece(e) {
  const ws = FAMILIES.map((f) => weight(f, e.difficulty));
  let pick = rnext(e.rng) * ws.reduce((a, b) => a + b, 0);
  let fam = FAMILIES[0];
  for (let i = 0; i < FAMILIES.length; i++) { if (pick < ws[i]) { fam = FAMILIES[i]; break; } pick -= ws[i]; }
  return fam.turns[rint(e.rng, fam.turns.length)];
}
function dealTray(e) {
  for (let i = 0; i < 50; i++) {
    e.tray = [...Array(TRAY)].map(() => randomPiece(e));
    if (e.difficulty !== "easy" || hasMove(e)) return;
  }
  e.tray[0] = FAMILIES[0].turns[0];
}
function create(difficulty, seed) {
  const e = { difficulty, rng: makeRng(seed), grid: [...Array(SIZE)].map(() => Array(SIZE).fill(null)), tray: [], score: 0, streak: 0, placements: 0, linesCleared: 0 };
  dealTray(e);
  return e;
}
function place(e, i, r0, c0) {
  const p = e.tray[i];
  if (!p || !fits(e, p, r0, c0)) return null;
  const { rows, cols } = wouldClear(e, p, r0, c0);
  for (const [r, c] of p.cells) e.grid[r0 + r][c0 + c] = p.color;
  e.tray[i] = null;
  e.placements++;
  const cleared = new Map();
  for (const r of rows) for (let c = 0; c < SIZE; c++) cleared.set(r * SIZE + c, e.grid[r][c]);
  for (const c of cols) for (let r = 0; r < SIZE; r++) cleared.set(r * SIZE + c, e.grid[r][c]);
  for (const k of cleared.keys()) e.grid[Math.floor(k / SIZE)][k % SIZE] = null;
  const lines = rows.length + cols.length;
  let points = p.cells.length;
  if (lines) { e.streak++; points += 10 * lines * lines * e.streak; e.linesCleared += lines; } else e.streak = 0;
  e.score += points;
  if (e.tray.every((x) => x == null)) dealTray(e);
  return { cleared, points, lines };
}

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), drag = null, burst = null, previousBest = 0, isNewBest = false, stop = null;
    let cv, scoreEl, streakEl, bestEl, boardX, boardY, cell, trayY, traySlot, ended = false;
    const persist = () => { if (!engine) return; if (!hasMove(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onCleanup(() => { stop?.(); persist(); });

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && `${cap(pending.difficulty)} · ${pending.score} points`,
        startNeedsConfirmation: !!pending && pending.placements > 0,
        onResume: () => { start(pending); },
        onStart: (d) => { start(create(d, (Math.random() * 2 ** 32) >>> 0)); persist(); },
      });
    }
    function start(e) { pending = null; drag = null; burst = null; isNewBest = false; ended = false; previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    const lift = () => cell * 1.2;
    function pieceOrigin(p, fx, fy) { return [fx - (p.width * cell) / 2, fy - lift() - p.height * cell]; }
    function target() {
      if (!drag) return null;
      const p = engine.tray[drag.index];
      const [ox, oy] = pieceOrigin(p, drag.x, drag.y);
      const r = Math.round((oy - boardY) / cell), c = Math.round((ox - boardX) / cell);
      return fits(engine, p, r, c) ? [r, c] : null;
    }

    function draw() {
      const g = cv.ctx, W = cv.width, H = cv.height, e = engine;
      g.clearRect(0, 0, W, H);
      roundRect(g, boardX - 4, boardY - 4, cell * SIZE + 8, cell * SIZE + 8, 14);
      g.fillStyle = "rgba(120,120,128,.18)";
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
        else { roundRect(g, x, y, cell - 2, cell - 2, cell * 0.18); g.fillStyle = "rgba(120,120,128,.14)"; g.fill(); }
      }
      if (burst) {
        const k = Math.min(1, (performance.now() - burst.t) / 400);
        for (const [idx, col] of burst.cells) {
          const s = (cell - 2) * (1 + 0.5 * k), x = boardX + (idx % SIZE) * cell + 1 - (s - cell + 2) / 2, y = boardY + Math.floor(idx / SIZE) * cell + 1 - (s - cell + 2) / 2;
          drawBlock(g, x, y, s, blockColor(col ?? 0), 1 - k);
        }
        const tk = (performance.now() - burst.t) / 900;
        g.save();
        g.globalAlpha = Math.max(0, 1 - tk);
        g.fillStyle = "#ff9500";
        g.font = `900 ${cell * 0.8}px ui-rounded, system-ui`;
        g.textAlign = "center";
        g.fillText(`+${burst.points}${burst.streak >= 2 ? `  ×${burst.streak}` : ""}`, boardX + (cell * SIZE) / 2, boardY + (cell * SIZE) / 2 - tk * 30);
        g.restore();
        if (tk >= 1) burst = null;
      }
      // Tray
      const small = cell * 0.55;
      e.tray.forEach((tp, i) => {
        if (!tp || drag?.index === i) return;
        const cx = traySlot * (i + 0.5), cy = trayY + traySlot * 0.5;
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
      scoreEl.textContent = engine.score;
      bestEl.textContent = Math.max(previousBest, engine.score);
      streakEl.textContent = `Streak ×${engine.streak}`;
      streakEl.style.visibility = engine.streak >= 2 ? "visible" : "hidden";
    }

    function playing() {
      const e = engine;
      ctx.setActions([hasMove(e) && pauseAction({
        tint: "var(--accent)", canPause: () => !!engine && hasMove(engine), summary: () => `${cap(e.difficulty)} · Score ${engine.score}`, rules: RULES, onRestart: () => { start(create(e.difficulty, (Math.random() * 2 ** 32) >>> 0)); }, restartLosesRun: true,
      }), { label: "New Game", onClick: async () => {
        if (e.placements > 0 && hasMove(e) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
        saves.delete(ID); engine = null; render();
      } }].filter(Boolean));
      const W = Math.min(window.innerWidth - 32, 528);
      cell = Math.min(W / SIZE, (window.innerHeight - 300) / (SIZE + 4));
      boardX = (W - cell * SIZE) / 2; boardY = 6;
      trayY = boardY + cell * SIZE + 20; traySlot = W / TRAY;
      cv = makeCanvas(W, trayY + cell * 3.2);
      scoreEl = h("div.mono", { style: { fontSize: "34px", fontWeight: 800 } });
      bestEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 700 } });
      streakEl = h("div", { style: { color: "var(--orange)", background: "rgba(255,149,0,.15)", fontWeight: 600, padding: "4px 10px", borderRadius: "99px" } });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "12px" } },
        h("div.hud", { style: { alignItems: "flex-end" } },
          h("div", h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Score"), scoreEl), streakEl,
          h("div", { style: { textAlign: "right" } }, h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, `Best · ${cap(e.difficulty)}`), bestEl)),
        h("div.center", cv.canvas)));
      const pt = (ev) => { const r = cv.canvas.getBoundingClientRect(); return [ev.clientX - r.left, ev.clientY - r.top]; };
      cv.canvas.addEventListener("pointerdown", (ev) => {
        if (!hasMove(engine)) return;
        const [x, y] = pt(ev);
        if (y < trayY - 10) return;
        const i = Math.min(TRAY - 1, Math.floor(x / traySlot));
        if (!engine.tray[i]) return;
        drag = { index: i, x, y };
        cv.canvas.setPointerCapture(ev.pointerId);
        haptic(5);
      });
      cv.canvas.addEventListener("pointermove", (ev) => { if (drag) { [drag.x, drag.y] = pt(ev); } });
      const end = () => {
        if (!drag) return;
        const t = target();
        const i = drag.index;
        drag = null;
        if (!t) return;
        const res = place(engine, i, t[0], t[1]);
        if (!res) return;
        haptic(res.lines ? 30 : 8);
        if (res.lines) burst = { t: performance.now(), cells: [...res.cleared], points: res.points, streak: engine.streak };
        if (!hasMove(engine)) isNewBest = bests.record(engine.score, ID, engine.difficulty);
        persist();
        hud();
      };
      cv.canvas.addEventListener("pointerup", end);
      cv.canvas.addEventListener("pointercancel", () => { drag = null; });
      hud();
      stop?.();
      stop = loop(() => {
        draw();
        if (!hasMove(engine) && !burst && !ended) {
          ended = true;
          scoreCard(root, { title: "No Room Left", score: engine.score, best: Math.max(previousBest, engine.score), isNewBest, detail: `${cap(engine.difficulty)} · ${plural(engine.linesCleared, "line")}`,
            tint: "var(--indigo)", onAgain: () => start(create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) });
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
