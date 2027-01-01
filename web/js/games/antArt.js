// Ant Art view: the Picture on a canvas, the Waiting Area and Lanes below,
// and Ants marching between them on an overlay canvas.
import { pauseAction, isMenuOpen } from "../core/menus.js";
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, makeCanvas, loop, roundRect, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import * as A from "./antArtEngine.js";

const ID = "antArt";
const ANT_INTERVAL = 0.1, FETCH = 0.35, CARRY = 0.5;
const RULES = "Clear the whole picture. Tap the front stack in a lane to send it to one of the 5 waiting spots. Its ants then carry off pixels of its color, one each, until its counter reaches zero and the spot frees up. Ants can only reach pixels on the outside of what's left, so peel the picture from the outside in. If all 5 spots are full and none can reach its color, the game is lost.";
const rgb = (c, a = 1) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${a})`;

function stackEl(color, count, big, dim = false) {
  const s = big ? 46 : 30;
  return h("div", {
    style: {
      width: s + "px", height: s + "px", borderRadius: (big ? 10 : 7) + "px", background: rgb(color),
      boxShadow: "inset 0 -4px 0 rgba(0,0,0,.2), inset 0 3px 0 rgba(255,255,255,.3)", display: "flex", alignItems: "center", justifyContent: "center",
      color: "#fff", fontWeight: 800, fontSize: (big ? 17 : 12) + "px", textShadow: "0 1px 2px rgba(0,0,0,.6)", opacity: dim ? 0.5 : 1, flex: "none",
    },
  }, "×" + count);
}

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID);
    let ants = [], antCount = 0, clock = 0, sinceStep = 0, sinceSave = 0, stopLoop = null, ended = false;
    let pic, overlay, leftEl, spotsEl, lanesEl, spotEls = [];

    const persist = () => { if (!engine) return; if (A.isFinished(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onHide(persist);
    ctx.onCleanup(() => { stopLoop?.(); persist(); });

    function setup() {
      ctx.setActions([]);
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && `${cap(pending.difficulty)} · ${pending.subject} · ${A.pixelsLeft(pending)} pixels left`,
        startNeedsConfirmation: !!pending && pending.taps > 0 && !A.isFinished(pending),
        onResume: () => { start(pending); pending = null; },
        onStart: (d) => {
          saves.delete(ID); pending = null;
          clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Drawing a picture…"));
          setTimeout(() => { start(A.create(d, (Math.random() * 2 ** 32) >>> 0)); persist(); }, 30);
        },
      });
    }

    function start(e) { engine = e; ants = []; ended = false; render(); }

    function tapLane(l) {
      if (A.tap(engine, l) == null) return;
      haptic(8);
      persist();
      drawControls();
    }

    function drawControls() {
      const e = engine;
      leftEl.textContent = `${A.pixelsLeft(e)} pixels left`;
      e.waiting.forEach((st, w) => {
        clear(spotEls[w]);
        if (st) spotEls[w].append(stackEl(e.palette[st.color], st.count, true, !A.canWork(e, st.color)));
      });
      clear(lanesEl);
      e.lanes.forEach((lane, l) => {
        const can = A.canTap(e, l);
        const col = h("button", {
          "aria-label": lane.length ? `Lane ${l + 1}, ${lane[0].count}` : `Lane ${l + 1}, empty`,
          style: { flex: 1, border: 0, background: "var(--fill)", borderRadius: "12px", padding: "8px 4px", display: "flex", flexDirection: "column", alignItems: "center", gap: "4px", cursor: can ? "pointer" : "default", opacity: lane.length && !can ? 0.6 : 1, minHeight: "120px" },
          on: { click: () => tapLane(l) },
        });
        lane.slice(0, 3).forEach((st, i) => col.append(stackEl(e.palette[st.color], st.count, i === 0)));
        if (lane.length > 3) col.append(h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, `+${lane.length - 3}`));
        lanesEl.append(col);
      });
    }

    function drawPicture() {
      const e = engine, g = pic.ctx, W = pic.width, cell = W / e.size;
      g.clearRect(0, 0, W, W);
      const claimed = new Set(ants.filter((a) => clock - a.born < FETCH).map((a) => a.take.pixel));
      e.target.forEach((t, i) => {
        if (t == null) return;
        const x = (i % e.size) * cell, y = Math.floor(i / e.size) * cell;
        if (!e.removed[i] || claimed.has(i)) {
          g.fillStyle = rgb(e.palette[t]);
          g.fillRect(x, y, cell + 0.5, cell + 0.5);
        } else {
          g.strokeStyle = rgb(e.palette[t], 0.22);
          g.lineWidth = 0.75;
          g.strokeRect(x + 0.5, y + 0.5, cell - 1, cell - 1);
        }
      });
    }

    function drawAnts() {
      const g = overlay.ctx;
      const rr = root.getBoundingClientRect();
      if (overlay.width !== rr.width || overlay.height !== rr.height) overlay.resize(rr.width, rr.height);
      g.clearRect(0, 0, overlay.width, overlay.height);
      const pr = pic.canvas.getBoundingClientRect();
      const cell = pr.width / engine.size;
      for (const a of ants) {
        const sr = spotEls[a.take.spot].getBoundingClientRect();
        const from = [sr.left + sr.width / 2 - rr.left, sr.top - rr.top];
        const p = a.take.pixel;
        const to = [pr.left - rr.left + ((p % engine.size) + 0.5) * cell, pr.top - rr.top + (Math.floor(p / engine.size) + 0.5) * cell];
        const exit = [a.exitsLeft ? -30 : rr.width + 30, to[1]];
        const t = clock - a.born;
        let x, y, carrying = false;
        if (t < FETCH) { const k = t / FETCH; x = from[0] + (to[0] - from[0]) * k; y = from[1] + (to[1] - from[1]) * k; }
        else { const k = Math.min(1, (t - FETCH) / CARRY); x = to[0] + (exit[0] - to[0]) * k; y = to[1] + (exit[1] - to[1]) * k; carrying = true; }
        // A little ant: three body dots, plus the pixel it carries.
        g.fillStyle = "#2a1a10";
        for (let k = 0; k < 3; k++) { g.beginPath(); g.arc(x + (k - 1) * 3.2, y, k === 1 ? 2 : 2.4, 0, Math.PI * 2); g.fill(); }
        if (carrying) {
          g.fillStyle = rgb(engine.palette[a.take.color]);
          g.fillRect(x - cell / 2, y - cell - 3, cell, cell);
        }
      }
    }

    function frame(dt) {
      if (isMenuOpen()) return;
      if (!engine) return;
      clock += dt;
      sinceStep += dt;
      sinceSave += dt;
      ants = ants.filter((a) => clock - a.born <= FETCH + CARRY);
      let changed = false;
      while (sinceStep >= ANT_INTERVAL) {
        sinceStep -= ANT_INTERVAL;
        if (A.isFinished(engine) || !A.isWorking(engine)) continue;
        for (const t of A.step(engine)) {
          antCount++;
          ants.push({ take: t, born: clock, exitsLeft: t.spot < 2 || (t.spot === 2 && antCount % 2 === 0) });
        }
        changed = true;
      }
      if (changed) { drawControls(); if (A.isFinished(engine)) persist(); }
      if (sinceSave > 3) { sinceSave = 0; persist(); }
      drawPicture();
      drawAnts();
      if (A.isFinished(engine) && !ants.length && !ended) { ended = true; endCard(); }
    }

    function endCard() {
      const e = engine, won = A.isWon(e);
      const card = overlayCard(root,
        won && h("div", { style: { fontSize: "96px", lineHeight: 1 } }, e.subject),
        h("h2", won ? "Cleared!" : "Stuck!"),
        !won && h("p", "Every waiting spot is full and none can reach its color."),
        h("button.btn.prominent", { style: { background: "#a2845e" }, on: { click: () => { engine = null; ctx.root.querySelector(".overlay")?.remove(); puzzleStart(e.difficulty); } } }, "Play Again"),
        h("button.btn", { on: { click: () => { engine = null; render(); } } }, "Change Difficulty"));
      card.classList.add("clear");
      card.firstChild.animate([{ transform: "scale(.6)", opacity: 0 }, { transform: "scale(1)", opacity: 1 }], { duration: 400, easing: "cubic-bezier(.3,1.5,.5,1)" });
    }

    function puzzleStart(d) {
      stopLoop?.(); stopLoop = null;
      clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Drawing a picture…"));
      setTimeout(() => { start(A.create(d, (Math.random() * 2 ** 32) >>> 0)); persist(); }, 30);
    }

    function playing() {
      const e = engine;
      ctx.setActions([!A.isFinished(e) && pauseAction({
        tint: "#8b5a2b", canPause: () => !!engine && !A.isFinished(engine), summary: () => `${e.subject} · ${A.pixelsLeft(e)} pixels left`, rules: RULES, onRestart: () => { start(A.create(e.difficulty, (Math.random() * 2 ** 32) >>> 0)); persist(); }, restartLosesRun: true,
      }), { label: "New Game", onClick: async () => {
        if (e.taps > 0 && !A.isFinished(e) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
        saves.delete(ID); engine = null; render();
      } }].filter(Boolean));
      const side = Math.max(160, Math.min(window.innerWidth - 32, 528, window.innerHeight - 400));
      pic = makeCanvas(side, side);
      overlay = makeCanvas(10, 10);
      Object.assign(overlay.canvas.style, { position: "absolute", left: 0, top: 0, pointerEvents: "none", zIndex: 5 });
      leftEl = h("div.mono", { style: { color: "var(--text2)", fontWeight: 600 } });
      spotEls = [...Array(A.WAITING)].map(() => h("div", { style: { flex: 1, height: "52px", borderRadius: "10px", border: "1.5px dashed rgba(128,128,128,.5)", display: "flex", alignItems: "center", justifyContent: "center" } }));
      spotsEl = h("div", { style: { display: "flex", gap: "8px" } }, spotEls);
      lanesEl = h("div", { style: { display: "flex", gap: "8px" } });
      root.style.position = "relative";
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "14px" } },
        h("div.hud", h("span", { style: { fontSize: "28px" } }, e.subject), leftEl),
        h("div.center", pic.canvas), spotsEl, lanesEl), overlay.canvas);
      drawControls();
      stopLoop?.();
      stopLoop = loop(frame);
    }

    function render() {
      if (engine) playing();
      else { stopLoop?.(); stopLoop = null; setup(); }
    }
    render();
  },
};
