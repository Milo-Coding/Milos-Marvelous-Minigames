// Single-player Sudoku. Cells are 0..<81, row-major; 0 means empty.
import { pauseMenu, toyButton } from "../core/menus.js";
import { h, clear } from "../core/ui.js";
import { saves, times, prefs, cap, clockText, plural } from "../core/store.js";
import { optionCard, sceneView, startView, toyPicker } from "../core/rungame.js";
import { INK_FONT, inkPath, paperScene } from "../core/themes.js";
import { sound } from "../core/sound.js";
import { makeRng, rshuffle } from "../core/rng.js";

const ID = "sudoku";
const TARGET_CLUES = { easy: 40, medium: 32, hard: 26, expert: 24 };
const LEVELS = Object.keys(TARGET_CLUES), TINT = "#385cc7";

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

/** All 9 rows, 9 columns and 9 boxes. */
const GROUPS = [...Array(9).keys()].flatMap((i) => {
  const nine = [...Array(9).keys()], corner = Math.floor(i / 3) * 27 + (i % 3) * 3;
  return [nine.map((k) => i * 9 + k), nine.map((k) => k * 9 + i), nine.map((k) => corner + Math.floor(k / 3) * 9 + (k % 3))];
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

/** Whether a puzzle falls to the two easiest steps, over and over: a cell with
 *  one digit left, or a digit with one cell left in a row, column or box. */
export function yieldsToSingles(givens) {
  const g = givens.slice();
  const step = () => {
    const masks = g.map((v, i) => (v ? 0 : candidates(g, i)));
    const only = masks.findIndex((m) => popcount(m) === 1);
    if (only >= 0) { g[only] = Math.log2(masks[only]); return true; }
    for (const group of GROUPS) for (let d = 1; d <= 9; d++) {
      const spots = group.filter((c) => masks[c] & (1 << d));
      if (spots.length === 1) { g[spots[0]] = d; return true; }
    }
    return false;
  };
  while (g.includes(0)) if (!step()) return false;
  return true;
}

/** Builds a puzzle with exactly one solution. Same seed -> same puzzle. An
 *  Expert puzzle can't be solved by looking for single digits alone. */
export function generate(difficulty, seed) {
  const rng = makeRng(seed);
  for (;;) {
    const puzzle = dig(difficulty, rng);
    if (difficulty !== "expert" || !yieldsToSingles(puzzle.givens)) return puzzle;
  }
}

function dig(difficulty, rng) {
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
  return { difficulty, givens: grid.slice(), solution, values: grid.slice(), notes: Array.from({ length: 81 }, () => []), mistakes: 0, history: [] };
}

const isFinished = (e) => e.values.every((v, i) => v === e.solution[i]);
const isGiven = (e, c) => e.givens[c] !== 0;
const hasConflict = (e, c) => e.values[c] !== 0 && PEERS[c].some((p) => e.values[p] === e.values[c]);
const correctCount = (e, d) => e.values.reduce((n, v, i) => n + (v === d && e.solution[i] === d ? 1 : 0), 0);

export function applyMove(e, move) {
  if (isFinished(e) || isGiven(e, move.cell)) return false;
  const c = move.cell, values = e.values.slice(), notes = e.notes.slice();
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
  // What the move changed, for Undo.
  const changes = values.flatMap((v, i) => (v !== e.values[i] || String(notes[i]) !== String(e.notes[i]) ? [[i, v, notes[i]]] : []));
  if (changes.length) (e.history ??= []).push(changes);
  return true;
}
/** Takes back the last move. Its mistake still counts. */
export function undo(e) {
  for (const [i, v, n] of e.history?.pop() ?? []) { e.values[i] = v; e.notes[i] = n; }
}
/** The rows, columns and boxes through a cell that are now filled in right. */
const completedGroups = (e, cell) => GROUPS.filter((g) => g.includes(cell) && g.every((c) => e.values[c] === e.solution[c]));

const RULES = `Fill the grid so that every row, every column and every 3×3 box holds each digit from 1 to 9 once. Every puzzle has exactly one solution.

• Tap a cell, then a digit. Tap the same digit again to take it out.
• Turn on Notes to pencil in the digits a cell could still be.
• A wrong digit turns red and counts as a mistake, even if you undo it.

Each difficulty keeps your fastest time. Expert puzzles can't be solved by looking for single digits alone.`;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, glow = null, isNewBest = false, resultTimer = 0;
    let selected = null, notesMode = false, paused = false, pausedByUser = false;
    let accumulated = 0, runningSince = null, timer = null;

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
    ctx.onCleanup(() => { if (engine) { stopClock(); paused = true; persist(); } clearInterval(timer); clearTimeout(resultTimer); document.removeEventListener("keydown", onKey); });

    function start(e, el, p) {
      engine = e;
      selected = e.values.indexOf(0);
      if (selected < 0) selected = null;
      notesMode = false;
      accumulated = el;
      paused = p; pausedByUser = p;
      runningSince = p || isFinished(e) ? null : Date.now();
      glow = null;
      isNewBest = false;
      render();
    }

    function newGame(d) {
      saves.delete(ID);
      ctx.setActions([]);
      clear(root).append(sceneView(paperScene), h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Writing a puzzle…"));
      setTimeout(() => {
        if (!root.isConnected) return;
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
      const { mistakes } = engine;
      if (!applyMove(engine, move)) return;
      const groups = move.type === "place" && engine.mistakes === mistakes ? completedGroups(engine, move.cell) : [];
      glow = groups.length ? new Set(groups.flat()) : null;
      if (engine.mistakes > mistakes) sound.play("bump"); else if (glow) sound.pop(groups.length + 2); else sound.play("tap");
      if (isFinished(engine)) {
        stopClock();
        isNewBest = times.record(Math.floor(elapsed()), ID, engine.difficulty);
        resultTimer = setTimeout(winCard, 900);
      }
      persist();
      render();
    }
    function takeBack() {
      if (paused || isFinished(engine) || !engine.history?.length) return;
      undo(engine);
      sound.play("whoosh");
      persist();
      render();
    }
    function onKey(e) {
      if (!engine || paused) return;
      if (e.key >= "1" && e.key <= "9") enter(+e.key);
      else if (e.key === "Backspace" || e.key === "Delete" || e.key === "0") { if (selected != null) act({ type: "clear", cell: selected }); }
      else if (e.key === "u" || (e.key === "z" && (e.metaKey || e.ctrlKey))) takeBack();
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
      const saved = saves.load(ID), d = prefs.get(ID + ".difficulty", "easy"), best = times.fastest(ID, d);
      startView(root, { id: ID, tint: TINT, rules: RULES, scene: sceneView(paperScene),
        saved: saved && `${cap(saved.engine.difficulty)} · ${clockText(saved.elapsed)}`,
        onResume: () => start(saved.engine, saved.elapsed, saved.pausedByUser), onPlay: () => newGame(d),
        options: optionCard("Difficulty", best != null ? `Fastest ${cap(d)}: ${clockText(best)}` : `No ${cap(d)} puzzle solved yet.`,
          toyPicker(ID + ".difficulty", LEVELS.map((v) => ({ value: v, label: cap(v) })), "easy", TINT, picker)) });
    }

    function winCard() {
      const e = engine, best = times.fastest(ID, e.difficulty);
      const close = () => { removeEventListener("hashchange", close); ov.remove(); };
      const ov = h("div.overlay", h("div.toycard", h("h2", "Solved!"), isNewBest && h("div.bestbadge", "👑 New Best!"),
        h("div.bigscore.mono", { style: { color: TINT } }, clockText(Math.floor(elapsed()))),
        h("p", [cap(e.difficulty), plural(e.mistakes, "mistake"), !isNewBest && `Best ${clockText(best)}`].filter(Boolean).join(" · ")),
        toyButton("+ New Puzzle", () => { close(); newGame(e.difficulty); }, { kind: "main", tint: TINT }), toyButton("⌂ Done", () => { close(); engine = null; render(); })));
      addEventListener("hashchange", close);
      root.append(ov);
      sound.play("win");
    }

    let clockEl;
    function playing() {
      const e = engine;
      ctx.setActions(canPause() && !paused ? [{ label: "❚❚", onClick: () => pause(true) }] : []);
      const side = Math.min(window.innerWidth - 32, 528, window.innerHeight - 270);
      const cs = side / 9;
      clockEl = h("span", "🕒 " + clockText(Math.floor(elapsed())));
      const board = h("div", { style: { background: "var(--paper)", boxShadow: "0 3px 8px rgba(0,0,0,.25)", position: "relative", width: side + "px", height: side + "px", margin: "0 auto" } });
      const sel = selected;
      for (let i = 0; i < 81; i++) {
        const v = e.values[i], given = isGiven(e, i);
        const wrong = v !== 0 && !given && v !== e.solution[i];
        let bg = (Math.floor(i / 27) + Math.floor((i % 9) / 3)) % 2 ? "color-mix(in srgb, var(--print) 4%, transparent)" : "transparent";
        if (sel != null) {
          if (sel === i) bg = "var(--highlighter)";
          else if (e.values[sel] !== 0 && v === e.values[sel]) bg = "color-mix(in srgb, var(--highlighter) 50%, transparent)";
          else if (PEERS[sel].includes(i)) bg = "color-mix(in srgb, var(--print) 9%, transparent)";
        }
        const cell = h("div", {
          role: "button",
          "aria-label": `Row ${Math.floor(i / 9) + 1}, column ${i % 9 + 1}, ${v === 0 ? "empty" : v}${given ? ", given" : wrong ? ", wrong" : ""}`,
          style: {
            position: "absolute", left: (i % 9) * cs + "px", top: Math.floor(i / 9) * cs + "px", width: cs + "px", height: cs + "px",
            background: bg, display: "flex", alignItems: "center", justifyContent: "center", cursor: "pointer",
            fontFamily: given ? `ui-serif, "Times New Roman", serif` : INK_FONT, fontSize: cs * (given ? 0.6 : 0.66) + "px", fontWeight: given ? 600 : 700, lineHeight: 1,
            color: wrong || (given && hasConflict(e, i)) ? "var(--redink)" : given ? "var(--print)" : "var(--ink)",
          },
          on: { click: () => { selected = i; render(); } },
        });
        if (glow?.has(i)) cell.animate([{ backgroundColor: "rgba(52,199,89,.55)" }, {}], 900);
        if (v) cell.textContent = v;
        else if (e.notes[i].length) {
          const g = h("div", { style: { display: "grid", gridTemplateColumns: "repeat(3, 1fr)", width: "100%", height: "100%", padding: "2px", fontFamily: "ui-rounded, system-ui", fontSize: cs * 0.25 + "px", color: "var(--text2)", fontWeight: 500 } });
          for (let d = 1; d <= 9; d++) g.append(h("div.center", e.notes[i].includes(d) ? String(d) : ""));
          cell.append(g);
        }
        if (wrong) cell.append(h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none" }, html: `<svg width="${cs}" height="${cs}"><path d="${inkPath(cs * 0.2, cs * 0.78, cs * 0.8, cs * 0.24, i)}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>` }));
        board.append(cell);
      }
      let lines = "";
      for (let k = 0; k <= 9; k++) {
        const p = k * cs, style = k % 3 === 0 ? `stroke-opacity=".9" stroke-width="2.5"` : `stroke-opacity=".28" stroke-width="1"`;
        lines += `<path d="${inkPath(p, 0, p, side, k, 0.7)}${inkPath(0, p, side, p, k + 20, 0.7)}" ${style}/>`;
      }
      board.append(h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none" }, html: `<svg width="${side}" height="${side}" fill="none" stroke="var(--print)" stroke-linecap="round" style="overflow:visible">${lines}</svg>` }));

      glow = null;

      const digits = h("div", { style: { display: "flex", gap: "5px" } });
      for (let d = 1; d <= 9; d++) {
        const left = 9 - correctCount(e, d);
        digits.append(h("button.digit" + (notesMode ? ".notes" : ""), { disabled: !left, "aria-label": `${notesMode ? "Note " : ""}${d}, ${left} left`, on: { click: () => enter(d) } }, String(d), h("small", String(left))));
      }
      const undoButton = toyButton("↩︎ Undo", takeBack);
      undoButton.disabled = !e.history?.length;
      clear(root).append(sceneView(paperScene), h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } },
        h("div.hud.mono", { style: { fontWeight: 700 } }, h("span", { style: { color: e.mistakes ? "var(--redink)" : "var(--text2)" } }, "✕ " + plural(e.mistakes, "mistake")), h("span", cap(e.difficulty)), clockEl),
        board,
        h("div", { style: { display: "flex", gap: "10px" } }, undoButton,
          toyButton("⌫ Erase", () => { if (!paused && selected != null) act({ type: "clear", cell: selected }); }),
          toyButton("✎ Notes", () => { notesMode = !notesMode; render(); }, { kind: notesMode ? "main" : "plain", tint: TINT })),
        digits));
      if (paused && canPause()) {
        pauseMenu(root, { tint: TINT,
          summary: `${cap(e.difficulty)} · ${e.values.filter(Boolean).length} of 81 filled`, rules: RULES, onResume: resume,
          onRestart: () => start({ ...e, values: e.givens.slice(), notes: e.givens.map(() => []), mistakes: 0, history: [] }, 0, false), restartLosesRun: true,
        });
      }
    }

    function render() {
      if (engine) playing();
      else picker();
    }
    timer = setInterval(() => { if (clockEl && engine && !paused) clockEl.textContent = "🕒 " + clockText(Math.floor(elapsed())); }, 1000);
    render();
  },
};
