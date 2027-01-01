// Grill Sort view: tap a food then a grill, or drag it across.
import { h, clear, haptic, loop } from "../core/ui.js";
import { clockText } from "../core/store.js";
import { sound } from "../core/sound.js";
import { levelGame } from "../core/levelgame.js";
import * as G from "./grillSortEngine.js";

const TINT = "#ed7329";
const FOODS = ["🌭", "🍄", "🌽", "🍤", "🥩", "🥕", "🍗", "🧅", "🍢", "🫑", "🧀", "🍕", "🍍", "🍆", "🥦", "🐟"];
const RULES = `Tap a food, then tap another grill to move it there, or drag it across. Three of the same food on one grill are cooked and cleared, and an empty grill is refilled from the plate beneath it.

A locked grill opens once the food on its tag has been cleared.

Clear everything before time runs out. The more time you have left, the more stars you earn. Undo is free, but it doesn't bring back the time. Shuffle mixes up the food on every open grill, once per level.

Every fifth level is a Challenge, where the plates are covered and you can't see what's coming.`;

// A market street at night, always evening: lights of the other stalls, out
// of focus, under a few stars.
const SPOTS = [[12, 42, 7], [80, 55, 10], [30, 78, 12], [92, 86, 8], [62, 94, 11], [8, 92, 6], [48, 36, 5]];
const STARS = [[8, 4], [22, 9], [37, 3], [51, 11], [64, 5], [78, 8], [91, 3], [15, 14], [70, 14], [44, 7]];
const SCENE = [...STARS.map(([x, y]) => `radial-gradient(circle at ${x}% ${y}%, rgba(255,255,255,.75) 0 1px, transparent 1.5px)`),
  ...SPOTS.map(([x, y, r]) => `radial-gradient(circle at ${x}% ${y}%, rgba(255,150,40,.1) 0 ${r}vw, transparent ${r + 0.3}vw)`),
  "linear-gradient(#120f2e, #381c38 55%, #4d261f)"].join(",");
const COALS = `<svg width="100%" height="100%" viewBox="0 0 120 68" preserveAspectRatio="none" style="position:absolute;inset:0;border-radius:14px;pointer-events:none"><rect width="120" height="68" fill="#3a3a3a"/><rect x="5" y="5" width="110" height="58" rx="9" fill="#290d08"/>${[...Array(18).keys()].map((i) => `<ellipse cx="${((i % 9) + (i < 9 ? 0.7 : 1.1)) * 11.5}" cy="${i < 9 ? 26 : 50}" rx="7.5" ry="6.5" fill="rgb(255,${110 + (i % 3) * 20},30)" opacity="${[0.85, 0.35, 0.6, 0.2, 0.7][(i * 7) % 5]}"/>`).join("")}${[...Array(9).keys()].map((i) => `<path d="M${(i + 1) * 12} 2V66" stroke="#8c8c8c" stroke-opacity=".75" stroke-width="1.6"/>`).join("")}</svg>`;
const CLOCHE = `<svg width="46" height="22" viewBox="0 0 46 22" aria-hidden="true"><path d="M3 22a20 18 0 0 1 40 0Z" fill="#c9c9c9" stroke="#666"/><path d="M9 19a14 13 0 0 1 10-11" stroke="#fff" stroke-width="2.5" fill="none" stroke-linecap="round"/><circle cx="23" cy="2.6" r="2.6" fill="#737373"/></svg>`;

function awning() {
  const n = 11, w = 560 / n;
  let s = "";
  for (let i = 0; i < n; i++) s += `<path d="M${i * w} 0h${w + 0.5}v26a${w / 2} 13 0 0 1 -${w + 0.5} 0Z" fill="${i % 2 ? "#f7e8cc" : "#cc3833"}"/>`;
  for (let i = 0; i < 5; i++) {
    const x = ((i + 0.5) * 560) / 5;
    s += `<circle cx="${x}" cy="54" r="32" fill="url(#glow)"/><path d="M${x} 26v16" stroke="#000" stroke-opacity=".6" stroke-width="1.5"/><ellipse cx="${x}" cy="54" rx="14" ry="12" fill="url(#lamp)"/><path d="M${x - 6} 41.5h12M${x - 6} 66.5h12" stroke="#262626" stroke-width="3"/>`;
  }
  return h("div", { "aria-hidden": true, style: { margin: "0 -16px -8px" }, html: `<svg viewBox="0 0 560 88" width="100%" style="display:block"><defs><radialGradient id="glow"><stop offset="0" stop-color="#ff9500" stop-opacity=".55"/><stop offset="1" stop-color="#ff9500" stop-opacity="0"/></radialGradient><radialGradient id="lamp"><stop offset="0" stop-color="#ffe68c"/><stop offset="1" stop-color="#ed5926"/></radialGradient></defs>${s}</svg>` });
}

export default {
  mount(ctx) {
    let selected = null, drag = null, sinceSave = 0, shownClears = 0, els = {}, grillEls = [];
    const game = levelGame(ctx, {
      id: "grillSort", tint: TINT, rules: RULES, E: G, draw, scene: SCENE, isDarkScene: true, pausesWhenLeft: true,
      onLeave: () => { selected = null; drag = null; },
      summary: (e) => `${e.cleared}/${e.totalTriples} cooked · ${clockText(e.timeLeft)} left`,
      result: (e) => (G.isWon(e) ? { title: "All Cooked!", detail: `${clockText(e.timeLeft)} to spare` } : { title: "Time's Up", detail: `${e.cleared}/${e.totalTriples} cooked` }),
    });
    ctx.onCleanup(loop((dt) => {
      if (game.paused || game.isOver()) return;
      G.tick(game.engine, dt);
      sinceSave += dt;
      drawClock();
      if (G.isLost(game.engine)) { selected = null; drawBoard(); }
      if (sinceSave > 5 || G.isLost(game.engine)) { sinceSave = 0; game.commit(); }
    }));

    const sameSpot = (a, b) => a && b && a.grill === b.grill && a.index === b.index;

    function act(fn) {
      const before = game.engine.cleared;
      fn();
      selected = null;
      const now = game.engine.cleared;
      if (now > before) { haptic(30); sound.pop(now); } else sound.play("tap");
      drawBoard();
      game.commit();
    }

    function tapSpot(s) {
      const e = game.engine;
      if (game.paused || game.isOver()) return;
      if (selected) {
        if (sameSpot(selected, s)) { selected = null; drawBoard(); return; }
        if (G.canMove(e, selected, s.grill)) { const from = selected; act(() => G.move(e, from, s.grill, s.index)); return; }
      }
      selected = G.itemAt(e, s) != null && e.grills[s.grill].lockKey == null ? s : null;
      if (selected) { haptic(5); sound.play("tap"); }
      drawBoard();
    }

    function drawClock() {
      const e = game.engine, share = e.timeLeft / e.seconds;
      els.time.textContent = clockText(e.timeLeft);
      els.time.style.color = e.timeLeft < 20 ? "#ff7366" : "";
      els.bar.style.width = `max(12px, ${share * 100}%)`;
      els.stars.forEach((s, i) => { s.style.color = share >= G.STAR_SHARES[i] ? "#ffd60a" : "#737373"; });
    }

    function drawBoard() {
      const e = game.engine, from = drag?.spot ?? selected, covered = G.coversPlates(e);
      drawClock();
      els.cleared.textContent = `${e.cleared}/${e.totalTriples}`;
      els.stuck.style.display = G.hasMove(e) || G.isFinished(e) ? "none" : "";
      els.undo.disabled = !G.canUndo(e);
      els.shuffle.disabled = !G.canShuffle(e);
      e.grills.forEach((g, gi) => {
        const el = grillEls[gi];
        el.box.style.outline = from && G.canMove(e, from, gi) ? "3px solid #ffd60a" : "none";
        clear(el.top);
        if (g.lockKey != null) {
          el.top.append(h("div", { "aria-label": `Locked until ${FOODS[g.lockKey]} is cleared`, style: { position: "absolute", inset: 0, borderRadius: "14px", background: "linear-gradient(#c7c7c7, #808080 55%, #9e9e9e)", display: "flex", alignItems: "center", justifyContent: "center", gap: "6px" } },
            h("span", { style: { position: "absolute", top: "-4px", width: "30px", height: "6px", borderRadius: "3px", background: "#4d4d4d" } }),
            h("span", { html: `<svg width="16" height="20" viewBox="0 0 16 20"><path d="M4 9V6a4 4 0 0 1 8 0v3" fill="none" stroke="#333" stroke-width="2.2"/><rect x="1" y="8.5" width="14" height="11" rx="2.5" fill="#333"/></svg>` }),
            h("span", { style: { fontSize: "26px", lineHeight: 1.2, padding: "2px 6px", background: "#fff5db", borderRadius: "6px", boxShadow: "0 1px 2px rgba(0,0,0,.4)" } }, FOODS[g.lockKey])));
        } else {
          const row = h("div", { style: { position: "absolute", inset: "0 4px", display: "flex" } });
          g.spots.forEach((k, i) => {
            const s = { grill: gi, index: i }, sel = sameSpot(selected, s);
            const spot = h("div", { role: "button", "aria-label": k == null ? "Empty spot" : FOODS[k], style: { flex: 1, display: "flex", alignItems: "center", justifyContent: "center", fontSize: "min(38px, 8.3vw)", cursor: "pointer", touchAction: "none" } },
              k != null && h("span", { style: {
                transition: "transform .2s", transform: sel ? "translateY(-10px) scale(1.25)" : "",
                filter: `drop-shadow(${sel ? "0 0 6px #ffd60a" : "0 2px 2px rgba(0,0,0,.5)"})`, opacity: sameSpot(drag?.spot, s) ? 0 : 1,
              } }, FOODS[k]));
            spot.addEventListener("pointerdown", (ev) => startDrag(ev, s));
            row.append(spot);
          });
          el.top.append(row);
        }
        if (e.lastClear === gi && e.cleared > shownClears) {
          const sp = h("div", { style: { position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center", fontSize: "30px", pointerEvents: "none", zIndex: 3, background: "radial-gradient(circle, rgba(255,214,10,.85), rgba(255,149,0,0) 60%)" } }, FOODS[e.lastClearKind].repeat(3));
          el.box.append(sp);
          sp.animate([{ transform: "scale(.9)", opacity: 1 }, { transform: "translateY(-46px) scale(1.25)", opacity: 0 }], { duration: 800, easing: "ease-out", fill: "forwards" }).finished.then(() => sp.remove(), () => {});
        }
        clear(el.plates);
        const next = g.plates[0];
        el.plates.style.visibility = next ? "" : "hidden";
        el.plates.setAttribute("aria-label", `${g.plates.length} plates waiting`);
        if (next) {
          el.plates.append(covered ? h("span", { html: CLOCHE, style: { marginTop: "-10px" } }) : h("span", { style: { fontSize: "15px", letterSpacing: "1px", marginTop: "-3px" } }, next.map((k) => FOODS[k]).join("")));
          if (g.plates.length > 1) el.plates.append(h("b", { style: { position: "absolute", right: "-12px", bottom: "-6px", fontSize: "11px", color: "#fff", background: "#b2561f", borderRadius: "99px", padding: "1px 5px" } }, `×${g.plates.length}`));
        }
      });
      shownClears = e.cleared;
    }

    function startDrag(ev, s) {
      const engine = game.engine;
      if (game.paused || game.isOver()) return;
      if (G.itemAt(engine, s) == null || engine.grills[s.grill].lockKey != null) { tapSpot(s); return; }
      const x0 = ev.clientX, y0 = ev.clientY;
      let ghost = null;
      const moveH = (m) => {
        if (!drag && Math.hypot(m.clientX - x0, m.clientY - y0) < 6) return;
        if (!drag) {
          drag = { spot: s };
          selected = null;
          ghost = h("div", { style: { position: "fixed", fontSize: "48px", pointerEvents: "none", zIndex: 40, filter: "drop-shadow(0 0 8px orange)", transform: "translate(-50%, -100%)" } }, FOODS[G.itemAt(engine, s)]);
          document.body.append(ghost);
          drawBoard();
        }
        ghost.style.left = m.clientX + "px";
        ghost.style.top = m.clientY + "px";
      };
      const up = (u) => {
        window.removeEventListener("pointermove", moveH);
        window.removeEventListener("pointerup", up);
        window.removeEventListener("pointercancel", up);
        // The player may have left, paused or started over meanwhile.
        if (game.engine !== engine || game.paused || game.isOver()) { ghost?.remove(); drag = null; return; }
        if (!drag) { tapSpot(s); return; }
        ghost?.remove();
        const d = drag;
        drag = null;
        const gi = grillEls.findIndex((el) => {
          const r = el.box.getBoundingClientRect();
          return u.clientX >= r.left && u.clientX <= r.right && u.clientY >= r.top && u.clientY <= r.bottom;
        });
        if (gi >= 0 && G.canMove(engine, d.spot, gi)) {
          const r = grillEls[gi].box.getBoundingClientRect();
          const near = Math.min(2, Math.max(0, Math.floor(((u.clientX - r.left) / r.width) * 3)));
          const free = engine.grills[gi].spots.map((x, i) => (x == null ? i : -1)).filter((i) => i >= 0);
          const target = free.reduce((b, i) => (Math.abs(i - near) < Math.abs(b - near) ? i : b), free[0]);
          act(() => G.move(engine, d.spot, gi, target));
        } else drawBoard();
      };
      window.addEventListener("pointermove", moveH);
      window.addEventListener("pointerup", up);
      window.addEventListener("pointercancel", up);
    }

    function draw(e) {
      selected = null;
      drag = null;
      shownClears = e.cleared;
      const big = { fontSize: "28px", fontWeight: 800 };
      els = { time: h("span"), cleared: h("div.mono", { style: big }), bar: h("div", { style: { height: "100%", borderRadius: "99px", background: "linear-gradient(#ffd60a, #ff9500, #ff3b30)", boxShadow: "0 0 10px rgba(255,149,0,.8)" } }),
        stars: G.STAR_SHARES.map((s) => h("span", { style: { position: "absolute", left: s * 100 + "%", top: "50%", transform: "translate(-50%,-54%)", fontSize: "21px", lineHeight: 1, textShadow: "0 0 2px #000, 0 0 2px #000" } }, "★")),
        stuck: h("b", { style: { textAlign: "center" } }, "Every grill is full. Undo or shuffle."),
        undo: h("button.toy.plain", { style: { flex: 1 }, on: { click: () => act(() => G.undo(game.engine)) } }, "↩\uFE0E Undo"),
        shuffle: h("button.toy.plain", { style: { flex: 1 }, on: { click: () => { act(() => G.shuffle(game.engine)); sound.play("whoosh"); } } }, "⤨ Shuffle") };
      const grid = h("div", { style: { display: "grid", gridTemplateColumns: `repeat(${e.grills.length <= 4 ? 2 : 3}, 1fr)`, gap: "14px 10px" } });
      grillEls = e.grills.map((_, gi) => {
        const top = h("div", { style: { position: "absolute", inset: 0 } });
        const box = h("div", { style: { position: "relative", alignSelf: "stretch", height: "68px", borderRadius: "14px", boxShadow: "0 0 10px rgba(255,149,0,.35)" }, html: COALS }, top);
        const plates = h("div", { style: { position: "relative", display: "flex", justifyContent: "center", alignItems: "center", width: "84px", height: "24px", borderRadius: "50%", background: "#f5f5f5", boxShadow: "0 3px 0 #b8b8b8, inset 0 0 0 3px #f5f5f5, inset 0 0 0 4.5px rgba(89,128,191,.5)" } });
        grid.append(h("div", { role: "group", "aria-label": `Grill ${gi + 1}`, style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "5px" } }, box, plates));
        return { box, top, plates };
      });
      const el = h("div", { style: { display: "flex", flexDirection: "column", gap: "12px", minHeight: "calc(100dvh - 90px)", color: "#fff", colorScheme: "dark" } },
        h("div.hud", h("div.mono", { style: big }, "🔥 ", els.time), els.cleared),
        h("div", { "aria-hidden": true, style: { position: "relative", height: "12px", borderRadius: "99px", background: "rgba(0,0,0,.45)" } }, els.bar, els.stars),
        awning(), h("div", { style: { flex: 1, display: "flex", flexDirection: "column", justifyContent: "center" } }, grid), els.stuck,
        h("div", { style: { display: "flex", gap: "12px" } }, els.undo, els.shuffle));
      drawBoard();
      return el;
    }
  },
};
