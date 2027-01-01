// Sand Fall view: an hourglass in the desert, drawn grain by grain.
import { h, makeCanvas, haptic } from "../core/ui.js";
import { prefs, plural } from "../core/store.js";
import { colorblind } from "../core/marks.js";
import { sound } from "../core/sound.js";
import { optionCard, runGame, runHeader, speedPicker, toyPicker } from "../core/rungame.js";
import { popupText, wellKeys, wellTouch } from "../core/well.js";
import { kindCells } from "./stackFallEngine.js";
import * as S from "./sandFallEngine.js";

const TINT = "#de7d21", SPEED = "sandFall.speed", COLORS = "sandFall.colors";
const RULES = `Pieces of colored sand fall into the hourglass and crumble when they land.

• When one color's sand reaches from the left wall to the right wall, all of it clears.
• Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once.
• Clear more bands with the same piece and their points multiply.
• Every 5 bands the pieces fall a level faster, and every clear pays more.
• The game ends when a new piece has no room.

Pick 3, 4 or 5 colors before you start. They stay the same all game, and each has its own Best. You can also start at a higher speed.`;
const RGB = [[0.93, 0.33, 0.35], [0.98, 0.80, 0.22], [0.28, 0.56, 0.96], [0.40, 0.78, 0.32], [0.68, 0.43, 0.93]];
const css = (c) => `rgb(${RGB[c - 1].map((v) => Math.round(v * 255)).join(",")})`;

/** In Colorblind Mode, red is plain, yellow dotted, blue diagonal, green striped, purple checked. */
function textured(c, x, y) {
  if (!colorblind.isOn) return false;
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

/** Dunes under a hot sky, or under the moon in dark mode. */
function desert() {
  const dune = (y, swell, shift, color) => {
    let d = "M0 100";
    for (let i = 0; i <= 40; i++) { const a = (i / 40) * 5 + shift; d += `L${i * 2.5} ${y + swell * Math.sin(a + 0.5 * Math.sin(a))}`; }
    return `<path d="${d}L100 100Z" style="fill:light-dark(${color}, color-mix(in srgb, ${color}, black 68%))"/>`;
  };
  return h("div", { style: { position: "absolute", inset: 0, background: "linear-gradient(light-dark(#9ed6f2, #0f0f2e), light-dark(#ffe8bd, #3d213d) 70%)" } },
    h("div", { style: { position: "absolute", left: "74%", top: "9%", width: "60px", height: "60px", borderRadius: "50%", background: "light-dark(#ffe080, #e6e6e6)", boxShadow: "0 0 0 22px light-dark(rgba(255,214,10,.2), rgba(255,255,255,.1))" } }),
    h("div", { style: { position: "absolute", inset: 0 }, html: `<svg width="100%" height="100%" viewBox="0 0 100 100" preserveAspectRatio="none">${dune(52, 5, 0.4, "#f5c480")}${dune(64, 6, 2.6, "#ebab61")}${dune(80, 5, 4.4, "#db914a")}</svg>` }));
}

export default {
  mount(ctx) {
    let cv, nextCv, header, board, cell = 20, flash = null;
    const off = document.createElement("canvas");
    off.width = S.W; off.height = S.H;
    const offCtx = off.getContext("2d");
    const img = offCtx.createImageData(S.W, S.H);
    const game = runGame(ctx, {
      id: "sandFall", tint: TINT, rules: RULES, hasColorMarks: true, E: S, draw, scene: desert,
      newRun: () => S.create(prefs.get(COLORS, 4), prefs.get(SPEED, 1)), canLoad: (e) => e.rulesVersion === S.RULES_VERSION,
      options: (redraw) => [
        optionCard("Sand Colors", "More colors are harder. Each has its own Best.", toyPicker(COLORS, S.COLOR_CHOICES.map((n) => ({ value: n, label: String(n) })), 4, TINT, redraw)),
        speedPicker(SPEED, TINT)],
      bestKey: (e) => String(e ? e.colors : prefs.get(COLORS, 4)),
      summary: (e) => `${e.colors} colors · Score ${e.score.toLocaleString()} · Level ${S.level(e)}`,
      result: (e) => ({ title: "Filled Up!", detail: `${e.colors} colors · Level ${S.level(e)} · ${plural(e.bands, "band")}` }),
      isSettled: () => !flash, onLeave: () => { flash = null; },
      onTick: (dt) => play((e) => S.tick(e, dt)), onFrame: drawBoard,
    });
    const drop = () => play((e) => S.hardDrop(e));
    wellKeys(ctx, { S, play, drop, isOn: () => !game.paused && !game.isOver() });

    function play(fn) {
      const e = game.engine;
      if (game.isOver() || game.paused) return;
      const locked = e.locked, level = S.level(e), clears = fn(e) ?? [];
      if (e.locked > locked) sound.play("pour");
      if (clears.length) {
        flash = { grains: new Set(clears.flatMap((c) => c.grains)), points: clears.reduce((a, c) => a + c.points, 0), chain: clears.at(-1).chain, t: performance.now() };
        haptic(clears.length > 1 ? [30, 30, 30] : 25);
        sound.pop(e.chain + 1);
        if (S.level(e) > level) sound.play("star");
      }
      if (e.locked > locked || clears.length || e.isOver) game.commit();
      hud();
    }

    function hud() {
      const e = game.engine;
      header.set(e.score, game.shownBest(), [S.level(e), e.bands]);
      board.classList.toggle("over", e.isOver);
    }

    function drawBoard() {
      const e = game.engine, d = img.data;
      d.fill(0);
      const put = (x, y, c, sh) => { const [r, g, b] = pixel(c, sh, x, y); const i = (y * S.W + x) * 4; d[i] = r; d[i + 1] = g; d[i + 2] = b; d[i + 3] = 255; };
      for (let i = 0; i < e.grains.length; i++) { const v = e.grains[i]; if (v) put(i % S.W, Math.floor(i / S.W), S.colorOf(v), S.shadeOf(v)); }
      if (!e.isOver) {
        for (const [col, by] of S.blocksOf(e.active)) for (let y = Math.max(0, by); y < Math.max(0, by + S.N); y++) for (let x = col * S.N; x < col * S.N + S.N; x++) put(x, y, e.active.color, (x * 7 + y * 13) & 3);
      }
      if (flash) {
        const k = (performance.now() - flash.t) / 900;
        if (k >= 1) flash = null;
        else for (const i of flash.grains) { const p = i * 4; d[p] = d[p + 1] = d[p + 2] = 255; d[p + 3] = Math.round(230 * Math.max(0, 1 - k * 1.6)); }
      }
      offCtx.putImageData(img, 0, 0);
      const g = cv.ctx;
      g.clearRect(0, 0, cv.width, cv.height);
      g.imageSmoothingEnabled = false;
      g.drawImage(off, 0, 0, cv.width, cv.height);
      if (flash) popupText(g, `+${flash.points}${flash.chain >= 2 ? `  ×${flash.chain}` : ""}`, cv.width / 2, cv.height / 3, 30, (performance.now() - flash.t) / 900);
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

    function draw() {
      cell = Math.max(8, Math.floor(Math.min((window.innerHeight - 180) / S.ROWS, (Math.min(window.innerWidth, 560) - 140) / S.COLS)));
      cv = makeCanvas(cell * S.COLS, cell * S.ROWS);
      nextCv = makeCanvas(60, 80);
      header = runHeader(["Level", "Bands"]);
      wellTouch(cv.canvas, { S, cell, play, drop });
      const cap = (wide) => h("div", { "aria-hidden": true, style: { height: "9px", borderRadius: "9px", margin: wide ? "0 -8px" : "0", background: "linear-gradient(90deg, #8c541a, #ffd473, #9e611f)", boxShadow: "inset 0 -1px rgba(0,0,0,.25)" } });
      board = h("div", { style: { margin: "0 8px", filter: "drop-shadow(0 6px 8px rgba(0,0,0,.3))" } }, cap(true), cap(),
        h("div", { style: { padding: "0 4px", background: "rgba(255,255,255,.55)" } }, h("div", { style: { background: "linear-gradient(90deg, rgba(255,255,255,.16), transparent 14%), linear-gradient(#291c29, #402929)" } }, cv.canvas)), cap(), cap(true));
      const el = h("div.wellgame", header.el, h("div.wellrow", board, h("div.wellside", h("div.wellbox", h("b", "Next"), nextCv.canvas))));
      hud();
      return el;
    }
  },
};
