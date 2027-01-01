// Cat Hatch view: drag blocks one cell at a time onto cats of their color.
import { h, clear, haptic } from "../core/ui.js";
import { clone, plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { mark } from "../core/marks.js";
import { levelGame, moveStars, undoRestart } from "../core/levelgame.js";
import * as C from "./catHatchEngine.js";

const TINT = "#e08542";
const PAINTS = ["rgb(237,84,92)", "rgb(64,128,237)", "rgb(82,189,92)", "rgb(250,189,41)", "rgb(161,97,224)", "rgb(26,173,173)"];
const DARK = ["rgb(80,22,26)", "rgb(17,35,80)", "rgb(20,62,26)", "rgb(110,74,6)", "rgb(58,26,92)", "rgb(6,60,62)"];
const RULES = `Drag a block to slide it around the room, one cell at a time. Each block is a hatch for cats of its color: slide it onto one and the cat drops in. A cat of any other color is in the way, and so is the furniture.

The number on a block is how many more cats it takes. Once it's full, it's gone. Sometimes you have to move a block out of the way first.

Send every cat home in few moves to earn more stars. Dragging one block counts as a single move, however far it goes and even if you let go on the way, until you move another. Undo takes back a whole drag, but the move still counts.

Every fifth level is a Challenge with more blocks shut in.`;

/** A round, sitting cat with any Mark on the tummy. */
function catSVG(color, size) {
  const fur = PAINTS[color], ink = "rgb(46,33,41)";
  return `<svg viewBox="0 0 100 100" width="${size}" height="${size}" style="display:block">
    <g stroke="${ink}" stroke-opacity=".6" stroke-width="3" stroke-linejoin="round" fill="${fur}">
      <path d="M20 32 L22 2 L44 18 Z M80 32 L78 2 L56 18 Z"/>
      <ellipse cx="50" cy="66" rx="36" ry="30"/>
      <ellipse cx="50" cy="38" rx="34" ry="26"/>
    </g>
    <ellipse cx="50" cy="77" rx="18" ry="15" fill="rgba(255,255,255,.75)"/>
    ${mark(color, 50, 77, 18, DARK[color], 'opacity=".8"')}
    <ellipse cx="37" cy="38" rx="5" ry="6" fill="${ink}"/><ellipse cx="63" cy="38" rx="5" ry="6" fill="${ink}"/>
    <circle cx="38" cy="36" r="1.8" fill="#fff"/><circle cx="64" cy="36" r="1.8" fill="#fff"/>
    <path d="M44 48 Q47 53 50 48 Q53 53 56 48" fill="none" stroke="${ink}" stroke-width="2.5" stroke-linecap="round"/>
    <ellipse cx="25" cy="45" rx="5" ry="3" fill="rgba(255,105,180,.45)"/><ellipse cx="75" cy="45" rx="5" ry="3" fill="rgba(255,105,180,.45)"/>
  </svg>`;
}

/**
 * One smooth outline around a Block's cells, so its sides run straight past
 * every join and its inside corners are as round as its outside ones. The same
 * as CellsOutline on iOS: `inset` pulls it in from the cells' edges, `corner`
 * rounds the corners that stick out and `notch` those that turn in, in cells.
 */
function outline(shape, s, inset, corner, notch) {
  const cells = new Set(shape.map(([r, c]) => r + "," + c)), has = (r, c) => cells.has(r + "," + c);
  // The sides with no neighbor, each [x, y, dx, dy], running clockwise around its cell.
  const edges = [];
  for (const [r, c] of shape) {
    if (!has(r - 1, c)) edges.push([c, r, 1, 0]);
    if (!has(r, c + 1)) edges.push([c + 1, r, 0, 1]);
    if (!has(r + 1, c)) edges.push([c + 1, r + 1, -1, 0]);
    if (!has(r, c - 1)) edges.push([c, r + 1, 0, -1]);
  }
  let d = "";
  while (edges.length) {
    // Follow the sides around, rounding each corner. Where two cells touch at
    // a corner, turn right to stay on the same cell.
    const first = edges.pop();
    let edge = first, from = "M";
    do {
      const x = edge[0] + edge[2], y = edge[1] + edge[3], turn = (e) => edge[2] * e[3] - edge[3] * e[2];
      const next = [first, ...edges].filter((e) => e[0] === x && e[1] === y).sort((a, b) => turn(b) - turn(a))[0];
      if (turn(next)) {
        const px = x - inset * (edge[3] + next[3]), py = y + inset * (edge[2] + next[2]), r = turn(next) > 0 ? corner : notch;
        d += `${from}${(px - edge[2] * r) * s} ${(py - edge[3] * r) * s}A${r * s} ${r * s} 0 0 ${turn(next) > 0 ? 1 : 0} ${(px + next[2] * r) * s} ${(py + next[3] * r) * s}`;
        from = "L";
      }
      if (next !== first) edges.splice(edges.indexOf(next), 1);
      edge = next;
    } while (edge !== first);
    d += "Z";
  }
  return `<path d="${d}"/>`;
}

/** A Block: a chunky colored frame around a dark hatch. */
function blockSVG(b, s) {
  const outer = outline(b.shape, s, 0.05, 0.18, 0.1), inner = outline(b.shape, s, 0.2, 0.12, 0.2);
  const marks = b.shape.map(([r, c]) => mark(b.color, c * s + s / 2, r * s + s / 2, s * 0.24, PAINTS[b.color], 'opacity=".5"')).join("");
  const W = C.widthOf(b) * s, H = C.heightOf(b) * s;
  return `<svg width="${W}" height="${H}" style="display:block;overflow:visible">
    <g fill="${DARK[b.color]}" opacity=".55">${outer}</g>
    <g transform="translate(0,${-s * 0.04})"><g fill="${PAINTS[b.color]}">${outer}</g><g fill="${DARK[b.color]}">${inner}</g>${marks}</g>
  </svg>`;
}

/** A wooden floor with sunlight across it, and furniture on the Walls. */
function roomSVG(n, s, walls) {
  const side = n * s, line = "rgb(179,147,109)";
  let art = `<rect width="${side}" height="${side}" fill="rgb(230,189,140)"/>`;
  for (let r = 0; r < n; r++) {
    if (r % 2) art += `<rect y="${r * s}" width="${side}" height="${s}" fill="rgb(218,179,133)"/>`;
    art += `<rect y="${r * s}" width="${side}" height="1" fill="${line}"/>`;
    for (let c = (r * 2) % 3; c < n; c += 3) art += `<rect x="${c * s}" y="${r * s}" width="1" height="${s}" fill="${line}"/>`;
  }
  for (let c = 1; c < n; c++) art += `<rect x="${c * s - 0.5}" width="1" height="${side}" fill="rgba(255,255,255,.18)"/>`;
  for (const x of [0.08, 0.42]) art += `<path d="M${side * (x + 0.22)} 0H${side * (x + 0.5)}L${side * (x + 0.28)} ${side}H${side * x}Z" fill="rgba(255,242,179,.28)"/>`;
  for (const [r, c] of walls) {
    const piece = [plant, books, stool][(r * 7 + c * 5) % 3]();
    art += `<g transform="translate(${c * s} ${r * s}) scale(${s / 100})"><rect x="4" y="4" width="92" height="92" rx="16" fill="rgb(92,64,51)" stroke="rgba(0,0,0,.35)" stroke-width="3"/>${piece}</g>`;
  }
  return `<svg width="${side}" height="${side}" style="position:absolute;inset:0" aria-hidden="true">${art}</svg>`;
}
const plant = () => `<circle cx="50" cy="50" r="30" fill="rgb(204,115,82)"/>` + [...Array(7)].map((_, i) =>
  `<ellipse cx="71" cy="50" rx="19" ry="9" transform="rotate(${(i * 360) / 7} 50 50)" fill="rgb(64,${i % 2 ? 168 : 143},82)"/>`).join("");
const books = () => ["rgb(184,66,64)", "rgb(237,219,184)", "rgb(61,102,140)"].map((fill, i) => {
  const w = 70 - i * 8, x = 50 - w / 2 + 3 * (i % 2), y = 66 - i * 20;
  return `<rect x="${x}" y="${y}" width="${w}" height="18" rx="3" fill="${fill}"/><rect x="${x + w * 0.12}" y="${y}" width="${w * 0.06}" height="18" fill="rgba(255,255,255,.5)"/>`;
}).join("");
const stool = () => `<rect x="15" y="15" width="70" height="70" rx="20" fill="rgb(122,127,156)"/><circle cx="50" cy="50" r="5" fill="rgba(0,0,0,.35)"/>`;

export default {
  mount(ctx) {
    let s = 50, boardEl, countEl, starsEl, footerEl;
    let blockEls = new Map(), catEls = new Map();
    let drag = null; // {id, x, y, moved: [rows, cols], before}
    const game = levelGame(ctx, {
      id: "catHatch", tint: TINT, rules: RULES, hasColorMarks: true, E: C, draw, onLeave: endDrag,
      summary: (e) => `${C.dropped(e)}/${e.totalCats} cats · ${plural(e.moves, "move")}`,
      result: (e) => ({ title: "All Cats Home!", detail: plural(e.moves, "move") + (C.starsOf(e) === 3 ? "" : ` · 3 stars takes ${C.starLimits(e)[0]}`) }),
    });

    // MARK: Drag

    function dragTo(id, rows, cols) {
      const engine = game.engine;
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
        if (res.emptied) sound.play("star"); else if (res.dropped.length) sound.pop(res.dropped.length);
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
      if (!C.blockById(engine, id)) endDrag();
    }

    function endDrag() {
      if (!drag) return;
      C.markUndoPoint(game.engine, drag.before);
      const el = blockEls.get(drag.id);
      if (el) { el.style.zIndex = ""; el.style.filter = ""; }
      drag = null;
      updateHud();
      game.commit();
    }

    function placeBlock(id) {
      const b = C.blockById(game.engine, id), el = blockEls.get(id);
      if (!b || !el) return;
      el.style.transform = `translate(${b.col * s}px, ${b.row * s}px)`;
      el.querySelector(".room").textContent = b.room;
    }

    function updateHud() {
      const e = game.engine;
      countEl.textContent = `${C.dropped(e)}/${e.totalCats}`;
      clear(starsEl).append(moveStars("Moves", e.moves, C.starsOf(e), C.starLimits(e)));
      clear(footerEl).append(undoRestart({ tint: TINT, canUndo: C.canUndo(e), canRestart: C.hasStarted(e), onRestart: game.restart, onUndo: () => {
        sound.play("tap");
        endDrag();
        C.undo(e);
        game.commit();
        game.redraw();
      } }));
    }

    function draw(e) {
      drag = null;
      const W = Math.min(window.innerWidth - 32, 528);
      const side = Math.max(240, Math.min(W, window.innerHeight - 230));
      s = side / e.size;
      countEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 800 } });
      starsEl = h("div");
      footerEl = h("div");
      boardEl = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "14px", overflow: "hidden", margin: "0 auto", touchAction: "none", userSelect: "none" }, html: roomSVG(e.size, s, e.walls) });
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
        h("div.room", { style: { position: "absolute", left: (first[1] + 0.05) * s + "px", top: (first[0] + 0.01) * s + "px", width: s * 0.36 + "px", height: s * 0.36 + "px",
          borderRadius: "50%", background: DARK[b.color], border: "1.5px solid rgba(255,255,255,.8)", color: "#fff", fontWeight: 900, fontSize: s * 0.26 + "px",
          display: "flex", alignItems: "center", justifyContent: "center", boxSizing: "border-box" } }, b.room));
        // Only the Block's own cells take touches, not the gaps in an L or T.
        for (const [r, c] of b.shape) {
          el.append(h("div", { style: { position: "absolute", left: c * s + "px", top: r * s + "px", width: s + "px", height: s + "px", pointerEvents: "auto", cursor: "grab" },
            on: { pointerdown: (ev) => {
              if (game.paused || game.isOver() || drag) return;
              ev.preventDefault();
              ev.target.setPointerCapture(ev.pointerId);
              drag = { id: b.id, x: ev.clientX, y: ev.clientY, moved: [0, 0], before: clone(e.board) };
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
      const el = h("div", { style: { display: "flex", flexDirection: "column", gap: "14px", width: W + "px", margin: "0 auto", minHeight: "calc(100dvh - 90px)" } },
        h("div.hud", h("div", { style: { display: "flex", alignItems: "center", gap: "8px" }, "aria-label": "Cats home" }, h("div", { html: catSVG(3, 36) }), countEl), starsEl),
        h("div", { style: { flex: 1, display: "flex", alignItems: "center" } }, boardEl), footerEl);
      updateHud();
      return el;
    }
  },
};
