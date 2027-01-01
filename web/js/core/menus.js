// The Pause menu, the level path and the level result: the screens that look
// the same in every game.
import { h, clear, dialog, confirmDestructive } from "./ui.js";
import { sound } from "./sound.js";
import { colorblind } from "./marks.js";
import { saves } from "./store.js";
import { levels, isChallenge, levelName } from "./levels.js";

/** A chunky button. kind "main" takes the tint, "plain" doesn't. */
export function toyButton(label, onClick, { kind = "plain", tint } = {}) {
  return h("button.toy." + kind, {
    style: tint ? { "--tint": tint } : null,
    on: { click: () => { sound.play("tap"); onClick(); } },
  }, label);
}

export function showRules(rules) { dialog("How to Play", rules, [{ label: "Done", prominent: true }], { cancel: false }); }

export function soundButton() {
  const label = () => (sound.isOn ? "🔊 Sound On" : "🔇 Sound Off");
  const b = toyButton(label(), () => { sound.isOn = !sound.isOn; b.textContent = label(); sound.play("tap"); });
  return b;
}

/** In the Pause menu of every game that has Marks. */
function colorblindButton() {
  const label = () => `👁 Colorblind Mode ${colorblind.isOn ? "On" : "Off"}`;
  const b = toyButton(label(), () => { colorblind.isOn = !colorblind.isOn; b.textContent = label(); });
  return b;
}

/**
 * Covers the game with the Pause menu. Returns the element; it removes itself
 * when a choice closes it, and when the page is left.
 */
export function pauseMenu(container, { tint = "var(--accent)", summary, rules, onResume, onRestart, restartLosesRun = false, hasColorMarks, onLevels, onSkip }) {
  const close = () => { removeEventListener("hashchange", close); el.remove(); };
  const el = h("div.pause", { role: "dialog", "aria-label": "Paused", style: { "--tint": tint } },
    h("div.toycard",
      h("h2", "Paused"),
      h("p", summary),
      toyButton("▶︎ Resume", () => { close(); onResume?.(); }, { kind: "main", tint }),
      onRestart && toyButton("↺ Restart", async () => {
        if (restartLosesRun && !(await confirmDestructive("Restart?", "Restart", "This game's progress will be lost."))) return;
        close();
        onRestart();
      }),
      onLevels && toyButton("🗺 Levels", () => { close(); onLevels(); }),
      onSkip && toyButton("⏭ Skip Level", () => { close(); onSkip(); }),
      soundButton(),
      hasColorMarks && colorblindButton(),
      toyButton("? How to Play", () => showRules(rules)),
      toyButton("⌂ Quit to Library", () => { close(); location.hash = "#/"; })));
  addEventListener("hashchange", close);
  container.append(el);
  return el;
}

/**
 * The toolbar button that pauses a turn-based game, which has no clock. Takes
 * pauseMenu's options, with summary as a function, and canPause().
 */
export function pauseAction({ canPause = () => true, summary, ...options }) {
  return { label: "❚❚", onClick: () => { if (canPause() && !isMenuOpen()) pauseMenu(document.body, { ...options, summary: summary() }); } };
}

/** Whether a menu opened by pauseAction is up. */
export const isMenuOpen = () => !!document.querySelector("body > .pause");

// MARK: Level path

const ROW = 92;
/** Locked levels shown past the newest one. */
const PREVIEW = 8;

/**
 * The first screen of a level game: a winding path, level 1 at the bottom.
 * saved: {level, summary} or null. extra: one more button, {label} and
 * either the level it plays or onClick.
 */
export function levelPath(root, { gameID, tint, rules, saved, extra, onResume, onPlay }) {
  const p = levels.load(gameID);
  const newest = levels.newest(p), last = newest + PREVIEW;
  const width = Math.min(window.innerWidth, 560), reach = Math.min(width * 0.3, 130);
  const x = (l) => width / 2 + Math.sin(l * 0.85) * reach, y = (l) => (last - l) * ROW + 80;
  const tap = async (level) => {
    sound.play("tap");
    if (level === saved?.level) return onResume();
    if (saved && !(await confirmDestructive(`Leave ${levelName(saved.level)}?`, `Play ${levelName(level)}`, "Your progress on it will be lost."))) return;
    onPlay(level);
  };
  const line = (from, to, color) => {
    let d = "";
    for (let l = from; l <= to; l++) d += `${d ? "L" : "M"}${x(l)} ${y(l)}`;
    return d && `<path d="${d}" fill="none" stroke="${color}" stroke-width="9" stroke-linecap="round" stroke-dasharray="1 17"/>`;
  };
  const height = y(1) + 80;
  const path = h("div.path", { style: { height: height + "px" } },
    h("div", { html: `<svg width="${width}" height="${height}" style="position:absolute;left:0;top:0" aria-hidden="true">${line(newest, last, "rgba(128,128,128,.45)")}${line(1, newest, tint)}</svg>` }));
  for (let l = last; l >= 1; l--) {
    const stars = p.stars[l], open = l <= newest;
    const state = stars == null ? (open ? "not finished" : "locked") : stars ? `${stars} star${stars === 1 ? "" : "s"}` : "skipped";
    path.append(h("button.node" + (open ? "" : ".locked") + (isChallenge(l) ? ".challenge" : "") + (l === newest ? ".newest" : ""), {
      disabled: !open, "aria-label": `${levelName(l)}, ${state}`, style: { left: x(l) + "px", top: y(l) + "px" }, on: { click: () => tap(l) },
    }, h("span.face", isChallenge(l) && h("small", "🔥"), String(l)), stars != null && starRow(stars)));
  }
  const skip = levels.canSkip(p);
  clear(root).append(h("div.levels", { style: { "--tint": tint } },
    h("div.levelbar", h("b", `⭐️ ${levels.totalStars(p)}`),
      extra && h("button.linkbtn", { on: { click: () => (extra.onClick ? (sound.play("tap"), extra.onClick()) : tap(extra.level)) } }, extra.label),
      h("button.linkbtn", { on: { click: () => showRules(rules) } }, "How to Play")),
    path,
    h("div.levelfoot",
      saved ? toyButton([h("div", `▶︎ Resume ${levelName(saved.level)}`), h("small", saved.summary)], onResume, { kind: "main", tint })
        : toyButton(`▶︎ Play ${levelName(newest)}`, () => onPlay(newest), { kind: "main", tint }),
      skip && toyButton(`Skip Level ${newest}`, () => {
        levels.skip(gameID);
        if (saved?.level === newest) { saves.delete(gameID); saved = null; }
        levelPath(root, { gameID, tint, rules, saved, extra, onResume, onPlay });
      }))));
  root.style.setProperty("--topbar", (root.previousElementSibling?.offsetHeight ?? 48) + "px");
  requestAnimationFrame(() => window.scrollTo(0, path.offsetTop + y(newest) - window.innerHeight / 2));
}

export function starRow(stars) {
  return h("span.stars", { "aria-hidden": true }, [1, 2, 3].map((i) => h("i" + (i <= stars ? ".on" : ""), "★")));
}

/** The card at the end of a level. stars is 0 after a loss. */
export function levelResult(container, { tint, level, stars, title, detail, canSkip, onNext, onReplay, onLevels, onSkip }) {
  const row = h("div.bigstars", { role: "img", "aria-label": `${stars} of 3 stars` }, [1, 2, 3].map(() => h("i", "★")));
  const close = () => { removeEventListener("hashchange", close); ov.remove(); };
  const go = (fn) => () => { close(); fn(); };
  const ov = h("div.overlay", h("div.toycard",
    h("small", levelName(level)),
    h("h2", title),
    stars > 0 && row,
    h("p", detail),
    stars > 0 ? [toyButton("↑ Next Level", go(onNext), { kind: "main", tint }), toyButton("↺ Replay", go(onReplay))]
      : [toyButton("↺ Try Again", go(onReplay), { kind: "main", tint }), canSkip && toyButton("⏭ Skip Level", go(onSkip))],
    toyButton("🗺 Levels", go(onLevels))));
  addEventListener("hashchange", close);
  container.append(ov);
  sound.play(stars ? "win" : "lose");
  for (let i = 0; i < stars; i++) {
    setTimeout(() => { if (ov.isConnected) { row.children[i].classList.add("on"); sound.play("star"); } }, 450 + i * 300);
  }
  return ov;
}
