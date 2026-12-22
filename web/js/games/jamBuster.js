// Jam Buster: cars (2 cells) and trucks (3) point one way. Tap one to drive it
// off the board; if something's in its way it Bumps and costs a Heart.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import { makeRng, rint, rpick } from "../core/rng.js";
import { vehicleSVG, lotSVG, starSVG } from "./jamBusterArt.js";

const ID = "jamBuster";
const HEARTS = 3;
const CONFIG = { easy: { size: 6, vehicles: 10 }, medium: { size: 8, vehicles: 20 }, hard: { size: 10, vehicles: 32 } };
const STEP = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
const DIRS = ["up", "down", "left", "right"];
const PAINTS = ["#ff3b30", "#007aff", "#34c759", "#ff9500", "#af52de", "#30b0c7", "#ff2d55", "#ffcc00"];
/** How long a blocked vehicle takes to reach what it hits, in ms. */
const LUNGE = 130;
const RULES = "Every car points one way. Tap a car to drive it straight off the board. If something's in its way it bumps and you lose a heart. Clear every car before you lose all 3 hearts.";

export const cellsOf = (v) => [...Array(v.length)].map((_, k) => [v.row + k * STEP[v.direction][0], v.col + k * STEP[v.direction][1]]);

export function blocker(e, v) {
  const occ = new Map();
  for (const o of e.vehicles) if (o.id !== v.id) for (const [r, c] of cellsOf(o)) occ.set(r * e.size + c, o);
  let [r, c] = cellsOf(v)[v.length - 1];
  const [dr, dc] = STEP[v.direction];
  for (;;) {
    r += dr; c += dc;
    if (r < 0 || c < 0 || r >= e.size || c >= e.size) return null;
    const o = occ.get(r * e.size + c);
    if (o) return o;
  }
}

function isSolvable(size, vehicles) {
  const e = { size, vehicles: vehicles.slice() };
  while (e.vehicles.length) {
    const free = e.vehicles.find((v) => !blocker(e, v));
    if (!free) return false;
    e.vehicles = e.vehicles.filter((v) => v !== free);
  }
  return true;
}

export function create(difficulty, seed) {
  const { size, vehicles: count } = CONFIG[difficulty];
  const rng = makeRng(seed);
  const placed = [];
  let attempts = 0;
  while (placed.length < count && attempts < count * 200) {
    attempts++;
    const length = rint(rng, 4) === 0 ? 3 : 2;
    const v = { id: placed.length, row: rint(rng, size), col: rint(rng, size), length, direction: rpick(rng, DIRS), paint: rint(rng, 8) };
    const cells = cellsOf(v);
    if (!cells.every(([r, c]) => r >= 0 && c >= 0 && r < size && c < size)) continue;
    const taken = new Set(placed.flatMap((p) => cellsOf(p).map(([r, c]) => r * size + c)));
    if (cells.some(([r, c]) => taken.has(r * size + c))) continue;
    if (isSolvable(size, [...placed, v])) placed.push(v);
  }
  return { difficulty, size, vehicles: placed, hearts: HEARTS, taps: 0, total: placed.length };
}

const isWon = (e) => e.vehicles.length === 0;
const isLost = (e) => e.hearts <= 0 && !isWon(e);
const isFinished = (e) => isWon(e) || isLost(e);
const cleared = (e) => e.total - e.vehicles.length;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID);
    const persist = () => { if (!engine) return; if (isFinished(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onCleanup(persist);

    function setup() {
      ctx.setActions([]);
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && `${cap(pending.difficulty)} · ${cleared(pending)}/${pending.total} out · ${pending.hearts} hearts`,
        startNeedsConfirmation: !!pending && pending.taps > 0 && !isFinished(pending),
        onResume: () => { engine = pending; pending = null; render(); },
        onStart: (d) => { pending = null; newGame(d); },
      });
    }
    function newGame(d) { engine = create(d, (Math.random() * 2 ** 32) >>> 0); persist(); render(); }

    let board, heartsEl, outEl, s, els = new Map();

    function tap(v) {
      if (isFinished(engine)) return;
      const cur = engine.vehicles.find((x) => x.id === v.id);
      if (!cur) return;
      engine.taps++;
      const b = blocker(engine, cur);
      if (b) {
        engine.hearts--;
        haptic([30, 40, 30]);
        // The tapped vehicle drives into its blocker and rolls back; the blocker shakes.
        const [dr, dc] = STEP[cur.direction], [r, c] = cellsOf(cur)[cur.length - 1];
        const gap = Math.min(...cellsOf(b).map(([br, bc]) => Math.abs(br - r) + Math.abs(bc - c))) - 1, reach = (gap + 0.1) * s;
        els.get(cur.id).firstChild.animate([{ transform: "none", easing: "ease-in" }, { transform: `translate(${dc * reach}px, ${dr * reach}px)`, offset: LUNGE / (LUNGE + 350), easing: "ease-out" }, { transform: "none" }], { duration: LUNGE + 350 });
        const axis = b.direction === "left" || b.direction === "right" ? "X" : "Y", d = s * 0.08;
        els.get(b.id).firstChild.animate([0, d, -d, d, -d, 0].map((x) => ({ transform: `translate${axis}(${x}px)` })), { duration: 300, delay: LUNGE });
        effect(starSVG(s * 0.9), c + 0.5 + dc * (gap + 0.5), r + 0.5 + dr * (gap + 0.5), [{ transform: "scale(.2)", opacity: 1 }, { transform: "scale(1.15)", opacity: 0 }], { duration: 350, delay: LUNGE });
        heartsEl.animate([{ transform: "scale(1)" }, { transform: "scale(1.3)" }, { transform: "scale(1)" }], { duration: 300 });
      } else {
        engine.vehicles = engine.vehicles.filter((x) => x.id !== cur.id);
        haptic(8);
        const el = els.get(cur.id);
        const side = s * engine.size;
        const [dr, dc] = STEP[cur.direction];
        // Exhaust hangs where its back end was.
        for (let i = 0; i < 3; i++) {
          const back = (i * 0.16 + 0.1) * s, across = (i - 1) * 0.16 * s;
          effect(`<div style="width:${s * 0.3}px;height:${s * 0.3}px;border-radius:50%;background:rgba(255,255,255,.45)"></div>`, cur.col + 0.5 - dc * 0.4, cur.row + 0.5 - dr * 0.4,
            [{ transform: "scale(.4)", opacity: 1 }, { transform: `translate(${-dc * back + dr * across}px, ${-dr * back + dc * across}px) scale(1.5)`, opacity: 0 }], { duration: 500 });
        }
        el.style.transition = "transform .35s ease-in";
        el.style.transform += ` translate(${dc * side}px, ${dr * side}px)`;
        el.style.pointerEvents = "none";
        setTimeout(() => el.remove(), 400);
        els.delete(cur.id);
      }
      persist();
      hud();
      if (isFinished(engine)) setTimeout(endCard, isWon(engine) ? 350 : 300);
    }

    /** Plays a short effect centered at (x, y), in cells, then removes it. */
    function effect(html, x, y, frames, timing) {
      const art = h("div", { html }), at = h("div", { style: { position: "absolute", left: x * s + "px", top: y * s + "px", transform: "translate(-50%,-50%)", pointerEvents: "none" } }, art);
      art.style.opacity = 0; // until its delay is over
      board.append(at);
      art.animate(frames, { easing: "ease-out", ...timing }).onfinish = () => at.remove();
    }

    function hud() {
      heartsEl.textContent = [...Array(HEARTS)].map((_, i) => (i < engine.hearts ? "♥" : "♡")).join(" ");
      outEl.textContent = `${cleared(engine)}/${engine.total} out`;
    }

    function endCard() {
      const e = engine;
      overlayCard(root, h("h2", isWon(e) ? "Jam Busted!" : "Out of Hearts"),
        h("p", `${cap(e.difficulty)} · ${cleared(e)}/${e.total} out`),
        h("button.btn.prominent", { on: { click: () => newGame(e.difficulty) } }, "Play Again"),
        h("button.btn", { on: { click: () => { engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
    }

    function playing() {
      const e = engine;
      ctx.setActions([{ label: "New Game", onClick: async () => {
        if (e.taps > 0 && !isFinished(e) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
        saves.delete(ID); engine = null; render();
      } }]);
      const side = Math.min(window.innerWidth - 32, 528, window.innerHeight - 160);
      s = side / e.size;
      board = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "12px", overflow: "hidden", margin: "0 auto" }, html: lotSVG(e.size, side) });
      els = new Map();
      for (const v of e.vehicles) {
        const cells = cellsOf(v);
        const r0 = Math.min(v.row, cells[v.length - 1][0]), c0 = Math.min(v.col, cells[v.length - 1][1]);
        const hz = v.direction === "left" || v.direction === "right";
        const w = hz ? v.length * s : s, hh = hz ? s : v.length * s;
        const pad = s * 0.05;
        const body = h("div", { style: { position: "absolute", left: pad + "px", top: pad + "px" }, html: vehicleSVG(v, PAINTS[v.paint % PAINTS.length], v.length * s - 2 * pad, s - 2 * pad) });
        const el = h("div", { role: "button", "aria-label": `${v.length === 3 ? "Truck" : "Car"} pointing ${v.direction}`, style: { position: "absolute", left: 0, top: 0, width: w + "px", height: hh + "px", transform: `translate(${c0 * s}px, ${r0 * s}px)`, cursor: "pointer" }, on: { click: () => tap(v) } }, body);
        els.set(v.id, el);
        board.append(el);
      }
      heartsEl = h("div", { style: { color: "var(--red)", fontSize: "24px", letterSpacing: "2px" } });
      outEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 700 } });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } }, h("div.hud", heartsEl, outEl), board));
      hud();
      if (isFinished(e)) endCard();
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
