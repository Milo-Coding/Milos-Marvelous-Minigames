// Match Three: plays back the engine's steps so swaps, clears and falls animate.
import { h, clear, haptic } from "../core/ui.js";
import { plural } from "../core/store.js";
import { sound } from "../core/sound.js";
import { starRow } from "../core/menus.js";
import { levelGame } from "../core/levelgame.js";
import * as M from "./matchThreeEngine.js";

const { SIZE, areAdjacent } = M;
const TINT = "#8f54e6";
const COLORS = ["#ed3847", "#2980fa", "#38c25c", "#ffd129", "#b866f5", "#ff8c24"];
const NAMES = ["Red circle", "Blue diamond", "Green triangle", "Yellow square", "Purple hexagon", "Orange star"];
const SHAPES = [
  '<circle cx="50" cy="48" r="42"/>',
  '<path d="M50 3 L92 48 L50 93 L8 48Z"/>',
  '<path d="M50 8 Q54 8 57 13 L92 78 Q95 87 86 87 L14 87 Q5 87 8 78 L43 13 Q46 8 50 8Z"/>',
  '<rect x="10" y="8" width="80" height="80" rx="13"/>',
  '<path d="M50 4 L90 26 L90 70 L50 92 L10 70 L10 26Z"/>',
  '<path d="M50 3 L62 35 L97 36 L69 57 L79 91 L50 71 L21 91 L31 57 L3 36 L38 35Z"/>',
];
const MARKS = { rowClearer: "⟷", columnClearer: "↕", bomb: "✸" };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** A glossy toy gem: a darker copy below for depth, and a shine on top. */
const toyGem = (k) => `<svg viewBox="0 0 100 100" width="100%" height="100%" style="display:block"><defs><linearGradient id="g${k}" x2="0" y2="1"><stop stop-color="color-mix(in srgb, ${COLORS[k]}, white 25%)"/><stop offset=".5" stop-color="${COLORS[k]}"/><stop offset="1" stop-color="color-mix(in srgb, ${COLORS[k]}, black 15%)"/></linearGradient><linearGradient id="shine" x2="0" y2="1"><stop offset=".08" stop-color="#fff" stop-opacity=".75"/><stop offset=".42" stop-color="#fff" stop-opacity=".1"/><stop offset=".43" stop-color="#fff" stop-opacity="0"/></linearGradient></defs><g fill="color-mix(in srgb, ${COLORS[k]}, black 45%)" transform="translate(0 7)">${SHAPES[k]}</g><g fill="url(#g${k})">${SHAPES[k]}</g><g fill="url(#shine)" transform="translate(11 10) scale(.78)">${SHAPES[k]}</g></svg>`;

function gemSVG(g) {
  if (g.special === "colorClearer") {
    return `<div style="width:100%;height:100%;border-radius:50%;background:conic-gradient(${COLORS.join(",")},${COLORS[0]});padding:3px"><div style="width:100%;height:100%;border-radius:50%;background:rgba(255,255,255,.9);display:flex;align-items:center;justify-content:center;font-size:130%">✨</div></div>`;
  }
  const mark = MARKS[g.special] ? `<div style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:900;font-size:110%;text-shadow:0 0 2px #000,0 0 2px #000">${MARKS[g.special]}</div>` : "";
  const ring = g.special === "bomb" ? `box-shadow:0 0 0 2.5px #fff, 0 0 8px ${COLORS[g.kind]};border-radius:50%;` : "";
  return `<div style="position:relative;width:100%;height:100%;${ring}">${toyGem(g.kind)}${mark}</div>`;
}

/** A frozen cell. Thick ice is whiter, with a second rim. */
const iceSVG = (n) => `<svg viewBox="0 0 40 40" width="100%" height="100%" style="display:block"><rect x="1.5" y="1.5" width="37" height="37" rx="7" fill="${n > 1 ? "rgba(225,243,255,.72)" : "rgba(190,230,255,.45)"}" stroke="${n > 1 ? "#fff" : "#86bcd9"}" stroke-width="2"/>${n > 1 ? '<rect x="5.5" y="5.5" width="29" height="29" rx="5" fill="none" stroke="#fff" stroke-width="1.5"/>' : ""}<path d="M8 17l9-9M8 23l15-15M26 34l8-8" stroke="#fff" stroke-opacity=".85" stroke-width="2" stroke-linecap="round"/></svg>`;
const ROSETTE = `<svg viewBox="0 0 40 40" width="100%" height="100%"><path d="M12 22l-5 15 7-3 4 5 4-14ZM28 22l5 15-7-3-4 5-4-14Z" fill="#6b3fb0"/><circle cx="20" cy="16" r="14" fill="${TINT}"/><path d="M20 7l2.7 5.7 6.3.8-4.6 4.3 1.2 6.2-5.6-3-5.6 3 1.2-6.2-4.6-4.3 6.3-.8Z" fill="#fff"/></svg>`;

const RULES = `Swap two neighboring gems to line up three or more of a kind. They clear, and the gems above fall. If the fall makes another match, that's a Cascade, and each one multiplies its points.

Each level has goals: reach a score, collect gems of certain kinds, or break the ice by clearing the gems frozen in it. Thick ice takes two clears. Meet every goal before you run out of moves. The more moves you have left, the more stars you earn.

Bigger matches make Powerups. Four in a line makes a Row or Column Clearer, an L or T makes a Bomb, and five in a line makes a Color Clearer: swap that with any gem to clear its kind. Match a Powerup to set it off, or swap two together.

Every fifth level is a Challenge with two goals at once.

Unlimited has no goals and no move limit. Play it for as long as you like.`;

export default {
  mount(ctx) {
    let cells = [], shown = null, animating = false, selected = null, hintTimer = null;
    let boardEl, cs = 0, gemEls = new Map(), iceEls = [], hudEl, calloutEl, blastLayer;
    const stopHint = () => { clearTimeout(hintTimer); hintTimer = null; for (const el of gemEls.values()) el.classList.remove("hinted"); };
    const met = (e) => `${e.goals.filter((g) => !M.missing(g, e)).length}/${e.goals.length} goals`;
    const game = levelGame(ctx, {
      id: "matchThree", tint: TINT, rules: RULES, E: M, draw, extra: { label: "∞ Unlimited", level: 0 }, onLeave: stopHint,
      isSettled: () => !animating,
      summary: (e) => (M.isUnlimited(e) ? `${e.score.toLocaleString()} points · ${plural(e.movesPlayed, "move")}` : `${met(e)} · ${plural(M.movesLeft(e), "move")} left`),
      result: (e) => (M.isWon(e) ? { title: "Goals Met!", detail: `${plural(M.movesLeft(e), "move")} left${M.starsOf(e) === 3 ? "" : ` · 3 stars takes ${M.starLimits(e)[0]}`}` } : { title: "Out of Moves", detail: met(e) + " met" }),
    });

    /** Points at a move after a while, on a board nobody touches. */
    function waitForHint() {
      stopHint();
      hintTimer = setTimeout(() => {
        const e = game.engine;
        if (animating || game.paused || game.isOver()) return;
        const moves = M.validSwaps(e.board), [a, b] = moves[Math.floor(Math.random() * moves.length)];
        for (const i of [a, b]) gemEls.get(cells[i].id)?.classList.add("hinted");
      }, 8000);
    }

    function hud() {
      const e = game.engine, big = { fontSize: "28px", fontWeight: 800, lineHeight: 1.1 }, small = { fontSize: "13px", color: "var(--text2)" };
      clear(hudEl);
      if (M.isUnlimited(e)) {
        hudEl.append(h("div", h("div.mono", { style: big }, shown.score.toLocaleString()), h("div", { style: small }, "Score")), h("div.mono", { style: { color: "var(--text2)" } }, plural(e.movesPlayed, "move")));
        return;
      }
      const left = M.movesLeft(e);
      hudEl.append(
        h("div", { style: { flex: 1, display: "flex", justifyContent: "space-around", background: "color-mix(in srgb, var(--card) 75%, transparent)", borderRadius: "20px", padding: "8px 14px" } }, e.goals.map((g) => {
          const m = M.missing(g, shown), name = g.type === "score" ? "Points" : g.type === "ice" ? "Ice" : NAMES[g.kind];
          return h("div", { role: "img", "aria-label": `${name}, ${m ? m + " to go" : "done"}`, style: { display: "flex", flexDirection: "column", alignItems: "center" } },
            h("div", { html: g.type === "score" ? ROSETTE : g.type === "ice" ? iceSVG(1) : toyGem(g.kind), style: { width: "34px", height: "34px" } }),
            h("b.mono", { style: { color: m ? "" : "var(--green)" } }, m ? m.toLocaleString() : "✓"));
        })),
        h("div", { role: "img", "aria-label": `${left} moves left, worth ${M.starsOf(e)} stars`, style: { textAlign: "center", minWidth: "70px" } },
          h("div.mono", { style: { ...big, fontSize: "34px", lineHeight: 1, color: left <= 3 ? "var(--red)" : "" } }, left), h("div", { style: small }, "Moves"), starRow(M.starsOf(e))));
    }

    function placeIce(ice) {
      ice.forEach((n, i) => {
        if (iceEls[i].n === n) return;
        iceEls[i].n = n;
        iceEls[i].el.innerHTML = n ? iceSVG(n) : "";
      });
    }

    function placeGems(board, { fresh = false } = {}) {
      const seen = new Set();
      board.forEach((g, i) => {
        if (!g) return;
        seen.add(g.id);
        const x = (i % SIZE) * cs, y = Math.floor(i / SIZE) * cs;
        let el = gemEls.get(g.id);
        if (!el) {
          el = h("div", { style: { position: "absolute", left: 0, top: 0, width: cs + "px", height: cs + "px", padding: "5px", transition: "transform .3s ease-in-out, opacity .3s", cursor: "pointer" } });
          el.dataset.sp = "";
          el.style.transform = `translate(${x}px, ${fresh ? y : y - cs * 2}px)`;
          el.style.opacity = fresh ? 1 : 0;
          boardEl.append(el);
          gemEls.set(g.id, el);
          el.getBoundingClientRect();
        }
        if (el.dataset.sp !== String(g.special) || el.dataset.kind !== String(g.kind)) {
          el.innerHTML = gemSVG(g);
          el.dataset.sp = String(g.special);
          el.dataset.kind = String(g.kind);
          el.setAttribute("aria-label", g.special === "colorClearer" ? "Color clearer" : NAMES[g.kind] + (g.special ? ", " + g.special : ""));
        }
        el.dataset.index = i;
        el.style.transform = `translate(${x}px, ${y}px)`;
        el.style.opacity = 1;
        el.style.background = selected === i ? "rgba(255,255,255,.35)" : "";
        el.style.borderRadius = "8px";
        el.firstChild.style.transform = selected === i ? "scale(1.15)" : "";
        el.firstChild.style.transition = "transform .2s";
      });
      for (const [id, el] of gemEls) {
        if (seen.has(id)) continue;
        gemEls.delete(id);
        el.style.transform += " scale(0.1)";
        el.style.opacity = 0;
        setTimeout(() => el.remove(), 300);
      }
    }

    function showBlasts(blasts) {
      clear(blastLayer);
      const board = cs * SIZE;
      for (const [k, sp] of Object.entries(blasts || {})) {
        const i = +k, r = Math.floor(i / SIZE), c = i % SIZE;
        let el;
        const beam = "linear-gradient(90deg, rgba(255,255,255,.2), #fff, #ffd60a, #fff, rgba(255,255,255,.2))";
        if (sp === "rowClearer") el = h("div", { style: { position: "absolute", left: 0, top: r * cs + cs * 0.15 + "px", width: board + "px", height: cs * 0.7 + "px", borderRadius: "99px", background: beam, boxShadow: "0 0 12px #ffd60a" } });
        else if (sp === "columnClearer") el = h("div", { style: { position: "absolute", top: 0, left: c * cs + cs * 0.15 + "px", height: board + "px", width: cs * 0.7 + "px", borderRadius: "99px", background: beam.replace("90deg", "180deg"), boxShadow: "0 0 12px #ffd60a" } });
        else if (sp === "bomb") el = h("div", { style: { position: "absolute", left: (c - 1) * cs + "px", top: (r - 1) * cs + "px", width: cs * 3 + "px", height: cs * 3 + "px", borderRadius: cs * 0.4 + "px", background: "radial-gradient(#fff, #ffd60a, rgba(255,149,0,0) 70%)" } });
        else el = h("div", { style: { position: "absolute", left: (c - 1) * cs + "px", top: (r - 1) * cs + "px", width: cs * 3 + "px", height: cs * 3 + "px", borderRadius: "50%", border: "6px solid", borderImage: "none", boxShadow: `0 0 0 6px ${COLORS[0]}, 0 0 0 12px ${COLORS[1]}`, opacity: 0.8 } });
        el.animate([{ transform: "scale(.2)", opacity: 0.4 }, { transform: "scale(1)", opacity: 0.9 }], { duration: 180, fill: "forwards" });
        blastLayer.append(el);
      }
    }

    function callout(n) {
      calloutEl.textContent = `Cascade ×${n}!`;
      calloutEl.style.fontSize = 30 + Math.min(n, 6) * 3 + "px";
      calloutEl.style.display = "block";
      calloutEl.animate([{ transform: "translateX(-50%) scale(.4)", opacity: 0 }, { transform: "translateX(-50%) scale(1.1)", opacity: 1 }, { transform: "translateX(-50%) scale(1)" }], { duration: 300 });
      clearTimeout(calloutEl._t);
      calloutEl._t = setTimeout(() => { calloutEl.style.display = "none"; }, 1200);
      haptic(20 + n * 10);
    }

    async function swap(a, b) {
      const e = game.engine;
      if (animating || game.paused || game.isOver()) return;
      // False once the player left or started over while this plays out.
      const still = () => game.engine === e && boardEl.isConnected;
      stopHint();
      selected = null;
      animating = true;
      const steps = M.applySwap(e, a, b);
      if (!steps) {
        const t = cells.slice();
        [t[a], t[b]] = [t[b], t[a]];
        haptic(40);
        sound.play("bump");
        placeGems(t); await sleep(170); if (!still()) return;
        placeGems(cells); await sleep(170); if (!still()) return;
        animating = false;
        waitForHint();
        return;
      }
      sound.play("whoosh");
      game.commit();
      for (const st of steps) {
        const broke = st.ice.some((n, i) => n !== shown.ice[i]), blasting = st.blasts && Object.keys(st.blasts).length > 0;
        cells = st.board;
        shown = st;
        placeGems(cells);
        placeIce(st.ice);
        showBlasts(st.blasts);
        hud();
        if (st.kind === "clear") {
          haptic(8);
          sound.pop(st.cascade);
          if (broke || blasting) sound.play("bump");
          if (st.cascade >= 2) callout(st.cascade);
        }
        await sleep(st.kind === "fall" ? 320 : blasting ? 380 : 220);
        if (!still()) return;
      }
      clear(blastLayer);
      animating = false;
      if (!game.isOver()) waitForHint();
    }

    function tap(i) {
      if (animating || game.paused || game.isOver()) return;
      waitForHint();
      if (selected != null && selected !== i && areAdjacent(selected, i)) { swap(selected, i); return; }
      selected = selected === i ? null : i;
      if (selected != null) sound.play("tap");
      placeGems(cells);
    }

    function draw(e) {
      cells = e.board.slice();
      shown = e;
      selected = null;
      animating = false;
      const side = Math.floor(Math.min(window.innerWidth - 44, 516, window.innerHeight - 250));
      cs = side / SIZE;
      gemEls = new Map();
      hudEl = h("div.hud", { style: { gap: "14px" } });
      boardEl = h("div", { style: { position: "relative", width: side + "px", height: side + "px", borderRadius: "16px", overflow: "hidden", touchAction: "none",
        background: `repeating-conic-gradient(rgba(255,255,255,.07) 0 25%, transparent 0 50%) 0 0 / ${cs * 2}px ${cs * 2}px, #33215c` } });
      iceEls = e.ice.map((_, i) => ({ n: 0, el: h("div", { style: { position: "absolute", left: (i % SIZE) * cs + "px", top: Math.floor(i / SIZE) * cs + "px", width: cs + "px", height: cs + "px", zIndex: 1, pointerEvents: "none" } }) }));
      blastLayer = h("div", { style: { position: "absolute", inset: 0, pointerEvents: "none", zIndex: 2 } });
      boardEl.append(...iceEls.map((x) => x.el), blastLayer);
      calloutEl = h("div", { style: { display: "none", position: "absolute", left: "50%", top: "-58px", transform: "translateX(-50%)", zIndex: 5, padding: "8px 18px", borderRadius: "99px", background: "linear-gradient(#ffb340,#ff9500)", color: "#fff", fontWeight: 900, whiteSpace: "nowrap", boxShadow: "0 4px 12px rgba(0,0,0,.3)", pointerEvents: "none", fontFamily: "ui-rounded, system-ui" } });
      // Tap or swipe on a gem.
      let down = null;
      boardEl.addEventListener("pointerdown", (ev) => {
        const r = boardEl.getBoundingClientRect();
        const c = Math.floor((ev.clientX - r.left) / cs), rr = Math.floor((ev.clientY - r.top) / cs);
        if (c < 0 || c >= SIZE || rr < 0 || rr >= SIZE) return;
        down = { i: rr * SIZE + c, x: ev.clientX, y: ev.clientY, moved: false };
      });
      boardEl.addEventListener("pointermove", (ev) => {
        if (!down || down.moved) return;
        const dx = ev.clientX - down.x, dy = ev.clientY - down.y;
        if (Math.hypot(dx, dy) < cs * 0.3) return;
        down.moved = true;
        const i = down.i, r = Math.floor(i / SIZE), c = i % SIZE;
        let t = null;
        if (Math.abs(dx) > Math.abs(dy)) t = dx > 0 ? (c < SIZE - 1 ? i + 1 : null) : (c > 0 ? i - 1 : null);
        else t = dy > 0 ? (r < SIZE - 1 ? i + SIZE : null) : (r > 0 ? i - SIZE : null);
        if (t != null) swap(i, t);
      });
      boardEl.addEventListener("pointerup", () => { if (down && !down.moved) tap(down.i); down = null; });
      boardEl.addEventListener("pointercancel", () => { down = null; });
      hud();
      placeGems(cells, { fresh: true });
      placeIce(e.ice);
      waitForHint();
      return h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", minHeight: "calc(100dvh - 90px)" } }, hudEl,
        h("div", { style: { flex: 1, display: "flex", alignItems: "center", justifyContent: "center" } },
          h("div", { style: { position: "relative", padding: "6px", borderRadius: "22px", background: `color-mix(in srgb, ${TINT}, black 25%)`, boxShadow: "0 5px 14px rgba(0,0,0,.3)" } }, calloutEl, boardEl)));
    }
  },
};
