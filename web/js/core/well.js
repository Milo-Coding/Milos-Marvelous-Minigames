// Steering a piece that falls into a Well, shared by Stack Fall and Sand Fall.

/**
 * Touches on the canvas: drag sideways to move, tap to turn, drag down to drop
 * faster, flick down to drop at once. S is the game's rules, cell one cell's
 * width, and play(fn) makes a move.
 */
export function wellTouch(canvas, { S, cell, play, drop }) {
  let swipe = null;
  canvas.style.touchAction = "none";
  canvas.addEventListener("pointerdown", (ev) => {
    swipe = { x: ev.clientX, y: ev.clientY, axis: null, cols: 0, rows: 0, lastY: ev.clientY, lastT: performance.now(), vy: 0 };
    try { canvas.setPointerCapture(ev.pointerId); } catch {}
  });
  canvas.addEventListener("pointermove", (ev) => {
    const s = swipe;
    if (!s) return;
    const dx = ev.clientX - s.x, dy = ev.clientY - s.y, now = performance.now();
    s.vy = ((ev.clientY - s.lastY) / Math.max(1, now - s.lastT)) * 1000;
    s.lastY = ev.clientY;
    s.lastT = now;
    if (!s.axis) {
      if (Math.abs(dx) > 12 && Math.abs(dx) > Math.abs(dy)) s.axis = "side";
      else if (dy > 12 && dy > Math.abs(dx)) s.axis = "down";
    }
    if (s.axis === "side") {
      const to = Math.trunc(dx / (cell * 0.9));
      play((e) => { while (s.cols < to) { S.move(e, 1); s.cols++; } while (s.cols > to) { S.move(e, -1); s.cols--; } });
    } else if (s.axis === "down") {
      const to = Math.trunc(dy / cell);
      play((e) => { while (s.rows < to) { S.softDrop(e); s.rows++; } });
    }
  });
  canvas.addEventListener("pointerup", (ev) => {
    const s = swipe;
    swipe = null;
    if (!s) return;
    if (!s.axis && Math.hypot(ev.clientX - s.x, ev.clientY - s.y) < 12) play((e) => { S.rotate(e); });
    else if (s.axis === "down" && s.vy > 900) drop();
  });
  canvas.addEventListener("pointercancel", () => { swipe = null; });
}

/** The arrow keys, Space, and C for Hold where a game has it. */
export function wellKeys(ctx, { S, play, drop, hold, isOn }) {
  const onKey = (ev) => {
    if (!isOn()) return;
    const k = ev.key;
    if (k === "ArrowLeft") play((e) => { S.move(e, -1); });
    else if (k === "ArrowRight") play((e) => { S.move(e, 1); });
    else if (k === "ArrowUp" || k === "x") play((e) => { S.rotate(e); });
    else if (k === "ArrowDown") play((e) => { S.softDrop(e); });
    else if (k === " ") drop();
    else if (hold && (k === "c" || k === "Shift")) hold();
    else return;
    ev.preventDefault();
  };
  document.addEventListener("keydown", onKey);
  ctx.onCleanup(() => document.removeEventListener("keydown", onKey));
}

/** Draws text that floats up and fades; k runs from 0 to 1. */
export function popupText(g, text, x, y, size, k) {
  g.save();
  g.globalAlpha = Math.max(0, 1 - k * k);
  g.font = `900 ${size}px ui-rounded, system-ui`;
  g.textAlign = "center";
  g.lineJoin = "round";
  g.lineWidth = size * 0.16;
  g.strokeStyle = "rgba(0,0,0,.55)";
  g.fillStyle = "#fff";
  g.strokeText(text, x, y - k * 40);
  g.fillText(text, x, y - k * 40);
  g.restore();
}
