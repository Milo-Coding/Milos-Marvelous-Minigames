// One glossy toy block, shared by Grid Blast and Stack Fall.
import { h, roundRect } from "../core/ui.js";

export const PALETTE = [
  [0.96, 0.36, 0.40], [1.00, 0.62, 0.22], [0.99, 0.82, 0.24], [0.52, 0.84, 0.30],
  [0.20, 0.74, 0.62], [0.30, 0.70, 0.98], [0.38, 0.45, 0.95], [0.66, 0.44, 0.95],
  [0.95, 0.45, 0.80], [0.98, 0.52, 0.30], [0.36, 0.82, 0.86], [0.78, 0.62, 0.98],
].map(([r, g, b]) => `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`);

export const blockColor = (i) => PALETTE[i % PALETTE.length];

/** A dark lip below, a rounded face and a shine. */
export function drawBlock(ctx, x, y, size, color, alpha = 1) {
  const m = size * 0.03, w = size - 2 * m, tall = w * 0.88;
  ctx.save();
  ctx.globalAlpha *= alpha;
  ctx.fillStyle = color;
  const part = (px, py, pw, ph, r, tone) => {
    roundRect(ctx, px, py, pw, ph, r);
    ctx.fillStyle = color;
    ctx.fill();
    if (tone) { ctx.fillStyle = tone; ctx.fill(); }
  };
  part(x + m, y + m, w, w, size * 0.24, "rgba(0,0,0,.38)");
  const g = ctx.createLinearGradient(0, y + m, 0, y + m + tall);
  g.addColorStop(0, "rgba(255,255,255,.22)");
  g.addColorStop(1, "rgba(255,255,255,0)");
  part(x + m, y + m, w, tall, size * 0.24, g);
  const p = size * 0.17;
  part(x + m + p, y + m + p, w - 2 * p, tall - 2 * p, size * 0.12, "rgba(0,0,0,.1)");
  roundRect(ctx, x + m + size * 0.12, y + m + size * 0.07, w - size * 0.24, size * 0.16, size * 0.08);
  ctx.fillStyle = "rgba(255,255,255,.55)";
  ctx.fill();
  ctx.restore();
}

/** A bright wall with big soft toy blocks on it, out of focus. */
export function toyRoom(tint) {
  const spots = [[8, 14, 90, -14, 0], [92, 10, 120, 18, 2], [96, 48, 80, -20, 7], [2, 56, 110, 12, 5], [14, 92, 130, 20, 3], [88, 88, 100, -10, 8]];
  return h("div", { style: { position: "absolute", inset: 0, background: `linear-gradient(light-dark(color-mix(in srgb, ${tint} 38%, white), color-mix(in srgb, ${tint} 40%, black)), light-dark(color-mix(in srgb, ${tint} 16%, white), color-mix(in srgb, ${tint} 20%, black)))` } },
    spots.map(([x, y, side, turn, c]) => h("div", { style: { position: "absolute", left: `calc(${x}% - ${side / 2}px)`, top: `calc(${y}% - ${side / 2}px)`, width: side + "px", height: side + "px", borderRadius: "24%",
      transform: `rotate(${turn}deg)`, opacity: 0.28, filter: "blur(5px)", background: PALETTE[c], boxShadow: "inset 0 -12px 0 rgba(0,0,0,.35), inset 0 14px 10px rgba(255,255,255,.5)" } })));
}
