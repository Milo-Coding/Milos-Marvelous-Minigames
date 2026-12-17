// Jam Buster: cars (2 cells) and trucks (3) point one way. Tap one to drive it
// off the board; if something's in its way it Bumps and costs a Heart.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import { makeRng, rint, rpick } from "../core/rng.js";

const ID = "jamBuster";
const HEARTS = 3;
const CONFIG = { easy: { size: 6, vehicles: 10 }, medium: { size: 8, vehicles: 20 }, hard: { size: 10, vehicles: 32 } };
const STEP = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
const DIRS = ["up", "down", "left", "right"];
const PAINTS = ["#ff3b30", "#007aff", "#34c759", "#ff9500", "#af52de", "#30b0c7", "#ff2d55", "#ffcc00"];
const ARROWS = { up: "↑", down: "↓", left: "←", right: "→" };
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
        for (const id of [cur.id, b.id]) {
          const el = els.get(id);
          const hz = ["left", "right"].includes(engine.vehicles.find((x) => x.id === id).direction);
          const d = s * 0.12;
          el.firstChild.animate([0, d, -d, d, -d, 0].map((x) => ({ transform: hz ? `translateX(${x}px)` : `translateY(${x}px)` })), { duration: 300 });
        }
        heartsEl.animate([{ transform: "scale(1)" }, { transform: "scale(1.3)" }, { transform: "scale(1)" }], { duration: 300 });
      } else {
        engine.vehicles = engine.vehicles.filter((x) => x.id !== cur.id);
        haptic(8);
        const el = els.get(cur.id);
        const side = s * engine.size;
        const [dr, dc] = STEP[cur.direction];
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
      let grid = "";
      for (let i = 1; i < e.size; i++) grid += `<line x1="${i * s}" y1="0" x2="${i * s}" y2="${side}"/><line x1="0" y1="${i * s}" x2="${side}" y2="${i * s}"/>`;
      board = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "12px", background: "#525252", overflow: "hidden", margin: "0 auto" },
        html: `<svg width="${side}" height="${side}" style="position:absolute;inset:0"><g stroke="rgba(255,255,255,.12)" stroke-dasharray="4 4">${grid}</g></svg>` });
      els = new Map();
      for (const v of e.vehicles) {
        const cells = cellsOf(v);
        const r0 = Math.min(v.row, cells[v.length - 1][0]), c0 = Math.min(v.col, cells[v.length - 1][1]);
        const hz = v.direction === "left" || v.direction === "right";
        const w = hz ? v.length * s : s, hh = hz ? s : v.length * s;
        const col = PAINTS[v.paint % PAINTS.length];
        const shield = { up: "top", down: "bottom", left: "left", right: "right" }[v.direction];
        const ws = h("div", { style: { position: "absolute", [shield]: s * 0.12 + "px", ...(hz ? { top: "50%", marginTop: -s * 0.3 + "px", width: s * 0.18 + "px", height: s * 0.6 + "px" } : { left: "50%", marginLeft: -s * 0.3 + "px", height: s * 0.18 + "px", width: s * 0.6 + "px" }), borderRadius: s * 0.1 + "px", background: "rgba(255,255,255,.55)" } });
        const body = h("div", { style: { position: "absolute", inset: s * 0.08 + "px", borderRadius: s * 0.25 + "px", background: `linear-gradient(color-mix(in srgb, ${col} 80%, white), ${col})`, display: "flex", alignItems: "center", justifyContent: "center", color: "#fff", fontWeight: 900, fontSize: s * 0.42 + "px", textShadow: "0 1px 1px rgba(0,0,0,.3)" } }, ARROWS[v.direction], ws);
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
