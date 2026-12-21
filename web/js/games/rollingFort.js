// Rolling Fort view: the fort rolls and fires on its own; buy Floors, tap a
// Floor to arm, upgrade or sell it, and spend Energy on a Blast or a Repair.
import { h, clear, puzzleSetup, confirmDestructive, scoreCard, bestScoresLine, makeCanvas, roundRect, haptic, loop, localPoint } from "../core/ui.js";
import { saves, bests, cap } from "../core/store.js";
import { FX, healthBar, lighten, rgb, shadow } from "./fx.js";
import * as R from "./rollingFortEngine.js";

const ID = "rollingFort", TINT = "rgb(217,89,38)";
const RULES = "Your fort rolls on by itself through endless zombies. The hero on top and the weapons on the floors fire on their own. Zombies you take down pay coins: buy a floor, then tap it to buy a weapon for it (one of three on offer: rifle, flamer, cannon or rocket), upgrade it or sell it. You can also upgrade the hero or your energy. Energy builds up over time: spend it on a Blast that hits every zombie on screen, or a Repair that patches up the hero and every floor. Every floor has its own health; when it runs out the floor is gone and everything above drops down. Walkers stop the fort and bite the bottom floor. Flyers skip the floors and go straight for the hero. A Brute comes every 250 m, tall enough to hit the bottom two floors at once. With no floors in the way, the hero gets bitten. The run ends when the hero's health runs out. Your score is meters rolled. Harder difficulties start the zombies tougher and toughen them faster.";
const ICON = { rifle: "🎯", flamer: "🔥", cannon: "💣", rocket: "🚀" };
const WALL = { null: rgb(0.5, 0.36, 0.24), rifle: rgb(0.55, 0.42, 0.3), flamer: rgb(0.6, 0.38, 0.28), cannon: rgb(0.5, 0.47, 0.43), rocket: rgb(0.48, 0.42, 0.5) };
const METAL = { rifle: rgb(0.25, 0.25, 0.25), flamer: rgb(0.7, 0.3, 0.15), cannon: rgb(0.18, 0.18, 0.18), rocket: rgb(0.35, 0.4, 0.3) };

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), paused = false, previousBest = 0, isNewBest = false, stop = null, ended = false;
    let cv, unit = 3, els = {}, selected = null, offerShown = false, time = 0;
    // Saves from before the Hero had health can't be resumed.
    if (pending && pending.heroHP == null) { saves.delete(ID); pending = null; }
    const fx = new FX();
    let heroSeen = 0, heroFlash = 0;
    const flashes = new Map();
    const persist = () => { if (!engine) return; if (R.isOver(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onHide(() => { if (engine && !R.isOver(engine) && !paused) { paused = true; render(); } persist(); });
    ctx.onCleanup(() => { stop?.(); persist(); });

    function setup() {
      ctx.setActions([]);
      stop?.(); stop = null;
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + bestScoresLine(ID),
        savedSummary: pending && `${cap(pending.difficulty)} · ${R.score(pending)} m · ${R.floorCount(pending)} floor${R.floorCount(pending) === 1 ? "" : "s"}`,
        startNeedsConfirmation: !!pending && R.hasStarted(pending),
        onResume: () => { start(pending); paused = true; render(); },
        onStart: (d) => start(R.create(d, (Math.random() * 2 ** 32) >>> 0)),
      });
    }
    function start(e) { pending = null; paused = false; isNewBest = false; ended = false; selected = null; fx.reset(); flashes.clear(); previousBest = bests.best(ID, e.difficulty); engine = e; persist(); render(); }

    function show(ev) {
      if (ev.kind === "killed") {
        fx.burst(ev.x, ev.y, rgb(0.55, 0.7, 0.45), { count: ev.zombie === "brute" ? 24 : 9, speed: [8, 22], size: [0.4, 0.8], life: [0.35, 0.6], look: "chunk", gravity: 50, upward: 8 });
        fx.popup(`+${ev.coins}`, ev.x, ev.y - R.KIND[ev.zombie].radius * 2, true);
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
      } else if (ev.kind === "bruteComing") {
        fx.popup("A Brute!", R.W - 20, R.GROUND - 30, false, 1.4);
        fx.shake(3, 0.3);
      } else if (ev.kind === "blast") {
        fx.shake(6, 0.4);
        for (const z of engine.zombies) fx.ring(z.x, z.y, 6, "#ffd60a", 0.4);
        fx.ring(R.W / 2, R.GROUND - 30, 60, "#ffd60a", 0.5);
        haptic(30);
      } else if (ev.kind === "repaired") {
        fx.popup("Repaired", R.FORT_RIGHT - 4, R.GROUND - 30, true);
      }
    }

    function act(fn) {
      if (paused || R.isOver(engine)) return;
      const events = fn() || [];
      for (const ev of events) show(ev);
      if (selected != null && !engine.floors.some((f) => f.id === selected)) selected = null;
      persist();
      hud();
    }

    // MARK: HUD and controls

    function hud() {
      const e = engine;
      els.meters.textContent = R.score(e);
      els.coins.textContent = e.coins;
      els.heroHP.textContent = `${Math.max(0, Math.ceil(e.heroHP))}/${R.heroMaxHP(e)}`;
      els.best.textContent = Math.max(previousBest, R.score(e));
      const busy = paused || R.isOver(e) || !!e.offer;
      const setBtn = (b, label, price, ok) => { b.firstChild.textContent = label; b.lastChild.textContent = price == null ? "Max" : price; b.disabled = busy || !ok; };
      setBtn(els.floor, "＋ Floor", R.nextFloorPrice(e), R.canBuyFloor(e));
      setBtn(els.hero, `Hero Lv ${e.heroLevel}`, R.heroUpgradePrice(e), R.canUpgradeHero(e));
      setBtn(els.energyUp, `⚡ ${R.energyRate(e)}/s`, R.energyUpgradePrice(e), R.canUpgradeEnergy(e));
      els.energyFill.style.width = (e.energy / R.MAX_ENERGY) * 100 + "%";
      els.energyText.textContent = `⚡ ${Math.floor(e.energy)}`;
      els.blast.disabled = busy || !R.canBlast(e);
      els.repair.disabled = busy || !R.canRepair(e);
      // The Floor card.
      const f = selected != null && e.floors.find((x) => x.id === selected);
      els.card.style.display = f ? "flex" : "none";
      if (f) {
        els.cardTitle.textContent = `${f.weapon ? ICON[f.weapon] + " " + R.WEAPON[f.weapon].name + " floor" : "Empty floor"} · Lv ${f.level}`;
        els.cardHP.textContent = `HP ${Math.ceil(f.hp)}/${R.maxHP(f)}`;
        const wp = R.weaponPrice(e, f.id);
        els.cardWeapon.style.display = wp == null ? "none" : "";
        els.cardWeapon.textContent = `Buy a Weapon ${wp}`;
        els.cardWeapon.disabled = !R.canBuyWeapon(e, f.id);
        const up = R.upgradePrice(e, f.id), sv = R.sellValue(e, f.id);
        els.cardUp.textContent = up == null ? "Max level" : `Upgrade ${up}`;
        els.cardUp.disabled = up == null || !R.canUpgrade(e, f.id);
        els.cardSell.style.display = sv == null ? "none" : "";
        els.cardSell.textContent = `Sell +${sv}`;
      }
      if (e.offer && !offerShown) offerCard();
    }

    function offerCard() {
      offerShown = true;
      const ov = h("div.overlay", { style: { position: "absolute" } },
        h("div.card", h("h2", { style: { margin: 0 } }, "Choose a Weapon"), h("p", { style: { margin: 0 } }, `for floor ${engine.floors.findIndex((f) => f.id === engine.offerFloor) + 1}`),
          h("div", { style: { display: "flex", gap: "10px" } }, engine.offer.map((w) => h("button.btn", {
            style: { flex: 1, display: "flex", flexDirection: "column", gap: "6px", alignItems: "center", padding: "12px 8px", border: `2px solid ${lighten(WALL[w], -0.1)}`, borderRadius: "14px", minWidth: "90px" },
            on: { click: () => { ov.remove(); offerShown = false; selected = null; act(() => R.choose(engine, w)); } },
          }, h("div", { style: { fontSize: "30px" } }, ICON[w]), h("b", R.WEAPON[w].name), h("div", { style: { fontSize: "12px", color: "var(--text2)" } }, R.WEAPON[w].blurb))))));
      root.append(ov);
    }

    // MARK: Drawing

    const P = (v) => v * unit;
    function person(g, x, feet, hgt, body, skin, facing, step, moving, flash, bulk = 1) {
      const sw = moving ? Math.sin(step) * 0.25 : 0;
      const tone = (c) => (flash > 0 ? lighten(c, 0.7 * flash) : c);
      shadow(g, P(x), P(feet), P(hgt * 0.28 * bulk), P(hgt * 0.07));
      g.lineCap = "round";
      g.strokeStyle = tone(rgb(0.25, 0.2, 0.2)); g.lineWidth = P(hgt * 0.12 * bulk);
      for (const s of [-1, 1]) { g.beginPath(); g.moveTo(P(x), P(feet - hgt * 0.42)); g.lineTo(P(x + s * sw * hgt * 0.5), P(feet)); g.stroke(); }
      g.fillStyle = tone(body);
      roundRect(g, P(x - hgt * 0.2 * bulk), P(feet - hgt * 0.78), P(hgt * 0.4 * bulk), P(hgt * 0.42), P(hgt * 0.1)); g.fill();
      g.strokeStyle = tone(skin); g.lineWidth = P(hgt * 0.09 * bulk);
      g.beginPath(); g.moveTo(P(x + facing * hgt * 0.1), P(feet - hgt * 0.68)); g.lineTo(P(x + facing * hgt * 0.42), P(feet - hgt * 0.62 + sw)); g.stroke();
      g.fillStyle = tone(skin);
      g.beginPath(); g.arc(P(x + facing * hgt * 0.03), P(feet - hgt * 0.88), P(hgt * 0.14 * Math.sqrt(bulk)), 0, 7); g.fill();
    }

    function draw(dt) {
      const g = cv.ctx, e = engine, m = e.meters;
      time += dt;
      const [sx, sy] = fx.offset(unit);
      g.clearRect(0, 0, cv.width, cv.height);
      g.save();
      roundRect(g, 0, 0, cv.width, cv.height, 12); g.clip();
      g.translate(sx, sy);
      const sky = g.createLinearGradient(0, 0, 0, cv.height);
      sky.addColorStop(0, rgb(0.98, 0.72, 0.48)); sky.addColorStop(1, rgb(0.62, 0.48, 0.62));
      g.fillStyle = sky; g.fillRect(-10, -10, cv.width + 20, cv.height + 20);
      g.fillStyle = "rgba(255,230,153,.9)"; g.beginPath(); g.arc(P(74), P(26), P(8), 0, 7); g.fill();
      g.fillStyle = rgb(0.46, 0.36, 0.48); g.beginPath(); g.moveTo(0, P(R.GROUND));
      for (let i = 0; i <= 50; i++) { const x = i * 2.2, wx = x + m * 0.15; g.lineTo(P(x), P(R.GROUND - 26 - 9 * Math.sin(wx * 0.07) - 5 * Math.sin(wx * 0.19))); }
      g.lineTo(P(R.W + 10), P(R.GROUND)); g.fill();
      const gap = 34, off = (m * 0.45) % gap, base = Math.floor((m * 0.45) / gap);
      for (let k = -1; k <= 4; k++) {
        const x = k * gap - off, idx = base + k, hh = 18 + ((Math.imul(idx, 7919) >>> 0) % 5 + 5) * 3, w = 14 + ((Math.imul(idx, 104729) >>> 0) % 3) * 3;
        g.fillStyle = rgb(0.33, 0.27, 0.36);
        g.beginPath(); g.moveTo(P(x), P(R.GROUND)); g.lineTo(P(x), P(R.GROUND - hh)); g.lineTo(P(x + w * 0.4), P(R.GROUND - hh - 3)); g.lineTo(P(x + w * 0.6), P(R.GROUND - hh + 1)); g.lineTo(P(x + w), P(R.GROUND - hh + 2)); g.lineTo(P(x + w), P(R.GROUND)); g.fill();
        g.fillStyle = rgb(0.2, 0.16, 0.22);
        for (let wy = R.GROUND - hh + 5; wy < R.GROUND - 4; wy += 6) for (const wx of [2.5, w - 5.5]) g.fillRect(P(x + wx), P(wy), P(3), P(3));
      }
      g.fillStyle = rgb(0.36, 0.31, 0.29); g.fillRect(-10, P(R.GROUND), cv.width + 20, P(R.H - R.GROUND) + 10);
      g.fillStyle = rgb(0.5, 0.42, 0.36); g.fillRect(-10, P(R.GROUND), cv.width + 20, P(1));
      g.fillStyle = "rgba(255,255,255,.35)";
      for (let k = 0; k <= 11; k++) g.fillRect(P(k * 10 - (m % 10)), P(R.GROUND + 5), P(5), P(0.8));

      // Hit flashes: a zombie whose health dropped since last frame flashes.
      for (const z of e.zombies) {
        const f = flashes.get(z.id);
        if (f && z.hp < f.hp - 0.001) f.t = 0.1;
        flashes.set(z.id, { hp: z.hp, t: Math.max(0, (f?.t ?? 0) - dt) });
      }
      for (const id of flashes.keys()) if (!e.zombies.some((z) => z.id === id)) flashes.delete(id);
      heroFlash = e.heroHP < heroSeen - 0.001 ? 0.1 : Math.max(0, heroFlash - dt);
      heroSeen = e.heroHP;
      const flash = (z) => (flashes.get(z.id)?.t ?? 0) / 0.1;

      for (const z of e.zombies) if (!R.KIND[z.kind].flies) {
        const brute = z.kind === "brute", runner = z.kind === "runner";
        const hgt = R.KIND[z.kind].height;
        person(g, z.x, R.GROUND, hgt, brute ? rgb(0.45, 0.25, 0.25) : runner ? rgb(0.5, 0.5, 0.62) : rgb(0.42, 0.48, 0.38),
          brute ? rgb(0.55, 0.7, 0.45) : rgb(0.6, 0.76, 0.5), -1, time * (runner ? 14 : 8) + z.id, !z.biting, flash(z), brute ? 1.3 : runner ? 0.8 : 1);
        g.fillStyle = "#e33"; g.beginPath(); g.arc(P(z.x - hgt * 0.08), P(R.GROUND - hgt * 0.9), P(hgt * 0.035), 0, 7); g.fill();
        if (z.hp < z.maxHP) healthBar(g, P(z.x - R.KIND[z.kind].radius), P(R.GROUND - hgt - 2.5), P(R.KIND[z.kind].radius * 2), P(0.9), z.hp / z.maxHP, "#ff453a");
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
        g.fillStyle = body; g.beginPath(); g.arc(P(z.x), P(z.y), P(r * 0.8), 0, 7); g.fill();
        g.fillStyle = "#f33"; for (const s of [-0.3, 0.3]) { g.beginPath(); g.arc(P(z.x + s * r), P(z.y - r * 0.15), P(r * 0.15), 0, 7); g.fill(); }
        if (z.hp < z.maxHP) healthBar(g, P(z.x - 3), P(z.y - r - 2.5), P(6), P(0.9), z.hp / z.maxHP, "#ff453a");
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
        if (f.hp < R.maxHP(f)) healthBar(g, P(left + 2), P(top + 1.2), P(w - 4), P(1), f.hp / R.maxHP(f), "#34c759");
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
      person(g, fx0, feet, 9, rgb(0.2, 0.45, 0.3), rgb(0.96, 0.78, 0.62), 1, time * 3, false, heroFlash / 0.1);
      healthBar(g, P(fx0 - 6), P(feet - 12.3), P(12), P(1.3), Math.max(0, e.heroHP / R.heroMaxHP(e)), "#34c759");
      g.fillStyle = rgb(0.3, 0.4, 0.25); g.beginPath(); g.arc(P(fx0 + 0.27), P(feet - 8.1), P(1.5), Math.PI, 0); g.fill();
      g.strokeStyle = "#333"; g.lineWidth = Math.max(1.5, P(0.8)); g.beginPath(); g.moveTo(P(fx0 + 1), P(feet - 5)); g.lineTo(P(fx0 + 5.5), P(feet - 5.4)); g.stroke();
    }

    function drawGun(g, f, y) {
      const x = R.FORT_RIGHT - 1, recoil = f.sinceShot < 0.1 ? 0.8 : 0, c = METAL[f.weapon];
      g.fillStyle = c;
      if (f.weapon === "rifle") {
        roundRect(g, P(x - recoil), P(y - 1), P(7), P(2), P(0.4)); g.fill();
        if (f.sinceShot < 0.06) { g.fillStyle = "#ffd60a"; g.beginPath(); g.arc(P(x + 8), P(y), P(1.6), 0, 7); g.fill(); }
      } else if (f.weapon === "flamer") {
        roundRect(g, P(x), P(y - 1.6), P(5), P(3.2), P(0.8)); g.fill();
        if (f.sinceShot < 0.25) {
          const flick = Math.sin(time * 40) * 1.5;
          const grad = g.createLinearGradient(P(x + 5), 0, P(x + 26), 0);
          grad.addColorStop(0, "#ffd60a"); grad.addColorStop(0.5, "#ff9f0a"); grad.addColorStop(1, "rgba(255,59,48,.2)");
          g.fillStyle = grad; g.beginPath(); g.moveTo(P(x + 5), P(y - 1));
          g.quadraticCurveTo(P(x + 14), P(y - 7), P(x + 25 + flick), P(y)); g.quadraticCurveTo(P(x + 14), P(y + 7), P(x + 5), P(y + 1)); g.fill();
        }
      } else if (f.weapon === "cannon") {
        roundRect(g, P(x - recoil), P(y - 2), P(7), P(4), P(1.6)); g.fill();
        g.fillStyle = lighten(c, -0.2); g.beginPath(); g.arc(P(x + 0.5), P(y), P(2.5), 0, 7); g.fill();
      } else {
        roundRect(g, P(x - recoil), P(y - 1.8), P(7), P(3.6), P(0.6)); g.fill();
        g.fillRect(P(x - recoil + 6), P(y - 2.2), P(1.2), P(4.4));
      }
      if (f.level > 1) { g.fillStyle = "#fff"; g.font = `900 ${P(2.6)}px ui-rounded, system-ui`; g.textAlign = "center"; g.textBaseline = "middle"; g.fillText(String(f.level), P(R.FORT_LEFT + 13.5), P(y + 1.6)); }
    }

    // MARK: Screen

    function playing() {
      const e = engine;
      ctx.setActions([
        !R.isOver(e) && !paused && { label: "❚❚", onClick: () => { paused = true; persist(); render(); } },
        { label: "New Game", onClick: async () => {
          if (R.hasStarted(engine) && !R.isOver(engine) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
          saves.delete(ID); engine = null; render();
        } },
      ].filter(Boolean));
      const maxW = Math.min(window.innerWidth - 32, 480), maxH = window.innerHeight - 260;
      unit = Math.max(1.6, Math.min(maxW / R.W, maxH / R.H));
      cv = makeCanvas(R.W * unit, R.H * unit);
      const stat = (label, key, big, align = "center") => { els[key] = h("div.mono", { style: { fontSize: big ? "26px" : "18px", fontWeight: 800 } }); return h("div", { style: { textAlign: align } }, h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label), els[key]); };
      const shopBtn = (key, onClick) => (els[key] = h("button.btn", { style: { flex: 1, display: "flex", flexDirection: "column", alignItems: "center", gap: "2px", padding: "6px 4px", color: TINT, fontSize: "13px", fontWeight: 700 }, on: { click: onClick } },
        h("span"), h("span.mono", { style: { color: "#d4a400", fontSize: "12px" } })));
      els.energyFill = h("div", { style: { position: "absolute", inset: "0 auto 0 0", background: "linear-gradient(90deg,#64d2ff,#0a84ff)", borderRadius: "99px" } });
      els.energyText = h("div.mono", { style: { position: "relative", color: "#fff", fontWeight: 800, fontSize: "13px", paddingLeft: "10px", textShadow: "0 1px 2px rgba(0,0,0,.6)" } });
      const special = (key, label, cost, fn) => (els[key] = h("button.btn.prominent", { style: { background: "#0a84ff", padding: "6px 10px", fontSize: "13px", lineHeight: 1.2 }, on: { click: () => act(fn) } }, label, h("br"), h("span.mono", { style: { fontSize: "11px" } }, `${cost}⚡`)));
      els.cardTitle = h("b");
      els.cardHP = h("span.mono", { style: { color: "var(--text2)", fontSize: "13px", marginLeft: "auto" } });
      els.cardUp = h("button.btn.prominent", { style: { background: TINT, fontSize: "13px" }, on: { click: () => act(() => R.upgrade(engine, selected)) } });
      els.cardWeapon = h("button.btn.prominent", { style: { background: "#0a84ff", fontSize: "13px" }, on: { click: () => act(() => R.buyWeapon(engine, selected)) } });
      els.cardSell = h("button.btn", { style: { fontSize: "13px" }, on: { click: () => { act(() => R.sell(engine, selected)); selected = null; hud(); } } });
      els.card = h("div.card", { style: { position: "absolute", left: "8px", right: "8px", top: "8px", display: "none", flexDirection: "column", gap: "8px", padding: "12px", zIndex: 2 } },
        h("div", { style: { display: "flex", gap: "8px", alignItems: "center" } }, els.cardTitle, els.cardHP),
        els.cardWeapon,
        h("div", { style: { display: "flex", gap: "8px" } }, els.cardUp, els.cardSell, h("button.btn", { style: { marginLeft: "auto" }, on: { click: () => { selected = null; hud(); } } }, "✕")));
      const field = h("div", { style: { position: "relative", width: cv.width + "px" } }, cv.canvas, els.card);
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "center" } },
        h("div.hud", { style: { width: cv.width + "px", alignItems: "flex-end" } }, stat("Meters", "meters", true, "left"), stat("❤️ Hero", "heroHP"), stat("🪙 Coins", "coins"), stat(`Best · ${cap(e.difficulty)}`, "best", false, "right")),
        field,
        h("div", { style: { display: "flex", gap: "8px", width: cv.width + "px" } },
          shopBtn("floor", () => act(() => { const n = R.floorCount(engine); R.buyFloor(engine); if (R.floorCount(engine) > n) selected = engine.floors[n].id; })), shopBtn("hero", () => act(() => R.upgradeHero(engine))), shopBtn("energyUp", () => act(() => R.upgradeEnergy(engine)))),
        h("div", { style: { display: "flex", gap: "8px", width: cv.width + "px", alignItems: "center" } },
          h("div", { style: { flex: 1, position: "relative", height: "30px", borderRadius: "99px", background: "rgba(128,128,128,.2)", display: "flex", alignItems: "center", overflow: "hidden" } }, els.energyFill, els.energyText),
          special("blast", "💥 Blast", R.BLAST_COST, () => R.blast(engine)), special("repair", "🔧 Repair", R.REPAIR_COST, () => R.repair(engine)))));
      cv.canvas.addEventListener("click", (ev) => {
        const pt = localPoint(cv.canvas, ev), x = pt.x / unit, y = pt.y / unit;
        if (x < R.FORT_RIGHT + 4 && y > R.heroFeetY(engine) && y < R.floorTop(-1)) {
          const id = engine.floors.find((_, k) => R.floorTop(k) <= y).id;
          selected = selected === id ? null : id;
        } else selected = null;
        hud();
      });
      offerShown = false;
      hud();
      if (paused && !R.isOver(e)) {
        root.append(h("div", { style: { position: "absolute", inset: 0, background: "var(--bg)", display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: "14px", zIndex: 10 } },
          h("div", { style: { fontSize: "56px", color: TINT } }, "⏸"), h("h2", { style: { margin: 0, fontSize: "32px" } }, "Paused"),
          h("div", { style: { color: "var(--text2)" } }, `${cap(e.difficulty)} · ${R.score(e)} m · ${R.floorCount(e)} floor${R.floorCount(e) === 1 ? "" : "s"}`),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: () => { paused = false; render(); } } }, "Resume"),
          h("button.btn", { on: { click: () => { persist(); ctx.back(); } } }, "Quit to Library")));
      }
      stop?.();
      let sinceSave = 0, sinceHud = 0;
      stop = loop((dt) => {
        const frozen = paused || R.isOver(engine) || !!engine.offer;
        if (!frozen) {
          for (const ev of R.tick(engine, Math.min(dt, 0.1))) show(ev);
          if (selected != null && !engine.floors.some((f) => f.id === selected)) selected = null;
          if (R.isOver(engine)) { selected = null; isNewBest = bests.record(R.score(engine), ID, engine.difficulty); persist(); }
          sinceSave += dt;
          if (sinceSave > 5) { sinceSave = 0; persist(); }
          sinceHud += dt;
          if (sinceHud > 0.1 || R.isOver(engine)) { sinceHud = 0; hud(); }
        }
        if (!paused) fx.update(Math.min(dt, 0.1));
        draw(frozen ? 0 : dt);
        if (R.isOver(engine) && !ended) {
          ended = true;
          setTimeout(() => scoreCard(root, { title: "Hero Down", score: R.score(engine), best: Math.max(previousBest, R.score(engine)), isNewBest, tint: TINT,
            detail: `${engine.kills} zombies · ${engine.brutes} brutes`, onAgain: () => start(R.create(engine.difficulty, (Math.random() * 2 ** 32) >>> 0)) }), 500);
        }
      });
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
