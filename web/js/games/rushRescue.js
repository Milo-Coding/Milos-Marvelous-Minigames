// Rush Rescue view: tap vehicles to drive them into Bays; passengers board
// one every 0.17 s.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap } from "../core/store.js";
import * as R from "./rushRescueEngine.js";

const ID = "rushRescue", BOARD_MS = 170, SHOWN_IN_LINE = 12;
const PAINTS = ["rgb(230,56,54)", "rgb(41,115,230)", "rgb(51,179,82)", "rgb(250,194,26)", "rgb(153,77,217)"];
const RULES = "Every vehicle points one way. Tap one with a clear path to drive it off the board and into the next free bay. If something's in its way it bumps and you lose a heart. The passenger at the front of the line boards a parked vehicle of their color, and a vehicle leaves once it's full, freeing its bay. Rescue everyone. If every bay is full and none fits the front passenger, or you lose all 3 hearts, the game is over.";
const ROT = { up: 0, right: 90, down: 180, left: 270 };

/** A vehicle drawn pointing up, `len` cells long, with `aboard` seats filled. */
function vehicleSVG(len, color, aboard, w, hgt) {
  const seatsN = len * 2, rows = len;
  let seat = "";
  for (let i = 0; i < seatsN; i++) {
    const r = Math.floor(i / 2), c = i % 2;
    const cx = 30 + c * 40, cy = 55 + (r * (100 * len - 100)) / Math.max(1, rows - 1);
    seat += `<circle cx="${cx}" cy="${cy}" r="11" fill="${i < aboard ? "rgb(255,217,179)" : "rgba(0,0,0,.25)"}" stroke="rgba(0,0,0,.3)" stroke-width="2"/>`;
  }
  return `<svg viewBox="0 0 100 ${100 * len}" width="${w}" height="${hgt}" preserveAspectRatio="none" style="display:block">
    <rect x="6" y="4" width="88" height="${100 * len - 8}" rx="22" fill="${color}" stroke="rgba(0,0,0,.35)" stroke-width="4"/>
    <rect x="16" y="14" width="68" height="20" rx="8" fill="rgba(200,230,255,.9)"/>
    <rect x="14" y="6" width="16" height="6" rx="2" fill="rgb(255,242,153)"/><rect x="70" y="6" width="16" height="6" rx="2" fill="rgb(255,242,153)"/>
    <rect x="14" y="${100 * len - 12}" width="14" height="5" rx="2" fill="rgb(191,13,13)"/><rect x="72" y="${100 * len - 12}" width="14" height="5" rx="2" fill="rgb(191,13,13)"/>
    ${seat}</svg>`;
}
const person = (color, size = 24) => h("div", { style: { width: size + "px", height: size * 1.4 + "px", position: "relative", flex: "none" } },
  h("div", { style: { position: "absolute", left: "25%", top: 0, width: "50%", height: "36%", borderRadius: "50%", background: "rgb(255,217,179)", border: "1.5px solid rgba(0,0,0,.3)", boxSizing: "border-box" } }),
  h("div", { style: { position: "absolute", left: "12%", bottom: 0, width: "76%", height: "60%", borderRadius: "40% 40% 12% 12%", background: color, border: "1.5px solid rgba(0,0,0,.3)", boxSizing: "border-box" } }));

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, timer = null, s = 40, heartsEl, countEl, lineEl, baysEl, boardEl, els = new Map(), endShown = false;
    const persist = () => { if (!engine) return; if (R.isFinished(engine)) saves.delete(ID); else saves.save(ID, engine); };
    const stopClock = () => { clearInterval(timer); timer = null; };
    ctx.onHide(() => { if (engine && !R.isFinished(engine) && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stopClock(); persist(); });

    const summary = (e) => `${cap(e.difficulty)} · ${e.rescued}/${e.totalPassengers} rescued · ${e.hearts} hearts`;
    function setup() {
      ctx.setActions([]);
      stopClock();
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && summary(pending),
        startNeedsConfirmation: !!pending && R.hasStarted(pending),
        onResume: () => start(pending),
        onStart: (d) => newGame(d),
      });
    }
    function newGame(d) { start(R.create(d, (Math.random() * 2 ** 32) >>> 0)); }
    function start(e) { pending = null; paused = false; endShown = false; engine = e; persist(); render(); }

    function tap(v) {
      if (paused || R.isFinished(engine)) return;
      const res = R.tap(engine, v.id);
      const el = els.get(v.id);
      if (res.kind === "bumped") {
        haptic([30, 40, 30]);
        const [dr, dc] = R.STEP[v.direction];
        const base = el.style.transform;
        el.animate([{ transform: base }, { transform: `${base} translate(${dc * s * 0.18}px, ${dr * s * 0.18}px)` }, { transform: base }], { duration: 220 });
        els.get(res.into)?.animate([{ filter: "brightness(1)" }, { filter: "brightness(1.6)" }, { filter: "brightness(1)" }], { duration: 300 });
        heartsEl.animate([{ transform: "scale(1)" }, { transform: "scale(1.3)" }, { transform: "scale(1)" }], { duration: 300 });
      } else if (res.kind === "noBay") {
        haptic(20);
        const base = el.style.transform;
        el.animate([{ transform: base }, { transform: `${base} rotate(4deg)` }, { transform: `${base} rotate(-4deg)` }, { transform: base }], { duration: 260 });
      } else if (res.kind === "escaped") {
        haptic(8);
        const [dr, dc] = R.STEP[v.direction];
        const side = s * engine.size;
        el.style.transition = "transform .3s ease-in, opacity .3s";
        el.style.transform += ` translate(${dc * side}px, ${dr * side}px)`;
        el.style.opacity = "0";
        el.style.pointerEvents = "none";
        setTimeout(() => el.remove(), 320);
        els.delete(v.id);
      }
      persist();
      update();
    }

    function step() {
      if (paused || !engine) return;
      const b = R.board(engine);
      if (!b) return;
      haptic(4);
      // A passenger walks from the front of the line to its bay.
      const from = lineEl.firstChild?.getBoundingClientRect(), to = baysEl.children[b.bay]?.getBoundingClientRect();
      if (from && to) {
        const p = person(PAINTS[b.color]);
        Object.assign(p.style, { position: "fixed", left: from.left + "px", top: from.top + "px", zIndex: 20, pointerEvents: "none", transition: "transform .3s ease-in-out, opacity .3s" });
        document.body.append(p);
        requestAnimationFrame(() => { p.style.transform = `translate(${to.left + to.width / 2 - from.left - 12}px, ${to.top + to.height / 2 - from.top - 17}px) scale(.6)`; p.style.opacity = ".2"; });
        setTimeout(() => p.remove(), 320);
      }
      if (!R.boardingBay(engine)) persist();
      update(b.departed ? b.bay : null);
    }

    function update(departedBay = null) {
      const e = engine;
      heartsEl.textContent = [...Array(R.HEARTS)].map((_, i) => (i < e.hearts ? "♥" : "♡")).join(" ");
      countEl.textContent = `🙋 ${e.rescued}/${e.totalPassengers}`;
      clear(lineEl);
      e.line.slice(0, SHOWN_IN_LINE).forEach((c, i) => {
        const p = person(PAINTS[c]);
        if (i === 0) { p.style.transform = "scale(1.15)"; p.style.transformOrigin = "bottom"; p.style.boxShadow = "0 6px 0 -2px rgba(255,149,0,.45)"; }
        lineEl.append(p);
      });
      if (e.line.length > SHOWN_IN_LINE) lineEl.append(h("span", { style: { marginLeft: "auto", fontWeight: 700, color: "var(--text2)" } }, `+${e.line.length - SHOWN_IN_LINE}`));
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
            inner.animate([{ transform: "translateY(0)", opacity: 1 }, { transform: "translateY(-44px) scale(.7)", opacity: 0 }], { duration: 400, easing: "ease-in" }).onfinish = () => { inner.remove(); slot.querySelector(".p").style.display = "flex"; };
          } else { inner?.remove(); slot.querySelector(".p").style.display = "flex"; }
          return;
        }
        slot.querySelector(".p").style.display = "none";
        const unit = Math.min(34, 104 / b.vehicle.length);
        const v = h("div.v", { style: { position: "absolute", left: "50%", top: "50%", transform: "translate(-50%,-50%)" }, html: vehicleSVG(b.vehicle.length, PAINTS[b.vehicle.color], b.aboard, unit, unit * b.vehicle.length) });
        inner?.remove();
        slot.append(v);
        if (wasEmpty) v.animate([{ transform: "translate(-50%, 110px)", opacity: 0 }, { transform: "translate(-50%,-50%)", opacity: 1 }], { duration: 450, easing: "cubic-bezier(.3,1.3,.5,1)" });
      });
      if (R.isFinished(e) && !endShown) { endShown = true; setTimeout(endCard, 500); }
    }

    function endCard() {
      const e = engine;
      stopClock();
      const items = R.isWon(e)
        ? [h("div", { style: { fontSize: "56px" } }, "🚌"), h("h2", "Everyone's Safe!"), h("p", `${cap(e.difficulty)} · ${e.totalPassengers} rescued · ${e.hearts} hearts left`)]
        : [h("h2", e.hearts <= 0 ? "Out of Hearts" : "No Room!"), h("p", e.hearts <= 0 ? "Three bumps and the rescue is off." : "Every bay is full and none fits the passenger at the front."),
          h("b.mono", `${e.rescued}/${e.totalPassengers} rescued`), h("button.btn", { style: { color: "var(--orange)" }, on: { click: () => { R.restart(engine); endShown = false; persist(); render(); } } }, "Try This Board Again")];
      overlayCard(root, ...items,
        h("button.btn.prominent", { style: { background: "var(--orange)" }, on: { click: () => newGame(e.difficulty) } }, "Play Again"),
        h("button.btn", { on: { click: () => { saves.delete(ID); engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
    }

    function playing() {
      const e = engine;
      ctx.setActions([
        !R.isFinished(e) && !paused && { label: "❚❚", onClick: () => { paused = true; persist(); render(); } },
        { label: "New Game", onClick: async () => {
          if (R.hasStarted(engine) && !R.isFinished(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const W = Math.min(window.innerWidth - 32, 528);
      const side = Math.max(220, Math.min(W, window.innerHeight - 330));
      s = side / e.size;
      heartsEl = h("div", { style: { color: "var(--red)", fontSize: "24px", letterSpacing: "2px" } });
      countEl = h("div.mono", { style: { fontSize: "22px", fontWeight: 700 } });
      lineEl = h("div", { style: { display: "flex", gap: "2px", alignItems: "flex-end", height: "38px" } });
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
        const pad = s * 0.08;
        const art = h("div", { style: { position: "absolute", left: "50%", top: "50%", width: s - 2 * pad + "px", height: v.length * s - 2 * pad + "px", transform: `translate(-50%,-50%) rotate(${ROT[v.direction]}deg)` }, html: vehicleSVG(v.length, PAINTS[v.color], 0, s - 2 * pad, v.length * s - 2 * pad) });
        const el = h("div", { role: "button", "aria-label": `${PAINTS[v.color]} ${v.length === 2 ? "car" : v.length === 3 ? "van" : "bus"} pointing ${v.direction}`,
          style: { position: "absolute", left: 0, top: 0, width: w + "px", height: hh + "px", transform: `translate(${c0 * s}px, ${r0 * s}px)`, cursor: "pointer" }, on: { click: () => tap(v) } }, art);
        els.set(v.id, el);
        boardEl.append(el);
      }
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "12px", width: W + "px", margin: "0 auto" } },
        h("div.hud", heartsEl, countEl), lineEl, baysEl, boardEl));
      update();
      if (paused && !R.isFinished(e)) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: "var(--orange)" } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, summary(e)),
          h("button.btn.prominent", { style: { background: "var(--orange)" }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { R.restart(engine); paused = false; endShown = false; persist(); render(); } } }, "Restart"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stopClock();
      timer = setInterval(step, BOARD_MS);
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
