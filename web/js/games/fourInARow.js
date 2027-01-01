// Four in a Row: drop discs into a 7-column, 6-row grid; four in a line wins.
// Cells are indexed row-major with row 0 at the top. A move is a column.
import { h, clear, haptic } from "../core/ui.js";
import { stone, woodGrain } from "../core/themes.js";
import { LOOKS, twoPlayerGame } from "../core/twoplayer.js";
import { plural } from "../core/store.js";
import { rint, rpick } from "../core/rng.js";

const COLS = 7, ROWS = 6;
const idx = (r, c) => r * COLS + c;

function landingRow(s, col) {
  for (let r = ROWS - 1; r >= 0; r--) if (s.cells[idx(r, col)] == null) return r;
  return null;
}
const isFinished = (s) => s.winningCells != null || !s.cells.includes(null);
const legalMoves = (s) => isFinished(s) ? [] : [...Array(COLS).keys()].filter((c) => landingRow(s, c) != null);

function lineThrough(cells, row, col) {
  const seat = cells[idx(row, col)];
  for (const [dr, dc] of [[0, 1], [1, 0], [1, 1], [1, -1]]) {
    const run = [idx(row, col)];
    for (const sign of [1, -1]) {
      let r = row + sign * dr, c = col + sign * dc;
      while (r >= 0 && r < ROWS && c >= 0 && c < COLS && cells[idx(r, c)] === seat) {
        run.push(idx(r, c));
        r += sign * dr; c += sign * dc;
      }
    }
    if (run.length >= 4) return run.sort((a, b) => a - b);
  }
  return null;
}

function apply(s, col) {
  if (isFinished(s) || col < 0 || col >= COLS) return null;
  const row = landingRow(s, col);
  if (row == null) return null;
  const cells = s.cells.slice();
  cells[idx(row, col)] = s.currentPlayer;
  return { cells, currentPlayer: 1 - s.currentPlayer, lastCell: idx(row, col), winningCells: lineThrough(cells, row, col) };
}

// ---- Computer opponent ----
// Easy: takes a win, otherwise any column (favoring the middle).
// Medium: looks 4 discs ahead. Hard: deepens one disc at a time within a fixed budget.
const HARD_BUDGET = 60000;
const WIN = 1000000;
const ORDER = [3, 2, 4, 1, 5, 0, 6];
// AI board: g[col*6 + row] with row 0 at the bottom; 0 empty, 1/2 = seat+1.
const WINDOWS = (() => {
  const out = [];
  for (let c = 0; c < COLS; c++) for (let r = 0; r < ROWS; r++) {
    for (const [dc, dr] of [[1, 0], [0, 1], [1, 1], [1, -1]]) {
      const cells = [0, 1, 2, 3].map((k) => [c + k * dc, r + k * dr]);
      if (cells.every(([x, y]) => x >= 0 && x < COLS && y >= 0 && y < ROWS)) out.push(cells.map(([x, y]) => x * 6 + y));
    }
  }
  return out;
})();

class Board {
  constructor(s) {
    this.g = new Int8Array(42);
    this.hgt = new Int8Array(7);
    this.discs = 0;
    for (let c = 0; c < COLS; c++) for (let r = 0; r < ROWS; r++) {
      const v = s.cells[idx(5 - r, c)];
      if (v != null) { this.g[c * 6 + r] = v + 1; this.hgt[c] = r + 1; this.discs++; }
    }
    this.toMove = s.currentPlayer + 1;
  }
  canPlay(c) { return this.hgt[c] < 6; }
  play(c) { this.g[c * 6 + this.hgt[c]] = this.toMove; this.hgt[c]++; this.discs++; this.toMove = 3 - this.toMove; }
  undo(c) { this.hgt[c]--; this.g[c * 6 + this.hgt[c]] = 0; this.discs--; this.toMove = 3 - this.toMove; }
  /** Would the last disc in column c (just played) make four? */
  lastWins(c) {
    const r = this.hgt[c] - 1, p = this.g[c * 6 + r];
    for (const [dc, dr] of [[1, 0], [0, 1], [1, 1], [1, -1]]) {
      let n = 1;
      for (const sgn of [1, -1]) {
        let x = c + sgn * dc, y = r + sgn * dr;
        while (x >= 0 && x < 7 && y >= 0 && y < 6 && this.g[x * 6 + y] === p) { n++; x += sgn * dc; y += sgn * dr; }
      }
      if (n >= 4) return true;
    }
    return false;
  }
  winsWith(c) { this.play(c); const w = this.lastWins(c); this.undo(c); return w; }
  evaluate() {
    const me = this.toMove, other = 3 - me;
    let score = 0;
    for (let r = 0; r < 6; r++) { const v = this.g[18 + r]; if (v === me) score += 3; else if (v === other) score -= 3; }
    for (const w of WINDOWS) {
      let a = 0, b = 0;
      for (const i of w) { const v = this.g[i]; if (v === me) a++; else if (v === other) b++; }
      if (b === 0) score += a === 3 ? 50 : a === 2 ? 5 : 0;
      if (a === 0) score -= b === 3 ? 50 : b === 2 ? 5 : 0;
    }
    return score;
  }
}

function search(limit) {
  const st = { nodes: 0 };
  const out = () => st.nodes > limit;
  function negamax(b, lastCol, depth, alpha, beta) {
    st.nodes++;
    if (lastCol >= 0 && b.lastWins(lastCol)) return -WIN - depth;
    if (b.discs === 42) return 0;
    if (depth === 0 || out()) return b.evaluate();
    let best = -Infinity;
    for (const m of ORDER) {
      if (!b.canPlay(m)) continue;
      b.play(m);
      const score = -negamax(b, m, depth - 1, -beta, -alpha);
      b.undo(m);
      if (score > best) best = score;
      if (score > alpha) alpha = score;
      if (alpha >= beta) break;
    }
    return best;
  }
  return {
    best(b, depth, rng) {
      const scored = [];
      for (const m of ORDER) {
        if (!b.canPlay(m)) continue;
        b.play(m);
        scored.push([m, -negamax(b, m, depth - 1, -Infinity, Infinity)]);
        b.undo(m);
        if (out()) return null;
      }
      const top = Math.max(...scored.map((x) => x[1]));
      return rpick(rng, scored.filter((x) => x[1] === top).map((x) => x[0]));
    },
  };
}

function ai(s, level, rng) {
  const b = new Board(s);
  const moves = [...Array(7).keys()].filter((c) => b.canPlay(c));
  const win = moves.find((c) => b.winsWith(c));
  if (win != null) return win;
  if (level === "easy") {
    const weights = moves.map((m) => 4 - Math.abs(m - 3));
    let pick = rint(rng, weights.reduce((a, b) => a + b, 0));
    for (let i = 0; i < moves.length; i++) { if (pick < weights[i]) return moves[i]; pick -= weights[i]; }
    return moves[0];
  }
  if (level === "medium") return search(Infinity).best(b, 4, rng);
  let choice = moves[0];
  const sr = search(HARD_BUDGET);
  for (let depth = 2; depth <= 42 - b.discs; depth++) {
    const attempt = { s: rng.s };
    const m = sr.best(b, depth, attempt);
    if (m == null) break;
    choice = m;
    rng.s = attempt.s;
  }
  return choice;
}

export const engine = {
  create: () => ({ cells: Array(COLS * ROWS).fill(null), currentPlayer: 0, lastCell: null, winningCells: null }),
  apply, currentPlayer: (s) => s.currentPlayer, isFinished,
  winner: (s) => s.winningCells ? s.cells[s.winningCells[0]] : null,
  hasStarted: (s) => s.lastCell != null,
  ai,
};

export default {
  mount(ctx) {
    let lastSeen;
    twoPlayerGame(ctx, {
      id: "fourInARow",
      look: LOOKS.wood,
      rules: "Take turns dropping a stone into a column. It falls to the lowest open space. Four in a row wins: across, down or diagonal.\n\nTap a column, or hold and slide to aim before you let go.",
      engine,
      flipsBoard: false,
      progress: (s) => plural(s.cells.filter((c) => c != null).length, "stone") + " played",
      marker: (seat, player) => stone(player),
      renderBoard(board, session, s) {
        const cs = Math.floor(Math.min((Math.min(window.innerWidth, 560) - 40) / COLS, (window.innerHeight - 260) / (ROWS + 1), 70));
        const W = cs * COLS, H = cs * ROWS, canDrop = (c) => session.canHumanMove && landingRow(s, c) != null;
        const at = (el, x, y) => { Object.assign(el.style, { position: "absolute", left: x + "px", top: y + "px" }); return el; };
        // Stones fall behind the front of the board.
        const stones = s.cells.map((seat, cell) => {
          if (seat == null) return null;
          const r = Math.floor(cell / COLS), el = at(stone(session.playerOfSeat(seat), cs * 0.9 + "px"), (cell % COLS) * cs + cs * 0.05, r * cs + cs * 0.05);
          if (cell === s.lastCell && lastSeen !== cell) {
            const from = -cs * (r + 1), y = (v) => ({ transform: `translateY(${v}px)` }), ms = 160 + 50 * r, total = ms + 180;
            el.animate([{ ...y(from), easing: "ease-in" }, { ...y(0), offset: ms / total, easing: "ease-out" }, { ...y(from * 0.09), offset: (ms + 90) / total, easing: "ease-in" }, y(0)], { duration: total });
          }
          return el;
        });
        lastSeen = s.lastCell;
        const hole = (cell, r) => `<circle cx="${(cell % COLS + 0.5) * cs}" cy="${(Math.floor(cell / COLS) + 0.5) * cs}" r="${r}"/>`;
        const holes = s.cells.map((_, i) => hole(i, cs * 0.4)).join(""), glow = s.winningCells ?? (s.lastCell == null ? [] : [s.lastCell]);
        const front = h("div", { style: { position: "absolute", inset: 0 }, html: `<svg width="${W}" height="${H}"><mask id="holes"><rect width="100%" height="100%" fill="#fff"/>${holes}</mask>
          <g mask="url(#holes)"><rect width="100%" height="100%" fill="#b0703d"/>${woodGrain(0, 0, W, H, 5)}</g><g fill="none" stroke="#40210f" stroke-opacity=".8" stroke-width="${cs * 0.05}">${holes}</g>
          <g fill="none" stroke="#fff" stroke-opacity="${s.winningCells ? 1 : 0.6}" stroke-width="${cs * (s.winningCells ? 0.09 : 0.04)}">${glow.map((c) => hole(c, cs * 0.42)).join("")}</g></svg>` });
        // For the keyboard and screen readers; touches aim instead.
        const keys = [...Array(COLS).keys()].map((c) => at(h("button", { "aria-label": `Column ${c + 1}`, disabled: !canDrop(c), style: { width: cs + "px", height: H + "px", border: 0, background: "none" },
          on: { click: (ev) => { if (ev.detail === 0) session.play(c); } } }), c * cs, 0));
        const ready = s.winningCells || session.isComputerTurn ? null : at(stone(session.playerOfSeat(s.currentPlayer), cs * 0.84 + "px"), 0, cs * 0.02);
        if (ready) ready.style.visibility = "hidden";
        const body = h("div", { style: { position: "relative", width: W + "px", height: H + "px", borderRadius: cs * 0.3 + "px", overflow: "hidden", background: "#29170d" } }, stones, front, keys);
        const wrap = h("div", { style: { position: "relative", paddingTop: cs * 0.9 + "px", touchAction: "none", cursor: "pointer", filter: "drop-shadow(0 8px 8px rgba(0,0,0,.35))" } }, ready, body);
        let aim = null;
        const point = (ev) => {
          aim = Math.min(COLS - 1, Math.max(0, Math.floor((ev.clientX - body.getBoundingClientRect().left) / cs)));
          if (ready) { ready.style.left = (aim + 0.08) * cs + "px"; ready.style.visibility = canDrop(aim) ? "" : "hidden"; }
        };
        wrap.addEventListener("pointerdown", (ev) => { try { wrap.setPointerCapture(ev.pointerId); } catch {} point(ev); });
        wrap.addEventListener("pointermove", (ev) => { if (aim != null || ev.pointerType === "mouse") { const on = aim != null; point(ev); if (!on) aim = null; } });
        wrap.addEventListener("pointerup", () => { const c = aim; aim = null; if (c != null && canDrop(c) && session.play(c)) haptic(15); });
        wrap.addEventListener("pointercancel", () => { aim = null; });
        clear(board).append(wrap);
      },
    });
  },
};
