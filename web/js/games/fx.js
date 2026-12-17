// Particles, floating popups, screen shake and small drawing helpers for the
// action Minigames (a port of GameFX). Positions are in field units; draw()
// maps them to the canvas with a scale.
import { roundRect } from "../core/ui.js";

const rand = (lo, hi) => lo + Math.random() * (hi - lo);

export class FX {
  constructor() { this.parts = []; this.popups = []; this.shakeT = 0; this.shakePower = 0; }
  reset() { this.parts = []; this.popups = []; this.shakeT = 0; }
  shake(power, seconds = 0.25) { if (power >= this.shakePower || this.shakeT <= 0) { this.shakePower = power; this.shakeT = seconds; } }
  burst(x, y, color, { count = 10, speed = [10, 30], size = [0.4, 0.8], life = [0.3, 0.6], look = "dot", drag = 2, gravity = 0, upward = 0 } = {}) {
    for (let i = 0; i < count; i++) {
      const a = Math.random() * Math.PI * 2, s = rand(...speed);
      const l = rand(...life);
      this.parts.push({ x, y, vx: Math.cos(a) * s, vy: Math.sin(a) * s - upward, size: rand(...size), life: l, max: l, color, look, drag, gravity, rot: Math.random() * 6 });
    }
  }
  ring(x, y, radius, color, life = 0.4) { this.parts.push({ x, y, vx: 0, vy: 0, size: radius, life, max: life, color, look: "ring", drag: 0, gravity: 0 }); }
  popup(text, x, y, good = true, life = 0.9) { this.popups.push({ text, x, y, good, life, max: life }); if (this.popups.length > 8) this.popups.shift(); }
  update(dt) {
    for (const p of this.parts) {
      p.life -= dt;
      p.vx *= Math.max(0, 1 - p.drag * dt); p.vy *= Math.max(0, 1 - p.drag * dt);
      p.vy += p.gravity * dt;
      p.x += p.vx * dt; p.y += p.vy * dt;
    }
    this.parts = this.parts.filter((p) => p.life > 0);
    for (const p of this.popups) p.life -= dt;
    this.popups = this.popups.filter((p) => p.life > 0);
    this.shakeT = Math.max(0, this.shakeT - dt);
  }
  /** Canvas offset for the current shake, in pixels. */
  offset(unit) { if (this.shakeT <= 0) return [0, 0]; const p = this.shakePower * unit * 0.5; return [rand(-p, p), rand(-p, p)]; }
  draw(g, unit, ox = 0, oy = 0) {
    for (const p of this.parts) {
      const k = p.life / p.max, x = ox + p.x * unit, y = oy + p.y * unit;
      g.globalAlpha = Math.max(0, Math.min(1, k * 1.4));
      g.fillStyle = g.strokeStyle = p.color;
      if (p.look === "ring") {
        g.lineWidth = unit * 0.6 * k;
        g.beginPath(); g.arc(x, y, p.size * unit * (1.2 - k), 0, Math.PI * 2); g.stroke();
      } else if (p.look === "spark") {
        g.lineWidth = p.size * unit * 0.6;
        g.beginPath(); g.moveTo(x, y); g.lineTo(x - p.vx * unit * 0.05, y - p.vy * unit * 0.05); g.stroke();
      } else if (p.look === "chunk") {
        const s = p.size * unit * 1.6;
        g.save(); g.translate(x, y); g.rotate(p.rot + (1 - k) * 6); g.fillRect(-s / 2, -s / 2, s, s); g.restore();
      } else if (p.look === "smoke") {
        g.globalAlpha *= 0.5;
        g.beginPath(); g.arc(x, y, p.size * unit * (2.5 - k), 0, Math.PI * 2); g.fill();
      } else {
        g.beginPath(); g.arc(x, y, p.size * unit, 0, Math.PI * 2); g.fill();
      }
    }
    g.globalAlpha = 1;
    g.textAlign = "center";
    for (const p of this.popups) {
      const k = p.life / p.max;
      g.globalAlpha = Math.min(1, k * 2);
      g.font = `900 ${Math.max(12, unit * 4.2)}px ui-rounded, system-ui`;
      const y = oy + (p.y - (1 - k) * 12) * unit;
      g.lineWidth = 3; g.strokeStyle = "rgba(0,0,0,.55)";
      g.strokeText(p.text, ox + p.x * unit, y);
      g.fillStyle = p.good ? "#5ee87a" : "#ff5a52";
      g.fillText(p.text, ox + p.x * unit, y);
    }
    g.globalAlpha = 1;
  }
}

/** A blob filled with a top-light gradient and an outline. */
export function shadedCircle(g, x, y, r, color, outline, lw = 1) {
  const grad = g.createRadialGradient(x - r * 0.35, y - r * 0.4, r * 0.1, x, y, r);
  grad.addColorStop(0, lighten(color, 0.35));
  grad.addColorStop(1, color);
  g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2);
  g.fillStyle = grad; g.fill();
  if (outline) { g.lineWidth = lw; g.strokeStyle = outline; g.stroke(); }
}
export function shadow(g, x, y, rx, ry, alpha = 0.25) {
  g.save(); g.globalAlpha = alpha; g.fillStyle = "#000";
  g.beginPath(); g.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2); g.fill(); g.restore();
}
export function healthBar(g, x, y, w, h, frac, color) {
  roundRect(g, x, y, w, h, h / 2); g.fillStyle = "rgba(0,0,0,.45)"; g.fill();
  if (frac > 0) { roundRect(g, x, y, w * Math.max(0, Math.min(1, frac)), h, h / 2); g.fillStyle = color; g.fill(); }
}
/** Mixes an rgb()/hex color toward white (by > 0) or black (by < 0). */
export function lighten(color, by) {
  const c = parse(color);
  const t = by > 0 ? 255 : 0, k = Math.abs(by);
  return `rgb(${c.map((v) => Math.round(v + (t - v) * k)).join(",")})`;
}
function parse(color) {
  if (color.startsWith("#")) { const n = parseInt(color.slice(1), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255]; }
  const m = color.match(/[\d.]+/g);
  return m ? m.slice(0, 3).map(Number) : [128, 128, 128];
}
export const rgb = (r, g, b) => `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`;
