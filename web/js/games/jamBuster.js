// Jam Buster: cars (2 cells) and trucks (3) point one way. Tap one to drive it
// off the board; if something's in its way it Bumps and costs a Heart.
import { h, clear, haptic, reducedMotion } from "../core/ui.js";
import { saves, plural } from "../core/store.js";
import { levels, levelName, levelDifficulty, levelSeed, ramp, isChallenge } from "../core/levels.js";
import { levelPath, levelResult, pauseMenu } from "../core/menus.js";
import { sound } from "../core/sound.js";
import { makeRng, rint, rpick } from "../core/rng.js";
import { vehicleSVG, lotSVG, starSVG } from "./jamBusterArt.js";

const ID = "jamBuster";
const TINT = "#e64d3d";
/** Escapes closer together than this, in ms, make a run. */
const RUN_GAP = 1200;
const STEP = { up: [-1, 0], down: [1, 0], left: [0, -1], right: [0, 1] };
const DIRS = ["up", "down", "left", "right"];
const PAINTS = ["#ff3b30", "#007aff", "#34c759", "#ff9500", "#af52de", "#30b0c7", "#ff2d55", "#ffcc00"];
/** How long a blocked vehicle takes to reach what it hits, in ms. */
const LUNGE = 130;
const RULES = `Every vehicle points one way. Tap one to drive it straight off the board. If something is in its way, it bumps and you lose a heart.

Clear every vehicle before your hearts run out. Three hearts left earns three stars, two earns two, and one earns one.

Every fifth level is a Challenge: you get a single heart, so look before you tap. Clear it for all three stars.`;

/** What a level's board is made of. The same numbers as JamBusterEngine.Config. */
export function config(level) {
  const size = ramp(level, 5, 10);
  return {
    size,
    vehicles: Math.round(size * size * (0.2 + 0.12 * levelDifficulty(level))),
    trucks: level < 4 ? 0 : ramp(level, 15, 35),
    // How many in 100 random spots with a clear way out are passed over.
    pickiness: ramp(level, 0, 85),
    hearts: isChallenge(level) ? 1 : 3,
  };
}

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

export function create(level) {
  const { size, vehicles: count, trucks, pickiness, hearts } = config(level);
  const rng = makeRng(levelSeed(level, ID));
  const placed = [];
  let attempts = 0;
  while (placed.length < count && attempts < count * 200) {
    attempts++;
    const length = rint(rng, 100) < trucks ? 3 : 2;
    const v = { id: placed.length, row: rint(rng, size), col: rint(rng, size), length, direction: rpick(rng, DIRS), paint: rint(rng, 8) };
    const cells = cellsOf(v);
    if (!cells.every(([r, c]) => r >= 0 && c >= 0 && r < size && c < size)) continue;
    const taken = new Set(placed.flatMap((p) => cellsOf(p).map(([r, c]) => r * size + c)));
    if (cells.some(([r, c]) => taken.has(r * size + c))) continue;
    const all = [...placed, v];
    // Too many free vehicles make a board easy; late on, take what fits.
    if (!blocker({ size, vehicles: all }, v) && attempts < count * 100 && rint(rng, 100) < pickiness) continue;
    if (isSolvable(size, all)) placed.push(v);
  }
  return { level, size, vehicles: placed, startingHearts: hearts, hearts, taps: 0, total: placed.length };
}

/** 3 for a clean sweep, 2 after one Bump, 1 after more. */
export const starsOf = (e) => (isWon(e) ? Math.max(1, 3 - (e.startingHearts - e.hearts)) : 0);
const isWon = (e) => e.vehicles.length === 0;
const isLost = (e) => e.hearts <= 0 && !isWon(e);
const isFinished = (e) => isWon(e) || isLost(e);
const cleared = (e) => e.total - e.vehicles.length;

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), run = 0, lastEscape = 0, menu = null;
    // Saves from before levels can't be resumed.
    if (pending && !pending.level) { saves.delete(ID); pending = null; }
    const persist = () => { if (!engine) return; if (isFinished(engine)) saves.delete(ID); else saves.save(ID, engine); };
    const summary = (e) => `${cleared(e)}/${e.total} out · ${plural(e.hearts, "heart")}`;
    ctx.onCleanup(persist);

    function path() {
      ctx.setActions([]);
      ctx.setTitle(ctx.title);
      ctx.setFull(true);
      levelPath(root, {
        gameID: ID, tint: TINT, rules: RULES, saved: pending && { level: pending.level, summary: summary(pending) },
        onResume: () => start(pending), onPlay: play,
      });
    }
    function start(e) { pending = null; engine = e; run = 0; lastEscape = 0; persist(); window.scrollTo(0, 0); playing(); }
    function play(level) { start(create(level)); }
    function showLevels() { persist(); engine = null; pending = saves.load(ID); path(); }

    let board, heartsEl, outEl, barEl, s, els = new Map();

    function tap(v) {
      if (isFinished(engine)) return;
      const cur = engine.vehicles.find((x) => x.id === v.id);
      if (!cur) return;
      engine.taps++;
      const b = blocker(engine, cur);
      if (b) {
        engine.hearts--;
        run = 0;
        setTimeout(() => sound.play("bump"), LUNGE);
        haptic([30, 40, 30]);
        // The tapped vehicle drives into its blocker and rolls back; the blocker shakes.
        const [dr, dc] = STEP[cur.direction], [r, c] = cellsOf(cur)[cur.length - 1];
        const gap = Math.min(...cellsOf(b).map(([br, bc]) => Math.abs(br - r) + Math.abs(bc - c))) - 1, reach = (gap + 0.1) * s;
        els.get(cur.id).firstChild.animate([{ transform: "none", easing: "ease-in" }, { transform: `translate(${dc * reach}px, ${dr * reach}px)`, offset: LUNGE / (LUNGE + 350), easing: "ease-out" }, { transform: "none" }], { duration: LUNGE + 350 });
        const axis = b.direction === "left" || b.direction === "right" ? "X" : "Y", d = s * 0.08;
        if (!reducedMotion()) els.get(b.id).firstChild.animate([0, d, -d, d, -d, 0].map((x) => ({ transform: `translate${axis}(${x}px)` })), { duration: 300, delay: LUNGE });
        effect(starSVG(s * 0.9), c + 0.5 + dc * (gap + 0.5), r + 0.5 + dr * (gap + 0.5), [{ transform: "scale(.2)", opacity: 1 }, { transform: "scale(1.15)", opacity: 0 }], { duration: 350, delay: LUNGE });
        heartsEl.animate([{ transform: "scale(1)" }, { transform: "scale(1.3)" }, { transform: "scale(1)" }], { duration: 300 });
      } else {
        engine.vehicles = engine.vehicles.filter((x) => x.id !== cur.id);
        haptic(8);
        run = performance.now() - lastEscape < RUN_GAP ? run + 1 : 1;
        lastEscape = performance.now();
        sound.play("whoosh");
        sound.pop(run);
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
      if (isFinished(engine)) {
        if (isWon(engine)) levels.win(ID, engine.level, starsOf(engine)); else levels.lose(ID, engine.level);
        ctx.setActions([]);
        const ended = engine;
        setTimeout(() => { if (engine === ended && root.isConnected) endCard(); }, 550);
      }
    }

    /** Plays a short effect centered at (x, y), in cells, then removes it. */
    function effect(html, x, y, frames, timing) {
      if (reducedMotion()) return;
      const art = h("div", { html }), at = h("div", { style: { position: "absolute", left: x * s + "px", top: y * s + "px", transform: "translate(-50%,-50%)", pointerEvents: "none" } }, art);
      art.style.opacity = 0; // until its delay is over
      board.append(at);
      art.animate(frames, { easing: "ease-out", ...timing }).onfinish = () => at.remove();
    }

    function hud() {
      clear(heartsEl).append([...Array(engine.startingHearts)].map((_, i) => (i < engine.hearts ? "♥" : "♡")).join(" "));
      heartsEl.setAttribute("aria-label", plural(engine.hearts, "heart") + " left");
      barEl.style.width = (cleared(engine) / engine.total) * 100 + "%";
      outEl.textContent = `${cleared(engine)}/${engine.total}`;
    }

    function endCard() {
      const e = engine, bumps = e.startingHearts - e.hearts, p = levels.load(ID);
      levelResult(document.body, {
        tint: TINT, level: e.level, stars: starsOf(e), title: isWon(e) ? "Jam Busted!" : "Out of Hearts",
        detail: isLost(e) ? `${e.vehicles.length} still stuck` : bumps ? plural(bumps, "bump") : "Not a single bump!",
        canSkip: levels.canSkip(p) && e.level === levels.newest(p),
        onNext: () => play(e.level + 1), onReplay: () => play(e.level), onLevels: showLevels,
        onSkip: () => { levels.skip(ID); play(e.level + 1); },
      });
    }

    function playing() {
      const e = engine;
      ctx.setFull(false);
      ctx.setTitle(levelName(e.level));
      ctx.setActions([{ label: "❚❚", onClick: () => {
        menu?.remove();
        menu = pauseMenu(root, { tint: TINT, summary: summary(engine), rules: RULES, onRestart: () => play(e.level), onLevels: showLevels });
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
      outEl = h("div.mono", { style: { fontSize: "20px", fontWeight: 800 } });
      barEl = h("div", { style: { height: "100%", borderRadius: "99px", background: TINT, transition: "width .35s" } });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px" } }, h("div.hud", heartsEl, h("div", { style: { flex: 1, height: "10px", borderRadius: "99px", background: "var(--fill)", margin: "0 8px", overflow: "hidden" } }, barEl), outEl), board));
      hud();
    }

    path();
  },
};
