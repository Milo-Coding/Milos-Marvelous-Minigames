// The Library and the router. Games are registered in registry.js only; the
// Library never needs editing.
import { colorblind } from "./core/marks.js";
import { h, clear, confirmDestructive } from "./core/ui.js";
import { saves } from "./core/store.js";
import { sound } from "./core/sound.js";
import { GAMES, dropOutdated } from "./registry.js";

dropOutdated();
const app = document.getElementById("app");
let cleanup = [];

function runCleanup() {
  for (const fn of cleanup.splice(0)) {
    try { fn(); } catch (e) { console.error(e); }
  }
}

function library() {
  document.title = "Milo's Marvelous Minigames";
  let editing = false;
  const grid = h("div.grid");
  const editBtn = h("button.linkbtn", { on: { click: () => { editing = !editing; draw(); } } });
  const clearBtn = h("button.btn.danger", { on: { click: async () => {
    if (await confirmDestructive("Clear all saves?", "Clear All", "Every game in progress will be deleted. Best scores, levels and stars are kept. This can't be undone.")) {
      for (const g of GAMES) saves.delete(g.id);
      draw();
    }
  } } }, "Clear All Saves");
  const soundBtn = h("button.soundbtn", { on: { click: () => { sound.isOn = !sound.isOn; drawSound(); sound.play("tap"); } } });
  const drawSound = () => {
    soundBtn.textContent = sound.isOn ? "🔊" : "🔇";
    soundBtn.setAttribute("aria-label", sound.isOn ? "Sound on" : "Sound off");
  };
  drawSound();
  const eyeBtn = h("button.soundbtn", { on: { click: () => { colorblind.isOn = !colorblind.isOn; drawEye(); sound.play("tap"); } } }, "👁");
  const drawEye = () => {
    eyeBtn.classList.toggle("on", colorblind.isOn);
    eyeBtn.title = `Colorblind mode ${colorblind.isOn ? "on" : "off"}`;
    eyeBtn.setAttribute("aria-label", eyeBtn.title);
  };
  drawEye();
  const draw = () => {
    const withSaves = GAMES.filter((g) => saves.has(g.id));
    if (!withSaves.length) editing = false;
    editBtn.textContent = editing ? "Done" : "Edit";
    editBtn.style.visibility = withSaves.length ? "visible" : "hidden";
    clearBtn.disabled = !withSaves.length;
    grid.classList.toggle("editing", editing);
    clear(grid);
    for (const g of GAMES) {
      const hasSave = saves.has(g.id);
      const card = h("a.gamecard", {
        href: "#/" + g.id,
        "aria-label": [g.title, hasSave && "game in progress", g.progress?.(g.id)].filter(Boolean).join(", "),
        style: { color: "inherit", textDecoration: "none" },
      },
      h("img", { src: `cards/card-${g.id}.jpg`, alt: "", width: "600", height: "450", loading: "lazy" }),
      h("div.info", h("div.name", g.title), h("div.detail", g.progress?.(g.id) ?? g.tagline)),
      hasSave && h("div.badge", "▶︎ Continue"),
      hasSave && h("button.del", {
        "aria-label": `Delete ${g.title} game in progress`,
        on: { click: async (e) => {
          e.preventDefault();
          e.stopPropagation();
          if (await confirmDestructive(`Delete your ${g.title} game in progress?`, "Delete", "This can't be undone.")) {
            saves.delete(g.id);
            draw();
          }
        } },
      }, "✕"));
      // Long-press (or right-click) offers to delete a save, as on iOS.
      if (hasSave) {
        let timer;
        const ask = async () => {
          if (await confirmDestructive(`Delete your ${g.title} game in progress?`, "Delete", "This can't be undone.")) {
            saves.delete(g.id);
            draw();
          }
        };
        card.addEventListener("contextmenu", (e) => { e.preventDefault(); ask(); });
        card.addEventListener("touchstart", () => { timer = setTimeout(() => { timer = "fired"; ask(); }, 600); }, { passive: true });
        const cancel = () => { if (timer !== "fired") clearTimeout(timer); };
        card.addEventListener("touchend", (e) => { if (timer === "fired") e.preventDefault(); cancel(); timer = null; });
        card.addEventListener("touchmove", cancel, { passive: true });
      }
      grid.append(card);
    }
  };
  draw();
  clear(app).append(h("div.screen.library",
    h("div", { style: { display: "flex", alignItems: "flex-end" } },
      h("h1.lib-title", { style: { flex: 1 } }, h("small", "Milo's Marvelous "), h("span", "Minigames")),
      h("div", { style: { padding: "0 16px 12px", display: "flex", alignItems: "center", gap: "4px" } }, editBtn, eyeBtn, soundBtn)),
    grid,
    h("div", { style: { textAlign: "center", padding: "8px 16px 24px" } }, clearBtn)));
}

async function openGame(id) {
  const entry = GAMES.find((g) => g.id === id);
  if (!entry) { location.hash = "#/"; return; }
  document.title = entry.title + " · Milo's Marvelous Minigames";
  const right = h("div.side.right");
  const root = h("div.content");
  const titleEl = h("div.title", entry.title);
  clear(app).append(h("div.screen",
    h("div.topbar",
      h("div.side", h("button.linkbtn", { on: { click: () => { location.hash = "#/"; } } }, "‹ Games")),
      titleEl,
      right),
    root));
  const ctx = {
    root,
    title: entry.title,
    setTitle(t) { titleEl.textContent = t; },
    /** Toolbar buttons on the right: [{label, onClick, disabled}] */
    setActions(actions) {
      clear(right);
      for (const a of actions) {
        right.append(h("button.linkbtn", { disabled: !!a.disabled, "aria-label": a.label === "❚❚" ? "Pause" : null, on: { click: a.onClick } }, a.label));
      }
    },
    setFull(full) { root.classList.toggle("full", full); },
    onCleanup(fn) { cleanup.push(fn); },
    /** Called when the page is hidden (switching apps or tabs). */
    onHide(fn) {
      const handler = () => { if (document.visibilityState === "hidden") fn(); };
      document.addEventListener("visibilitychange", handler);
      window.addEventListener("pagehide", fn);
      cleanup.push(() => {
        document.removeEventListener("visibilitychange", handler);
        window.removeEventListener("pagehide", fn);
      });
    },
    back() { location.hash = "#/"; },
  };
  try {
    const mod = await entry.load();
    mod.default.mount(ctx);
  } catch (e) {
    console.error(e);
    root.append(h("p", "This game couldn't load. " + e.message));
  }
}

function route() {
  runCleanup();
  window.scrollTo(0, 0);
  const id = location.hash.replace(/^#\/?/, "");
  if (id) openGame(id);
  else library();
}

window.addEventListener("hashchange", route);
route();
