// Ant Art view: the Picture on a canvas, the ant hills and Lanes below, and
// Ants marching between them on an overlay canvas.
import { h, clear, makeCanvas, loop, haptic } from "../core/ui.js";
import { sound } from "../core/sound.js";
import { levels, levelName } from "../core/levels.js";
import { colorblind } from "../core/marks.js";
import { starRow } from "../core/menus.js";
import { levelGame, moveStars } from "../core/levelgame.js";
import * as A from "./antArtEngine.js";

const ID = "antArt", TINT = "#cc4d42";
const ANT_INTERVAL = 0.1, FETCH = 0.35, CARRY = 0.5;
const RULES = `Ants carry off a picture, pixel by pixel. Tap the front stack in a lane to send it to an ant hill. Its ants then fetch pixels of its color, one each, until its counter reaches zero and the hill is free again.

Ants can only reach pixels on the outside of what's left, so peel the picture from the outside in. If every hill is taken and none can reach its color, the level is lost.

Use as few hills at once as you can: never needing two of them earns three stars, never needing one earns two.

Every fifth level is a Challenge with only 4 ant hills.

Every picture you clear goes into your gallery.`;
const rgb = (c, a = 1) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${a})`;
const SCENE = `repeating-linear-gradient(90deg, rgba(214,66,61,.24) 0 26px, transparent 26px 52px), repeating-linear-gradient(rgba(214,66,61,.24) 0 26px, transparent 26px 52px), light-dark(#fff7f0, #331a1a)`;

// Each color's own texture, as lines in a unit square, so pixels and Stacks
// match up without relying on hue, in Colorblind Mode. The same as PixelTexture on iOS.
const TEXTURES = ["", "M0 1L1 0", "M0 .5H1", "M.5 0a.5 .5 0 1 0 .01 0", "M0 0L1 1M0 1L1 0", "M.5 0V1", "M0 0L1 1", "M.5 0V1M0 .5H1", "M0 0H1V1H0Z", "M0 .15H1M0 .85H1"];
const inkFor = (c) => (0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2] > 0.62 ? "rgba(0,0,0,.22)" : "rgba(255,255,255,.38)");

/** Draws a Picture; isGone(i) pixels leave crumbs. */
function paintPicture(g, W, { size, target, palette }, isGone = () => false) {
  const cell = W / size, span = cell * 0.52;
  palette.forEach((c, k) => {
    const tiles = new Path2D(), marks = new Path2D(), crumbs = new Path2D(), texture = new Path2D(TEXTURES[k % 10]);
    target.forEach((t, i) => {
      if (t !== k) return;
      const x = (i % size) * cell, y = Math.floor(i / size) * cell;
      if (isGone(i)) { crumbs.rect(x + cell * 0.38, y + cell * 0.38, cell * 0.24, cell * 0.24); return; }
      tiles.rect(x - 0.2, y - 0.2, cell + 0.4, cell + 0.4);
      marks.addPath(texture, new DOMMatrix([span, 0, 0, span, x + cell * 0.24, y + cell * 0.24]));
    });
    g.fillStyle = rgb(c, 0.45); g.fill(crumbs);
    g.fillStyle = rgb(c); g.fill(tiles);
    g.strokeStyle = inkFor(c); g.lineWidth = Math.max(0.7, cell * 0.11); if (colorblind.isOn) g.stroke(marks);
  });
}

function stackEl(color, k, count, big, dim = false) {
  const s = big ? 12 : 9, t = `<svg xmlns="http://www.w3.org/2000/svg" width="${s}" height="${s}" viewBox="-.46 -.46 1.920 1.920"><path d="${TEXTURES[k % 10]}" fill="none" stroke="${inkFor(color)}" stroke-width=".2"/></svg>`;
  return h("div", { style: {
    height: (big ? 46 : 28) + "px", alignSelf: "stretch", borderRadius: (big ? 11 : 7) + "px", background: rgb(color), position: "relative",
    boxShadow: `0 ${big ? 4 : 2}px 0 color-mix(in srgb, ${rgb(color)}, black 30%), inset 0 0 0 1px rgba(255,255,255,.4)`, display: "flex", alignItems: "center", justifyContent: "center", opacity: dim ? 0.55 : 1, flex: "none",
  } }, h("div.colormark", { style: { position: "absolute", inset: 0, borderRadius: "inherit", background: `url('data:image/svg+xml,${encodeURIComponent(t)}')` } }), h("b.mono", { style: { position: "relative", color: "#fff", fontSize: (big ? 17 : 12) + "px", background: "rgba(0,0,0,.55)", borderRadius: "99px", padding: big ? "0 7px" : "0 5px" } }, String(count)));
}

const HILL = `<svg viewBox="0 0 90 60" width="100%" height="100%" preserveAspectRatio="none" style="position:absolute;inset:0" aria-hidden="true"><defs><linearGradient id="soil" x2="0" y2="1"><stop stop-color="#a88262"/><stop offset="1" stop-color="#775030"/></linearGradient></defs><path d="M0 60C9 45 20 4 45 4S81 45 90 60Z" fill="url(#soil)"/><ellipse cx="45" cy="33" rx="15" ry="8" fill="#311f13"/><g fill="#c4a78c"><circle cx="20" cy="51" r="1.5"/><circle cx="68" cy="48" r="1.5"/><circle cx="46" cy="13" r="1.5"/><circle cx="56" cy="54" r="1.5"/><circle cx="31" cy="48" r="1.5"/></g></svg>`;

/** A Picture in a wooden frame. */
function framed(pic, side) {
  const c = makeCanvas(side - 36, side - 36);
  paintPicture(c.ctx, side - 36, pic);
  return h("div", { style: { padding: "8px", borderRadius: "6px", background: "linear-gradient(135deg, #bd9271, #7e5531)", boxShadow: "0 4px 8px rgba(0,0,0,.4)", width: "fit-content" } },
    h("div", { style: { padding: "10px", background: "#fcfaf0" } }, c.canvas));
}

/** Every Picture cleared so far. */
function openGallery() {
  const stars = levels.load(ID).stars, done = Object.keys(stars).map(Number).filter((l) => stars[l] > 0).sort((a, b) => b - a);
  const close = () => { removeEventListener("hashchange", close); el.remove(); };
  const grid = h("div", { style: { display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(150px, 1fr))", gap: "20px 14px", justifyItems: "center" } });
  const el = h("div.pause", { role: "dialog", "aria-label": "Gallery", style: { "--tint": TINT, display: "block" } },
    h("div", { style: { maxWidth: "528px", margin: "0 auto" } },
      h("div", { style: { display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "18px" } }, h("h2", { style: { margin: 0 } }, "Gallery"), h("button.linkbtn", { on: { click: close } }, "Done")),
      done.length ? grid : h("p", { style: { textAlign: "center", color: "var(--text2)", marginTop: "30vh" } }, "No pictures yet. Clear a picture and it hangs here.")));
  addEventListener("hashchange", close);
  document.body.append(el);
  // One at a time, so a long gallery opens at once.
  const next = () => {
    const l = done.shift();
    if (l == null || !el.isConnected) return;
    const c = A.config(l);
    grid.append(h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "4px" } }, framed({ size: c.size, ...A.picture(A.subjectOf(l), c.size, c.colors) }, 150), h("b", { style: { fontSize: "14px" } }, levelName(l)), starRow(stars[l])));
    setTimeout(next);
  };
  next();
}

export default {
  mount(ctx) {
    const root = ctx.root;
    let ants = [], antCount = 0, clock = 0, sinceStep = 0, sinceSave = 0, isPrinted = false;
    let pic, plate, overlay, leftEl, starsEl, lanesEl, spotEls = [];
    const game = levelGame(ctx, {
      id: ID, tint: TINT, rules: RULES, E: A, draw, scene: SCENE, extra: { label: "🖼 Gallery", onClick: openGallery },
      onLeave: () => {}, isSettled: () => !ants.length,
      summary: (e) => `${e.subject} · ${e.pixelsLeft} pixels left`,
      result: (e) => (A.isWon(e) ? { title: "Picture Cleared!", detail: A.starsOf(e) === 3 ? "It's in your gallery" : `You used ${e.spotsUsed} hills at once. 3 stars takes ${e.waiting.length - 2}` }
        : { title: "Stuck!", detail: "Every ant hill is taken and none can reach its color." }),
    });

    const redraw = () => { if (game.engine && pic) drawPicture(); };
    addEventListener("colorblind", redraw);
    ctx.onCleanup(() => removeEventListener("colorblind", redraw));

    function tapLane(l) {
      if (game.paused || game.isOver() || A.tap(game.engine, l) == null) return;
      haptic(8);
      sound.play("tap");
      drawControls();
      game.commit();
    }

    function drawControls() {
      const e = game.engine, n = e.waiting.length;
      leftEl.textContent = e.pixelsLeft;
      clear(starsEl).append(moveStars("Hills Used", e.spotsUsed, A.starsOf(e), [n - 2, n - 1]));
      e.waiting.forEach((st, w) => {
        clear(spotEls[w].slot);
        if (st) spotEls[w].slot.append(stackEl(e.palette[st.color], st.color, st.count, true, !A.canWork(e, st.color)));
      });
      clear(lanesEl);
      e.lanes.forEach((lane, l) => {
        const can = A.canTap(e, l);
        lanesEl.append(h("button", {
          "aria-label": lane.length ? `Lane ${l + 1}, ${lane[0].count} pixels` : `Lane ${l + 1}, empty`, disabled: !can,
          style: { flex: 1, minWidth: 0, border: 0, color: "inherit", background: "color-mix(in srgb, var(--card) 75%, transparent)", borderRadius: "16px", padding: "6px", display: "flex", flexDirection: "column", alignItems: "center", gap: "8px", cursor: can ? "pointer" : "default", height: "158px" },
          on: { pointerdown: () => tapLane(l), click: (ev) => { if (ev.detail === 0) tapLane(l); } },
        }, lane.slice(0, 3).map((st, i) => stackEl(e.palette[st.color], st.color, st.count, i === 0)),
          lane.length > 3 && h("b", { style: { fontSize: "12px", color: "var(--text2)", marginTop: "auto" } }, `+${lane.length - 3}`)));
      });
    }

    function drawPicture() {
      const e = game.engine, claimed = new Set(ants.filter((a) => clock - a.born < FETCH).map((a) => a.take.pixel));
      pic.ctx.clearRect(0, 0, pic.width, pic.width);
      paintPicture(pic.ctx, pic.width, e, (i) => e.removed[i] && !claimed.has(i));
    }

    function drawAnts() {
      const g = overlay.ctx, rr = root.getBoundingClientRect(), e = game.engine;
      if (overlay.width !== rr.width || overlay.height !== rr.height) overlay.resize(rr.width, rr.height);
      g.clearRect(0, 0, overlay.width, overlay.height);
      const pr = pic.canvas.getBoundingClientRect(), cell = pr.width / e.size;
      for (const a of ants) {
        const sr = spotEls[a.take.spot].el.getBoundingClientRect(), p = a.take.pixel, t = clock - a.born;
        const from = [sr.left + sr.width / 2 - rr.left, sr.top - rr.top + 6];
        const to = [pr.left - rr.left + ((p % e.size) + 0.5) * cell, pr.top - rr.top + (Math.floor(p / e.size) + 0.5) * cell];
        const exit = [a.exitsLeft ? -30 : rr.width + 30, to[1]], carrying = t >= FETCH;
        const [s, d, k] = carrying ? [to, exit, Math.min(1, (t - FETCH) / CARRY) ** 2] : [from, to, 1 - (1 - t / FETCH) ** 2];
        g.save();
        g.translate(s[0] + (d[0] - s[0]) * k, s[1] + (d[1] - s[1]) * k);
        if (carrying) { g.fillStyle = rgb(e.palette[a.take.color]); g.fillRect(-cell / 2, -cell - 3, cell, cell); }
        // A little ant facing where it's going: body, head and wiggling legs.
        g.rotate(Math.atan2(d[1] - s[1], d[0] - s[0]));
        g.strokeStyle = g.fillStyle = "#2a1a10";
        const w = Math.sin(clock * 40 + a.id) * 1.5;
        g.beginPath();
        for (const x of [-2.5, 0, 2.5]) { g.moveTo(x + w, -4); g.lineTo(x, 0); g.lineTo(x - w, 4); }
        g.stroke();
        g.beginPath();
        for (const [x, r] of [[-3.8, 2.8], [0, 1.9], [3.5, 2.2]]) { g.moveTo(x + r, 0); g.arc(x, 0, r, 0, Math.PI * 2); }
        g.fill();
        g.restore();
      }
    }

    ctx.onCleanup(loop((dt) => {
      const e = game.engine;
      if (!e || !pic || game.paused) return;
      clock += dt;
      sinceStep += dt;
      sinceSave += dt;
      const had = ants.length;
      ants = ants.filter((a) => clock - a.born <= FETCH + CARRY);
      let changed = false;
      while (sinceStep >= ANT_INTERVAL) {
        sinceStep -= ANT_INTERVAL;
        if (game.isOver() || !A.isWorking(e)) continue;
        const busy = e.waiting.filter(Boolean).length;
        // With nothing left to tap, the Ants hurry up.
        for (let n = e.lanes.every((l) => !l.length) ? 3 : 1; n > 0; n--) for (const take of A.step(e)) {
          antCount++;
          ants.push({ id: antCount, take, born: clock, exitsLeft: take.spot < 2 || (take.spot === 2 && antCount % 2 === 0) });
        }
        const done = busy - e.waiting.filter(Boolean).length;
        if (done) sound.pop(done);
        changed = true;
      }
      if (changed) { drawControls(); game.commit({ save: false }); }
      if (sinceSave > 3) { sinceSave = 0; game.commit(); }
      if (had || changed) { drawPicture(); drawAnts(); }
      if (A.isWon(e) && !ants.length && !isPrinted) {
        // Once cleared, the Picture is back as a framed print.
        isPrinted = true;
        const print = h("div", { style: { position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center" } }, framed(e, plate.offsetWidth - 28));
        plate.append(print);
        print.animate([{ transform: "scale(.7)", opacity: 0 }, { transform: "scale(1)", opacity: 1 }], { duration: 450, easing: "cubic-bezier(.3,1.4,.5,1)" });
      }
    }));

    function draw(e) {
      ants = [];
      isPrinted = false;
      const side = Math.max(150, Math.min(window.innerWidth - 60, 500, window.innerHeight - 430));
      pic = makeCanvas(side, side);
      overlay = makeCanvas(10, 10);
      Object.assign(overlay.canvas.style, { position: "absolute", left: 0, top: 0, pointerEvents: "none", zIndex: 5 });
      root.style.position = "relative";
      leftEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 800, lineHeight: 1.1 } });
      starsEl = h("div");
      plate = h("div", { role: "img", "aria-label": `Picture of ${e.subject}`, style: { position: "relative", alignSelf: "center", padding: "14px", borderRadius: "30px", background: "#fcfaf0", boxShadow: "0 5px 12px rgba(0,0,0,.28), inset 0 0 0 6px #fcfaf0, inset 0 0 0 8px rgba(115,158,204,.55)" } }, pic.canvas);
      spotEls = e.waiting.map(() => {
        const slot = h("div", { style: { position: "absolute", inset: "10px 7px 4px", display: "flex", flexDirection: "column" } });
        return { slot, el: h("div", { style: { position: "relative", flex: 1, maxWidth: "100px", height: "60px" }, html: HILL }, slot) };
      });
      lanesEl = h("div", { style: { display: "flex", gap: "10px" } });
      const el = h("div", { style: { display: "flex", flexDirection: "column", gap: "14px" } },
        h("div.hud", { style: { background: "color-mix(in srgb, var(--card) 88%, transparent)", borderRadius: "18px", padding: "8px 16px" } }, h("div", leftEl, h("div", { style: { fontSize: "14px", color: "var(--text2)" } }, "Pixels Left")), starsEl),
        plate, h("div", { style: { display: "flex", gap: "6px", justifyContent: "center" } }, spotEls.map((s) => s.el)), lanesEl, overlay.canvas);
      drawControls();
      drawPicture();
      return el;
    }
  },
};
