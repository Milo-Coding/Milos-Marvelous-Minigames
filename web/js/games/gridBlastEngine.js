// Grid Blast's rules: pieces from the Tray go onto an 8x8 grid; full rows and
// columns clear. Pieces never turn. Ends when nothing in the Tray fits.
import { makeRng, randomSeed, rnext, rint } from "../core/rng.js";

export const SIZE = 8, TRAY = 3;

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
/** How often a family is dealt. The mix is the same all run. */
const weight = (f) => (f.cellCount === 1 ? 0.6 : 1);

export function fits(e, p, r0, c0) {
  return p.cells.every(([r, c]) => r0 + r >= 0 && r0 + r < SIZE && c0 + c >= 0 && c0 + c < SIZE && e.grid[r0 + r][c0 + c] == null);
}
export function fitsAnywhere(e, p) {
  for (let r = 0; r <= SIZE - p.height; r++) for (let c = 0; c <= SIZE - p.width; c++) if (fits(e, p, r, c)) return true;
  return false;
}
export const hasMove = (e) => e.tray.some((p) => p && fitsAnywhere(e, p));
export function wouldClear(e, p, r0, c0) {
  if (!fits(e, p, r0, c0)) return { rows: [], cols: [] };
  const f = e.grid.map((row) => row.map((x) => x != null));
  for (const [r, c] of p.cells) f[r0 + r][c0 + c] = true;
  return { rows: [...Array(SIZE).keys()].filter((r) => f[r].every(Boolean)), cols: [...Array(SIZE).keys()].filter((c) => f.every((row) => row[c])) };
}
function randomPiece(e) {
  const ws = FAMILIES.map((f) => weight(f));
  let pick = rnext(e.rng) * ws.reduce((a, b) => a + b, 0);
  let fam = FAMILIES[0];
  for (let i = 0; i < FAMILIES.length; i++) { if (pick < ws[i]) { fam = FAMILIES[i]; break; } pick -= ws[i]; }
  return fam.turns[rint(e.rng, fam.turns.length)];
}
/** Deals 3 new pieces, whether or not they fit. */
function dealTray(e) { e.tray = [...Array(TRAY)].map(() => randomPiece(e)); }

export function create(seed = randomSeed()) {
  const e = { rng: makeRng(seed), grid: [...Array(SIZE)].map(() => Array(SIZE).fill(null)), tray: [], score: 0, streak: 0, placements: 0, linesCleared: 0 };
  dealTray(e);
  return e;
}
export const restarted = () => create();
export const isFinished = (e) => !hasMove(e);
export const hasStarted = (e) => e.placements > 0;

export function place(e, i, r0, c0) {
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
