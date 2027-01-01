// Dots and Boxes: take turns drawing a line; closing a box claims it and
// moves again. Lines: horizontals first (row-major), then verticals.
import { h, clear, haptic } from "../core/ui.js";
import { inkPath, pencilMark } from "../core/themes.js";
import { LOOKS, PLAYER_HEX, twoPlayerGame } from "../core/twoplayer.js";
import { optionCard, toyPicker } from "../core/rungame.js";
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
  /** A pencil stroke, or a pop for every box closed in a row. */
  moveSound: (old, s) => (s.owners.filter((o) => o != null).length > old.owners.filter((o) => o != null).length ? "pop" + Math.min(6, score(s, old.currentPlayer)) : "tap"),
};

export default {
  mount(ctx) {
    let drawnLast = null;
    const SIZE = "dotsAndBoxes.useCustom";
    const custom = (side, fallback, max) => Math.min(Math.max(prefs.get("dotsAndBoxes.custom" + side, fallback), MIN), max);
    const size = () => (prefs.get(SIZE, false) ? [custom("Rows", 6, MAX_ROWS), custom("Cols", 5, MAX_COLS)] : [STANDARD, STANDARD]);
    twoPlayerGame(ctx, {
      id: "dotsAndBoxes",
      look: LOOKS.paper,
      rules: "Take turns drawing a line between two dots. Close a box to claim it and go again. Most boxes wins.",
      engine,
      makeEngine: () => create(...size()),
      remake: (s) => create(s.rows, s.cols),
      progress: (s) => `${s.rows}×${s.cols} · ${s.owners.filter((o) => o != null).length} of ${s.owners.length} boxes closed`,
      score,
      marker: (seat, player) => h("span", { style: { display: "flex" }, html: `<svg width="26" height="26">${pencilMark(player, 0, 0, 26, PLAYER_HEX[player])}</svg>` }),
      options: (redraw) => {
        const [r, c] = size();
        const stepper = (label, key, val, max) => {
          const button = (by, sign) => h("button.round", { "aria-label": `${by > 0 ? "More" : "Fewer"} ${label.toLowerCase()}`, disabled: val + by < MIN || val + by > max, on: { click: () => { prefs.set("dotsAndBoxes.custom" + key, val + by); redraw(); } } }, sign);
          return h("div", { style: { display: "flex", alignItems: "center", gap: "8px" } }, h("span", { style: { flex: 1 } }, `${label}: ${val}`), button(-1, "−"), button(1, "+"));
        };
        return optionCard("Board", null, toyPicker(SIZE, [{ value: false, label: `${STANDARD} × ${STANDARD}` }, { value: true, label: "Custom" }], false, LOOKS.paper.tint, redraw),
          prefs.get(SIZE, false) && h("div", { style: { display: "flex", gap: "16px", alignItems: "center" } },
            h("div", { style: { flex: 1, display: "flex", flexDirection: "column", gap: "8px" } }, stepper("Rows", "Rows", r, MAX_ROWS), stepper("Columns", "Cols", c, MAX_COLS)), preview(r, c)));
      },
      renderBoard(board, session, s) {
        const margin = 0.3;
        const maxW = Math.min(window.innerWidth, 560) - 32, maxH = window.innerHeight - 220;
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
          svg += pencilMark(session.playerOfSeat(o), x, y, u, session.hexOfSeat(o));
        });
        s.drawnBy.forEach((o, line) => {
          const p = position(s, line);
          const [x, y] = pt(p.row, p.col);
          const last = s.lastMove === line, [x2, y2] = p.horizontal ? [x + u, y] : [x, y + u];
          if (o == null) {
            const a = u * 0.25;
            svg += p.horizontal ? `<path d="M${x + a} ${y}H${x2 - a}" class="open"/>` : `<path d="M${x} ${y + a}V${y2 - a}" class="open"/>`;
            return;
          }
          const isNew = last && drawnLast !== line, w = u * (last ? 0.13 : 0.09);
          svg += `<path d="${inkPath(x, y, x2, y2, line, w * 0.3)}" fill="none" stroke="${session.hexOfSeat(o)}" stroke-width="${w}" stroke-linecap="round" ${isNew ? `class="strike quick" pathLength="1"` : ""}/>`;
        });
        drawnLast = s.lastMove;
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
  },
};

function preview(rows, cols) {
  const W = 90, H = 110, d = 5;
  const step = Math.min((W - d) / cols, (H - d) / rows);
  const ox = (W - step * cols) / 2, oy = (H - step * rows) / 2;
  let g = "", dots = "";
  for (let r = 0; r <= rows; r++) g += `<line x1="${ox}" y1="${oy + r * step}" x2="${ox + cols * step}" y2="${oy + r * step}"/>`;
  for (let c = 0; c <= cols; c++) g += `<line x1="${ox + c * step}" y1="${oy}" x2="${ox + c * step}" y2="${oy + rows * step}"/>`;
  for (let r = 0; r <= rows; r++) for (let c = 0; c <= cols; c++) dots += `<circle cx="${ox + c * step}" cy="${oy + r * step}" r="${d / 2}"/>`;
  return h("div", { html: `<svg width="${W}" height="${H}"><g stroke="rgba(128,128,128,.3)">${g}</g><g fill="currentColor">${dots}</g></svg>` });
}
