// The looks several games share: the notebook of the pencil-and-paper games,
// and the wooden table and stone pieces of the board games.
import { h } from "./ui.js";

/** -1...1, the same every time for the same numbers. */
const jitter = (seed, i) => { const x = Math.sin(seed * 12.9898 + i * 78.233) * 43758.5453; return (x - Math.floor(x)) * 2 - 1; };

// MARK: Paper

export const INK_FONT = `Noteworthy, "Bradley Hand", "Segoe Print", "Comic Sans MS", cursive`;

/** A page of squared paper with a red margin and punched holes. */
export const paperScene = () => h("div.paperscene", ["14%", "50%", "86%"].map((top) => h("i", { style: { top } })));

/** An SVG path for a line drawn by hand: never quite straight, always the same for a seed. */
export function inkPath(x1, y1, x2, y2, seed, wobble = 1.2) {
  const len = Math.hypot(x2 - x1, y2 - y1) || 1, nx = -(y2 - y1) / len, ny = (x2 - x1) / len, steps = Math.max(2, Math.floor(len / 40));
  const pt = (i) => {
    const t = i / steps, off = (i === 0 ? 0.4 : 1) * wobble * jitter(seed, i);
    return [x1 + (x2 - x1) * t + nx * off, y1 + (y2 - y1) * t + ny * off];
  };
  const f = (p) => p.map((v) => v.toFixed(1)).join(" ");
  let last = pt(0), d = `M${f(last)}`;
  for (let i = 1; i <= steps; i++) { const p = pt(i); d += `Q${f(last)} ${f([(last[0] + p[0]) / 2, (last[1] + p[1]) / 2])}`; last = p; }
  return d + `L${f(last)}`;
}

/** How a player fills a box, as SVG: Player 1 hatches one way, Player 2 crosses. */
export function pencilMark(player, x, y, size, color) {
  const a = x + size * 0.1, b = y + size * 0.1, s = size * 0.8, n = 6, lines = [];
  for (let i = 1; i < n * 2; i++) {
    const t = (i / n) * s, lo = Math.max(0, t - s), hi = Math.min(s, t);
    lines.push(inkPath(a + lo, b + hi, a + hi, b + lo, i, 0.6));
    if (player === 1) lines.push(inkPath(a + lo, b + s - hi, a + hi, b + s - lo, i + 50, 0.6));
  }
  return `<rect x="${a}" y="${b}" width="${s}" height="${s}" fill="${color}" opacity=".22"/><path d="${lines.join("")}" fill="none" stroke="${color}" stroke-opacity=".75" stroke-width="${Math.max(1.3, size * 0.035)}" stroke-linecap="round"/>`;
}

// MARK: Wood

/** Grain lines and a knot or two, as SVG. */
function grain(x, y, w, height, seed) {
  let out = "", py = y + 2;
  for (let i = 0; py < y + height; i++) {
    const sway = 3 + 2 * jitter(seed, i), phase = jitter(seed + 1, i) * 3;
    let d = "";
    for (let k = 0; k <= 12; k++) d += `${k ? "L" : "M"}${(x + (w * k) / 12).toFixed(1)} ${(py + sway * Math.sin((k / 12) * 5 + phase)).toFixed(1)}`;
    out += `<path d="${d}" fill="none" stroke="${jitter(seed + 2, i) > 0 ? "#000" : "#fff"}" stroke-opacity="${(0.065 + 0.035 * jitter(seed + 3, i)).toFixed(3)}" stroke-width="${(1.5 + 0.9 * jitter(seed + 4, i)).toFixed(1)}"/>`;
    py += 6.5 + 2.5 * jitter(seed + 5, i);
  }
  const cx = x + w * (0.5 + 0.4 * jitter(seed, 90)), cy = y + height * (0.5 + 0.3 * jitter(seed, 91));
  for (let k = 1; k <= 4; k++) out += `<ellipse cx="${cx}" cy="${cy}" rx="${k * 7}" ry="${k * 2.8}" fill="none" stroke="#000" stroke-opacity=".07" stroke-width="1.5"/>`;
  return out;
}

/** The tabletop: planks, oak by day and walnut in dark mode. */
export function woodScene() {
  let out = "";
  for (let i = 0; i < 7; i++) {
    const y = i * 120, shade = 5 + 5 * Math.abs(jitter(3, i));
    out += `<rect y="${y}" width="400" height="121" style="fill:color-mix(in srgb, light-dark(#d6ad7a, #332117), black ${shade}%)"/><g>${grain(0, y, 400, 120, i + 1)}</g><path d="M0 ${y + 1}H400" stroke="#000" stroke-opacity=".28" stroke-width="2"/>`;
  }
  return h("div", { style: { position: "absolute", inset: 0 }, html: `<svg width="100%" height="100%" viewBox="0 0 400 840" preserveAspectRatio="none">${out}</svg>` });
}

/** The slab a wooden board is cut from. Put a board's pieces inside it. */
export function woodSlab(w, height, ...children) {
  return h("div.slab", { style: { width: w + "px", height: height + "px" } },
    h("div.slabface", { html: `<svg width="${w}" height="${height}">${grain(0, 0, w, height, 11)}</svg>` }), children);
}

/** Grain for a shape of one's own. */
export const woodGrain = grain;

/** SVG for grooves cut along a path: dark inside, lit along the lower edge. */
export const groove = (d, width) => `<g fill="none" stroke-width="${width}" stroke-linecap="round"><path d="${d}" transform="translate(0 ${width * 0.3})" stroke="#fff" stroke-opacity=".28"/><path d="${d}" stroke="#331a0a" stroke-opacity=".82"/></g>`;

/** A polished stone. Each player's has its own carving as well as its own
 *  color: a ring for Player 1, a cross for Player 2. */
export function stone(player, size = "100%") {
  const carving = player === 0 ? `<circle cx="20" cy="20" r="6.8"/>` : `<path d="M13.2 13.2L26.8 26.8M26.8 13.2L13.2 26.8"/>`;
  return h("span.stone.p" + player, { style: { width: size, height: size },
    html: `<svg viewBox="0 0 40 40" width="100%" height="100%" fill="none" stroke-width="3" stroke-linecap="round"><g stroke="#fff" stroke-opacity=".45" transform="translate(0 1)">${carving}</g><g stroke="#000" stroke-opacity=".6">${carving}</g><ellipse cx="14" cy="7" rx="6.5" ry="2.8" fill="#fff" fill-opacity=".4"/></svg>` });
}
