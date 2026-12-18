// Grill Sort view: tap a food then a grill, or drag it across.
import { h, clear, puzzleSetup, confirmDestructive, overlayCard, haptic } from "../core/ui.js";
import { saves, cap, clockText } from "../core/store.js";
import * as G from "./grillSortEngine.js";

const ID = "grillSort";
const FOODS = ["🌭", "🍢", "🥩", "🍤", "🌽", "🍄", "🧅", "🥕", "🫑", "🍗", "🧀", "🍕"];
const RULES = "Tap a food, then tap another grill to move it there, or drag it across. Three of the same food on one grill are cooked and cleared, and an empty grill is refilled from the plates beneath it. Locked grills open once the food on their tag is cleared. Clear it all before time runs out.";

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID);
    let selected = null, paused = false, drag = null, timer = null;
    const grillEls = [];
    let timeEl, clearedEl, gridEl, boosterEls;

    const persist = () => {
      if (!engine) return;
      if (G.isFinished(engine)) saves.delete(ID); else saves.save(ID, engine);
    };
    const stop = () => { clearInterval(timer); timer = null; };
    const run = () => {
      stop();
      let last = performance.now();
      timer = setInterval(() => {
        const now = performance.now();
        const dt = (now - last) / 1000;
        last = now;
        if (!engine || paused || G.isFinished(engine)) return;
        G.tick(engine, dt);
        updateHud();
        if (G.isFinished(engine)) { persist(); render(); }
      }, 250);
    };
    ctx.onHide(() => { if (engine && !G.isFinished(engine)) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop(); persist(); });

    const sameSpot = (a, b) => a && b && a.grill === b.grill && a.index === b.index;

    function setup() {
      ctx.setActions([]);
      puzzleSetup(root, {
        gameID: ID, rules: RULES,
        savedSummary: pending && `${cap(pending.difficulty)} · ${pending.cleared}/${pending.totalTriples} cleared · ${clockText(pending.timeLeft)} left`,
        startNeedsConfirmation: !!pending && pending.moveCount > 0 && !G.isFinished(pending),
        onResume: () => { engine = pending; pending = null; selected = null; paused = false; render(); },
        onStart: (d) => newGame(d),
      });
    }

    function newGame(d) {
      saves.delete(ID);
      pending = null; engine = null; selected = null; paused = false;
      clear(root).append(h("div.center", { style: { height: "60vh", color: "var(--text2)" } }, "Firing up the grills…"));
      setTimeout(() => { engine = G.create(d, (Math.random() * 2 ** 32) >>> 0); persist(); render(); }, 30);
    }

    async function abandon() {
      if (engine.moveCount > 0 && !G.isFinished(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
      engine = null; pending = null; saves.delete(ID); render();
    }

    function act(fn) {
      fn();
      selected = null;
      persist();
      if (engine.lastClear != null) haptic(30);
      if (G.isFinished(engine)) render(); else drawBoard();
    }

    function tapSpot(s) {
      if (!engine || G.isFinished(engine) || paused) return;
      if (selected) {
        if (sameSpot(selected, s)) { selected = null; drawBoard(); return; }
        if (G.canMove(engine, selected, s.grill)) { const from = selected; act(() => G.move(engine, from, s.grill, s.index)); return; }
      }
      selected = G.itemAt(engine, s) != null && engine.grills[s.grill].lockKey == null ? s : null;
      if (selected) haptic(5);
      drawBoard();
    }
    function tapGrill(g) {
      if (!selected || !G.canMove(engine, selected, g)) return;
      const from = selected;
      act(() => G.move(engine, from, g, null));
    }

    function updateHud() {
      if (!timeEl) return;
      timeEl.textContent = clockText(engine.timeLeft);
      timeEl.style.color = engine.timeLeft < 30 ? "var(--red)" : "";
      clearedEl.textContent = `${engine.cleared}/${engine.totalTriples}`;
    }

    function drawBoard() {
      const e = engine;
      updateHud();
      const from = drag?.spot ?? selected;
      e.grills.forEach((g, gi) => {
        const el = grillEls[gi];
        const canDrop = from ? G.canMove(e, from, gi) : false;
        el.box.style.outline = canDrop ? "3px solid var(--orange)" : "none";
        clear(el.top);
        if (g.lockKey != null) {
          el.top.append(h("div", { style: { position: "absolute", inset: 0, borderRadius: "12px", background: "#6b6b6b", display: "flex", alignItems: "center", justifyContent: "center", gap: "6px" } },
            h("span", { style: { color: "rgba(255,255,255,.8)" } }, "🔒"),
            h("span", { style: { fontSize: "26px", padding: "2px 4px", background: "#f2f2f2", borderRadius: "6px" } }, FOODS[g.lockKey])));
        } else {
          const row = h("div", { style: { position: "absolute", inset: "0 4px", display: "flex" } });
          g.spots.forEach((k, i) => {
            const s = { grill: gi, index: i };
            const sel = sameSpot(selected, s);
            const spot = h("div", { style: { flex: 1, display: "flex", alignItems: "center", justifyContent: "center", fontSize: "34px", cursor: "pointer", touchAction: "none" } },
              k != null && h("span", { style: {
                transition: "transform .2s", transform: sel ? "translateY(-8px) scale(1.25)" : "",
                filter: sel ? "drop-shadow(0 0 6px orange)" : "", opacity: sameSpot(drag?.spot, s) ? 0 : 1,
              } }, FOODS[k]));
            spot.addEventListener("pointerdown", (ev) => startDrag(ev, s));
            row.append(spot);
          });
          el.top.append(row);
        }
        if (e.lastClear === gi) {
          const sp = h("div", { style: { position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center", fontSize: "30px", pointerEvents: "none" } }, "✨");
          sp.animate([{ transform: "scale(.3)", opacity: 0 }, { transform: "scale(1.2)", opacity: 1 }, { opacity: 0 }], { duration: 900, fill: "forwards" });
          el.top.append(sp);
        }
        clear(el.plates);
        const next = g.plates[0];
        el.plates.style.background = next ? "var(--fill)" : "transparent";
        if (next) {
          el.plates.append(...next.map((k) => h("span", { style: { fontSize: "14px" } }, FOODS[k])));
          if (g.plates.length > 1) el.plates.append(h("span", { style: { fontSize: "11px", fontWeight: 700, color: "var(--text2)" } }, `+${g.plates.length - 1}`));
        } else el.plates.append(h("span", { style: { fontSize: "14px" } }, " "));
      });
      boosterEls.undo.textContent = `↩︎ Undo (${e.undosLeft})`;
      boosterEls.undo.disabled = !G.canUndo(e);
      boosterEls.shuffle.textContent = `🔀 Shuffle (${e.shufflesLeft})`;
      boosterEls.shuffle.disabled = !G.canShuffle(e);
    }

    function startDrag(ev, s) {
      if (!engine || paused || G.isFinished(engine)) return;
      if (G.itemAt(engine, s) == null || engine.grills[s.grill].lockKey != null) { tapSpot(s); return; }
      const x0 = ev.clientX, y0 = ev.clientY;
      let ghost = null;
      const moveH = (m) => {
        if (!drag && Math.hypot(m.clientX - x0, m.clientY - y0) < 6) return;
        if (!drag) {
          drag = { spot: s };
          selected = null;
          ghost = h("div", { style: { position: "fixed", fontSize: "44px", pointerEvents: "none", zIndex: 40, filter: "drop-shadow(0 0 8px orange)", transform: "translate(-50%, -100%)" } }, FOODS[G.itemAt(engine, s)]);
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

    function playing() {
      const e = engine;
      ctx.setActions([
        !G.isFinished(e) && !paused && { label: "❚❚", onClick: () => { paused = true; selected = null; render(); } },
        { label: "New Game", onClick: abandon },
      ].filter(Boolean));
      timeEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } });
      clearedEl = h("div.mono", { style: { fontSize: "28px", fontWeight: 700 } });
      gridEl = h("div", { style: { display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: "12px 10px" } });
      grillEls.length = 0;
      e.grills.forEach((_, gi) => {
        const top = h("div", { style: { position: "absolute", inset: 0 } });
        const box = h("div", {
          style: { position: "relative", alignSelf: "stretch", height: "64px", borderRadius: "12px", background: "linear-gradient(#474747, #292929)", cursor: "pointer" },
          html: `<svg width="100%" height="100%" style="position:absolute;inset:0" preserveAspectRatio="none" viewBox="0 0 60 64"><g stroke="rgba(255,59,48,.25)" stroke-width="1"><line x1="10" y1="6" x2="10" y2="58"/><line x1="20" y1="6" x2="20" y2="58"/><line x1="30" y1="6" x2="30" y2="58"/><line x1="40" y1="6" x2="40" y2="58"/><line x1="50" y1="6" x2="50" y2="58"/><line x1="4" y1="32" x2="56" y2="32"/></g></svg>`,
          on: { click: (ev) => { if (ev.target === box || ev.target.tagName === "svg" || ev.target.tagName === "line") tapGrill(gi); } },
        });
        box.append(top);
        const plates = h("div", { style: { display: "flex", gap: "2px", padding: "2px 8px", borderRadius: "99px", alignItems: "center", minHeight: "22px" } });
        grillEls.push({ box, top, plates });
        gridEl.append(h("div", { style: { display: "flex", flexDirection: "column", alignItems: "center", gap: "4px" } }, box, plates));
        box.firstChild && (box.firstChild.style.pointerEvents = "none");
      });
      // Taps on empty parts of a grill also count as tapping that grill.
      grillEls.forEach((el, gi) => el.top.addEventListener("click", (ev) => { if (ev.target === el.top || ev.target.parentElement === el.top) tapGrill(gi); }));
      boosterEls = {
        undo: h("button.btn", { style: { color: "var(--orange)" }, on: { click: () => act(() => G.undo(engine)) } }),
        shuffle: h("button.btn", { style: { color: "var(--orange)" }, on: { click: () => act(() => G.shuffle(engine)) } }),
      };
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "14px" } },
        h("div.hud", h("div", h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Time"), timeEl),
          h("div", { style: { textAlign: "right" } }, h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, "Cleared"), clearedEl)),
        gridEl,
        h("div.toolbar-row", { style: { gap: "24px" } }, boosterEls.undo, boosterEls.shuffle)));
      drawBoard();
      if (paused && !G.isFinished(e)) {
        const card = h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10, textAlign: "center", padding: "20px" } },
          h("div", { style: { fontSize: "56px", color: "var(--orange)" } }, "⏸"),
          h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, `${cap(e.difficulty)} · ${clockText(e.timeLeft)} left · ${e.cleared}/${e.totalTriples} cleared`),
          h("button.btn.prominent", { style: { background: "var(--orange)" }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { style: { color: "var(--orange)" }, on: { click: () => { G.restart(engine); selected = null; paused = false; persist(); render(); } } }, "Restart"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library"));
        root.append(card);
      } else if (G.isFinished(e)) {
        const won = G.isWon(e);
        overlayCard(root,
          h("h2", won ? "All Cooked!" : G.isOutOfTime(e) ? "Time's Up" : "Out of Moves"),
          h("p", `${cap(e.difficulty)} · ${e.cleared}/${e.totalTriples} cleared`),
          won && h("div", { style: { fontWeight: 600 } }, `${clockText(e.timeLeft)} to spare`),
          h("button.btn.prominent", { style: { background: "var(--orange)" }, on: { click: () => newGame(e.difficulty) } }, "Play Again"),
          h("button.btn", { on: { click: () => { engine = null; render(); } } }, "Change Difficulty")).classList.add("clear");
      }
    }

    function render() {
      if (engine) { playing(); run(); } else { stop(); timeEl = null; setup(); }
    }
    render();
  },
};
