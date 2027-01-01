// Rolling Fort view: the fort rolls and fires on its own; buy Floors, tap a
// Floor to arm, upgrade or sell it, and spend Energy on a Blast or a Repair.
// Scrap from every run buys permanent upgrades in the Workshop.
import { h, roundRect, haptic } from "../core/ui.js";
import { plural, prefs } from "../core/store.js";
import { sound } from "../core/sound.js";
import { upgrades } from "../core/upgrades.js";
import { workshop } from "../core/workshop.js";
import { fullCanvas, runGame, runHeader } from "../core/rungame.js";
import { FX, lighten, rgb } from "./fx.js";
import { WHITE, ball, darker, fill, fillLinear, fillRadial, lifeBar, lighter, mix, oval, person, poly, sheenBox, star, stroke } from "./sprites.js";
import * as R from "./rollingFortEngine.js";

const ID = "rollingFort", TINT = "#d95926", BLUE = "#0a84ff";
const RULES = `Your fort rolls on by itself through endless zombies. The hero on top and the weapons on the floors fire on their own.

• Zombies pay coins. Buy a floor, then tap it to arm it with one of three weapons, upgrade it or sell it. Coins also upgrade the hero and your energy.
• At level 5 a weapon turns to gold and fires faster, and again at level 10.
• Energy builds up over time. Spend it on a Blast that hits every zombie in sight, or a Repair for the hero and every floor.
• When a floor runs out of health it's gone, and everything above drops down.

Walkers stop the fort and bite the bottom floor. Flyers go straight for the hero. Spitters hang back and spit at any floor. A Brute comes every 250 meters, tall enough to hit the bottom two floors at once.

The run ends when the hero's health runs out. Your score is meters rolled, and every run earns Scrap. Spend it in the Workshop on upgrades that last for good. You can get all of it back at any time.`;
const SPEEDS = [1, 2, 4];
const ICON = { rifle: "🎯", flamer: "🔥", cannon: "💣", rocket: "🚀", coil: "⚡" };
const FACE = { rifle: "#4d85bf", flamer: "#e06b2e", cannon: "#6b737a", rocket: "#9e5cbf", coil: "#1a999e" };
const WALL = { null: rgb(0.5, 0.36, 0.24), rifle: rgb(0.55, 0.42, 0.3), flamer: rgb(0.6, 0.38, 0.28), cannon: rgb(0.5, 0.47, 0.43), rocket: rgb(0.48, 0.42, 0.5), coil: rgb(0.36, 0.47, 0.47) };
const METAL = { rifle: [0.3, 0.3, 0.3], flamer: [0.7, 0.3, 0.15], cannon: [0.22, 0.22, 0.22], rocket: [0.35, 0.4, 0.3], coil: [0.25, 0.42, 0.45] };
/** What a stretch of road runs through, in order. */
const LANDS = [
  { skyTop: [0.96, 0.6, 0.4], skyLow: [0.98, 0.8, 0.56], far: [0.6, 0.42, 0.5], near: [0.36, 0.27, 0.36], road: [0.4, 0.33, 0.3], prop: "ruin" },
  { skyTop: [0.4, 0.7, 0.9], skyLow: [0.84, 0.93, 0.86], far: [0.48, 0.67, 0.58], near: [0.2, 0.42, 0.3], road: [0.45, 0.37, 0.26], prop: "pine" },
  { skyTop: [0.07, 0.09, 0.22], skyLow: [0.28, 0.28, 0.48], far: [0.19, 0.2, 0.36], near: [0.12, 0.13, 0.22], road: [0.22, 0.22, 0.28], prop: "grave", isNight: true },
  { skyTop: [0.5, 0.66, 0.88], skyLow: [0.93, 0.93, 0.97], far: [0.76, 0.84, 0.93], near: [0.42, 0.48, 0.6], road: [0.8, 0.84, 0.9], prop: "house" },
];
const landAt = (m) => LANDS[Math.floor(Math.max(0, m) / R.LAND_LENGTH) % LANDS.length];
/** The colors at m meters, blending into the next land's over its last stretch. */
function blendedLand(m) {
  const now = landAt(m), next = landAt(m + R.LAND_LENGTH), t = Math.max(0, ((m % R.LAND_LENGTH) - (R.LAND_LENGTH - 40)) / 40);
  if (!t) return now;
  const c = { isNight: (t > 0.5 ? next : now).isNight };
  for (const k of ["skyTop", "skyLow", "far", "near", "road"]) c[k] = mix(now[k], next[k], t);
  return c;
}

const RED = [1, 0.23, 0.19], GREEN = [0.2, 0.78, 0.35];
const HERO = { body: [0.2, 0.45, 0.3], head: ["helmet", [0.3, 0.4, 0.25]] };
const ZOMBIE = {
  walker: { body: [0.42, 0.48, 0.38], skin: [0.6, 0.75, 0.5], eyes: RED },
  runner: { body: [0.5, 0.5, 0.62], skin: [0.62, 0.78, 0.55], bulk: 0.8, eyes: RED },
  spitter: { body: [0.48, 0.62, 0.2], skin: [0.72, 0.85, 0.35], head: ["hood", [0.34, 0.45, 0.14]], eyes: RED },
  brute: { body: [0.45, 0.25, 0.25], skin: [0.55, 0.7, 0.45], legs: [0.25, 0.2, 0.2], bulk: 1.3, eyes: RED },
};

/** Sky, hills and things by the roadside, scrolling at different speeds. The
 *  sides are in field units, and g is moved to the field's corner. */
function drawLand(g, m, time, unit, left, top, right, bottom) {
  const P = (v) => v * unit, ground = R.GROUND, land = blendedLand(m);
  const box = (x, y, w, hh) => { g.beginPath(); g.rect(P(x), P(y), P(w), P(hh)); };
  box(left, top, right - left, ground - top); fillLinear(g, 0, P(top), 0, P(ground - 10), [[land.skyTop], [land.skyLow]]);
  if (land.isNight) for (let k = 0; k < 46; k++) {
    oval(g, P(left + (((k * 7919) % 1000) / 1000) * (right - left)), P(top + (((k * 104729) % 1000) / 1000) * (ground - 30 - top)), P(0.25), P(0.25));
    fill(g, WHITE, 0.4 + 0.3 * Math.sin(time * 2 + k));
  }
  const sun = land.isNight ? [0.93, 0.95, 1] : [1, 0.94, 0.72];
  oval(g, P(76), P(26), P(18), P(18)); fillRadial(g, P(76), P(26), P(18), [[sun, 0.5], [sun, 0]]);
  g.beginPath();
  if (land.isNight) { g.arc(P(76), P(26), P(7), 0.35, 4.6); g.quadraticCurveTo(P(74), P(29), P(76 + 7 * Math.cos(0.35)), P(26 + 7 * Math.sin(0.35))); } else g.arc(P(76), P(26), P(7), 0, 7);
  fill(g, sun);
  const span = right - left + 50;
  for (let k = 0; k < 4; k++) {
    const x = right + 25 - ((m * 0.06 + time * 0.6 + (k * span) / 4) % span), y = 12 + ((k * 37) % 30);
    for (const [dx, dy, r] of [[-6, 1, 4], [0, -1, 5.5], [6, 1, 4]]) { oval(g, P(x + dx), P(y + dy), P(r * 1.4), P(r * 0.6)); fill(g, WHITE, land.isNight ? 0.07 : 0.35); }
  }
  // A little shade up top, so the numbers there stay readable.
  box(left, top, right - left, 42); fillLinear(g, 0, P(top), 0, P(top + 42), [[[0, 0, 0], 0.45], [[0, 0, 0], 0]]);
  for (const [speed, height, color] of [[0.1, 36, mix(land.far, land.skyLow, 0.45)], [0.2, 24, land.far]]) {
    g.beginPath(); g.moveTo(P(left), P(ground));
    for (let x = left; x <= right + 2; x += 2) { const wx = x + m * speed + height * 9; g.lineTo(P(x), P(ground - height - 9 * Math.sin(wx * 0.07) - 5 * Math.sin(wx * 0.17))); }
    g.lineTo(P(right + 2), P(ground)); fill(g, color);
  }
  const gap = 26, scrolled = m * 0.45;
  for (let i = Math.floor((scrolled + left) / gap) - 1; i <= Math.ceil((scrolled + right) / gap); i++) {
    // Each belongs to the land it first came into view in, so none changes on screen.
    drawProp(g, P, landAt((i * gap - 100) / 0.45 + 30), i * gap - scrolled, Math.abs(i));
  }
  box(left, ground, right - left, bottom - ground); fillLinear(g, 0, P(ground), 0, P(bottom), [[land.road], [darker(land.road, 0.35)]]);
  box(left, ground, right - left, 1.1); fill(g, lighter(land.road, 0.25));
  for (let k = Math.floor((m + left) / 10) - 1; k <= (m + right) / 10 + 1; k++) {
    const x = k * 10 - m, r = (Math.abs(k) * 7919) % 7;
    roundRect(g, P(x), P(ground + 5.2), P(5), P(0.9), P(0.4)); fill(g, WHITE, 0.3);
    oval(g, P(x + r + 0.8), P(ground + 2.4 + r * 0.25), P(0.8), P(0.4)); fill(g, darker(land.road, 0.3));
  }
}

function drawProp(g, P, land, x, seed) {
  const ground = R.GROUND, k = ((seed * 7919) % 97) / 97, c = land.near;
  const shape = (color, ...pts) => { poly(g, ...pts.map(([a, b]) => [P(x + a), P(ground - b)])); fill(g, color); };
  const isHouse = land.prop === "house" && seed % 3 === 0;
  if (land.prop === "ruin") {
    const hh = 26 + k * 20, w = 13 + k * 6;
    shape(c, [0, 0], [0, hh], [w * 0.4, hh + 3], [w * 0.6, hh - 2], [w, hh - 3], [w, 0]);
    shape(darker(c, 0.2), [w * 0.8, 0], [w * 0.8, hh - 2.5], [w, hh - 3], [w, 0]);
    for (let y = 5, i = 0; y < hh - 6; y += 6.5, i++) [2.2, w * 0.5].forEach((wx, j) => {
      // Somebody's still home, here and there.
      g.beginPath(); g.rect(P(x + wx), P(ground - y - 3.4), P(3), P(3.4)); fill(g, (seed + i * 3 + j * 5) % 7 === 0 ? [1, 0.8, 0.4] : darker(c, 0.4));
    });
  } else if (isHouse) {
    shape([0.45, 0.33, 0.27], [-8, 0], [-8, 13], [8, 13], [8, 0]);
    shape(WHITE, [-10.5, 12], [0, 23], [10.5, 12]);
    shape([1, 0.8, 0.4], [-5, 4], [-5, 9], [-1, 9], [-1, 4]);
    shape([0.28, 0.2, 0.18], [2, 0], [2, 8], [6, 8], [6, 0]);
  } else if (land.prop !== "grave") {
    const hh = 22 + k * 14;
    shape([0.35, 0.25, 0.18], [-1, 0], [-1, 6], [1, 6], [1, 0]);
    for (let i = 0; i < 3; i++) {
      const base = 4 + i * hh * 0.24, half = 7.5 - i * 1.7;
      shape(lighter(c, 0.06 * i), [-half, base], [0, base + hh * 0.42], [half, base]);
      if (land.prop === "house") shape(WHITE, [-half * 0.55, base + hh * 0.19], [0, base + hh * 0.42], [half * 0.55, base + hh * 0.19], [0, base + hh * 0.24]);
    }
  } else if (seed % 2 === 0) {
    // A bare tree.
    g.beginPath(); g.moveTo(P(x), P(ground)); g.lineTo(P(x + 1), P(ground - 20 - k * 8));
    for (const [y, dx, dy] of [[9, -7, 8], [13, 7, 9], [17, -5, 7]]) { g.moveTo(P(x + 0.6), P(ground - y)); g.lineTo(P(x + dx), P(ground - y - dy)); }
    stroke(g, c, P(1.6), 1, "round");
  } else for (const [dx, hh] of [[-5, 8], [3, 6]]) {
    roundRect(g, P(x + dx), P(ground - hh), P(5), P(hh + 2), P(2.4)); fill(g, lighter(c, 0.2));
    g.beginPath(); g.rect(P(x + dx + 2.1), P(ground - hh + 1.6), P(0.8), P(3)); g.rect(P(x + dx + 1.3), P(ground - hh + 2.3), P(2.4), P(0.8)); fill(g, c);
  }
}

export default {
  mount(ctx) {
    let view = null, header = null, els = {}, unit = 3, ox = 0, oy = 0, selected = null, time = 0, panelTop = 0, sinceHud = 0;
    const fx = new FX();
    const speed = () => prefs.get(ID + ".speed", 1);
    const game = runGame(ctx, {
      id: ID, tint: TINT, rules: RULES, E: R, isDarkScene: true, isCompact: true, unit: "meter", startButton: "🔨 Workshop",
      draw: playing, newRun: () => R.create(upgrades.load(ID).levels), canLoad: (e) => e.rulesVersion === R.RULES_VERSION,
      options: (redraw) => workshop(ID, R.UPGRADES, { title: "Workshop", currency: "Scrap", icon: "⚙️", tint: TINT }, redraw),
      scene: () => { const back = fullCanvas(); back.fit(); place(back.width, back.height, 0); paintLand(back, 0, 0); return back.canvas; },
      summary: (e) => `${plural(e.score, "meter")} · ${plural(R.floorCount(e), "floor")}`,
      result: (e) => ({ title: "Hero Down", detail: `${plural(e.kills, "zombie")} · +${R.scrap(e)} Scrap` }),
      onRunEnd: (e) => upgrades.earn(ID, R.scrap(e)), onTick: tick, onFrame: draw,
    });

    function show(ev) {
      if (ev.kind === "killed") {
        fx.popup(`+${ev.coins}`, ev.x, ev.y - R.KIND[ev.zombie].radius * 2, true);
        if (ev.zombie === "brute") sound.play("star");
      } else if (ev.kind === "boom") {
        fx.burst(ev.x, ev.y, "#ff9f0a", { count: 12, speed: [ev.radius * 2, ev.radius * 5], size: [0.6, 1.2], life: [0.25, 0.5], look: "spark", drag: 4 });
        fx.burst(ev.x, ev.y, "#ddd", { count: 6, speed: [ev.radius, ev.radius * 2], size: [ev.radius * 0.2, ev.radius * 0.35], life: [0.4, 0.7], look: "smoke", drag: 4, upward: 6 });
        fx.ring(ev.x, ev.y, ev.radius, "#ff9f0a", 0.35);
        haptic(8);
      } else if (ev.kind === "floorLost") {
        fx.burst(R.FORT_RIGHT - 8, R.floorMidY(ev.index), rgb(0.55, 0.38, 0.22), { count: 16, speed: [10, 30], size: [0.8, 1.5], life: [0.5, 0.9], look: "chunk", gravity: 80, drag: 1, upward: 10 });
        fx.shake(5, 0.35);
        fx.popup("Floor lost!", R.FORT_RIGHT + 8, R.floorMidY(ev.index), false);
        haptic([40, 30, 40]);
        sound.play("bump");
      } else if (ev.kind === "bruteComing") {
        fx.popup("A Brute!", R.W - 20, R.GROUND - 30, false, 1.4);
        fx.shake(3, 0.3);
        sound.play("whoosh");
      } else if (ev.kind === "blast") {
        fx.shake(6, 0.4);
        for (const z of game.engine.zombies) fx.ring(z.x, z.y, 6, "#ffd60a", 0.4);
        fx.ring(R.W / 2, R.GROUND - 30, 60, "#ffd60a", 0.5);
        haptic(30);
        sound.play("bump");
      } else if (ev.kind === "repaired") {
        fx.popup("Repaired", R.FORT_RIGHT - 4, R.GROUND - 30, true);
        sound.play("pop3");
      } else if (ev.kind === "splat") {
        fx.burst(ev.x, ev.y, rgb(0.6, 0.85, 0.25), { count: 8, speed: [8, 20], size: [0.5, 1], life: [0.3, 0.5], gravity: 40 });
      }
    }

    /** Runs one of the shop's rules, with a sound if it cost coins. */
    function act(fn) {
      const e = game.engine;
      if (game.paused || game.isOver()) return;
      const coins = e.coins;
      for (const ev of fn(e) || []) show(ev);
      if (e.coins !== coins) sound.play("buy");
      checkSelected();
      game.commit();
      hud();
    }
    const checkSelected = () => { if (selected != null && !game.engine.floors.some((f) => f.id === selected)) selected = null; };

    function tick(dt) {
      const e = game.engine;
      if (e.offer) return;
      for (const ev of R.tick(e, Math.min(dt, 0.1) * speed())) show(ev);
      checkSelected();
      time += dt;
      fx.update(Math.min(dt, 0.1));
      sinceHud += dt;
      if (sinceHud > 0.1 || R.isFinished(e)) { sinceHud = 0; hud(); }
      if (R.isFinished(e)) { selected = null; hud(); game.commit(); }
    }

    // MARK: Numbers and controls

    function hud() {
      const e = game.engine;
      header.set(e.score, game.shownBest(), [Math.max(0, Math.ceil(e.heroHP)), e.coins.toLocaleString()]);
      const busy = game.isOver() || !!e.offer;
      const set = (b, label, price, ok) => { b.firstChild.textContent = label; b.lastChild.replaceChildren(...(price == null ? ["Max"] : [h("i.coin"), String(price)])); b.disabled = busy || !ok; };
      set(els.floor, "＋ Floor", R.nextFloorPrice(e), R.canBuyFloor(e));
      set(els.hero, `Hero ${e.heroLevel}`, R.heroUpgradePrice(e), R.canUpgradeHero(e));
      set(els.power, `Energy ${e.energyLevel + 1}`, R.energyUpgradePrice(e), R.canUpgradeEnergy(e));
      els.energyFill.style.width = (e.energy / R.MAX_ENERGY) * 100 + "%";
      els.energyText.textContent = `⚡ ${Math.floor(e.energy)}`;
      els.blast.disabled = busy || !R.canBlast(e);
      els.repair.disabled = busy || !R.canRepair(e);
      const f = e.floors.find((x) => x.id === selected);
      els.card.style.display = f ? "" : "none";
      if (f) {
        els.cardIcon.textContent = ICON[f.weapon] ?? "＋";
        els.cardIcon.style.background = FACE[f.weapon] ?? "#73523a";
        els.cardTitle.textContent = f.weapon ? `${R.WEAPON[f.weapon].name} Floor` : "Empty Floor";
        els.cardHP.textContent = `Level ${f.level} · Health ${Math.ceil(f.hp)}/${Math.floor(R.maxHP(e, f))}`;
        const weapon = R.weaponPrice(e, f.id), up = R.upgradePrice(e, f.id), value = R.sellValue(e, f.id);
        els.cardWeapon.style.display = weapon == null ? "none" : "";
        set(els.cardWeapon, "Weapon", weapon, R.canBuyWeapon(e, f.id));
        set(els.cardUp, "Upgrade", up, R.canUpgrade(e, f.id));
        els.cardSell.style.display = value == null ? "none" : "";
        set(els.cardSell, "Sell", `+${value}`, true);
      }
      if (e.offer && !els.offer) { els.offer = offerCard(e.offer); els.screen.append(els.offer); }
    }

    const key = (label, face, onClick, price = "") => h("button.chunky", { style: { "--face": face }, on: { click: onClick } }, h("span", label), h("small.mono", price));

    function offerCard(offer) {
      return h("div.overlay", h("div.toycard", h("h2", "Choose a Weapon"), h("div.weaponpick", offer.map((w) =>
        h("button.chunky", { style: { "--face": FACE[w] }, on: { click: () => {
          els.offer.remove(); els.offer = null; selected = null;
          act((e) => R.choose(e, w));
          sound.play("star");
        } } }, h("span", ICON[w]), h("b", R.WEAPON[w].name), h("small", R.WEAPON[w].blurb))))));
    }

    function playing() {
      fx.reset();
      selected = null;
      view = fullCanvas();
      header = runHeader(["Hero", "Coins"]);
      els = { cardIcon: h("span.badge"), cardTitle: h("b"), cardHP: h("small.mono", { style: { display: "block" } }), energyFill: h("i"), energyText: h("span.mono") };
      const buy = (fn) => () => act((e) => { fn(e); });
      els.floor = key("", TINT, buy((e) => { const n = R.floorCount(e); R.buyFloor(e); if (R.floorCount(e) > n) selected = e.floors[n].id; }));
      els.hero = key("", TINT, buy(R.upgradeHero));
      els.power = key("", TINT, buy(R.upgradeEnergy));
      els.blast = key("💥 Blast", BLUE, () => act(R.blast), `⚡ ${R.BLAST_COST}`);
      els.repair = key("🔧 Repair", BLUE, () => act(R.repair), `⚡ ${R.REPAIR_COST}`);
      const pace = h("button.chunky", { style: { flex: "none", width: "84px" }, on: { click: () => {
        prefs.set(ID + ".speed", SPEEDS[(SPEEDS.indexOf(speed()) + 1) % SPEEDS.length]); sound.play("tap"); showPace();
      } } });
      const showPace = () => { pace.textContent = `▶▶ ${speed()}×`; pace.style.setProperty("--face", speed() > 1 ? "#ff9500" : "#735c4d"); pace.setAttribute("aria-label", `Speed ${speed()} times`); };
      showPace();
      els.cardWeapon = key("", BLUE, buy((e) => R.buyWeapon(e, selected)));
      els.cardUp = key("", TINT, buy((e) => R.upgrade(e, selected)));
      els.cardSell = key("", "#8e8e93", buy((e) => R.sell(e, selected)));
      els.card = h("div.fortcard", h("div.line", els.cardIcon, h("div", { style: { flex: 1 } }, els.cardTitle, els.cardHP),
        h("button.linkbtn", { "aria-label": "Close", style: { color: "#fff", padding: "8px 12px" }, on: { click: () => { selected = null; hud(); } } }, "✕")),
      h("div.keys", els.cardWeapon, els.cardUp, els.cardSell));
      els.panel = h("div.fortpanel", h("div.keys", els.floor, els.hero, els.power), h("div.energy", els.energyFill, els.energyText), h("div.keys", els.blast, els.repair, pace));
      view.canvas.addEventListener("click", (ev) => {
        const e = game.engine, x = (ev.clientX - ox) / unit, y = (ev.clientY - oy) / unit;
        const f = x > 0 && x < R.FORT_RIGHT + 4 && y > R.heroFeetY(e) && y < R.floorTop(-1) && e.floors.find((_, k) => R.floorTop(k) <= y);
        selected = f && f.id !== selected ? f.id : null;
        hud();
      });
      els.screen = h("div", view.canvas, h("div", { style: { position: "relative", pointerEvents: "none" } }, header.el), els.card, els.panel);
      panelTop = 0;
      hud();
      return els.screen;
    }

    // MARK: Drawing

    const P = (v) => v * unit;
    /** Fits the field above the panel, against the right edge: zombies walk in from there. */
    function place(width, bottom, top) {
      unit = Math.min(width / R.W, Math.max(200, bottom - top) / (R.H - 12));
      ox = width - R.W * unit;
      oy = bottom - R.H * unit;
    }
    function paintLand(v, meters, t) {
      const g = v.ctx;
      g.save(); g.translate(ox, oy);
      drawLand(g, meters, t, unit, -ox / unit - 4, -oy / unit - 4, (v.width - ox) / unit + 4, R.H + 4);
      g.restore();
    }
    function draw() {
      const before = view.width + view.height, g = view.ctx, e = game.engine;
      view.fit();
      if (!panelTop || before !== view.width + view.height) {
        panelTop = els.panel.getBoundingClientRect().top;
        place(view.width, panelTop + 4, view.top + 10);
      }
      const [sx, sy] = fx.offset(unit), x = ox, y = oy;
      ox += sx; oy += sy; paintLand(view, e.meters, time); ox = x; oy = y;
      g.save(); g.translate(ox + sx, oy + sy);
      // Hit flashes, and a puff where a zombie falls.
      fx.track("zombies", e.zombies, { onGone: (z) => fx.puff(z.x, z.y, R.KIND[z.kind].radius * 0.6, rgb(0.55, 0.7, 0.45)) });
      fx.track("hero", [{ id: 0, x: R.HERO_X, y: 0, hp: e.heroHP }]);
      const flash = (z) => fx.flash("zombies", z.id);

      for (const z of e.zombies) if (!R.KIND[z.kind].flies) {
        const { height: hgt, radius: r } = R.KIND[z.kind];
        person(g, ZOMBIE[z.kind] ?? ZOMBIE.walker, P(z.x), P(R.GROUND), P(hgt), { facing: -1, step: time * (z.kind === "runner" ? 14 : 8) + z.id,
          moving: !z.biting, attack: z.biting ? Math.max(0, 1 - z.biteCooldown * 2) : 0, flash: flash(z) });
        if (z.hp < z.maxHP) lifeBar(g, P(z.x - r), P(R.GROUND - hgt - 2.5), P(r * 2), P(0.9), z.hp / z.maxHP, RED);
      }
      drawFort(g, e);
      for (const z of e.zombies) if (R.KIND[z.kind].flies) {
        const r = R.KIND[z.kind].radius, flap = Math.sin(time * 18 + z.id) * 0.6;
        const body = flash(z) > 0 ? lighten(rgb(0.42, 0.32, 0.48), 0.7 * flash(z)) : rgb(0.42, 0.32, 0.48);
        g.fillStyle = lighten(body, -0.25);
        for (const s of [-1, 1]) {
          g.beginPath(); g.moveTo(P(z.x), P(z.y));
          g.quadraticCurveTo(P(z.x + s * r * 1.2), P(z.y - r * (1.4 + flap)), P(z.x + s * r * 2.4), P(z.y - r * (0.4 + flap)));
          g.quadraticCurveTo(P(z.x + s * r * 1.3), P(z.y + r * 0.2), P(z.x), P(z.y)); g.fill();
        }
        g.strokeStyle = "rgba(255,255,255,.35)"; g.lineWidth = 1; g.stroke();
        g.fillStyle = body; g.beginPath(); g.arc(P(z.x), P(z.y), P(r * 0.8), 0, 7); g.fill();
        g.fillStyle = "#f33"; for (const s of [-0.3, 0.3]) { g.beginPath(); g.arc(P(z.x + s * r), P(z.y - r * 0.15), P(r * 0.15), 0, 7); g.fill(); }
        if (z.hp < z.maxHP) lifeBar(g, P(z.x - 3), P(z.y - r - 2.5), P(6), P(0.9), z.hp / z.maxHP, RED);
      }
      for (const s of e.shots) {
        const a = Math.atan2(s.ty - s.y, s.tx - s.x);
        if (s.weapon === "cannon") { g.fillStyle = "#222"; g.beginPath(); g.arc(P(s.x), P(s.y), P(1.3), 0, 7); g.fill(); }
        else if (s.weapon === "rocket") {
          g.save(); g.translate(P(s.x), P(s.y)); g.rotate(a);
          g.fillStyle = "#ff9f0a"; g.beginPath(); g.ellipse(P(-3.5), 0, P(1), P(0.6), 0, 0, 7); g.fill();
          g.fillStyle = "#ddd"; roundRect(g, P(-2.5), P(-0.7), P(3.5), P(1.4), P(0.5)); g.fill(); g.restore();
        } else {
          g.strokeStyle = "#ffd60a"; g.lineWidth = Math.max(1, P(0.5)); g.lineCap = "round";
          g.beginPath(); g.moveTo(P(s.x - Math.cos(a) * 3), P(s.y - Math.sin(a) * 3)); g.lineTo(P(s.x), P(s.y)); g.stroke();
        }
      }
      for (const q of e.spits) { oval(g, P(q.x + 2.2), P(q.y - q.vy * 0.05), P(1.2), P(0.7)); fill(g, [0.6, 0.85, 0.25], 0.5); ball(g, P(q.x), P(q.y), P(1.3), P(1.3), [0.6, 0.85, 0.25], [0.3, 0.42, 0.12]); }
      fx.draw(g, unit);
      g.restore();
    }

    function drawFort(g, e) {
      const left = R.FORT_LEFT, w = R.FORT_RIGHT - R.FORT_LEFT;
      for (let i = e.floors.length - 1; i >= 0; i--) {
        const f = e.floors[i], top = R.floorTop(i), c = WALL[f.weapon];
        const grad = g.createLinearGradient(0, P(top), 0, P(top + R.FLOOR_H));
        grad.addColorStop(0, lighten(c, 0.25)); grad.addColorStop(1, lighten(c, -0.25));
        roundRect(g, P(left + 1), P(top), P(w - 2), P(R.FLOOR_H), P(1.2)); g.fillStyle = grad; g.fill();
        g.strokeStyle = "rgba(0,0,0,.45)"; g.lineWidth = 1; g.stroke();
        g.fillStyle = "rgba(0,0,0,.18)"; for (const k of [1, 2]) g.fillRect(P(left + 1.5), P(top + (k * R.FLOOR_H) / 3), P(w - 3), P(0.35));
        g.fillStyle = rgb(0.15, 0.12, 0.12); roundRect(g, P(left + 4), P(top + 4), P(5), P(4), P(0.6)); g.fill();
        if (i === e.floors.length - 1) { g.fillStyle = lighten(c, -0.15); for (let k = 0; k < 4; k++) g.fillRect(P(left + 1 + (k * (w - 2)) / 3.5), P(top - 2), P(2.6), P(2.2)); }
        if (f.weapon) drawGun(g, f, R.floorMidY(i));
        else {
          // An empty mount, waiting for a Weapon.
          g.strokeStyle = "rgba(255,255,255,.7)"; g.lineWidth = Math.max(1, P(0.4)); g.setLineDash([P(1), P(1)]);
          roundRect(g, P(left + 11), P(top + 3.5), P(6), P(6), P(1)); g.stroke(); g.setLineDash([]);
          g.fillStyle = "#fff"; g.font = `900 ${P(5)}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle"; g.fillText("+", P(left + 14), P(top + 6.6));
        }
        if (f.hp < R.maxHP(e, f) * 0.6) drawCracks(g, top, f.hp < R.maxHP(e, f) * 0.3);
        if (f.hp < R.maxHP(e, f)) lifeBar(g, P(left + 2), P(top + 1.2), P(w - 4), P(1), f.hp / R.maxHP(e, f), GREEN);
        if (selected === f.id) { g.strokeStyle = "#ffd60a"; g.lineWidth = 2.5; roundRect(g, P(left - 0.5), P(top - 1.5), P(w + 1), P(R.FLOOR_H + 3), P(1.5)); g.stroke(); }
      }
      const cartTop = R.floorTop(-1);
      const grad = g.createLinearGradient(0, P(cartTop), 0, P(cartTop + R.CART_H - 3));
      grad.addColorStop(0, lighten(WALL.null, 0.25)); grad.addColorStop(1, lighten(WALL.null, -0.25));
      roundRect(g, P(left), P(cartTop), P(w), P(R.CART_H - 3), P(1.5)); g.fillStyle = grad; g.fill();
      g.strokeStyle = "rgba(0,0,0,.45)"; g.lineWidth = 1; g.stroke();
      const spin = e.meters / 2.5;
      for (const wx of [left + 4.5, R.FORT_RIGHT - 4.5]) {
        const cx = P(wx), cy = P(R.GROUND - 3), r = P(3);
        g.fillStyle = "#262626"; g.beginPath(); g.arc(cx, cy, r, 0, 7); g.fill();
        g.fillStyle = "#8c8c8c"; g.beginPath(); g.arc(cx, cy, r * 0.55, 0, 7); g.fill();
        g.strokeStyle = "#4d4d4d"; g.lineWidth = Math.max(1, P(0.4));
        for (let k = 0; k < 3; k++) { const a = spin + (k * Math.PI) / 3; g.beginPath(); g.moveTo(cx - Math.cos(a) * r * 0.85, cy - Math.sin(a) * r * 0.85); g.lineTo(cx + Math.cos(a) * r * 0.85, cy + Math.sin(a) * r * 0.85); g.stroke(); }
      }
      // The Hero.
      const fx0 = R.HERO_X, feet = R.heroFeetY(e) - 0.2;
      person(g, HERO, P(fx0), P(feet), P(9), { step: time * 3, flash: fx.flash("hero", 0) }, false);
      lifeBar(g, P(fx0 - 6), P(feet - 12.3), P(12), P(1.3), Math.max(0, e.heroHP / R.heroMaxHP(e)), GREEN);
      g.strokeStyle = "#333"; g.lineWidth = Math.max(1.5, P(0.8)); g.lineCap = "round"; g.beginPath(); g.moveTo(P(fx0 + 1), P(feet - 5)); g.lineTo(P(fx0 + 5.5), P(feet - 5.4)); g.stroke();
    }

    function drawCracks(g, top, badly) {
      g.beginPath();
      for (const [x, y] of badly ? [[7, 7.5], [14, 9], [19, 3.5]] : [[17, 8.5]]) {
        const at = (dx, dy) => [P(R.FORT_LEFT + x + dx), P(top + y + dy)];
        g.moveTo(...at(-2.5, -2)); g.lineTo(...at(-0.5, 0)); g.lineTo(...at(-1.2, 1.2)); g.lineTo(...at(1, 3));
      }
      g.strokeStyle = "rgba(0,0,0,.6)"; g.lineWidth = Math.max(1, P(0.45)); g.stroke();
    }

    function drawGun(g, f, y) {
      const x = R.FORT_RIGHT - 1, recoil = f.sinceShot < 0.1 ? 0.8 : 0, c = f.level >= 5 ? [0.93, 0.7, 0.2] : METAL[f.weapon];
      const metal = (mx, my, w, hh, corner) => sheenBox(g, P(mx), P(my), P(w), P(hh), P(corner), c, [0.05, 0.05, 0.05], Math.max(1, P(0.3)));
      if (f.weapon === "rifle") {
        metal(x - recoil, y - 1.1, 7, 2.2, 0.4);
        if (f.sinceShot < 0.06) { star(g, P(x + 8), P(y), P(2), P(0.8), 5); fill(g, [1, 0.84, 0.04]); }
      } else if (f.weapon === "flamer") {
        metal(x, y - 1.6, 5, 3.2, 0.8);
        if (f.sinceShot < 0.25) {
          const flick = Math.sin(time * 40) * 1.5;
          const grad = g.createLinearGradient(P(x + 5), 0, P(x + 26), 0);
          grad.addColorStop(0, "#ffd60a"); grad.addColorStop(0.5, "#ff9f0a"); grad.addColorStop(1, "rgba(255,59,48,.2)");
          g.fillStyle = grad; g.beginPath(); g.moveTo(P(x + 5), P(y - 1));
          g.quadraticCurveTo(P(x + 14), P(y - 7), P(x + 25 + flick), P(y)); g.quadraticCurveTo(P(x + 14), P(y + 7), P(x + 5), P(y + 1)); g.fill();
        }
      } else if (f.weapon === "cannon") {
        metal(x - recoil, y - 2, 7, 4, 1.6);
        g.beginPath(); g.arc(P(x + 0.5), P(y), P(2.5), 0, 7); fill(g, darker(c, 0.2));
        if (f.sinceShot < 0.12) { g.fillStyle = "rgba(255,255,255,.6)"; g.beginPath(); g.arc(P(x + 8), P(y), P(2), 0, 7); g.fill(); }
      } else if (f.weapon === "coil") {
        metal(x, y - 0.6, 5, 1.2, 0.3);
        for (let k = 0; k < 3; k++) metal(x + 0.6 + k * 1.5, y - 2, 0.9, 4, 0.4);
        g.beginPath(); g.arc(P(x + 6.1), P(y), P(1.5), 0, 7); fill(g, f.sinceShot < 0.2 ? [0.85, 1, 1] : [0.45, 0.88, 1]);
        if (f.sinceShot < 0.18 && f.zap.length > 1) {
          g.beginPath(); g.moveTo(P(f.zap[0][0]), P(f.zap[0][1]));
          for (let i = 1; i < f.zap.length; i++) for (let k = 1; k <= 5; k++) {
            const [ax, ay] = f.zap[i - 1], [bx, by] = f.zap[i], t = k / 5, wobble = k === 5 ? 0 : Math.sin(time * 90 + k * 2.4) * 2.2;
            g.lineTo(P(ax + (bx - ax) * t), P(ay + (by - ay) * t + wobble));
          }
          g.lineJoin = "round"; stroke(g, [0.39, 0.82, 1], P(1.8), 0.5, "round"); stroke(g, WHITE, P(0.6), 1, "round");
        }
      } else {
        metal(x - recoil, y - 1.8, 7, 3.6, 0.6);
        metal(x - recoil + 5.8, y - 2.3, 1.5, 4.6, 0.4);
      }
      if (f.level > 1) { g.fillStyle = "#fff"; g.font = `900 ${P(2.6)}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle"; g.fillText(String(f.level), P(R.FORT_LEFT + 13.5), P(y + 1.6)); }
    }
  },
};
