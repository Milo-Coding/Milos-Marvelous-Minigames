// Small DOM helpers and the screens Minigames share: setup forms, dialogs,
// end cards and canvases.
import { prefs, DIFFICULTIES, cap, bests } from "./store.js";

/** Whether the player asked their device for less motion: cut shakes and particles. */
export const reducedMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

/** h("div.cls#id", {attrs, on:{click}}, ...children) */
export function h(tag, attrs, ...children) {
  const [name, ...rest] = tag.split(/(?=[.#])/);
  const el = document.createElement(name || "div");
  for (const r of rest) {
    if (r[0] === ".") el.classList.add(r.slice(1));
    else el.id = r.slice(1);
  }
  if (attrs && (typeof attrs !== "object" || attrs instanceof Node || Array.isArray(attrs))) {
    children.unshift(attrs);
    attrs = null;
  }
  if (attrs) {
    for (const [k, v] of Object.entries(attrs)) {
      if (v == null || v === false) continue;
      if (k === "on") for (const [ev, fn] of Object.entries(v)) el.addEventListener(ev, fn);
      else if (k === "style" && typeof v === "object") {
        // CSS variables can't be set as properties.
        for (const [p, x] of Object.entries(v)) if (p.startsWith("--")) el.style.setProperty(p, x); else el.style[p] = x;
      }
      else if (k === "class") el.className += " " + v;
      else if (k === "text") el.textContent = v;
      else if (k === "html") el.innerHTML = v;
      else if (k in el && typeof v !== "string") el[k] = v;
      else el.setAttribute(k, v === true ? "" : v);
    }
  }
  append(el, children);
  return el;
}

function append(el, children) {
  for (const c of children.flat(Infinity)) {
    if (c == null || c === false) continue;
    el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
}

export function clear(el) {
  while (el.firstChild) el.firstChild.remove();
  return el;
}

/** A grouped form section, like a SwiftUI Form Section. */
export function section(header, rows, footer) {
  return h("div.section",
    header && h("div.header", header),
    h("div.body", rows),
    footer && h("div.footer", footer));
}

/** A segmented picker. options: [{value, label}] */
export function segmented(options, value, onChange) {
  const el = h("div.segmented");
  const draw = (v) => {
    clear(el);
    for (const o of options) {
      el.append(h("button" + (o.value === v ? ".on" : ""), {
        type: "button",
        on: { click: () => { draw(o.value); onChange(o.value); } },
      }, o.label));
    }
  };
  draw(value);
  return el;
}

export function toggle(checked, onChange) {
  const input = h("input", { type: "checkbox" });
  input.checked = checked;
  input.addEventListener("change", () => onChange(input.checked));
  return h("label.toggle", input, h("span"));
}

/** A modal dialog with buttons; resolves to the chosen button's value or null.
 *  Leaving the page (the back button) closes it, as null. */
export function dialog(title, message, buttons, { cancel = true } = {}) {
  return new Promise((resolve) => {
    const leave = () => done(null);
    const done = (v) => { removeEventListener("hashchange", leave); ov.remove(); resolve(v); };
    const ov = h("div.overlay", { on: { click: (e) => { if (cancel && e.target === ov) done(null); } } },
      h("div.card.dialog",
        h("h3", title),
        message && h("p", message),
        h("div.actions",
          buttons.map((b) => h("button.btn" + (b.role === "destructive" ? ".danger" : b.prominent ? ".prominent" : ""),
            { on: { click: () => done(b.value ?? b.label) } }, b.label)),
          cancel && h("button.btn", { on: { click: () => done(null) } }, "Cancel"))));
    document.body.append(ov);
    addEventListener("hashchange", leave);
  });
}

/** "Abandon …?" with one destructive button. Resolves true when confirmed. */
export async function confirmDestructive(title, button, message) {
  return (await dialog(title, message, [{ label: button, role: "destructive", value: true }])) === true;
}

/** An overlay card placed over the game area. Returns the element; remove() to close. */
export function overlayCard(container, ...children) {
  const ov = h("div.overlay", h("div.card", children));
  ov.style.position = "absolute";
  container.append(ov);
  return ov;
}

let toastTimer;
export function toast(text) {
  document.querySelector(".toast")?.remove();
  const el = h("div.toast", text);
  document.body.append(el);
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.remove(), 1600);
}

/**
 * The setup screen the puzzle Minigames share: resume a saved game, or pick
 * Easy/Medium/Hard and start. The difficulty is remembered per game.
 */
export function puzzleSetup(root, { gameID, rules, savedSummary, onResume, onStart, startNeedsConfirmation = false,
  options = DIFFICULTIES.map((d) => ({ value: d, label: cap(d) })), showBest = false, extra }) {
  let difficulty = prefs.get(gameID + ".difficulty", options[0].value);
  if (!options.some((o) => o.value === difficulty)) difficulty = options[0].value;
  const bestLine = h("div.footer");
  const drawBest = () => {
    if (showBest) bestLine.textContent = `Best on ${cap(difficulty)}: ${bests.best(gameID, difficulty)}`;
  };
  drawBest();
  const start = async () => {
    if (startNeedsConfirmation && savedSummary &&
      !(await confirmDestructive("Abandon saved game?", "Start New Game"))) return;
    onStart(difficulty);
  };
  clear(root).append(h("div.form",
    savedSummary && section(null, h("button.row.button", { on: { click: onResume } },
      h("div", h("div", { style: { fontWeight: 600 } }, "▶︎ Resume"), h("div.sub", savedSummary)))),
    h("div.section", h("div.header", "Difficulty"),
      h("div.body", h("div.row", segmented(options, difficulty, (v) => {
        difficulty = v; prefs.set(gameID + ".difficulty", v); drawBest();
      }))),
      showBest && bestLine),
    extra,
    section(null, h("button.row.button.center", { on: { click: start } }, savedSummary ? "Start New Game" : "Start"), rules)));
}

/** End-of-game card for scored Minigames. */
export function scoreCard(container, { title = "Game Over", score, best, isNewBest, detail = "", tint = "var(--accent)", onAgain, onBack }) {
  const ov = overlayCard(container,
    h("h2", title),
    isNewBest && h("div", { style: { color: "#d4a400", background: "rgba(255,204,0,.18)", fontWeight: 700, padding: "4px 12px", borderRadius: "99px" } }, "★ New Best!"),
    h("div.mono", { style: { fontSize: "48px", fontWeight: 900, lineHeight: 1.1 } }, String(score)),
    h("p", `Best ${best}${detail ? " · " + detail : ""}`),
    h("button.btn.prominent", { style: { background: tint }, on: { click: onAgain } }, "Play Again"),
    h("button.btn", { on: { click: onBack ?? (() => { location.hash = "#/"; }) } }, "Back to Library"));
  ov.classList.add("clear");
  return ov;
}

/** "Best — Easy 120 · Medium 80 · Hard 40" */
export function bestScoresLine(gameID) {
  return "Best — " + DIFFICULTIES.map((d) => `${cap(d)} ${bests.best(gameID, d)}`).join(" · ");
}

/**
 * A crisp canvas that fills `width`×`height` CSS pixels. Returns
 * {canvas, ctx, resize(w,h)}; ctx is pre-scaled to CSS pixels.
 */
export function makeCanvas(width, height) {
  const canvas = h("canvas.game");
  const ctx = canvas.getContext("2d");
  const api = {
    canvas, ctx, width, height,
    resize(w, hh) {
      const dpr = Math.min(3, window.devicePixelRatio || 1);
      api.width = w; api.height = hh;
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(hh * dpr);
      canvas.style.width = w + "px";
      canvas.style.height = hh + "px";
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    },
  };
  api.resize(width, height);
  return api;
}

/** Pointer position in CSS pixels relative to an element. */
export function localPoint(el, e) {
  const r = el.getBoundingClientRect();
  return { x: e.clientX - r.left, y: e.clientY - r.top };
}

/** Width available to a game board inside the screen. */
export function availableWidth(max = 528) {
  return Math.min(max, Math.min(window.innerWidth, 560) - 32);
}

/** Height available below the top bar. */
export function availableHeight() {
  return window.innerHeight - 56;
}

/** A requestAnimationFrame loop; returns stop(). dt is in seconds, capped. */
export function loop(fn) {
  let last = performance.now();
  let id = 0;
  let running = true;
  const tick = (now) => {
    if (!running) return;
    const dt = Math.min(0.1, Math.max(0, (now - last) / 1000));
    last = now;
    fn(dt, now / 1000);
    id = requestAnimationFrame(tick);
  };
  id = requestAnimationFrame(tick);
  return () => { running = false; cancelAnimationFrame(id); };
}

export function roundRect(ctx, x, y, w, hh, r) {
  r = Math.max(0, Math.min(r, w / 2, hh / 2));
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + hh, r);
  ctx.arcTo(x + w, y + hh, x, y + hh, r);
  ctx.arcTo(x, y + hh, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

export function isDark() {
  return window.matchMedia?.("(prefers-color-scheme: dark)").matches;
}

export function cssVar(name) {
  return getComputedStyle(document.documentElement).getPropertyValue(name).trim();
}

/** Short vibration where supported (Android); silently ignored elsewhere. */
export function haptic(ms = 10) {
  try { navigator.vibrate?.(ms); } catch {}
}
