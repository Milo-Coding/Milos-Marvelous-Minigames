// Sand Fall view: same controls as Stack Fall; the Well is drawn grain by grain.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop } from "../core/ui.js";
import { saves, bests, prefs, cap, plural, DIFFICULTIES } from "../core/store.js";
import { kindCells } from "./stackFallEngine.js";
import * as S from "./sandFallEngine.js";

const ID = "sandFall";
const TINT = "#ff9500";
const RULES = "Pieces of colored sand fall into the well. Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once. A landed piece crumbles into sand. When one color's sand reaches from the left wall to the right wall, all of it clears. Clearing more bands from one piece multiplies their points. Every 5 bands the pieces fall faster. Easy uses 3 colors, Medium 4 and Hard 5.";
const RGB = [[0.93, 0.33, 0.35], [0.98, 0.80, 0.22], [0.28, 0.56, 0.96], [0.40, 0.78, 0.32], [0.68, 0.43, 0.93]];
const css = (c) => `rgb(${RGB[c - 1].map((v) => Math.round(v * 255)).join(",")})`;

/** Red is plain, yellow dotted, blue diagonal, green striped, purple checked. */
function textured(c, x, y) {
  switch (c) {
    case 2: return x % 3 === 1 && y % 3 === 1;
    case 3: return (x + y) % 4 === 0;
    case 4: return y % 3 === 0;
    case 5: return (Math.floor(x / 2) + Math.floor(y / 2)) % 2 === 0;
    default: return false;
  }
}
function pixel(c, shade, x, y) {
  let f = 0.84 + 0.06 * shade;
  if (textured(c, x, y)) f *= 0.74;
  return RGB[c - 1].map((v) => Math.min(255, v * f * 255));
}

// Bests from before the current rules can't be compared: drop them once.
if (prefs.get(ID + ".bestRules", 0) < S.RULES_VERSION) {
  for (const d of DIFFICULTIES) try { localStorage.removeItem(`mmm.${ID}.best.${d}`); } catch {}
  prefs.set(ID + ".bestRules", S.RULES_VERSION);
}

export default {
  mount(ctx) {
    const root = ctx.root;
    let pending = saves.load(ID);
    if (pending && pending.rulesVersion !== S.RULES_VERSION) { saves.delete(ID); pending = null; }
    let engine = null, paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
    let cv, nextCv, scoreEl, levelEl, bandsEl, bestEl, cell = 20, flash = null, swipe = null;
    const off = document.createElement("canvas");
    off.width = S.W; off.height = S.H;
    const offCtx = off.getContext("2d");
    const img = offCtx.createImageData(S.W, S.H);
    const persist = () => { if (!engine) return; if (engine.isOver) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onHide(() => { if (engine && !engine.isOver && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); document.removeEventListener("keydown", onKey); });

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && `${cap(pending.difficulty)} · Score ${pending.score} · Level ${S.level(pending)}`,
        startNeedsConfirmation: !!pending && pending.locked > 0,
        onResume: () => start(pending),
        onStart: (d) => start(S.create(d, (Math.random() * 2 ** 32) >>> 0)),
      });
    }
    function start(e) { pending = null; paused = false; isNewBest = false; ended = false; flash = null; previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    function play(fn) {
      if (!engine || engine.isOver || paused) return;
      const clears = fn(engine);
      if (Array.isArray(clears) && clears.length) {
        const pts = clears.reduce((a, c) => a + c.points, 0);
        flash = { grains: new Set(clears.flatMap((c) => c.grains)), points: pts, chain: clears.at(-1).chain, t: performance.now() };
        haptic(clears.length > 1 ? [30, 30, 30] : 25);
      }
      if (engine.isOver) { isNewBest = bests.record(engine.score, ID, engine.difficulty); persist(); }
      hud();
    }
    function onKey(e) {
      if (!engine || paused) return;
      const k = e.key;
      if (k === "ArrowLeft") play((x) => S.move(x, -1));
      else if (k === "ArrowRight") play((x) => S.move(x, 1));
      else if (k === "ArrowUp" || k === "x") play((x) => S.rotate(x));
      else if (k === "ArrowDown") play((x) => S.softDrop(x));
      else if (k === " ") play((x) => S.hardDrop(x));
      else return;
      e.preventDefault();
    }
    document.addEventListener("keydown", onKey);

    function hud() { scoreEl.textContent = engine.score; levelEl.textContent = S.level(engine); bandsEl.textContent = engine.bands; bestEl.textContent = Math.max(previousBest, engine.score); }

    function draw() {
      const e = engine, d = img.data;
      d.fill(0);
      const put = (x, y, c, sh) => { const [r, g, b] = pixel(c, sh, x, y); const i = (y * S.W + x) * 4; d[i] = r; d[i + 1] = g; d[i + 2] = b; d[i + 3] = 255; };
      for (let i = 0; i < e.grains.length; i++) { const v = e.grains[i]; if (v) put(i % S.W, Math.floor(i / S.W), S.colorOf(v), S.shadeOf(v)); }
      if (!e.isOver) {
        for (const [col, by] of S.blocksOf(e.active)) for (let y = Math.max(0, by); y < Math.max(0, by + S.N); y++) for (let x = col * S.N; x < col * S.N + S.N; x++) put(x, y, e.active.color, (x * 7 + y * 13) & 3);
      }
      if (flash) {
        const k = (performance.now() - flash.t) / 700;
        if (k >= 1) flash = null;
        else for (const i of flash.grains) { const p = i * 4; d[p] = d[p + 1] = d[p + 2] = 255; d[p + 3] = Math.round(230 * (1 - k)); }
      }
      offCtx.putImageData(img, 0, 0);
      const g = cv.ctx;
      g.clearRect(0, 0, cv.width, cv.height);
      roundRect(g, 0, 0, cv.width, cv.height, 8);
      g.fillStyle = "rgba(120,120,128,.12)";
      g.fill();
      g.imageSmoothingEnabled = false;
      g.drawImage(off, 0, 0, cv.width, cv.height);
      if (flash) {
        const k = (performance.now() - flash.t) / 900;
        g.save();
        g.globalAlpha = Math.max(0, 1 - k);
        g.fillStyle = TINT;
        g.font = `900 ${cell * 1.2}px ui-rounded, system-ui`;
        g.textAlign = "center";
        g.fillText(`+${flash.points}${flash.chain >= 2 ? ` ×${flash.chain}` : ""}`, cv.width / 2, cv.height / 3 - k * 30);
        g.restore();
      }
      // Next pieces
      const ng = nextCv.ctx, s = 12;
      ng.clearRect(0, 0, nextCv.width, nextCv.height);
      S.nextPieces(e).forEach((n, i) => {
        const cells = kindCells(n.kind, 0);
        const minR = Math.min(...cells.map((x) => x[0])), maxR = Math.max(...cells.map((x) => x[0]));
        const minC = Math.min(...cells.map((x) => x[1])), maxC = Math.max(...cells.map((x) => x[1]));
        const ox = (nextCv.width - (maxC - minC + 1) * s) / 2, oy = i * s * 3.2 + (s * 3 - (maxR - minR + 1) * s) / 2;
        for (const [r, c] of cells) {
          const x = ox + (c - minC) * s, y = oy + (r - minR) * s;
          ng.fillStyle = css(n.color);
          ng.fillRect(x, y, s - 1, s - 1);
          ng.fillStyle = "rgba(0,0,0,.26)";
          for (let gy = 0; gy < 4; gy++) for (let gx = 0; gx < 4; gx++) if (textured(n.color, gx, gy)) ng.fillRect(x + gx * (s - 1) / 4, y + gy * (s - 1) / 4, (s - 1) / 4, (s - 1) / 4);
        }
      });
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !e.isOver && !paused && { label: "❚❚", onClick: () => { paused = true; render(); } },
        { label: "New Game", onClick: async () => {
          if (engine.locked > 0 && !engine.isOver && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const avH = window.innerHeight - 170, avW = Math.min(window.innerWidth - 32, 528) - 86;
      cell = Math.max(8, Math.floor(Math.min(avH / S.ROWS, avW / S.COLS)));
      cv = makeCanvas(cell * S.COLS, cell * S.ROWS);
      cv.canvas.style.touchAction = "none";
      nextCv = makeCanvas(64, 80);
      const stat = (label, el) => h("div", { style: { textAlign: "center" } }, h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label), el);
      scoreEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 800 } });
      levelEl = h("div.mono", { style: { fontWeight: 700 } });
      bandsEl = h("div.mono", { style: { fontWeight: 700 } });
      bestEl = h("div.mono", { style: { fontWeight: 700 } });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "10px" } },
        h("div.hud", stat("Score", scoreEl), stat("Level", levelEl), stat("Bands", bandsEl), stat(`Best · ${cap(e.difficulty)}`, bestEl)),
        h("div", { style: { display: "flex", gap: "10px", justifyContent: "center", alignItems: "flex-start" } }, cv.canvas,
          h("div", { style: { background: "rgba(120,120,128,.12)", borderRadius: "10px", padding: "6px", display: "flex", flexDirection: "column", alignItems: "center", gap: "4px" } },
            h("div", { style: { fontSize: "11px", fontWeight: 700, color: "var(--text2)" } }, "Next"), nextCv.canvas))));
      hud();

      cv.canvas.addEventListener("pointerdown", (ev) => {
        swipe = { x: ev.clientX, y: ev.clientY, axis: null, cols: 0, rows: 0, lastY: ev.clientY, lastT: performance.now(), vy: 0 };
        cv.canvas.setPointerCapture(ev.pointerId);
      });
      cv.canvas.addEventListener("pointermove", (ev) => {
        if (!swipe) return;
        const dx = ev.clientX - swipe.x, dy = ev.clientY - swipe.y, now = performance.now();
        swipe.vy = ((ev.clientY - swipe.lastY) / Math.max(1, now - swipe.lastT)) * 1000;
        swipe.lastY = ev.clientY; swipe.lastT = now;
        if (!swipe.axis) {
          if (Math.abs(dx) > 12 && Math.abs(dx) > Math.abs(dy)) swipe.axis = "side";
          else if (dy > 12 && dy > Math.abs(dx)) swipe.axis = "down";
        }
        if (swipe.axis === "side") {
          const t = Math.trunc(dx / (cell * 0.9));
          play((x) => { while (swipe.cols < t) { S.move(x, 1); swipe.cols++; } while (swipe.cols > t) { S.move(x, -1); swipe.cols--; } });
        } else if (swipe.axis === "down") {
          const t = Math.trunc(dy / cell);
          play((x) => { while (swipe.rows < t) { S.softDrop(x); swipe.rows++; } });
        }
      });
      cv.canvas.addEventListener("pointerup", (ev) => {
        const s = swipe;
        swipe = null;
        if (!s) return;
        if (!s.axis && Math.hypot(ev.clientX - s.x, ev.clientY - s.y) < 12) play((x) => S.rotate(x));
        else if (s.axis === "down" && s.vy > 900) play((x) => S.hardDrop(x));
      });

      if (paused && !e.isOver) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, `${cap(e.difficulty)} · Score ${e.score} · Level ${S.level(e)}`),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let sinceSave = 0;
      stop = loop((dt) => {
        if (!paused && !engine.isOver) {
          play((x) => S.tick(x, Math.min(dt, 0.1)));
          sinceSave += dt;
          if (sinceSave > 3) { sinceSave = 0; persist(); }
        }
        draw();
        if (engine.isOver && !ended) {
          ended = true;
          scoreCard(root, { title: "Game Over", score: engine.score, best: Math.max(previousBest, engine.score), isNewBest, tint: TINT,
            detail: `Level ${S.level(engine)} · ${plural(engine.bands, "band")}`, onAgain: () => start(S.create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) });
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
