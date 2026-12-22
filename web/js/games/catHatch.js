// Cat Hatch view: drag blocks one cell at a time onto cats of their color.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap, clockText, clone } from "../core/store.js";
import * as C from "./catHatchEngine.js";

const ID = "catHatch";
const PAINTS = ["rgb(237,84,92)", "rgb(64,128,237)", "rgb(82,189,92)", "rgb(250,189,41)", "rgb(161,97,224)"];
const DARK = ["rgb(80,22,26)", "rgb(17,35,80)", "rgb(20,62,26)", "rgb(110,74,6)", "rgb(58,26,92)"];
/** A mark per color, so colors can be told apart without relying on hue. */
const MARKS = ["♥", "●", "♣", "★", "☾"];
const RULES = "Drag a block to slide it around the board, one cell at a time. Each block is a hatch for cats of its color: slide it onto a cat of its color and the cat drops in. A cat of any other color is in the way. The number on a block is how many more cats it takes; once it's full, it's gone. Sometimes you have to move a block out of the way first. Drop every cat before time runs out. Undo takes back a whole drag.";

/** A round, sitting cat with its color's mark on the tummy. */
function catSVG(color, size) {
  const fur = PAINTS[color], ink = "rgb(46,33,41)";
  return `<svg viewBox="0 0 100 100" width="${size}" height="${size}" style="display:block">
    <g stroke="${ink}" stroke-opacity=".6" stroke-width="3" stroke-linejoin="round" fill="${fur}">
      <path d="M20 32 L22 2 L44 18 Z M80 32 L78 2 L56 18 Z"/>
      <ellipse cx="50" cy="66" rx="36" ry="30"/>
      <ellipse cx="50" cy="38" rx="34" ry="26"/>
    </g>
    <ellipse cx="50" cy="77" rx="18" ry="15" fill="rgba(255,255,255,.75)"/>
    <text x="50" y="84" text-anchor="middle" font-size="18" font-weight="700" fill="${DARK[color]}" opacity=".8">${MARKS[color]}</text>
    <ellipse cx="37" cy="38" rx="5" ry="6" fill="${ink}"/><ellipse cx="63" cy="38" rx="5" ry="6" fill="${ink}"/>
    <circle cx="38" cy="36" r="1.8" fill="#fff"/><circle cx="64" cy="36" r="1.8" fill="#fff"/>
    <path d="M44 48 Q47 53 50 48 Q53 53 56 48" fill="none" stroke="${ink}" stroke-width="2.5" stroke-linecap="round"/>
    <ellipse cx="25" cy="45" rx="5" ry="3" fill="rgba(255,105,180,.45)"/><ellipse cx="75" cy="45" rx="5" ry="3" fill="rgba(255,105,180,.45)"/>
  </svg>`;
}

/** A Block: a chunky colored frame around a dark hatch. Cells grow to meet their neighbors, so it reads as one piece. */
function blockSVG(b, s) {
  const cells = new Set(b.shape.map(([r, c]) => r + "," + c));
  const has = (r, c) => cells.has(r + "," + c);
  const rect = ([r, c], inset, rad) => {
    const l = has(r, c - 1) ? -inset : inset, rt = has(r, c + 1) ? -inset : inset;
    const t = has(r - 1, c) ? -inset : inset, bt = has(r + 1, c) ? -inset : inset;
    return `<rect x="${c * s + l}" y="${r * s + t}" width="${s - l - rt}" height="${s - t - bt}" rx="${rad}"/>`;
  };
  const outer = b.shape.map((c) => rect(c, s * 0.05, s * 0.18)).join("");
  const inner = b.shape.map((c) => rect(c, s * 0.2, s * 0.12)).join("");
  const marks = b.shape.map(([r, c]) => `<text x="${c * s + s / 2}" y="${r * s + s / 2 + s * 0.06}" text-anchor="middle" font-size="${s * 0.24}" fill="${PAINTS[b.color]}" opacity=".5">${MARKS[b.color]}</text>`).join("");
  const W = C.widthOf(b) * s, H = C.heightOf(b) * s;
  return `<svg width="${W}" height="${H}" style="display:block;overflow:visible">
    <g fill="${DARK[b.color]}" opacity=".55">${outer}</g>
    <g transform="translate(0,${-s * 0.04})"><g fill="${PAINTS[b.color]}">${outer}</g><g fill="${DARK[b.color]}">${inner}</g>${marks}</g>
  </svg>`;
}

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, timer = null, endShown = false;
    let s = 50, boardEl, timeEl, countEl, undoBtn;
    let blockEls = new Map(), catEls = new Map();
    let drag = null; // {id, x, y, moved: [rows, cols], before}

    const persist = () => { if (!engine) return; if (C.isFinished(engine)) saves.delete(ID); else saves.save(ID, engine); };
    const stop = () => { clearInterval(timer); timer = null; };
    const run = () => {
      stop();
      let last = performance.now();
      timer = setInterval(() => {
        const now = performance.now(), dt = (now - last) / 1000;
        last = now;
        if (!engine || paused || C.isFinished(engine)) return;
        C.tick(engine, dt);
        updateHud();
        if (C.isFinished(engine)) { endDrag(); persist(); render(); }
      }, 250);
    };
    ctx.onHide(() => { if (engine && !C.isFinished(engine) && !paused) { endDrag(); paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop(); endDrag(); persist(); });

    const summary = (e) => `${cap(e.difficulty)} · ${C.dropped(e)}/${e.totalCats} cats · ${clockText(e.timeLeft)} left`;

    function setup() {
      ctx.setActions([]);
      stop();
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && summary(pending),
        startNeedsConfirmation: !!pending && C.hasStarted(pending) && !C.isFinished(pending),
        onResume: () => start(pending),
        onStart: (d) => newGame(d),
      });
    }
    function newGame(d) {
      saves.delete(ID);
      pending = null; engine = null;
      clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Rounding up the cats…"));
      setTimeout(() => start(C.create(d, (Math.random() * 2 ** 32) >>> 0)), 30);
    }
    function start(e) { pending = null; paused = false; endShown = false; drag = null; engine = e; persist(); render(); }

    // MARK: Drag

    function dragTo(id, rows, cols) {
      let changed = false;
      while ((drag.moved[0] !== rows || drag.moved[1] !== cols) && C.blockById(engine, id)) {
        const dr = rows - drag.moved[0], dc = cols - drag.moved[1];
        const v = dr === 0 ? null : dr > 0 ? "down" : "up";
        const hz = dc === 0 ? null : dc > 0 ? "right" : "left";
        const tries = (Math.abs(dr) >= Math.abs(dc) ? [v, hz] : [hz, v]).filter(Boolean);
        const d = tries.find((t) => C.canSlide(engine, id, t));
        if (!d) break;
        const res = C.slide(engine, id, d);
        drag.moved[0] += C.DIRS[d][0];
        drag.moved[1] += C.DIRS[d][1];
        changed = true;
        for (const cid of res.dropped) {
          const el = catEls.get(cid);
          catEls.delete(cid);
          haptic(12);
          el?.animate([{ transform: el.style.transform + " scale(1)", opacity: 1 }, { transform: el.style.transform + " scale(.2)", opacity: 0 }], { duration: 260, easing: "ease-in" }).finished.then(() => el.remove());
        }
        if (res.emptied) {
          haptic([20, 30, 20]);
          const el = blockEls.get(id);
          blockEls.delete(id);
          if (el) {
            el.style.transition = "transform .25s, opacity .3s";
            el.style.opacity = "0";
            el.style.pointerEvents = "none";
            setTimeout(() => el.remove(), 320);
          }
        }
      }
      if (!changed) return;
      placeBlock(id);
      updateHud();
      if (!C.blockById(engine, id) || C.isFinished(engine)) endDrag();
      if (C.isFinished(engine)) { persist(); setTimeout(render, 350); }
    }

    function endDrag() {
      if (!drag) return;
      if (engine) { C.markUndoPoint(engine, drag.before); persist(); }
      const el = blockEls.get(drag.id);
      if (el) { el.style.zIndex = ""; el.style.filter = ""; }
      drag = null;
      if (engine && !C.isFinished(engine)) updateHud();
    }

    function placeBlock(id) {
      const b = C.blockById(engine, id), el = blockEls.get(id);
      if (!b || !el) return;
      el.style.transform = `translate(${b.col * s}px, ${b.row * s}px)`;
      el.querySelector(".room").textContent = b.room;
    }

    function updateHud() {
      const e = engine;
      timeEl.textContent = clockText(e.timeLeft);
      timeEl.style.color = e.timeLeft < 20 ? "var(--red)" : "";
      countEl.textContent = `${C.dropped(e)}/${e.totalCats}`;
      undoBtn.disabled = !C.canUndo(e);
    }

    function endCard() {
      const e = engine;
      stop();
      const items = C.isWon(e)
        ? [h("div", { html: catSVG(3, 64) }), h("h2", "All Cats Home!"), h("p", `${cap(e.difficulty)} · ${clockText(e.timeLeft)} to spare`)]
        : [h("h2", "Time's Up"), h("b.mono", `${C.dropped(e)}/${e.totalCats} cats dropped`),
          h("button.btn", { style: { color: "var(--purple, #a155e0)" }, on: { click: () => { C.restart(engine); endShown = false; persist(); render(); } } }, "Try This Board Again")];
      overlayCard(root, ...items,
        h("button.btn.prominent", { style: { background: "rgb(161,97,224)" }, on: { click: () => newGame(e.difficulty) } }, "Play Again"),
        h("button.btn", { on: { click: () => { saves.delete(ID); engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !C.isFinished(e) && !paused && { label: "❚❚", onClick: () => { endDrag(); paused = true; persist(); render(); } },
        { label: "New Game", onClick: async () => {
          if (C.hasStarted(engine) && !C.isFinished(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const W = Math.min(window.innerWidth - 32, 528);
      const side = Math.max(240, Math.min(W, window.innerHeight - 230));
      s = side / e.size;
      timeEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 800 } });
      countEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 800 } });
      undoBtn = h("button.btn", { style: { color: "rgb(161,97,224)", alignSelf: "center" },
        on: { click: () => { endDrag(); C.undo(engine); persist(); render(); } } }, "↶ Undo");

      let tiles = "";
      for (let r = 0; r < e.size; r++) for (let c = 0; c < e.size; c++) if ((r + c) % 2) tiles += `<rect x="${c * s}" y="${r * s}" width="${s}" height="${s}"/>`;
      let walls = "";
      for (const [r, c] of e.walls) walls += `<rect x="${c * s + s * 0.04}" y="${r * s + s * 0.04}" width="${s * 0.92}" height="${s * 0.92}" rx="${s * 0.16}"/>`;
      boardEl = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "14px", background: "rgb(250,235,214)", overflow: "hidden", margin: "0 auto", touchAction: "none", userSelect: "none" },
        html: `<svg width="${side}" height="${side}" style="position:absolute;inset:0">
          <defs><linearGradient id="chWall" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#8c8c8c"/><stop offset="1" stop-color="#616161"/></linearGradient></defs>
          <g fill="rgba(237,217,191,.7)">${tiles}</g><g fill="url(#chWall)" stroke="rgba(0,0,0,.3)" stroke-width="1.5">${walls}</g></svg>` });
      catEls = new Map();
      for (const cat of e.board.cats) {
        const el = h("div", { "aria-label": `${C.COLOR_NAMES[cat.color]} cat`, html: catSVG(cat.color, s * 0.84),
          style: { position: "absolute", left: 0, top: 0, padding: s * 0.08 + "px", transform: `translate(${cat.cell[1] * s}px, ${cat.cell[0] * s}px)`, transformOrigin: "center", pointerEvents: "none" } });
        catEls.set(cat.id, el);
        boardEl.append(el);
      }
      blockEls = new Map();
      for (const b of e.board.blocks) {
        const first = b.shape[0];
        const el = h("div", { role: "button", "aria-label": `${C.COLOR_NAMES[b.color]} block, room for ${b.room} more`,
          style: { position: "absolute", left: 0, top: 0, width: C.widthOf(b) * s + "px", height: C.heightOf(b) * s + "px", transition: "transform .15s ease-out", pointerEvents: "none" },
          html: blockSVG(b, s) },
        h("div.room", { style: { position: "absolute", left: first[1] * s + s * 0.02 + "px", top: first[0] * s - s * 0.02 + "px", width: s * 0.36 + "px", height: s * 0.36 + "px",
          borderRadius: "50%", background: DARK[b.color], border: "1.5px solid rgba(255,255,255,.8)", color: "#fff", fontWeight: 900, fontSize: s * 0.26 + "px",
          display: "flex", alignItems: "center", justifyContent: "center", boxSizing: "border-box" } }, b.room));
        // Only the Block's own cells take touches, not the gaps in an L or T.
        for (const [r, c] of b.shape) {
          el.append(h("div", { style: { position: "absolute", left: c * s + "px", top: r * s + "px", width: s + "px", height: s + "px", pointerEvents: "auto", cursor: "grab" },
            on: { pointerdown: (ev) => {
              if (paused || C.isFinished(engine) || drag) return;
              ev.preventDefault();
              ev.target.setPointerCapture(ev.pointerId);
              drag = { id: b.id, x: ev.clientX, y: ev.clientY, moved: [0, 0], before: clone(engine.board) };
              el.style.zIndex = 2;
              el.style.filter = "drop-shadow(0 4px 6px rgba(0,0,0,.35))";
            },
            pointermove: (ev) => {
              if (!drag || drag.id !== b.id) return;
              dragTo(b.id, Math.round((ev.clientY - drag.y) / s), Math.round((ev.clientX - drag.x) / s));
            },
            pointerup: () => { if (drag?.id === b.id) endDrag(); },
            pointercancel: () => { if (drag?.id === b.id) endDrag(); } } }));
        }
        blockEls.set(b.id, el);
        boardEl.append(el);
        placeBlock(b.id);
      }
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "14px", width: W + "px", margin: "0 auto" } },
        h("div.hud", h("div", h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Time"), timeEl),
          h("div", { style: { textAlign: "right" } }, h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Cats"), countEl)),
        boardEl, undoBtn));
      updateHud();
      if (C.isFinished(e)) {
        if (!endShown) { endShown = true; endCard(); }
        return;
      }
      if (paused) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: "rgb(161,97,224)" } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, summary(e)),
          h("button.btn.prominent", { style: { background: "rgb(161,97,224)" }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { C.restart(engine); paused = false; persist(); render(); } } }, "Restart"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
        stop();
        return;
      }
      run();
    }

    function render() { endShown = false; if (engine) playing(); else setup(); }
    render();
  },
};
