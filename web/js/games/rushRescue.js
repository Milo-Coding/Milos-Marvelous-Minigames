// Rush Rescue view: tap vehicles to drive them into Bays; passengers board
// one every 0.17 s.
import { h, clear, haptic, reducedMotion } from "../core/ui.js";
import { sound } from "../core/sound.js";
import { isChallenge } from "../core/levels.js";
import { mark } from "../core/marks.js";
import { starRow } from "../core/menus.js";
import { levelGame } from "../core/levelgame.js";
import * as R from "./rushRescueEngine.js";

const TINT = "#f2851a", BOARD_MS = 170, SHOWN_IN_LINE = 12, FIGURE = 26;
const PAINTS = ["rgb(230,56,54)", "rgb(41,115,230)", "rgb(51,179,82)", "rgb(250,194,26)", "rgb(153,77,217)", "rgb(26,173,179)"];
const COLOR_NAMES = ["red", "blue", "green", "yellow", "purple", "teal"];
const RULES = `Every vehicle points one way. Tap one with a clear path to drive it off the board and into the next free bay. If something is in its way it bumps and stays put, at no cost.

The passenger at the front of the line boards a parked vehicle with their color and mark. A full vehicle leaves and frees its bay. Look down the line before you tap: if every bay is full and none fits the front passenger, the level is lost.

Rescue everyone. You earn three stars if the bays never fill up, and two if they fill up once or twice.

Every fifth level is a Challenge with one bay fewer. Clear it for all three stars.`;
const ROT = { right: 0, down: 90, left: 180, up: 270 };

/** Mixes an "rgb(r,g,b)" color with white (`to` 255) or black (`to` 0). */
const mix = (color, to, by) => `rgb(${color.match(/\d+/g).map((n) => Math.round(n * (1 - by) + to * by)).join(",")})`;

/**
 * A vehicle seen from above (a port of the app's VehicleArt): wheels, a
 * painted body, windows, lights and an arrow on the roof. In a bay (`aboard`
 * set) the roof is open to show its seats filling up. `along` and `across` are
 * its size in pixels. Drawn pointing right, 100 units wide, then turned.
 */
function vehicleSVG(len, index, direction, along, across, aboard = null) {
  const color = PAINTS[index], upright = (x, size) => `<g transform="translate(${x} 0) rotate(${-ROT[direction]})">${mark(index, 0, 0, size, "#fff")}</g>`;
  const L = (100 * along) / across, rear = 4 - L / 2, front = L / 2 - 4, half = 36, bus = len === 4;
  const rect = (x, y, w, hgt, r, fill, more = "") => `<rect x="${x}" y="${y}" width="${w}" height="${hgt}" rx="${r}" fill="${fill}" ${more}/>`;
  const both = (draw) => draw(-1) + draw(1);
  const GLASS = "rgba(199,230,255,.9)", paint = `rr-${color.replace(/\D+/g, "-")}`;
  const body = (fill, more) => rect(rear, -half, front - rear, half * 2, bus ? 14 : 24, fill, more);
  let art = `<linearGradient id="${paint}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${mix(color, 255, 0.25)}"/><stop offset=".5" stop-color="${color}"/><stop offset="1" stop-color="${mix(color, 0, 0.2)}"/></linearGradient>`;

  // Wheels, shadow, body and lights.
  for (const x of bus ? [rear + 50, rear + 110, front - 55] : [rear + 42, front - 45]) art += both((k) => rect(x - 15, k * half - 7 - k * 2, 30, 14, 5, "rgb(26,26,26)"));
  art += body("rgba(0,0,0,.3)", 'transform="translate(3 5)"') + body(`url(#${paint})`, 'stroke="rgba(0,0,0,.25)" stroke-width="2.5"');
  art += both((k) => rect(front - 10, k * half * 0.7 - 6, 8, 12, 3, "rgb(255,242,153)") + rect(rear + 2, k * half * 0.7 - 5, 6, 10, 2, "rgb(191,13,13)"));

  // A toy's gloss along one side.
  art += rect(rear + 20, -half * 0.95, front - rear - 40, 6, 3, "rgba(255,255,255,.45)");

  // Windshield, slightly wider at the front.
  const back = front - (bus ? 30 : 62), nose = front - (bus ? 12 : 38);
  art += `<path d="M${back} ${-half * 0.78}L${nose} ${-half * 0.9}V${half * 0.9}L${back} ${half * 0.78}Z" fill="${GLASS}"/>`;

  if (aboard !== null) {
    // Open roof: two rows of seats, filled seats show a passenger.
    const x = rear + 14, w = back - rear - 20, hgt = half * 1.44, step = w / len, r = Math.min(step, hgt / 2) * 0.36;
    art += rect(x, -hgt / 2, w, hgt, 8, "rgba(0,0,0,.35)");
    for (let i = 0; i < len * 2; i++) {
      const look = i < aboard ? `fill="rgb(255,217,179)" stroke="${mix(color, 0, 0.35)}" stroke-width="${r * 0.45}"` : `fill="none" stroke="rgba(255,255,255,.35)" stroke-width="${r * 0.2}"`;
      art += `<circle cx="${x + w - ((i >> 1) + 0.5) * step}" cy="${(i % 2 - 0.5) * hgt / 2}" r="${r}" ${look}/>`;
    }
  } else {
    if (len === 2) {
      // Rear window and roof.
      art += rect(rear + 16, -half * 0.7, 16, half * 1.4, 5, GLASS) + rect(rear + 36, -half * 0.74, back - rear - 40, half * 1.48, 10, mix(color, 0, 0.12));
    } else {
      // Side windows along both edges, and the roof between them.
      const from = rear + 18, to = back - 8, count = bus ? 7 : 3, w = (to - from - 6 * (count - 1)) / count;
      for (let i = 0; i < count; i++) art += both((k) => rect(from + i * (w + 6), k > 0 ? half * 0.58 : -half * 0.88, w, half * 0.3, 3, GLASS));
      art += rect(from, -half / 2, to - from, half, 8, `rgba(255,255,255,${bus ? 0.25 : 0.12})`);
    }
    // Arrow on the roof.
    const mid = (rear + back) / 2 + 28;
    art += `<path class="roofarrow" style="--unmarked:${len === 2 ? -11 : -22}px" d="M${mid - 10} -13L${mid + 8} 0L${mid - 10} 13" fill="none" stroke="rgba(255,255,255,.95)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>`;
    // The color's mark behind it, upright whichever way the vehicle points.
    art += upright(mid - (len === 2 ? 50 : 62), len === 2 ? 28 : 36);
  }

  const flat = direction === "left" || direction === "right", [w, hgt] = flat ? [L, 100] : [100, L];
  return `<svg viewBox="${-w / 2} ${-hgt / 2} ${w} ${hgt}" width="${flat ? along : across}" height="${flat ? across : along}" style="display:block"><g transform="rotate(${ROT[direction]})">${art}</g></svg>`;
}
/** A passenger: a round head over shoulders in their color, with any Mark. */
const person = (color) => h("div", { html: `<svg width="24" height="34" viewBox="0 0 24 34" style="display:block" stroke="rgba(0,0,0,.25)">
  <path d="M3 34V23a9 9 0 0 1 18 0V34Z" fill="${PAINTS[color]}"/><circle cx="12" cy="6.500" r="6" fill="rgb(255,217,179)"/>${mark(color, 12, 26, 11, "#fff", 'stroke="none"')}</svg>`, style: { flex: "none" } });

export default {
  mount(ctx) {
    let timer = null, s = 40, walking = 0, countEl, starsEl, lineEl, baysEl, boardEl, els = new Map();
    const game = levelGame(ctx, {
      id: "rushRescue", tint: TINT, rules: RULES, hasColorMarks: true, E: R, draw, pausesWhenLeft: true,
      summary: (e) => `${e.rescued}/${e.totalPassengers} rescued`,
      result: (e) => (R.isWon(e)
        ? { title: "Everyone's Safe!", detail: isChallenge(e.level) || !e.timesFull ? `${e.totalPassengers} rescued` : `The bays filled up ${e.timesFull === 1 ? "once" : e.timesFull + " times"}` }
        : { title: "No Room!", detail: `Every bay is full and none fits the passenger at the front. ${e.rescued}/${e.totalPassengers} rescued.` }),
      isSettled: () => !walking,
    });
    ctx.onCleanup(() => clearInterval(timer));

    function tap(v) {
      const engine = game.engine;
      if (game.paused || game.isOver()) return;
      const res = R.tap(engine, v.id);
      const el = els.get(v.id);
      if (res.kind === "bumped") {
        haptic([30, 40, 30]);
        sound.play("bump");
        const [dr, dc] = R.STEP[v.direction];
        const base = el.style.transform;
        el.animate([{ transform: base }, { transform: `${base} translate(${dc * s * 0.18}px, ${dr * s * 0.18}px)` }, { transform: base }], { duration: 220 });
        els.get(res.into)?.animate([{ filter: "brightness(1)" }, { filter: "brightness(1.6)" }, { filter: "brightness(1)" }], { duration: 300 });
      } else if (res.kind === "noBay") {
        haptic(20);
        sound.play("bump");
        const base = el.style.transform;
        if (!reducedMotion()) el.animate([{ transform: base }, { transform: `${base} rotate(4deg)` }, { transform: `${base} rotate(-4deg)` }, { transform: base }], { duration: 260 });
      } else if (res.kind === "escaped") {
        haptic(8);
        sound.play("whoosh");
        const [dr, dc] = R.STEP[v.direction];
        const side = s * engine.size;
        el.style.transition = "transform .3s ease-in, opacity .3s";
        el.style.transform += ` translate(${dc * side}px, ${dr * side}px)`;
        el.style.opacity = "0";
        el.style.pointerEvents = "none";
        setTimeout(() => el.remove(), 320);
        els.delete(v.id);
      }
      update();
      game.commit();
    }

    function step() {
      const engine = game.engine;
      if (!engine || game.paused || game.isOver()) return;
      const b = R.board(engine);
      if (!b) return;
      haptic(4);
      if (b.departed) sound.play("star"); else sound.pop(engine.bays[b.bay].aboard);
      // A passenger walks from the front of the line to its bay.
      const from = lineEl.firstChild?.getBoundingClientRect(), to = baysEl.children[b.bay]?.getBoundingClientRect();
      if (from && to) {
        const p = person(b.color);
        walking++;
        Object.assign(p.style, { position: "fixed", left: from.left + "px", top: from.top + "px", zIndex: 20, pointerEvents: "none", transition: "transform .3s ease-in-out, opacity .3s" });
        document.body.append(p);
        requestAnimationFrame(() => { p.style.transform = `translate(${to.left + to.width / 2 - from.left - 12}px, ${to.top + to.height / 2 - from.top - 17}px) scale(.6)`; p.style.opacity = ".2"; });
        setTimeout(() => { p.remove(); walking--; }, 320);
      }
      update(b.departed ? b.bay : null);
      game.commit({ save: R.boardingBay(engine) == null });
    }

    function update(departedBay = null) {
      const e = game.engine;
      clear(starsEl).append(starRow(R.starsOf(e)));
      starsEl.setAttribute("aria-label", `On course for ${R.starsOf(e)} stars`);
      countEl.textContent = `🙋 ${e.rescued}/${e.totalPassengers}`;
      clear(lineEl);
      // Leaves room for the count of those not shown.
      const shown = Math.min(SHOWN_IN_LINE, Math.floor((Math.min(window.innerWidth - 32, 528) - 64) / FIGURE));
      e.line.slice(0, shown).forEach((c, i) => {
        const p = person(c);
        if (i === 0) { p.style.transform = "scale(1.15)"; p.style.transformOrigin = "bottom"; }
        lineEl.append(p);
      });
      if (e.line.length > shown) lineEl.append(h("span", { style: { marginLeft: "auto", fontWeight: 700, color: "#4d4d4d" } }, `+${e.line.length - shown}`));
      const stuck = R.isStuck(e);
      e.bays.forEach((b, i) => {
        const slot = baysEl.children[i];
        const key = b ? `${b.vehicle.id}:${b.aboard}` : "";
        slot.style.background = b && stuck ? "rgba(255,59,48,.25)" : "transparent";
        if (slot.dataset.key === key) return;
        const wasEmpty = !slot.dataset.key;
        slot.dataset.key = key;
        const inner = slot.querySelector(".v");
        if (!b) {
          if (inner && departedBay === i) {
            inner.animate([{ transform: "translate(-50%,-50%)", opacity: 1 }, { transform: "translate(-50%, calc(-50% - 44px)) scale(.7)", opacity: 0 }], { duration: 400, easing: "ease-in" }).onfinish = () => { inner.remove(); slot.querySelector(".p").style.display = "flex"; };
          } else { inner?.remove(); slot.querySelector(".p").style.display = "flex"; }
          return;
        }
        slot.querySelector(".p").style.display = "none";
        const unit = Math.min(34, 104 / b.vehicle.length);
        const v = h("div.v", { style: { position: "absolute", left: "50%", top: "50%", transform: "translate(-50%,-50%)" }, html: vehicleSVG(b.vehicle.length, b.vehicle.color, "up", unit * b.vehicle.length, unit, b.aboard) });
        inner?.remove();
        slot.append(v);
        if (wasEmpty) v.animate([{ transform: "translate(-50%, 110px)", opacity: 0 }, { transform: "translate(-50%,-50%)", opacity: 1 }], { duration: 450, easing: "cubic-bezier(.3,1.3,.5,1)" });
      });
    }

    function draw(e) {
      walking = 0;
      const W = Math.min(window.innerWidth - 32, 528);
      const side = Math.max(220, Math.min(W, window.innerHeight - 350));
      s = side / e.size;
      starsEl = h("div", { role: "img" });
      countEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 700 } });
      lineEl = h("div", { style: { display: "flex", gap: "2px", alignItems: "flex-end", height: "50px", boxSizing: "border-box", padding: "6px 10px 8px", borderRadius: "12px", position: "relative",
        // A paved platform with a yellow safety line.
        background: "linear-gradient(#ffcc1a, #ffcc1a) 50% calc(100% - 2px) / calc(100% - 24px) 3px no-repeat, linear-gradient(#d6d6d6, #c2c2c2)" } });
      baysEl = h("div", { style: { display: "flex", gap: "6px", padding: "6px", borderRadius: "14px", background: "rgb(71,71,71)" } });
      for (let i = 0; i < e.bays.length; i++) {
        baysEl.append(h("div", { style: { flex: 1, height: "112px", position: "relative", borderRadius: "8px", borderLeft: "2px solid rgba(255,255,255,.6)", borderRight: "2px solid rgba(255,255,255,.6)" } },
          h("div.p", { style: { position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center", color: "rgba(255,255,255,.3)", fontSize: "20px", fontWeight: 800 } }, "Ⓟ")));
      }
      let grid = "";
      for (let i = 1; i < e.size; i++) grid += `<line x1="${i * s}" y1="0" x2="${i * s}" y2="${side}"/><line x1="0" y1="${i * s}" x2="${side}" y2="${i * s}"/>`;
      boardEl = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "14px", background: "linear-gradient(rgb(56,61,69), rgb(45,49,55))", overflow: "hidden", margin: "0 auto" },
        html: `<svg width="${side}" height="${side}" style="position:absolute;inset:0"><g stroke="rgba(255,255,255,.12)" stroke-dasharray="4 4">${grid}</g></svg>` });
      els = new Map();
      for (const v of e.vehicles) {
        const cells = R.cellsOf(v);
        const r0 = Math.min(v.row, cells[v.length - 1][0]), c0 = Math.min(v.col, cells[v.length - 1][1]);
        const hz = v.direction === "left" || v.direction === "right";
        const w = hz ? v.length * s : s, hh = hz ? s : v.length * s;
        const pad = s * 0.05;
        const art = h("div", { style: { position: "absolute", left: pad + "px", top: pad + "px" }, html: vehicleSVG(v.length, v.color, v.direction, v.length * s - 2 * pad, s - 2 * pad) });
        const el = h("div", { role: "button", "aria-label": `${COLOR_NAMES[v.color]} ${v.length === 2 ? "car" : v.length === 3 ? "van" : "bus"} pointing ${v.direction}`,
          style: { position: "absolute", left: 0, top: 0, width: w + "px", height: hh + "px", transform: `translate(${c0 * s}px, ${r0 * s}px)`, cursor: "pointer" }, on: { click: () => tap(v) } }, art);
        els.set(v.id, el);
        boardEl.append(el);
      }
      const el = h("div", { style: { display: "flex", flexDirection: "column", gap: "12px", width: W + "px", margin: "0 auto" } },
        h("div.hud", countEl, starsEl), lineEl, baysEl, boardEl);
      update();
      clearInterval(timer);
      timer = setInterval(step, BOARD_MS);
      return el;
    }
  },
};
