// One bevelled block, shared by Grid Blast and Stack Fall.
import { roundRect } from "../core/ui.js";

export const PALETTE = [
  [0.96, 0.36, 0.40], [1.00, 0.62, 0.22], [0.99, 0.82, 0.24], [0.52, 0.84, 0.30],
  [0.20, 0.74, 0.62], [0.30, 0.70, 0.98], [0.38, 0.45, 0.95], [0.66, 0.44, 0.95],
  [0.95, 0.45, 0.80], [0.98, 0.52, 0.30], [0.36, 0.82, 0.86], [0.78, 0.62, 0.98],
].map(([r, g, b]) => `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`);

export const blockColor = (i) => PALETTE[i % PALETTE.length];

export function drawBlock(ctx, x, y, size, color, alpha = 1) {
  const r = size * 0.18;
  ctx.save();
  ctx.globalAlpha = alpha;
  roundRect(ctx, x, y, size, size, r);
  ctx.fillStyle = color;
  ctx.fill();
  const g = ctx.createLinearGradient(x, y, x + size, y + size);
  g.addColorStop(0, "rgba(255,255,255,.45)");
  g.addColorStop(0.5, "rgba(255,255,255,0)");
  g.addColorStop(1, "rgba(0,0,0,.22)");
  ctx.fillStyle = g;
  ctx.fill();
  const p = size * 0.16;
  roundRect(ctx, x + p, y + p, size - 2 * p, size - 2 * p, r * 0.6);
  ctx.fillStyle = color;
  ctx.fill();
  roundRect(ctx, x, y, size, size, r);
  ctx.strokeStyle = "rgba(0,0,0,.15)";
  ctx.lineWidth = Math.max(0.5, size * 0.03);
  ctx.stroke();
  ctx.restore();
}
