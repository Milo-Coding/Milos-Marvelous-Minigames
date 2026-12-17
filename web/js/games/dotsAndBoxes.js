// Dots and Boxes: take turns drawing a line; closing a box claims it and
// moves again. Lines: horizontals first (row-major), then verticals.
import { h, clear, segmented, haptic } from "../core/ui.js";
import { twoPlayerGame } from "../core/twoplayer.js";
import { prefs } from "../core/store.js";
import { rpick, rnext } from "../core/rng.js";

const MAX_ROWS = 10, MAX_COLS = 8, STANDARD = 4, MIN = 2;

const hCount = (s) => (s.rows + 1) * s.cols;
const hLine = (s, r, c) => r * s.cols + c;
const vLine = (s, r, c) => hCount(s) + r * (s.cols + 1) + c;
function position(s, line) {
  if (line < hCount(s)) return { horizontal: true, row: Math.floor(line / s.cols), col: line % s.cols };
  const v = line - hCount(s);
  return { horizontal: false, row: Math.floor(v / (s.cols + 1)), col: v % (s.cols + 1) };
}
function linesOfBox(s, box) {
  const r = Math.floor(box / s.cols), c = box % s.cols;
  return [hLine(s, r, c), hLine(s, r + 1, c), vLine(s, r, c), vLine(s, r, c + 1)];
}
function boxesTouching(s, line) {
  const p = position(s, line);
  if (p.horizontal) return [p.row - 1, p.row].filter((r) => r >= 0 && r < s.rows).map((r) => r * s.cols + p.col);
  return [p.col - 1, p.col].filter((c) => c >= 0 && c < s.cols).map((c) => p.row * s.cols + c);
}
const sidesDrawn = (s, box) => linesOfBox(s, box).filter((l) => s.drawnBy[l] != null).length;
const isFinished = (s) => !s.owners.includes(null);
const score = (s, p) => s.owners.filter((o) => o === p).length;
function winner(s) {
  if (!isFinished(s)) return null;
  const a = score(s, 0), b = score(s, 1);
  return a === b ? null : a > b ? 0 : 1;
}

function create(rows, cols) {
  const s = { rows, cols, currentPlayer: 0, lastMove: null };
  s.drawnBy = Array((rows + 1) * cols + rows * (cols + 1)).fill(null);
  s.owners = Array(rows * cols).fill(null);
  return s;
}

function apply(s, line) {
  if (isFinished(s) || line < 0 || line >= s.drawnBy.length || s.drawnBy[line] != null) return null;
  const n = { ...s, drawnBy: s.drawnBy.slice(), owners: s.owners.slice(), lastMove: line };
  n.drawnBy[line] = s.currentPlayer;
  let completed = 0;
  for (const box of boxesTouching(n, line)) if (sidesDrawn(n, box) === 4) { n.owners[box] = s.currentPlayer; completed++; }
  if (!completed) n.currentPlayer = 1 - s.currentPlayer;
  return n;
}

// ---- Computer opponent ----
// Easy: takes a box about half the time. Medium: takes boxes, avoids giving
// them, and gives the fewest when it must. Hard: searches the endgame exactly.
const SEARCH_THRESHOLD = 18, SEARCH_BUDGET = 300000;

class Board {
  constructor(e) {
    this.lineCount = e.drawnBy.length;
    this.linesOfBox = e.owners.map((_, b) => linesOfBox(e, b));
    this.boxesOfLine = e.drawnBy.map((_, l) => boxesTouching(e, l));
    this.drawn = e.drawnBy.map((d) => d != null);
    this.sides = e.owners.map((_, b) => sidesDrawn(e, b));
  }
  copy() {
    const b = Object.create(Board.prototype);
    Object.assign(b, this, { drawn: this.drawn.slice(), sides: this.sides.slice() });
    return b;
  }
  get openLines() { return this.drawn.map((d, i) => (d ? -1 : i)).filter((i) => i >= 0); }
  draw(l) { if (this.drawn[l]) return; this.drawn[l] = true; for (const b of this.boxesOfLine[l]) this.sides[b]++; }
  completes(l) { return this.boxesOfLine[l].filter((b) => this.sides[b] === 3).length; }
  givesBox(l) { return this.boxesOfLine[l].some((b) => this.sides[b] === 2); }
  boxesConceded(l) {
    const b = this.copy();
    b.draw(l);
    let taken = 0, box;
    while ((box = b.sides.indexOf(3)) >= 0) {
      const missing = b.linesOfBox[box].find((x) => !b.drawn[x]);
      taken += b.completes(missing);
      b.draw(missing);
    }
    return taken;
  }
}

/** Exact search over the last few open lines; values are boxes gained minus boxes lost. */
function exactSearch(board, budget) {
  const open = board.openLines;
  const n = open.length;
  const full = n === 0 ? 0 : (2 ** n) - 1;
  const bitOf = new Map(open.map((l, i) => [l, i]));
  const boxes = [...new Set(open.flatMap((l) => board.boxesOfLine[l]))].sort((a, b) => a - b);
  const slot = new Map(boxes.map((b, i) => [b, i]));
  const boxMasks = boxes.map((box) => board.linesOfBox[box].reduce((m, l) => (bitOf.has(l) ? m | (1 << bitOf.get(l)) : m), 0));
  const boxA = open.map((l) => (board.boxesOfLine[l].length ? slot.get(board.boxesOfLine[l][0]) : -1));
  const boxB = open.map((l) => (board.boxesOfLine[l].length > 1 ? slot.get(board.boxesOfLine[l][1]) : -1));
  const memo = new Map();
  let drawn = 0, nodes = 0, aborted = false;
  const gained = (line, after) => {
    let g = 0;
    if (boxA[line] >= 0 && (boxMasks[boxA[line]] & ~after) === 0) g++;
    if (boxB[line] >= 0 && (boxMasks[boxB[line]] & ~after) === 0) g++;
    return g;
  };
  const value = (line) => {
    const saved = drawn;
    drawn |= 1 << line;
    const g = gained(line, drawn);
    const rest = negamax();
    drawn = saved;
    return g > 0 ? g + rest : -rest;
  };
  const negamax = () => {
    if ((~drawn & full) === 0) return 0;
    const m = memo.get(drawn);
    if (m !== undefined) return m;
    if (++nodes > budget) { aborted = true; return 0; }
    let best = -Infinity;
    for (let line = 0; line < n; line++) {
      if (drawn & (1 << line)) continue;
      best = Math.max(best, value(line));
      if (aborted) return 0;
    }
    memo.set(drawn, best);
    return best;
  };
  let best = null;
  for (let line = 0; line < n; line++) {
    const v = value(line);
    if (aborted) return null;
    if (!best || v > best.v) best = { line, v };
  }
  return best ? open[best.line] : null;
}

function heuristic(board, open, captures, rng) {
  if (captures.length) return rpick(rng, captures);
  const safe = open.filter((l) => !board.givesBox(l));
  if (safe.length) return rpick(rng, safe);
  const costs = open.map((l) => [l, board.boxesConceded(l)]);
  const least = Math.min(...costs.map((c) => c[1]));
  return rpick(rng, costs.filter((c) => c[1] === least))[0];
}

function ai(e, level, rng) {
  const board = new Board(e);
  const open = board.openLines;
  const captures = open.filter((l) => board.completes(l) > 0);
  if (level === "easy") {
    if (captures.length && rnext(rng) < 0.5) return rpick(rng, captures);
    return rpick(rng, open);
  }
  if (level === "hard" && open.length <= SEARCH_THRESHOLD) {
    const best = exactSearch(board, SEARCH_BUDGET);
    if (best != null) return best;
  }
  return heuristic(board, open, captures, rng);
}

export const engine = {
  create: () => create(STANDARD, STANDARD),
  apply, currentPlayer: (s) => s.currentPlayer, isFinished, winner,
  hasStarted: (s) => s.drawnBy.some((d) => d != null), ai,
};

export default {
  mount(ctx) {
    let useCustom = prefs.get("dotsAndBoxes.useCustom", false);
    let rows = prefs.get("dotsAndBoxes.customRows", 6);
    let cols = prefs.get("dotsAndBoxes.customCols", 5);
    const size = () => useCustom ? [Math.min(Math.max(rows, MIN), MAX_ROWS), Math.min(Math.max(cols, MIN), MAX_COLS)] : [STANDARD, STANDARD];
    let session;
    const initial = (seat) => {
      if (!session) return "";
      const p = session.playerOfSeat(seat);
      return session.vsComputer ? (p === 0 ? "Y" : "C") : String(p + 1);
    };
    session = twoPlayerGame(ctx, {
      id: "dotsAndBoxes",
      title: "Dots and Boxes",
      rules: "Take turns drawing a line between two dots. Close a box to claim it and go again. Most boxes wins.",
      engine,
      drawTitle: "It's a Tie",
      abandonMessage: "The boxes drawn so far will be lost.",
      makeEngine: () => { const [r, c] = size(); return create(r, c); },
      progress: (s) => `${s.rows}×${s.cols} · ${score(s, 0)}–${score(s, 1)}`,
      marker: () => null,
      chipContent: (seat, s) => h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "2px" } },
        h("div", { style: { fontSize: "15px", fontWeight: 500 } }, session.nameOfSeat(seat)),
        h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } }, String(score(s, seat)))),
      endExtra: (s) => h("div.mono", { style: { fontSize: "22px", color: "var(--text2)" } },
        `${score(s, session.player1Seat)} – ${score(s, 1 - session.player1Seat)}`),
      setupExtra: () => {
        const body = h("div.body");
        const draw = () => {
          clear(body).append(h("div.row", segmented([{ value: false, label: `${STANDARD} × ${STANDARD}` }, { value: true, label: "Custom" }], useCustom,
            (v) => { useCustom = v; prefs.set("dotsAndBoxes.useCustom", v); draw(); })));
          if (useCustom) {
            const [r, c] = size();
            const stepper = (label, val, lo, hi, set) => h("div.row", h("span.grow", `${label}: ${val}`),
              h("button.btn.small", { disabled: val <= lo, on: { click: () => { set(val - 1); draw(); } } }, "−"),
              h("button.btn.small", { disabled: val >= hi, on: { click: () => { set(val + 1); draw(); } } }, "+"));
            body.append(
              stepper("Rows", r, MIN, MAX_ROWS, (v) => { rows = v; prefs.set("dotsAndBoxes.customRows", v); }),
              stepper("Columns", c, MIN, MAX_COLS, (v) => { cols = v; prefs.set("dotsAndBoxes.customCols", v); }),
              h("div.row", { style: { justifyContent: "center" } }, preview(r, c)));
          }
        };
        draw();
        return h("div.section", h("div.header", "Board"), body);
      },
      renderBoard(board, session, s) {
        const margin = 0.3;
        const maxW = Math.min(window.innerWidth, 560) - 32, maxH = window.innerHeight - 280;
        const u = Math.min(maxW / (s.cols + 2 * margin), maxH / (s.rows + 2 * margin));
        const m = u * margin;
        const W = s.cols * u + 2 * m, H = s.rows * u + 2 * m;
        const pt = (r, c) => [m + c * u, m + r * u];
        const wrap = h("div", { style: { position: "relative", width: W + "px", height: H + "px" } });
        let svg = "";
        s.owners.forEach((o, box) => {
          if (o == null) return;
          const r = Math.floor(box / s.cols), c = box % s.cols;
          const [x, y] = pt(r, c);
          const col = session.hexOfSeat(o);
          svg += `<rect x="${x}" y="${y}" width="${u}" height="${u}" fill="${col}" fill-opacity=".3"/>`;
          svg += `<text x="${x + u / 2}" y="${y + u / 2}" fill="${col}" font-size="${u * 0.4}" font-weight="700" text-anchor="middle" dominant-baseline="central" font-family="ui-rounded, system-ui">${initial(o)}</text>`;
        });
        s.drawnBy.forEach((o, line) => {
          const p = position(s, line);
          const [x, y] = pt(p.row, p.col);
          const last = s.lastMove === line;
          const t = u * (last ? 0.11 : 0.08), len = u * 0.84;
          const cx = p.horizontal ? x + u / 2 : x, cy = p.horizontal ? y : y + u / 2;
          const w = p.horizontal ? len : t, hh = p.horizontal ? t : len;
          const col = o == null ? "rgba(128,128,128,.18)" : session.hexOfSeat(o);
          svg += `<rect x="${cx - w / 2}" y="${cy - hh / 2}" width="${w}" height="${hh}" rx="${t / 2}" fill="${col}" ${last && o != null ? `style="filter:drop-shadow(0 0 5px ${col})"` : ""}/>`;
        });
        let dots = "";
        for (let r = 0; r <= s.rows; r++) for (let c = 0; c <= s.cols; c++) {
          const [x, y] = pt(r, c);
          dots += `<circle cx="${x}" cy="${y}" r="${u * 0.08}"/>`;
        }
        wrap.append(h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none" }, html: `<svg width="${W}" height="${H}">${svg}<g fill="currentColor">${dots}</g></svg>` }));
        // Tap targets for open lines.
        s.drawnBy.forEach((o, line) => {
          if (o != null) return;
          const p = position(s, line);
          const [x, y] = pt(p.row, p.col);
          const cx = p.horizontal ? x + u / 2 : x, cy = p.horizontal ? y : y + u / 2;
          const w = p.horizontal ? u * 0.6 : u * 0.4, hh = p.horizontal ? u * 0.4 : u * 0.6;
          wrap.append(h("div", {
            role: "button",
            "aria-label": p.horizontal ? `Horizontal line, row ${p.row + 1}, columns ${p.col + 1} to ${p.col + 2}` : `Vertical line, column ${p.col + 1}, rows ${p.row + 1} to ${p.row + 2}`,
            style: { position: "absolute", left: cx - w / 2 + "px", top: cy - hh / 2 + "px", width: w + "px", height: hh + "px", cursor: session.canHumanMove ? "pointer" : "default" },
            on: { click: () => { if (session.play(line)) haptic(); } },
          }));
        });
        clear(board).append(wrap);
      },
    });
    session.again = (s) => () => create(s.rows, s.cols);
  },
};

function preview(rows, cols) {
  const W = 140, H = 160, d = 5;
  const step = Math.min((W - d) / cols, (H - d) / rows);
  const ox = (W - step * cols) / 2, oy = (H - step * rows) / 2;
  let g = "", dots = "";
  for (let r = 0; r <= rows; r++) g += `<line x1="${ox}" y1="${oy + r * step}" x2="${ox + cols * step}" y2="${oy + r * step}"/>`;
  for (let c = 0; c <= cols; c++) g += `<line x1="${ox + c * step}" y1="${oy}" x2="${ox + c * step}" y2="${oy + rows * step}"/>`;
  for (let r = 0; r <= rows; r++) for (let c = 0; c <= cols; c++) dots += `<circle cx="${ox + c * step}" cy="${oy + r * step}" r="${d / 2}"/>`;
  return h("div", { html: `<svg width="${W}" height="${H}"><g stroke="rgba(128,128,128,.3)">${g}</g><g fill="currentColor">${dots}</g></svg>` });
}
