// Ant Art: the Picture starts complete. Tapping a Lane's front Stack moves it
// to a free Waiting Area spot; each step its Ants carry off the nearest
// exposed pixel of its color until its counter runs out.
import { makeRng, rpick, rrange, rfloat } from "../core/rng.js";

export const WAITING = 5, LANES = 4;
const CONFIG = { easy: { size: 24, colors: 5, scramble: 1 }, medium: { size: 32, colors: 7, scramble: 2.5 }, hard: { size: 40, colors: 9, scramble: 4 } };
const SUBJECTS = ["🍎", "🐸", "🐙", "🌻", "🍉", "🐞", "🦊", "🐳", "🍄", "🐢", "🍓", "🐥", "🚀", "🌵", "🐝", "🍒", "🐟", "🦋", "🌈", "🐧"];
const BASE = [
  [0.90, 0.20, 0.20], [0.98, 0.55, 0.10], [0.98, 0.85, 0.15], [0.30, 0.75, 0.25], [0.10, 0.45, 0.20],
  [0.25, 0.60, 0.95], [0.15, 0.25, 0.65], [0.60, 0.35, 0.85], [0.95, 0.55, 0.75], [0.55, 0.35, 0.20],
  [0.15, 0.15, 0.15], [0.92, 0.92, 0.92], [0.60, 0.60, 0.62],
];

const dist = (a, b) => 2 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2;
const closest = (c, cands) => cands.reduce((best, i) => (dist(c, BASE[i]) < dist(c, BASE[best]) ? i : best), cands[0]);

/** Turns an emoji into a pixel Picture with at most maxColors colors (needs a DOM canvas). */
export function picture(emoji, size, maxColors) {
  const px = size * 8;
  const cv = document.createElement("canvas");
  cv.width = cv.height = px;
  const g = cv.getContext("2d", { willReadFrequently: true });
  g.textAlign = "center";
  g.textBaseline = "middle";
  g.font = `${px * 0.82}px "Apple Color Emoji","Segoe UI Emoji","Noto Color Emoji",sans-serif`;
  g.fillText(emoji, px / 2, px / 2);
  const data = g.getImageData(0, 0, px, px).data;
  let minX = px, maxX = 0, minY = px, maxY = 0;
  for (let y = 0; y < px; y++) for (let x = 0; x < px; x++) {
    if (data[(y * px + x) * 4 + 3] > 30) { minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y); }
  }
  if (minX > maxX) { minX = 0; maxX = px - 1; minY = 0; maxY = px - 1; }
  const side = Math.max(maxX - minX, maxY - minY) + 1;
  const ox = Math.floor((minX + maxX + 1 - side) / 2), oy = Math.floor((minY + maxY + 1 - side) / 2);
  const nearest = [];
  const all = BASE.map((_, i) => i);
  for (let row = 0; row < size; row++) for (let col = 0; col < size; col++) {
    let r = 0, gg = 0, b = 0, a = 0, n = 0;
    const y0 = oy + Math.floor((row * side) / size), y1 = oy + Math.floor(((row + 1) * side) / size);
    const x0 = ox + Math.floor((col * side) / size), x1 = ox + Math.floor(((col + 1) * side) / size);
    for (let y = Math.max(0, y0); y < Math.min(px, Math.max(y1, y0 + 1)); y++) {
      for (let x = Math.max(0, x0); x < Math.min(px, Math.max(x1, x0 + 1)); x++) {
        const i = (y * px + x) * 4;
        // getImageData is not premultiplied; weight by alpha like the iOS version.
        r += data[i] * data[i + 3] / 255; gg += data[i + 1] * data[i + 3] / 255; b += data[i + 2] * data[i + 3] / 255; a += data[i + 3]; n++;
      }
    }
    if (!n || a / n <= 120) { nearest.push(null); continue; }
    nearest.push(closest([r / a, gg / a, b / a], all));
  }
  const counts = new Map();
  for (const c of nearest) if (c != null) counts.set(c, (counts.get(c) || 0) + 1);
  const kept = [...counts.entries()].sort((x, y) => y[1] - x[1] || x[0] - y[0]).slice(0, maxColors).map((x) => x[0]);
  const target = nearest.map((c) => (c == null ? null : kept.indexOf(closest(BASE[c], kept))));
  return { target, palette: kept.map((i) => BASE[i]) };
}

function neighbors(i, size) {
  const r = Math.floor(i / size), c = i % size, n = [];
  if (r > 0) n.push(i - size);
  if (r < size - 1) n.push(i + size);
  if (c > 0) n.push(i - 1);
  if (c < size - 1) n.push(i + 1);
  return n;
}

function peelDepth(target, size) {
  const depth = target.map(() => Infinity);
  const queue = [];
  target.forEach((t, i) => {
    if (t == null) return;
    const n = neighbors(i, size);
    if (n.length < 4 || n.some((j) => target[j] == null)) { depth[i] = 0; queue.push(i); }
  });
  for (let h = 0; h < queue.length; h++) {
    const i = queue[h];
    for (const j of neighbors(i, size)) if (target[j] != null && depth[j] === Infinity) { depth[j] = depth[i] + 1; queue.push(j); }
  }
  return depth.map((d) => (d === Infinity ? 0 : d));
}

function deal(target, size, scramble, rng) {
  const depth = peelDepth(target, size);
  const stacks = [];
  const colors = [...new Set(target.filter((c) => c != null))].sort((a, b) => a - b);
  for (const c of colors) {
    const pixels = target.map((t, i) => (t === c ? i : -1)).filter((i) => i >= 0).sort((a, b) => depth[a] - depth[b]);
    let i = 0;
    while (i < pixels.length) {
      const left = pixels.length - i;
      let n = left <= 30 ? left : rrange(rng, 8, 30);
      if (left - n >= 1 && left - n < 8) n = left - 8;
      let key = 0;
      for (let k = i; k < i + n; k++) key += depth[pixels[k]];
      stacks.push([{ color: c, count: n }, key / n + rfloat(rng, 0, Math.max(scramble, 0.001))]);
      i += n;
    }
  }
  stacks.sort((a, b) => a[1] - b[1]);
  const lanes = [...Array(LANES)].map(() => []);
  stacks.forEach(([s], i) => lanes[i % LANES].push(s));
  return lanes;
}

export function create(difficulty, seed) {
  const rng = makeRng(seed);
  const c = CONFIG[difficulty];
  const subject = rpick(rng, SUBJECTS);
  const pic = picture(subject, c.size, c.colors);
  const e = { difficulty, subject, size: c.size, palette: pic.palette, target: pic.target, removed: pic.target.map((t) => t == null), waiting: Array(WAITING).fill(null), taps: 0, lanes: [] };
  let noise = c.scramble, tries = 0;
  for (;;) {
    e.lanes = deal(e.target, e.size, noise, rng);
    if (solvedGreedily(e)) return e;
    if (++tries % 4 === 0) noise /= 2;
  }
}

export const pixelsLeft = (e) => e.removed.reduce((n, r) => n + (r ? 0 : 1), 0);
export const isWon = (e) => pixelsLeft(e) === 0;
export function isExposed(e, i) {
  if (e.removed[i]) return false;
  const s = e.size, r = Math.floor(i / s), c = i % s;
  if (r === 0 || c === 0 || r === s - 1 || c === s - 1) return true;
  return e.removed[i - 1] || e.removed[i + 1] || e.removed[i - s] || e.removed[i + s];
}
export const canWork = (e, color) => e.target.some((t, i) => t === color && isExposed(e, i));
export const isLost = (e) => !isWon(e) && e.waiting.every((w) => w != null) && e.waiting.every((w) => !canWork(e, w.color));
export const isFinished = (e) => isWon(e) || isLost(e);
export const hasFreeSpot = (e) => e.waiting.includes(null);
export const isWorking = (e) => e.waiting.some((w) => w && canWork(e, w.color));
export const canTap = (e, lane) => !isFinished(e) && hasFreeSpot(e) && e.lanes[lane]?.length > 0;

export function tap(e, lane) {
  if (!canTap(e, lane)) return null;
  const spot = e.waiting.indexOf(null);
  e.waiting[spot] = e.lanes[lane].shift();
  e.taps++;
  return spot;
}

/** Every Stack in the Waiting Area sends one Ant; returns the takes. */
export function step(e) {
  if (isFinished(e)) return [];
  const takes = [];
  e.waiting.forEach((stack, spot) => {
    if (!stack) return;
    const ax = ((spot + 0.5) * e.size) / WAITING, ay = e.size + 2;
    let best = -1, bd = Infinity;
    for (let i = 0; i < e.target.length; i++) {
      if (e.target[i] !== stack.color || !isExposed(e, i)) continue;
      const d = ((i % e.size) + 0.5 - ax) ** 2 + (Math.floor(i / e.size) + 0.5 - ay) ** 2;
      if (d < bd) { bd = d; best = i; }
    }
    if (best < 0) return;
    e.removed[best] = true;
    takes.push({ spot, pixel: best, color: stack.color });
    stack.count--;
    if (stack.count === 0) e.waiting[spot] = null;
  });
  return takes;
}

function greedyTap(e) {
  if (!hasFreeSpot(e)) return null;
  const exposed = new Map();
  e.target.forEach((t, i) => { if (isExposed(e, i)) exposed.set(t, (exposed.get(t) || 0) + 1); });
  const working = new Set(e.waiting.filter(Boolean).map((w) => w.color));
  const options = e.lanes.map((_, i) => i).filter((l) => canTap(e, l) && (exposed.get(e.lanes[l][0].color) || 0) > 0);
  const fresh = options.filter((l) => !working.has(e.lanes[l][0].color));
  const pool = fresh.length ? fresh : options;
  if (!pool.length) return null;
  return pool.reduce((b, l) => ((exposed.get(e.lanes[l][0].color) > exposed.get(e.lanes[b][0].color)) ? l : b), pool[0]);
}

function solvedGreedily(src) {
  const e = { ...src, removed: src.removed.slice(), waiting: src.waiting.map((w) => w && { ...w }), lanes: src.lanes.map((l) => l.map((s) => ({ ...s }))) };
  for (let g = 0; g < 100000 && !isFinished(e); g++) {
    const lane = greedyTap(e);
    if (lane != null) tap(e, lane);
    else if (isWorking(e)) step(e);
    else {
      const any = e.lanes.findIndex((_, l) => canTap(e, l));
      if (any >= 0) tap(e, any); else break;
    }
  }
  return isWon(e);
}
