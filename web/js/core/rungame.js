// Everything around a game played for score until it ends: the start screen,
// Pause, the Save, the Best, the clock and the result. The same job as
// RunSession and RunScreen on iOS.
import { h, clear, confirmDestructive, loop, reducedMotion } from "./ui.js";
import { bests, clockText, plural, prefs, saves, times } from "./store.js";
import { sound } from "./sound.js";
import { pauseMenu, showRules, toyButton } from "./menus.js";

/**
 * E is the game's rules: restarted(e), isFinished(e) and hasStarted(e). Runs
 * keep their score in e.score. With E.IS_RACE a run is won by finishing it, and
 * its Best is the fastest time, from e.seconds.
 *
 * newRun() starts one with the choices made; options(redraw) returns the
 * elements that make them. draw(e) returns the board's element, drawn afresh
 * for every new run. onTick(dt) runs every frame while a run is on, onFrame()
 * every frame it can be seen. bestKey(e) names the Best it counts toward, and
 * bestKey() the one to show before a run. canLoad(save) turns down old Saves.
 * onRunEnd(e) is called once for every run, when it's over or left for a new
 * one. startButton names the button from the result to the start screen.
 * scene is a CSS background, or a function that returns an element.
 */
export function runGame(ctx, { id, title = ctx.title, tint, rules, E, summary, result, draw, newRun, options = () => [], onTick, onFrame,
  bestKey = () => "run", hasColorMarks = false, canLoad = () => true, unit, scene, isDarkScene = false, isSettled = () => true, onLeave = () => {}, onRunEnd = () => {},
  isCompact = false, startButton = "⌂ Done" }) {
  const root = ctx.root;
  let menu = null, recorded = false, previousBest = 0, isNewBest = false, sinceSave = 0, going = 0;

  const game = {
    engine: null,
    paused: false,
    isOver: () => !game.engine || E.isFinished(game.engine),
    shownBest: () => Math.max(previousBest, game.engine?.score ?? 0),
    /** Call after every change: saves, and records the score if it ended the run. */
    commit({ save = true } = {}) {
      const e = game.engine;
      if (!e) return;
      if (E.isFinished(e) && !recorded) {
        recorded = true;
        isNewBest = E.IS_RACE ? times.record(e.seconds, id) : bests.record(e.score, id, bestKey(e)) || e.score > previousBest;
        ctx.setActions([]);
        onRunEnd(e);
        awaitResult(e);
      }
      if (save || E.isFinished(e)) persist();
    },
    /** Keeps the score so far, for a run that can be left for good partway. */
    bankScore() { bests.record(game.engine.score, id, bestKey(game.engine)); },
    redraw() { clear(root).append(backdrop(), draw(game.engine)); },
    restart() { play(E.restarted(game.engine), game.engine); },
    pause,
  };

  const persist = () => {
    if (!game.engine) return;
    if (E.isFinished(game.engine)) saves.delete(id); else saves.save(id, game.engine);
  };
  const backdrop = () => {
    document.body.classList.toggle("darkscene", isDarkScene);
    return sceneView(scene, tint);
  };

  function startScreen() {
    leave();
    let saved = saves.load(id);
    if (saved && !canLoad(saved)) { saves.delete(id); saved = null; }
    ctx.setActions([]);
    const best = bests.best(id, bestKey()), fastest = E.IS_RACE && times.fastest(id);
    startView(root, { id, tint, rules, isCompact, scene: backdrop(), options: options(startScreen), badge: fastest ? `👑 Best ${clockText(fastest)}` : best > 0 && `👑 Best ${unit ? plural(best, unit) : best.toLocaleString()}`,
      saved: saved && summary(saved), onResume: () => start(saved), onPlay: () => play(newRun(), saved) });
  }
  /** Starts a new run in place of an older one, which may not be over. */
  function play(e, old) {
    if (old && !E.isFinished(old)) onRunEnd(old);
    start(e);
  }
  function leave() {
    if (game.engine) { onLeave(); persist(); }
    game.engine = null;
    game.paused = false;
    document.body.classList.remove("darkscene");
    menu?.remove();
    menu = null;
  }
  function start(e) {
    leave();
    game.engine = e;
    recorded = false;
    isNewBest = false;
    going = 0;
    previousBest = bests.best(id, bestKey(e));
    persist();
    ctx.setActions([{ label: "❚❚", onClick: pause }]);
    window.scrollTo(0, 0);
    game.redraw();
  }
  function pause() {
    if (game.paused || game.isOver()) return;
    persist();
    game.paused = true;
    menu = pauseMenu(root, { hasColorMarks,
      tint, summary: summary(game.engine), rules, onRestart: game.restart, restartLosesRun: E.hasStarted(game.engine),
      onResume: () => { game.paused = false; menu = null; going = 0; },
    });
  }
  function awaitResult(e) {
    const still = () => game.engine === e && root.isConnected;
    const show = () => {
      if (!still()) return;
      if (!isSettled()) { setTimeout(show, 100); return; }
      const { title: heading, detail } = result(e);
      setTimeout(() => { if (still()) menu = runResult(root, { tint, title: heading, detail, score: e.score, best: game.shownBest(), time: E.IS_RACE && { now: e.seconds, best: times.fastest(id) }, unit, isNewBest, startButton, onAgain: game.restart, onDone: startScreen }); }, 700);
    };
    show();
  }

  const stop = loop((dt) => {
    if (!game.engine) return;
    if (onTick && !game.paused && !game.isOver()) {
      // Time starts slowly, so the player can find their place first.
      going += dt;
      onTick(dt * Math.min(1, 0.15 + going));
      sinceSave += dt;
      if (sinceSave > 3) { sinceSave = 0; persist(); }
    }
    if (!game.paused) onFrame?.();
  });
  // A game with a clock pauses when it's left; the others only save.
  ctx.onHide(() => { if (onTick) pause(); persist(); });
  ctx.onCleanup(() => { stop(); document.body.classList.remove("darkscene"); leave(); });
  startScreen();
  return game;
}

/** What's behind a game: a CSS background, or a function that returns an element. */
export function sceneView(scene, tint) {
  return h("div", { "aria-hidden": true, style: { position: "fixed", inset: 0, zIndex: -1, pointerEvents: "none", overflow: "hidden",
    background: typeof scene === "string" ? scene : `linear-gradient(color-mix(in srgb, ${tint} 30%, transparent), color-mix(in srgb, ${tint} 6%, transparent))` } },
  typeof scene === "function" && scene());
}

/** The first screen of a game without levels: its picture, its choices, and
 *  Play or Resume. saved describes the saved game, if there is one. */
export function startView(root, { id, tint, rules, scene, badge, options, saved, isCompact = false, onResume, onPlay }) {
  const play = async () => {
    if (saved && !(await confirmDestructive("Leave your saved game?", "New Game", "Its progress will be lost."))) return;
    onPlay();
  };
  clear(root).append(scene, h("div.runstart", { style: { "--tint": tint } },
    h("img" + (isCompact ? ".low" : ""), { src: `cards/card-${id}.jpg`, alt: "", width: "600", height: "450" }),
    badge && h("div.bestbadge", badge),
    options,
    h("div.runfoot",
      saved && toyButton([h("div", "▶︎ Resume"), h("small", saved)], onResume, { kind: "main", tint }),
      h("div", { style: { display: "flex", gap: "10px" } }, toyButton("? How to Play", () => showRules(rules)),
        toyButton(saved ? "+ New Game" : "▶︎ Play", play, { kind: saved ? "plain" : "main", tint })))));
}

/** The card at the end of a run. */
function runResult(container, { tint, title, detail, score, best, time, unit, isNewBest, startButton, onAgain, onDone }) {
  const close = () => { removeEventListener("hashchange", close); ov.remove(); };
  const go = (fn) => () => { close(); fn(); };
  const number = h("div.bigscore.mono", { style: { color: tint }, "aria-label": time ? clockText(time.now) : unit ? plural(score, unit) : String(score) });
  const ov = h("div.overlay", h("div.toycard", h("h2", title), isNewBest && h("div.bestbadge", "👑 New Best!"), number,
    unit && h("small", score === 1 ? unit : unit + "s"),
    h("p", (isNewBest ? "" : `Best ${time ? clockText(time.best) : best.toLocaleString()} · `) + detail),
    toyButton("↺ Play Again", go(onAgain), { kind: "main", tint }), toyButton(startButton, go(onDone))));
  addEventListener("hashchange", close);
  container.append(ov);
  sound.play(isNewBest || time ? "win" : "lose");
  const began = performance.now();
  const count = () => {
    const k = reducedMotion() ? 1 : Math.min(1, (performance.now() - began) / 500);
    number.textContent = time ? clockText(time.now) : Math.round(score * k).toLocaleString();
    if (k < 1 && ov.isConnected) requestAnimationFrame(count); else if (isNewBest) sound.play("star");
  };
  count();
  return ov;
}

/** A canvas that fills the window, behind a run's header. Call fit() before
 *  each drawing: it follows the window's size. top is where the page's bar ends. */
export function fullCanvas() {
  const canvas = h("canvas", { style: { position: "fixed", inset: 0, width: "100%", height: "100%", touchAction: "none" } });
  const view = { canvas, ctx: canvas.getContext("2d"), width: 0, height: 0, top: 52, fit() {
    const w = innerWidth, hh = innerHeight, dpr = Math.min(devicePixelRatio || 1, 2);
    if (w !== view.width || hh !== view.height) {
      view.width = w; view.height = hh;
      canvas.width = w * dpr; canvas.height = hh * dpr;
      view.top = document.querySelector(".topbar")?.getBoundingClientRect().bottom ?? 52;
    }
    view.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  } };
  return view;
}

/** The numbers above a run's board. Returns {el, set(score, best, stats)}. */
export function runHeader(labels = []) {
  const score = h("div.mono.score"), best = h("div.mono.best"), stats = labels.map(() => h("div.mono"));
  const el = h("div.runheader", score, labels.map((l, i) => h("div.stat", h("small", l), stats[i])), best);
  return { el, set(s, b, values = []) {
    score.textContent = s.toLocaleString();
    best.textContent = `👑 ${b.toLocaleString()}`;
    best.style.display = b ? "" : "none";
    values.forEach((v, i) => { stats[i].textContent = v; });
  } };
}

/** A start-screen choice on its own card. */
export const optionCard = (title, note, ...content) => h("div.optioncard", h("b", title), content, note && h("small", note));

/** A row of chunky choices that remembers the one picked. redraw() shows the new choice. */
export function toyPicker(key, choices, fallback, tint, redraw) {
  const now = prefs.get(key, fallback);
  return h("div.choices" + (choices.length > 3 ? ".tight" : ""), { role: "radiogroup" }, choices.map(({ value, label }) => {
    const b = toyButton(label, () => { prefs.set(key, value); redraw(); }, { kind: value === now ? "main" : "plain", tint });
    b.setAttribute("role", "radio");
    b.setAttribute("aria-checked", value === now);
    return b;
  }));
}

/** Picks the level a falling game starts on, 1 to 10. */
export function speedPicker(key, tint) {
  const number = h("b.mono", { style: { fontSize: "28px", width: "40px", textAlign: "center" } });
  const bars = [...Array(10)].map((_, i) => h("i", { style: { flex: 1, height: 12 + (i + 1) * 2.6 + "px", borderRadius: "4px", cursor: "pointer" }, on: { click: () => set(i + 1) } }));
  const show = (n) => { number.textContent = n; bars.forEach((b, i) => { b.style.background = i < n ? tint : "var(--fill2)"; }); };
  const set = (n) => { n = Math.min(10, Math.max(1, n)); prefs.set(key, n); sound.play("tap"); show(n); };
  const step = (by, label, name) => h("button.round", { "aria-label": name, on: { click: () => set(prefs.get(key, 1) + by) } }, label);
  show(prefs.get(key, 1));
  return optionCard("Starting Speed", "A faster start earns more for every clear.",
    h("div", { style: { display: "flex", alignItems: "center", gap: "12px" } }, step(-1, "−", "Slower"),
      h("div", { style: { flex: 1, display: "flex", alignItems: "flex-end", gap: "4px" } }, bars), number, step(1, "+", "Faster")));
}
