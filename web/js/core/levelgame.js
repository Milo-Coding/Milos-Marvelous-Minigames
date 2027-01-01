// Everything around a level game's board: the path, dealing, Pause, the Save
// and the result. The same job as LevelSession and LevelScreen on iOS.
import { h, clear } from "./ui.js";
import { saves } from "./store.js";
import { levels, levelName } from "./levels.js";
import { levelPath, levelResult, pauseMenu, starRow } from "./menus.js";

/**
 * E is the game's rules: create(level), restarted(e), isWon(e), isLost(e),
 * hasStarted(e), starsOf(e), and canLose (whether a level can end in a loss;
 * if not, starting over counts as the failed try).
 *
 * draw(e) returns the board's element, drawn afresh for every new board.
 * summary(e) is a line of text; result(e) is {title, detail}. isSettled() is
 * false while the last move still plays out. pausesWhenLeft is for games that
 * run by themselves. extra is one more button on the path (see levelPath).
 * scene is a CSS background for the board, and isDarkScene says it's dark even
 * in light mode.
 */
export function levelGame(ctx, { id, tint, rules, E, summary, result, draw, onLeave = () => {}, isSettled = () => true, pausesWhenLeft = false, hasColorMarks = false, extra, scene, isDarkScene = false }) {
  const root = ctx.root;
  let saved = null, menu = null, recorded = false;
  const isFinished = (e) => E.isWon(e) || E.isLost(e);

  const game = {
    engine: null,
    paused: false,
    isOver: () => !game.engine || isFinished(game.engine),
    /** Call after every move: saves, and records the result if it ended the level. */
    commit({ save = true } = {}) {
      const e = game.engine;
      if (!e) return;
      if (isFinished(e) && !recorded) {
        recorded = true;
        if (E.isWon(e)) levels.win(id, e.level, E.starsOf(e)); else levels.lose(id, e.level);
        ctx.setActions([]);
        awaitResult(e);
      }
      if (save || isFinished(e)) persist();
    },
    /** Draws the board again, e.g. after an Undo. */
    redraw() { clear(root).append(backdrop(), draw(game.engine)); document.body.classList.toggle("darkscene", isDarkScene); },
    restart() {
      const e = game.engine;
      if (!E.canLose && E.hasStarted(e) && !isFinished(e)) levels.lose(id, e.level);
      start(E.restarted(e));
    },
  };

  const persist = () => {
    if (!game.engine) return;
    if (isFinished(game.engine)) saves.delete(id); else saves.save(id, game.engine);
  };
  const canSkip = () => {
    const p = levels.load(id);
    return levels.canSkip(p) && game.engine?.level === levels.newest(p);
  };
  const backdrop = () => h("div", { style: { position: "fixed", inset: 0, zIndex: -1, pointerEvents: "none",
    background: scene ? (typeof scene === "function" ? scene() : scene) : `linear-gradient(color-mix(in srgb, ${tint} 22%, transparent), color-mix(in srgb, ${tint} 4%, transparent))` } });

  function path() {
    leave();
    saved = saves.load(id);
    // Saves from before levels can't be resumed.
    if (saved && saved.level == null) { saves.delete(id); saved = null; }
    ctx.setActions([]);
    ctx.setTitle(ctx.title);
    ctx.setFull(true);
    levelPath(root, { gameID: id, tint, rules, extra, saved: saved && { level: saved.level, summary: summary(saved) }, onResume: () => start(saved), onPlay: play });
  }
  function play(level) {
    leave();
    ctx.setFull(false);
    ctx.setTitle(levelName(level));
    ctx.setActions([]);
    const wait = h("div");
    clear(root).append(backdrop(), wait);
    // Lets the page draw first, as some levels take a moment to deal.
    setTimeout(() => { if (wait.isConnected) start(E.create(level)); }, 30);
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
    persist();
    ctx.setFull(false);
    ctx.setTitle(levelName(e.level));
    ctx.setActions([{ label: "❚❚", onClick: pause }]);
    window.scrollTo(0, 0);
    game.redraw();
  }
  function pause() {
    if (game.paused || game.isOver()) return;
    onLeave();
    persist();
    game.paused = true;
    menu = pauseMenu(root, { hasColorMarks,
      tint, summary: summary(game.engine), rules,
      onResume: () => { game.paused = false; menu = null; },
      onRestart: game.restart, restartLosesRun: game.engine.level === 0, onLevels: path, onSkip: canSkip() ? skip : null,
    });
  }
  function skip() {
    const next = game.engine.level + 1;
    game.engine = null;
    saves.delete(id);
    levels.skip(id);
    play(next);
  }
  function awaitResult(e) {
    const still = () => game.engine === e && root.isConnected;
    const show = () => {
      if (!still()) return;
      levelResult(document.body, {
        tint, level: e.level, stars: E.isWon(e) ? E.starsOf(e) : 0, ...result(e), canSkip: canSkip(),
        onNext: () => play(e.level + 1), onReplay: game.restart, onLevels: path, onSkip: skip,
      });
    };
    const settle = () => { if (still()) setTimeout(isSettled() ? show : settle, isSettled() ? 550 : 60); };
    settle();
  }

  ctx.onCleanup(() => { document.body.classList.remove("darkscene"); if (game.engine) { onLeave(); persist(); } });
  ctx.onHide(() => { if (!game.engine) return; if (pausesWhenLeft) pause(); persist(); });
  path();
  return game;
}

/** How many moves have been made, and the Stars finishing now would earn. */
export function moveStars(label, count, stars, [three, two]) {
  const limit = stars === 3 ? three : stars === 2 ? two : null;
  return h("div", { role: "img", "aria-label": `${label} ${count}. ${limit ? `${stars} stars up to ${limit}` : "1 star"}`, style: { textAlign: "right" } },
    starRow(stars), h("div.mono", { style: { fontSize: "14px", color: "var(--text2)" } }, `${label} ${count}${limit ? ` of ${limit}` : ""}`));
}

/** Undo and Restart, under a puzzle's board. */
export function undoRestart({ tint, main = false, canUndo, canRestart, onUndo, onRestart }) {
  const button = (label, can, onClick) => {
    const b = h("button.toy." + (main ? "main" : "plain"), { disabled: !can, style: { "--tint": tint, flex: 1 }, on: { click: onClick } }, label);
    return b;
  };
  return h("div", { style: { display: "flex", gap: "12px" } }, button("↩\uFE0E Undo", canUndo, onUndo), button("↺ Restart", canRestart, onRestart));
}
