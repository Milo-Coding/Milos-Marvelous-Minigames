// Four in a Row: drop discs into a 7-column, 6-row grid; four in a line wins.
// Cells are indexed row-major with row 0 at the top. A move is a column.
import { h, clear, haptic } from "../core/ui.js";
import { twoPlayerGame } from "../core/twoplayer.js";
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
      title: "Four in a Row",
      rules: "Take turns dropping a disc into a column. It falls to the lowest open space. Four in a row — across, down, or diagonal — wins.",
      engine,
      flipsBoard: false,
      progress: (s) => `${s.cells.filter((c) => c != null).length} discs played`,
      marker: (seat, color) => h("span", { style: { width: "100%", height: "100%", borderRadius: "50%", background: color } }),
      renderBoard(board, session, s) {
        const cs = Math.floor(Math.min((Math.min(window.innerWidth, 560) - 40) / COLS, (window.innerHeight - 260) / ROWS, 70));
        const disc = cs * 0.84;
        const grid = h("div", {
          style: {
            display: "flex", padding: cs * 0.08 + "px", borderRadius: cs * 0.3 + "px",
            background: "linear-gradient(#6a68e6, #4a48c6)", boxShadow: "0 6px 20px rgba(0,0,0,.25)",
          },
        });
        for (let c = 0; c < COLS; c++) {
          const canDrop = session.canHumanMove && landingRow(s, c) != null;
          const col = h("div", {
            role: "button",
            "aria-label": `Column ${c + 1}`,
            style: { display: "flex", flexDirection: "column", padding: `0 ${(cs - disc) / 2}px`, cursor: canDrop ? "pointer" : "default" },
            on: { click: () => { if (canDrop && session.play(c)) haptic(15); } },
          });
          for (let r = 0; r < ROWS; r++) {
            const cell = idx(r, c);
            const seat = s.cells[cell];
            const win = s.winningCells?.includes(cell);
            const slot = h("div", {
              style: { width: disc + "px", height: disc + "px", padding: disc * 0.06 + "px" },
            }, h("div", {
              style: { width: "100%", height: "100%", borderRadius: "50%", background: "var(--bg)", position: "relative", overflow: "visible" },
            }, seat != null && h("div", {
              style: {
                position: "absolute", inset: 0, borderRadius: "50%",
                background: `radial-gradient(circle at 35% 30%, color-mix(in srgb, ${session.colorOfSeat(seat)} 70%, white), ${session.colorOfSeat(seat)} 60%)`,
                boxShadow: win ? `0 0 10px ${session.colorOfSeat(seat)}, inset 0 0 0 ${disc * 0.08}px rgba(255,255,255,.9)` : "inset 0 -2px 4px rgba(0,0,0,.25)",
              },
            })));
            if (seat != null && cell === s.lastCell && lastSeen !== s.lastCell) {
              slot.firstChild.firstChild.animate(
                [{ transform: `translateY(${-cs * (r + 1)}px)`, opacity: 0.6 }, { transform: "translateY(0)", opacity: 1 }],
                { duration: 220 + 40 * r, easing: "ease-in" });
            }
            col.append(slot);
          }
          grid.append(col);
        }
        lastSeen = s.lastCell;
        clear(board).append(grid);
      },
    });
  },
};
