// Small DOM helpers, dialogs and canvases that Minigames share.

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
