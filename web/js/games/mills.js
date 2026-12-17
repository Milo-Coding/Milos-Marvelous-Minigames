// Mills (Nine Men's Morris). Each side places 9 pieces, then moves them along
// the lines. Three in a line is a Mill and removes an enemy piece. A side down
// to 3 may fly; a side with 2 pieces or no move loses. Points are 0...23, outer
// square first, top to bottom, left to right. A move is a whole turn:
// {from (null while placing), to, remove (when it forms a Mill)}.
import { h, clear, dialog, haptic } from "../core/ui.js";
import { twoPlayerGame } from "../core/twoplayer.js";
import { rpick, rnext } from "../core/rng.js";

const PIECES = 9;
const QUIET_LIMIT = 100;
const MILLS = [
  [0, 1, 2], [3, 4, 5], [6, 7, 8], [9, 10, 11], [12, 13, 14], [15, 16, 17], [18, 19, 20], [21, 22, 23],
  [0, 9, 21], [3, 10, 18], [6, 11, 15], [1, 4, 7], [16, 19, 22], [8, 12, 17], [5, 13, 20], [2, 14, 23],
];
const COORDS = [
  [0, 0], [3, 0], [6, 0], [1, 1], [3, 1], [5, 1], [2, 2], [3, 2], [4, 2],
  [0, 3], [1, 3], [2, 3], [4, 3], [5, 3], [6, 3],
  [2, 4], [3, 4], [4, 4], [1, 5], [3, 5], [5, 5], [0, 6], [3, 6], [6, 6],
];
const NEIGHBORS = (() => {
  const r = Array.from({ length: 24 }, () => []);
  for (const l of MILLS) for (const [a, b] of [[l[0], l[1]], [l[1], l[2]]]) { r[a].push(b); r[b].push(a); }
  return r.map((x) => x.sort((a, b) => a - b));
})();
const MILLS_THROUGH = [...Array(24).keys()].map((p) => MILLS.filter((l) => l.includes(p)));

const onBoard = (s, seat) => s.points.reduce((n, p) => n + (p === seat ? 1 : 0), 0);
const isPlacing = (s, seat) => s.inHand[seat] > 0;
const canFly = (s, seat) => !isPlacing(s, seat) && onBoard(s, seat) === 3;
const isDrawOffered = (s) => s.drawOffer === "pending";
const isDraw = (s) => s.winner == null && (s.quietMoves >= QUIET_LIMIT || s.drawOffer === "accepted");
const isFinished = (s) => s.winner != null || isDraw(s);
const isThreeAgainstThree = (s) => s.inHand[0] === 0 && s.inHand[1] === 0 && onBoard(s, 0) === 3 && onBoard(s, 1) === 3;

function isInMill(s, p) {
  const seat = s.points[p];
  if (seat == null) return false;
  return MILLS_THROUGH[p].some((l) => l.every((q) => s.points[q] === seat));
}
function formsMill(s, from, to, seat) {
  return MILLS_THROUGH[to].some((l) => l.every((q) => q === to || (q !== from && s.points[q] === seat)));
}
function removable(s, seat) {
  const enemy = [];
  s.points.forEach((p, i) => { if (p === 1 - seat) enemy.push(i); });
  const free = enemy.filter((p) => !isInMill(s, p));
  return free.length ? free : enemy;
}
const empties = (s) => s.points.map((p, i) => (p == null ? i : -1)).filter((i) => i >= 0);
function destinations(s, from, seat) {
  if (from == null) return empties(s);
  if (s.points[from] !== seat) return [];
  if (canFly(s, seat)) return empties(s);
  return NEIGHBORS[from].filter((q) => s.points[q] == null);
}
function plainMoves(s, seat) {
  if (isPlacing(s, seat)) return destinations(s, null, seat).map((to) => ({ from: null, to }));
  const out = [];
  s.points.forEach((p, f) => { if (p === seat) for (const to of destinations(s, f, seat)) out.push({ from: f, to }); });
  return out;
}
function legalMoves(s) {
  if (isFinished(s) || isDrawOffered(s)) return [];
  const seat = s.currentPlayer;
  const out = [];
  for (const m of plainMoves(s, seat)) {
    if (!formsMill(s, m.from, m.to, seat)) { out.push({ from: m.from, to: m.to, remove: null }); continue; }
    const after = { points: s.points.slice() };
    after.points[m.to] = seat;
    if (m.from != null) after.points[m.from] = null;
    const targets = removable(after, seat);
    if (!targets.length) out.push({ from: m.from, to: m.to, remove: null });
    else for (const r of targets) out.push({ from: m.from, to: m.to, remove: r });
  }
  return out;
}

function apply(s, move) {
  if (isFinished(s) || isDrawOffered(s)) return null;
  const seat = s.currentPlayer;
  const from = move.from ?? null, remove = move.remove ?? null;
  if (s.points[move.to] != null || !destinations(s, from, seat).includes(move.to)) return null;
  if (from == null && !isPlacing(s, seat)) return null;
  if (from != null && isPlacing(s, seat)) return null;
  const mill = formsMill(s, from, move.to, seat);
  const n = { ...s, points: s.points.slice(), inHand: s.inHand.slice() };
  if (from != null) n.points[from] = null; else n.inHand[seat]--;
  n.points[move.to] = seat;
  const targets = removable(n, seat);
  if (mill && targets.length) {
    if (remove == null || !targets.includes(remove)) return null;
    n.points[remove] = null;
  } else if (remove != null) return null;
  n.moveCount++;
  const everyonePlaced = n.inHand[0] === 0 && n.inHand[1] === 0;
  n.quietMoves = remove != null || !everyonePlaced ? 0 : n.quietMoves + 1;
  n.lastMove = { from, to: move.to, remove };
  n.currentPlayer = 1 - seat;
  const enemy = 1 - seat;
  if (!isPlacing(n, enemy) && onBoard(n, enemy) < 3) n.winner = seat;
  else if (!plainMoves(n, enemy).length) n.winner = seat;
  else if (n.drawOffer == null && isThreeAgainstThree(n) && !isThreeAgainstThree(s)) n.drawOffer = "pending";
  return n;
}

// ---- Computer opponent ----
const HARD_BUDGET = 10000, WIN = 1000000;
function evaluate(e) {
  const me = e.currentPlayer, them = 1 - me;
  const side = (s) => {
    let score = 100 * (onBoard(e, s) + e.inHand[s]);
    for (const l of MILLS) {
      let mine = 0, empty = 0;
      for (const q of l) { if (e.points[q] === s) mine++; else if (e.points[q] == null) empty++; }
      if (mine === 3) score += 12;
      if (mine === 2 && empty === 1) score += 6;
    }
    if (!isPlacing(e, s)) score += 2 * Math.min(plainMoves(e, s).length, 12);
    return score;
  };
  return side(me) - side(them);
}
const ordered = (moves) => [...moves.filter((m) => m.remove != null), ...moves.filter((m) => m.remove == null)];
function search(limit) {
  const st = { nodes: 0 };
  const out = () => st.nodes > limit;
  function negamax(e, depth, alpha, beta) {
    st.nodes++;
    if (e.winner != null) return e.winner === e.currentPlayer ? WIN + depth : -WIN - depth;
    if (isFinished(e) || isDrawOffered(e)) return 0;
    if (depth === 0 || out()) return evaluate(e);
    let best = -Infinity;
    for (const m of ordered(legalMoves(e))) {
      const score = -negamax(apply(e, m), depth - 1, -beta, -alpha);
      best = Math.max(best, score);
      alpha = Math.max(alpha, score);
      if (alpha >= beta) break;
    }
    return best;
  }
  return {
    best(e, moves, depth, rng) {
      const scored = [];
      for (const m of ordered(moves)) {
        scored.push([m, -negamax(apply(e, m), depth - 1, -Infinity, Infinity)]);
        if (out()) return null;
      }
      const top = Math.max(...scored.map((x) => x[1]));
      return rpick(rng, scored.filter((x) => x[1] === top).map((x) => x[0]));
    },
  };
}
function ai(e, level, rng) {
  const moves = legalMoves(e);
  if (level === "easy") {
    const mills = moves.filter((m) => m.remove != null);
    if (mills.length && rnext(rng) < 0.5) return rpick(rng, mills);
    return rpick(rng, moves);
  }
  if (level === "medium") return search(Infinity).best(e, moves, 2, rng);
  let choice = rpick(rng, moves);
  const sr = search(HARD_BUDGET);
  for (let depth = 1; depth <= 8; depth++) {
    const attempt = { s: rng.s };
    const m = sr.best(e, moves, depth, attempt);
    if (m == null) break;
    choice = m;
    rng.s = attempt.s;
  }
  return choice;
}

export const engine = {
  create: () => ({ points: Array(24).fill(null), inHand: [PIECES, PIECES], currentPlayer: 0, lastMove: null, winner: null, quietMoves: 0, moveCount: 0, drawOffer: null }),
  apply, currentPlayer: (s) => s.currentPlayer, isFinished, winner: (s) => s.winner,
  hasStarted: (s) => s.moveCount > 0, isAwaitingDecision: isDrawOffered, ai,
};

function piece(color, size) {
  return h("span", {
    style: {
      display: "block", width: size, height: size, borderRadius: "50%",
      background: `radial-gradient(circle at 35% 30%, color-mix(in srgb, ${color} 65%, white), ${color} 65%)`,
      boxShadow: "inset 0 0 0 3px " + color + ", inset 0 0 0 5px rgba(255,255,255,.7), 0 1px 3px rgba(0,0,0,.3)",
    },
  });
}

export default {
  mount(ctx) {
    let selected = null, pending = null, seenMove = -1, offerShown = false;
    twoPlayerGame(ctx, {
      id: "mills",
      title: "Mills",
      rules: "Place your 9 pieces, then move them along the lines. Three in a line is a mill: remove one of the other side's pieces (pieces in a mill are safe while others aren't). Down to 3 pieces, you can fly anywhere. A side left with 2 pieces, or with no move, loses. When both sides are down to 3, you're offered a draw; turn it down and it's a fight to the finish. 50 moves each without a removal is also a draw.",
      engine,
      progress: (e) => `${onBoard(e, 0) + e.inHand[0]}–${onBoard(e, 1) + e.inHand[1]} pieces`,
      marker: (seat, color) => piece(color, "100%"),
      renderBoard(board, session, e) {
        if (e.moveCount !== seenMove) { selected = null; pending = null; seenMove = e.moveCount; }
        const seat = e.currentPlayer;
        const removableAfter = (p) => legalMoves(e).filter((m) => m.from === p.from && m.to === p.to).map((m) => m.remove).filter((r) => r != null);
        const can = session.canHumanMove;
        let targets = new Set();
        if (can) {
          if (pending) targets = new Set(removableAfter(pending));
          else if (isPlacing(e, seat)) targets = new Set(destinations(e, null, seat));
          else if (selected != null) targets = new Set(destinations(e, selected, seat));
        }
        let hint = " ";
        if (can) {
          if (pending) hint = "Mill! Tap a piece to remove";
          else if (isPlacing(e, seat)) hint = `Place a piece (${e.inHand[seat]} left)`;
          else if (selected != null) hint = canFly(e, seat) ? "Fly to any empty point" : "Move to a highlighted point";
          else hint = canFly(e, seat) ? "Pick a piece to fly" : "Pick a piece to move";
        }
        const redraw = () => session.rerender();
        const tap = (p) => {
          if (!session.canHumanMove) return;
          if (pending) {
            if (!removableAfter(pending).includes(p)) return;
            session.play({ from: pending.from, to: pending.to, remove: p });
            return;
          }
          if (e.points[p] === seat && !isPlacing(e, seat)) { selected = selected === p ? null : p; redraw(); return; }
          if (e.points[p] != null) return;
          const from = isPlacing(e, seat) ? null : selected;
          if (!(isPlacing(e, seat) || from != null) || !destinations(e, from, seat).includes(p)) return;
          if (formsMill(e, from, p, seat) && removableAfter({ from, to: p }).length) {
            pending = { from, to: p };
            haptic(30);
            redraw();
          } else {
            session.play({ from, to: p, remove: null });
            haptic();
          }
        };
        const occupant = (p) => {
          if (pending) { if (p === pending.to) return seat; if (p === pending.from) return null; }
          return e.points[p];
        };
        const side = Math.min(window.innerWidth - 32, 500, window.innerHeight - 330);
        const step = side / 7;
        let lines = "";
        for (const l of MILLS) {
          const a = COORDS[l[0]], b = COORDS[l[2]];
          lines += `<line x1="${(a[0] + 0.5) * step}" y1="${(a[1] + 0.5) * step}" x2="${(b[0] + 0.5) * step}" y2="${(b[1] + 0.5) * step}"/>`;
        }
        const wrap = h("div", { style: { position: "relative", width: side + "px", height: side + "px" } },
          h("div", { style: { position: "absolute", inset: 0 }, html: `<svg width="${side}" height="${side}"><g stroke="rgba(128,128,128,.6)" stroke-width="3">${lines}</g></svg>` }));
        for (let p = 0; p < 24; p++) {
          const owner = occupant(p);
          const isTarget = targets.has(p);
          const isLast = e.lastMove?.to === p;
          const inner = h("div", { style: { position: "relative", width: "100%", height: "100%", display: "flex", alignItems: "center", justifyContent: "center" } },
            h("span", { style: { position: "absolute", width: step * 0.18 + "px", height: step * 0.18 + "px", borderRadius: "50%", background: "var(--text)" } }));
          if (owner != null) {
            const pc = piece(session.colorOfSeat(owner), step * 0.72 + "px");
            pc.style.position = "relative";
            pc.style.transition = "transform .2s";
            if (selected === p) pc.style.transform = "scale(1.15)";
            inner.append(pc);
            if (isTarget || isLast) {
              inner.append(h("span", { style: {
                position: "absolute", width: step * 0.86 + "px", height: step * 0.86 + "px", borderRadius: "50%",
                border: isTarget ? "3px solid var(--red)" : "2px solid rgba(128,128,128,.45)",
              } }));
            }
          } else if (isTarget) {
            inner.append(h("span", { style: { position: "relative", width: step * 0.42 + "px", height: step * 0.42 + "px", borderRadius: "50%", background: `color-mix(in srgb, ${session.colorOfSeat(seat)} 30%, transparent)` } }));
          }
          wrap.append(h("div", {
            role: "button",
            "aria-label": `Point ${p + 1}, ${owner == null ? "empty" : session.nameOfSeat(owner) + "'s piece"}`,
            style: { position: "absolute", left: COORDS[p][0] * step + "px", top: COORDS[p][1] * step + "px", width: step + "px", height: step + "px", cursor: "pointer" },
            on: { click: () => tap(p) },
          }, inner));
        }
        const hand = (s) => {
          const color = session.colorOfSeat(s);
          const left = s === session.player1Seat;
          return h("div", { style: { display: "flex", flexDirection: "column", alignItems: left ? "flex-start" : "flex-end", gap: "4px" } },
            h("div", { style: { display: "flex", gap: "3px", height: "14px" } }, Array.from({ length: e.inHand[s] }, () => piece(color, "14px"))),
            h("div.mono", { style: { fontSize: "12px", color: "var(--text2)" } }, `${e.inHand[s]} to place · ${onBoard(e, s)} on board`));
        };
        clear(board).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "14px", alignItems: "center", width: "100%" } },
          h("div", { style: { fontSize: "15px", fontWeight: 600, color: pending ? "var(--red)" : "var(--text2)", minHeight: "20px" } }, hint),
          wrap,
          h("div", { style: { display: "flex", justifyContent: "space-between", width: "100%" } }, hand(session.player1Seat), hand(1 - session.player1Seat))));

        if (isDrawOffered(e) && !offerShown) {
          offerShown = true;
          dialog("Both sides are down to 3", session.vsComputer ? "The computer will take a draw. Call it one?" : "Call it a draw?",
            [{ label: "Draw", value: true, prominent: true }, { label: "Keep Playing", value: false }], { cancel: false })
            .then((accept) => {
              offerShown = false;
              session.update((st) => (isDrawOffered(st) ? { ...st, drawOffer: accept ? "accepted" : "declined" } : st));
            });
        }
      },
    });
  },
};
