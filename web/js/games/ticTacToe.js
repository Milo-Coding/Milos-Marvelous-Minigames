// Tic Tac Toe on a 3x3 grid. Cells are indexed row-major; seat 0 plays X and moves first.
import { h, clear, haptic } from "../core/ui.js";
import { twoPlayerGame } from "../core/twoplayer.js";
import { rpick } from "../core/rng.js";

const LINES = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]];

const winningLine = (s) => LINES.find(([a, b, c]) => s.cells[a] != null && s.cells[a] === s.cells[b] && s.cells[a] === s.cells[c]) ?? null;
const winner = (s) => { const l = winningLine(s); return l ? s.cells[l[0]] : null; };
const isFinished = (s) => winningLine(s) != null || !s.cells.includes(null);
const legalMoves = (s) => isFinished(s) ? [] : s.cells.map((c, i) => c == null ? i : -1).filter((i) => i >= 0);

function apply(s, m) {
  if (isFinished(s) || m < 0 || m > 8 || s.cells[m] != null) return null;
  const cells = s.cells.slice();
  cells[m] = s.currentPlayer;
  return { cells, currentPlayer: 1 - s.currentPlayer, lastMove: m };
}

/** Score for the side to move: +10 - depth for a win, 0 for a draw. */
function negamax(s, depth = 0) {
  const w = winner(s);
  if (w != null) return w === s.currentPlayer ? 10 - depth : depth - 10;
  if (isFinished(s)) return 0;
  let best = -Infinity;
  for (const m of legalMoves(s)) best = Math.max(best, -negamax(apply(s, m), depth + 1));
  return best;
}

function ai(s, level, rng) {
  const moves = legalMoves(s);
  const me = s.currentPlayer;
  const winning = (seat) => moves.find((m) => {
    const cells = s.cells.slice();
    cells[m] = seat;
    return winner({ cells }) === seat;
  });
  if (level === "easy") return winning(me) ?? rpick(rng, moves);
  if (level === "medium") return winning(me) ?? winning(1 - me) ?? rpick(rng, moves);
  const scored = moves.map((m) => [m, -negamax(apply(s, m))]);
  const best = Math.max(...scored.map((x) => x[1]));
  return rpick(rng, scored.filter((x) => x[1] === best).map((x) => x[0]));
}

export const engine = {
  create: () => ({ cells: Array(9).fill(null), currentPlayer: 0, lastMove: null }),
  apply, currentPlayer: (s) => s.currentPlayer, isFinished, winner,
  hasStarted: (s) => s.cells.some((c) => c != null),
  ai,
};

function mark(seat, color, size = "100%") {
  const svg = seat === 0
    ? `<svg viewBox="0 0 10 10" width="${size}" height="${size}"><path d="M2 2L8 8M8 2L2 8" stroke="${color}" stroke-width="1.6" stroke-linecap="round"/></svg>`
    : `<svg viewBox="0 0 10 10" width="${size}" height="${size}"><circle cx="5" cy="5" r="3.3" fill="none" stroke="${color}" stroke-width="1.4"/></svg>`;
  return h("span", { html: svg, style: { display: "flex", width: "100%", height: "100%" } });
}

export default {
  mount(ctx) {
    let lastSeen = null;
    twoPlayerGame(ctx, {
      id: "ticTacToe",
      title: "Tic Tac Toe",
      rules: "Take turns marking a square. X goes first. Three in a row — across, down, or diagonal — wins.",
      engine,
      progress: (s) => `Move ${s.cells.filter((c) => c != null).length + 1}`,
      marker: (seat, color) => mark(seat, color),
      renderBoard(board, session, s) {
        const side = Math.min(window.innerWidth - 32, 500, window.innerHeight - 260);
        const cell = side / 3;
        const wrap = h("div", { style: { position: "relative", width: side + "px", height: side + "px" } });
        for (let i = 0; i < 9; i++) {
          const seat = s.cells[i];
          const el = h("button", {
            "aria-label": `Row ${Math.floor(i / 3) + 1}, column ${i % 3 + 1}, ${seat == null ? "empty" : seat === 0 ? "X" : "O"}`,
            style: {
              position: "absolute", left: (i % 3) * cell + "px", top: Math.floor(i / 3) * cell + "px",
              width: cell + "px", height: cell + "px", border: 0, background: "none", padding: cell * 0.22 + "px",
              cursor: seat == null && session.canHumanMove ? "pointer" : "default",
            },
            on: { click: () => { if (seat == null && session.play(i)) haptic(); } },
          }, seat != null && mark(seat, session.colorOfSeat(seat)));
          if (seat != null && i === s.lastMove && lastSeen !== s.lastMove) {
            el.firstChild.animate([{ transform: "scale(.3)", opacity: 0 }, { transform: "scale(1.1)" }, { transform: "scale(1)", opacity: 1 }], { duration: 250 });
          }
          wrap.append(el);
        }
        lastSeen = s.lastMove;
        const line = winningLine(s);
        const c = (i) => [(i % 3 + 0.5) * cell, (Math.floor(i / 3) + 0.5) * cell];
        let lines = "";
        for (let i = 1; i <= 2; i++) {
          lines += `<line x1="${i * cell}" y1="${cell * 0.08}" x2="${i * cell}" y2="${side - cell * 0.08}"/>`;
          lines += `<line y1="${i * cell}" x1="${cell * 0.08}" y2="${i * cell}" x2="${side - cell * 0.08}"/>`;
        }
        let strike = "";
        if (line) {
          const [x1, y1] = c(line[0]), [x2, y2] = c(line[2]);
          const col = session.hexOfSeat(winner(s));
          strike = `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${col}" stroke-width="8" stroke-linecap="round" style="filter:drop-shadow(0 0 6px ${col})"/>`;
        }
        wrap.append(h("div", {
          style: { position: "absolute", inset: 0, pointerEvents: "none" },
          html: `<svg width="${side}" height="${side}"><g stroke="rgba(128,128,128,.5)" stroke-width="5" stroke-linecap="round">${lines}</g>${strike}</svg>`,
        }));
        clear(board).append(wrap);
      },
    });
  },
};
