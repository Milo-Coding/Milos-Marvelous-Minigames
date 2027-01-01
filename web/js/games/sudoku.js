// Single-player Sudoku. Cells are 0..<81, row-major; 0 means empty.
import { pauseMenu } from "../core/menus.js";
import { h, clear, confirmDestructive, dialog, overlayCard } from "../core/ui.js";
import { saves, cap, plural } from "../core/store.js";
import { makeRng, rshuffle } from "../core/rng.js";

const ID = "sudoku";
const TARGET_CLUES = { easy: 40, medium: 32, hard: 26 };

const PEERS = [...Array(81).keys()].map((cell) => {
  const r = Math.floor(cell / 9), c = cell % 9, br = Math.floor(r / 3) * 3, bc = Math.floor(c / 3) * 3;
  const set = new Set();
  for (let i = 0; i < 9; i++) {
    set.add(r * 9 + i);
    set.add(i * 9 + c);
    set.add((br + Math.floor(i / 3)) * 9 + bc + (i % 3));
  }
  set.delete(cell);
  return [...set].sort((a, b) => a - b);
});

function candidates(g, cell) {
  let used = 0;
  for (const p of PEERS[cell]) used |= 1 << g[p];
  return ~used & 0b1111111110;
}
function fill(g, rng) {
  const cell = g.indexOf(0);
  if (cell < 0) return true;
  const mask = candidates(g, cell);
  for (const d of rshuffle(rng, [1, 2, 3, 4, 5, 6, 7, 8, 9])) {
    if (!(mask & (1 << d))) continue;
    g[cell] = d;
    if (fill(g, rng)) return true;
  }
  g[cell] = 0;
  return false;
}
const popcount = (m) => { let n = 0; while (m) { m &= m - 1; n++; } return n; };
function countSolutions(grid, limit) {
  const g = grid.slice();
  let count = 0;
  const search = () => {
    let best = -1, bestMask = 0, bestCount = 10;
    for (let i = 0; i < 81; i++) {
      if (g[i]) continue;
      const m = candidates(g, i), n = popcount(m);
      if (n === 0) return;
      if (n < bestCount) { best = i; bestMask = m; bestCount = n; if (n === 1) break; }
    }
    if (best < 0) { count++; return; }
    for (let d = 1; d <= 9; d++) {
      if (!(bestMask & (1 << d))) continue;
      g[best] = d;
      search();
      if (count >= limit) break;
    }
    g[best] = 0;
  };
  search();
  return count;
}

/** Builds a puzzle with exactly one solution. Same seed -> same puzzle. */
export function generate(difficulty, seed) {
  const rng = makeRng(seed);
  const grid = Array(81).fill(0);
  fill(grid, rng);
  const solution = grid.slice();
  let clues = 81;
  for (const cell of rshuffle(rng, [...Array(81).keys()])) {
    if (clues <= TARGET_CLUES[difficulty]) break;
    const saved = grid[cell];
    grid[cell] = 0;
    if (countSolutions(grid, 2) === 1) clues--;
    else grid[cell] = saved;
  }
  return { difficulty, givens: grid.slice(), solution, values: grid.slice(), notes: Array.from({ length: 81 }, () => []), mistakes: 0 };
}

const isFinished = (e) => e.values.every((v, i) => v === e.solution[i]);
const isGiven = (e, c) => e.givens[c] !== 0;
const hasConflict = (e, c) => e.values[c] !== 0 && PEERS[c].some((p) => e.values[p] === e.values[c]);
const correctCount = (e, d) => e.values.reduce((n, v, i) => n + (v === d && e.solution[i] === d ? 1 : 0), 0);
const hasProgress = (e) => !isFinished(e) && (e.values.some((v, i) => v !== e.givens[i]) || e.mistakes > 0 || e.notes.some((n) => n.length));

function applyMove(e, move) {
  if (isFinished(e) || isGiven(e, move.cell)) return false;
  const c = move.cell;
  if (move.type === "place") {
    e.values[c] = move.digit;
    e.notes[c] = [];
    if (move.digit === e.solution[c]) for (const p of PEERS[c]) e.notes[p] = e.notes[p].filter((d) => d !== move.digit);
    else e.mistakes++;
  } else if (move.type === "clear") {
    e.values[c] = 0;
    e.notes[c] = [];
  } else {
    if (e.values[c] !== 0) return false;
    const n = e.notes[c];
    e.notes[c] = n.includes(move.digit) ? n.filter((d) => d !== move.digit) : [...n, move.digit].sort();
  }
  return true;
}

const fmt = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

const RULES = `Fill the grid so that every row, every column and every 3×3 box holds each digit from 1 to 9 once. Every puzzle has exactly one solution.

Tap a cell, then a digit. Turn on Notes to pencil in the digits a cell could still be.`;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID);
    let selected = null, notesMode = false, paused = false, pausedByUser = false;
    let accumulated = 0, runningSince = null, timer = null, winShown = false;

    const elapsed = () => accumulated + (runningSince ? (Date.now() - runningSince) / 1000 : 0);
    const persist = () => {
      if (!engine) return;
      if (isFinished(engine)) saves.delete(ID);
      else saves.save(ID, { engine, elapsed: elapsed(), pausedByUser });
    };
    const stopClock = () => { accumulated = elapsed(); runningSince = null; };
    const canPause = () => engine && !isFinished(engine);
    const pause = (byUser) => {
      if (!canPause()) return;
      stopClock();
      if (!paused || byUser) pausedByUser = byUser;
      paused = true;
      persist();
      render();
    };
    const resume = () => {
      if (!paused || !canPause()) return;
      paused = false; pausedByUser = false; runningSince = Date.now();
      persist();
      render();
    };
    ctx.onHide(() => { if (engine) pause(pausedByUser); });
    ctx.onCleanup(() => { if (engine) { stopClock(); paused = true; persist(); } clearInterval(timer); document.removeEventListener("keydown", onKey); });

    function start(e, el, p) {
      engine = e;
      selected = e.values.indexOf(0);
      if (selected < 0) selected = null;
      notesMode = false;
      accumulated = el;
      paused = p; pausedByUser = p;
      runningSince = p || isFinished(e) ? null : Date.now();
      winShown = false;
      render();
    }

    async function newGame(d) {
      if (engine ? hasProgress(engine) : pending && hasProgress(pending.engine)) {
        if (!(await confirmDestructive("Abandon current game?", `Start New ${cap(d)} Game`, "Your progress on the current puzzle will be lost."))) return;
      }
      pending = null;
      saves.delete(ID);
      clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Generating puzzle…"));
      setTimeout(() => {
        start(generate(d, (Math.random() * 2 ** 32) >>> 0), 0, false);
        persist();
      }, 30);
    }

    function enter(d) {
      if (paused || !engine || selected == null || isGiven(engine, selected)) return;
      let move;
      if (notesMode) move = { type: "note", cell: selected, digit: d };
      else if (engine.values[selected] === d) move = { type: "clear", cell: selected };
      else move = { type: "place", cell: selected, digit: d };
      act(move);
    }
    function act(move) {
      if (!applyMove(engine, move)) return;
      if (isFinished(engine)) stopClock();
      persist();
      render();
    }
    function onKey(e) {
      if (!engine || paused) return;
      if (e.key >= "1" && e.key <= "9") enter(+e.key);
      else if (e.key === "Backspace" || e.key === "Delete" || e.key === "0") { if (selected != null) act({ type: "clear", cell: selected }); }
      else if (e.key === "n" || e.key === "N") { notesMode = !notesMode; render(); }
      else if (e.key.startsWith("Arrow")) {
        const s = selected ?? 0;
        const r = Math.floor(s / 9), c = s % 9;
        const [dr, dc] = { ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1] }[e.key];
        selected = ((r + dr + 9) % 9) * 9 + ((c + dc + 9) % 9);
        e.preventDefault();
        render();
      }
    }
    document.addEventListener("keydown", onKey);

    function picker() {
      ctx.setActions([]);
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "16px", paddingTop: "40px" } },
        h("div", { style: { fontSize: "56px" } }, "🔢"),
        pending
          ? [h("button.btn.prominent", { style: { background: "var(--green)", width: "240px", padding: "12px" }, on: { click: () => { const p = pending; pending = null; start(p.engine, p.elapsed, p.pausedByUser); } } },
            h("div", "Resume"), h("div", { style: { fontSize: "12px", fontWeight: 400 } }, `${cap(pending.engine.difficulty)} · ${fmt(Math.floor(pending.elapsed))}`)),
          h("div", { style: { color: "var(--text2)", fontSize: "15px" } }, "or start a new game")]
          : h("div", { style: { fontSize: "22px", fontWeight: 700 } }, "Choose a difficulty"),
        ["easy", "medium", "hard"].map((d) => h("button.btn.prominent", { style: { width: "240px", padding: "12px" }, on: { click: () => newGame(d) } }, cap(d)))));
    }

    let clockEl;
    function playing() {
      const e = engine;
      ctx.setActions([
        canPause() && !paused && { label: "❚❚", onClick: () => pause(true) },
        { label: "New", onClick: async () => {
          const d = await dialog("New Game", null, ["easy", "medium", "hard"].map((x) => ({ label: cap(x), value: x })));
          if (d) newGame(d);
        } },
      ].filter(Boolean));
      const side = Math.min(window.innerWidth - 32, 528, window.innerHeight - 290);
      const cs = side / 9;
      clockEl = h("span", fmt(Math.floor(elapsed())));
      const board = h("div", { style: { position: "relative", width: side + "px", height: side + "px", margin: "0 auto" } });
      const sel = selected;
      for (let i = 0; i < 81; i++) {
        const v = e.values[i], given = isGiven(e, i);
        const wrong = v !== 0 && !given && v !== e.solution[i];
        let bg = "transparent";
        if (sel != null) {
          if (sel === i) bg = "color-mix(in srgb, var(--accent) 35%, transparent)";
          else if (e.values[sel] !== 0 && v === e.values[sel]) bg = "color-mix(in srgb, var(--accent) 20%, transparent)";
          else if (PEERS[sel].includes(i)) bg = "rgba(128,128,128,.12)";
        }
        const cell = h("div", {
          role: "button",
          "aria-label": `Row ${Math.floor(i / 9) + 1}, column ${i % 9 + 1}, ${v === 0 ? "empty" : v}${given ? ", given" : ""}`,
          style: {
            position: "absolute", left: (i % 9) * cs + "px", top: Math.floor(i / 9) * cs + "px", width: cs + "px", height: cs + "px",
            background: bg, display: "flex", alignItems: "center", justifyContent: "center", cursor: "pointer",
            fontFamily: "ui-rounded, system-ui", fontSize: cs * 0.6 + "px", fontWeight: given ? 700 : 400,
            color: hasConflict(e, i) || wrong ? "var(--red)" : given ? "var(--text)" : "var(--accent)",
          },
          on: { click: () => { selected = i; render(); } },
        });
        if (v) cell.textContent = v;
        else if (e.notes[i].length) {
          const g = h("div", { style: { display: "grid", gridTemplateColumns: "repeat(3, 1fr)", width: "100%", height: "100%", padding: "2px", fontSize: cs * 0.22 + "px", color: "var(--text2)", fontWeight: 400 } });
          for (let d = 1; d <= 9; d++) g.append(h("div.center", e.notes[i].includes(d) ? String(d) : ""));
          cell.append(g);
        }
        board.append(cell);
      }
      let lines = "";
      for (let k = 0; k <= 9; k++) {
        const p = Math.min(side - 1, Math.max(1, k * cs));
        const st = k % 3 === 0 ? `stroke-opacity=".9" stroke-width="2"` : `stroke-opacity=".25" stroke-width=".5"`;
        lines += `<line x1="${p}" y1="0" x2="${p}" y2="${side}" ${st}/><line x1="0" y1="${p}" x2="${side}" y2="${p}" ${st}/>`;
      }
      board.append(h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none" }, html: `<svg width="${side}" height="${side}" stroke="currentColor">${lines}</svg>` }));

      const digits = h("div", { style: { display: "flex", gap: "6px" } });
      for (let d = 1; d <= 9; d++) {
        const done = correctCount(e, d) === 9;
        digits.append(h("button.btn", {
          disabled: done, "aria-label": notesMode ? `Note ${d}` : String(d),
          style: { flex: 1, minHeight: "48px", fontSize: "22px", padding: 0, opacity: done ? 0.3 : 1 },
          on: { click: () => enter(d) },
        }, String(d)));
      }
      const controls = h("div", { style: { display: "flex", flexDirection: "column", gap: "12px" } },
        h("div.toolbar-row", { style: { gap: "24px" } },
          h("button.btn", { on: { click: () => { if (!paused && selected != null) act({ type: "clear", cell: selected }); } } }, "⌫ Erase"),
          h("button.btn" + (notesMode ? ".prominent" : ""), { on: { click: () => { notesMode = !notesMode; render(); } } }, notesMode ? "✎ Notes On" : "✎ Notes Off")),
        digits);
      const playArea = h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", position: "relative" } },
        h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } }, board, controls));
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } },
        h("div.hud.mono", { style: { color: "var(--text2)", fontSize: "15px", fontWeight: 500 } }, h("span", cap(e.difficulty)), clockEl, h("span", `Mistakes: ${e.mistakes}`)),
        playArea));
      if (paused && canPause()) {
        pauseMenu(root, {
          summary: `${cap(e.difficulty)} · ${e.values.filter(Boolean).length} of 81 filled`, rules: RULES, onResume: resume,
          onRestart: () => start({ ...e, values: e.givens.slice(), notes: e.givens.map(() => []), mistakes: 0 }, 0, false), restartLosesRun: true,
        });
      }
      if (isFinished(e)) {
        winShown = true;
        const card = overlayCard(root, h("h2", "Solved!"),
          h("p", `${cap(e.difficulty)} · ${fmt(Math.floor(elapsed()))} · ${plural(e.mistakes, "mistake")}`),
          h("button.btn.prominent", { on: { click: () => newGame(e.difficulty) } }, "Play Again"));
        card.classList.add("clear");
      }
    }

    function render() {
      if (engine) playing();
      else picker();
    }
    timer = setInterval(() => { if (clockEl && engine && !paused) clockEl.textContent = fmt(Math.floor(elapsed())); }, 1000);
    render();
  },
};
