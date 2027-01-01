// Word Guess: find the hidden word in 6 tries. The player picks 4, 5 or 6 letters.
import { pauseAction, isMenuOpen, toyButton } from "../core/menus.js";
import { h, clear, haptic } from "../core/ui.js";
import { saves, prefs, plural } from "../core/store.js";
import { optionCard, sceneView, startView, toyPicker } from "../core/rungame.js";
import { INK_FONT, paperScene } from "../core/themes.js";
import { sound } from "../core/sound.js";

const ID = "wordGuess", MAX = 6;
const TINT = "rgb(92,163,92)";
const RANK = { absent: 0, present: 1, correct: 2 };
const LENGTHS = [4, 5, 6];
const RULES = `Find the hidden word in 6 tries. Each guess must be a real word, and its letters are marked:

• Green square: the right letter in the right spot.
• Yellow circle: in the word, but in another spot.
• Crossed out in gray: not in the word.

Pick 4, 5 or 6 letters. Each length counts its own wins in a row.`;

let wordsPromise = null;
function loadWords() {
  const get = (n) => fetch(`data/${n}.txt`).then((r) => r.text()).then((t) => t.split("\n").map((s) => s.trim()).filter(Boolean));
  wordsPromise ??= Promise.all([get("WordGuessAnswers"), get("WordGuessAllowed")]).then(([answers, allowed]) => {
    const byLen = {};
    for (const w of answers) (byLen[w.length] ??= []).push(w);
    return { answers: byLen, allowed: new Set([...allowed, ...answers]) };
  });
  return wordsPromise;
}

export function marks(guess, answer) {
  const g = [...guess], a = [...answer];
  const m = g.map(() => "absent");
  const unmatched = {};
  g.forEach((ch, i) => { if (ch === a[i]) m[i] = "correct"; else if (i < a.length) unmatched[a[i]] = (unmatched[a[i]] ?? 0) + 1; });
  g.forEach((ch, i) => { if (m[i] !== "correct" && unmatched[ch] > 0) { m[i] = "present"; unmatched[ch]--; } });
  return m;
}
const isWon = (e) => e.guesses.at(-1) === e.answer;
const isOver = (e) => isWon(e) || e.guesses.length >= MAX;

// Stats per length: played, won, Win Run, longest Win Run, and wins by tries.
// The names go back to when the lengths were called difficulties.
const statsKey = (n) => `${ID}.stats.${{ 4: "easy", 5: "medium", 6: "hard" }[n]}`;
export const getStats = (n) => ({ played: 0, won: 0, winRun: 0, longestWinRun: 0, tries: Array(MAX).fill(0), ...prefs.get(statsKey(n), {}) });
/** Adds a game, won in some number of tries or lost (null). */
function recordStats(wonIn, n) {
  const s = getStats(n);
  s.played++;
  if (wonIn) { s.won++; s.tries[wonIn - 1]++; s.winRun++; s.longestWinRun = Math.max(s.longestWinRun, s.winRun); } else s.winRun = 0;
  prefs.set(statsKey(n), s);
  return s;
}
const winPercent = (s) => (s.played ? Math.round((s.won / s.played) * 100) : 0);

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, words = null, message = null, msgTimer = null, resultTimer = 0, shakeRow = false, turning = -1;
    const persist = () => { if (!engine) return; if (isOver(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onCleanup(() => { persist(); document.removeEventListener("keydown", onKey); clearTimeout(msgTimer); clearTimeout(resultTimer); });

    function setup() {
      ctx.setActions([]);
      const saved = saves.load(ID), n = prefs.get(ID + ".length", 5), s = getStats(n);
      startView(root, { id: ID, tint: TINT, rules: RULES, scene: sceneView(paperScene),
        saved: saved && `${saved.answer.length} letters · Guess ${saved.guesses.length + 1} of ${MAX}`, onResume: () => start(saved), onPlay: () => newGame(n),
        options: optionCard("Letters", s.played ? `${s.won} of ${s.played} won · Win Run ${s.winRun} · Longest ${s.longestWinRun}` : `No ${n}-letter words played yet.`,
          toyPicker(ID + ".length", LENGTHS.map((v) => ({ value: v, label: String(v) })), 5, TINT, setup)) });
    }
    async function newGame(n) {
      words = await loadWords();
      if (!root.isConnected) return;
      const pool = words.answers[n] ?? ["word"];
      start({ answer: pool[Math.floor(Math.random() * pool.length)], guesses: [], current: "" });
    }
    function start(e) { message = null; turning = -1; engine = e; persist(); render(); loadWords().then((w) => { words = w; }); }

    function type(ch) {
      if (!engine || isOver(engine) || engine.current.length >= engine.answer.length || !/^[a-z]$/.test(ch)) return;
      engine.current += ch; sound.play("tap"); persist(); render();
    }
    function del() { if (!engine || isOver(engine) || !engine.current) return; engine.current = engine.current.slice(0, -1); persist(); render(); }
    function reject(text) {
      message = text; shakeRow = true; haptic([20, 40, 20]); sound.play("bump");
      clearTimeout(msgTimer);
      msgTimer = setTimeout(() => { message = null; render(); }, 1400);
      render();
    }
    async function submit() {
      if (!engine || isOver(engine)) return;
      if (engine.current.length !== engine.answer.length) return reject("Not enough letters");
      words ??= await loadWords();
      if (engine.current !== engine.answer && !words.allowed.has(engine.current)) return reject("Not in word list");
      engine.guesses.push(engine.current);
      engine.current = "";
      // The row turns over tile by tile, and the result waits for it.
      turning = engine.guesses.length - 1;
      const L = engine.answer.length;
      marks(engine.guesses.at(-1), engine.answer).forEach((m, i) => { if (m !== "absent") setTimeout(() => sound.pop(m === "correct" ? i + 2 : 1), i * 150 + 150); });
      if (isOver(engine)) {
        const e = engine, stats = recordStats(isWon(e) ? e.guesses.length : null, L);
        resultTimer = setTimeout(() => { if (engine === e) endCard(e, stats); }, 900 + 150 * L);
      }
      haptic(isWon(engine) ? [30, 50, 30] : 10);
      persist(); render();
    }
    function onKey(ev) {
      if (isMenuOpen()) return;
      if (!engine || ev.metaKey || ev.ctrlKey || ev.altKey) return;
      if (ev.key === "Enter") submit();
      else if (ev.key === "Backspace") del();
      else if (/^[a-zA-Z]$/.test(ev.key)) type(ev.key.toLowerCase());
      else return;
      ev.preventDefault();
    }
    document.addEventListener("keydown", onKey);

    function playing() {
      const e = engine, L = e.answer.length;
      ctx.setActions(isOver(e) ? [] : [pauseAction({ tint: TINT, canPause: () => !!engine && !isOver(engine), summary: () => `Guess ${e.guesses.length + 1} of ${MAX}`, rules: RULES,
        onRestart: () => newGame(L), restartLosesRun: e.guesses.length > 0 })]);
      const W = Math.min(window.innerWidth - 32, 420);
      const tile = Math.min(62, (W - (L - 1) * 6) / L, (window.innerHeight - 380) / MAX - 6);
      const grid = h("div", { style: { display: "flex", flexDirection: "column", gap: "6px", alignItems: "center" } });
      for (let r = 0; r < MAX; r++) {
        const word = r < e.guesses.length ? e.guesses[r] : r === e.guesses.length ? e.current : "";
        const m = r < e.guesses.length ? marks(e.guesses[r], e.answer) : null;
        const row = h("div", { style: { display: "flex", gap: "6px" } });
        for (let i = 0; i < L; i++) {
          const ch = word[i] ?? "";
          const el = h("div.tile" + (m ? "." + m[i] : ch ? ".typed" : ""), { style: { width: tile + "px", height: tile + "px", fontSize: tile * 0.56 + "px", fontFamily: INK_FONT } }, h("span", ch));
          if (r === turning) {
            // Blank until it's edge-on, then marked.
            const plain = { background: "var(--paper)", color: "var(--ink)", borderRadius: "7px" };
            el.animate([{ transform: "rotateX(0)", ...plain }, { transform: "rotateX(90deg)", ...plain, offset: 0.5 }, { transform: "rotateX(90deg)", offset: 0.5 }, { transform: "rotateX(0)" }], { duration: 300, delay: i * 150, fill: "backwards" });
          }
          row.append(el);
        }
        if (r === e.guesses.length && shakeRow) {
          row.animate([{ transform: "translateX(0)" }, { transform: "translateX(-8px)" }, { transform: "translateX(8px)" }, { transform: "translateX(-6px)" }, { transform: "translateX(0)" }], { duration: 350 });
        }
        grid.append(row);
      }
      shakeRow = false;
      turning = -1;
      // Keyboard
      const best = {};
      for (const g of e.guesses) marks(g, e.answer).forEach((mk, i) => { const c = g[i]; if (!best[c] || RANK[mk] > RANK[best[c]]) best[c] = mk; });
      const gap = 5, key = Math.min(44, (Math.min(window.innerWidth - 16, 520) - 9 * gap) / 10);
      const kb = h("div", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "center", touchAction: "manipulation" } });
      const btn = (label, w, onClick, mark, aria) => h("button.key" + (mark ? "." + mark : ""), { "aria-label": aria ?? label, style: { width: w + "px", height: key * 1.35 + "px", fontSize: label.length > 1 ? "13px" : "18px" }, on: { click: onClick } }, label);
      ["qwertyuiop", "asdfghjkl", "zxcvbnm"].forEach((letters, r) => {
        const row = h("div", { style: { display: "flex", gap: gap + "px" } });
        if (r === 2) row.append(btn("Enter", key * 1.5 + gap / 2, submit, null, "Enter guess"));
        for (const c of letters) row.append(btn(c, key, () => type(c), best[c]));
        if (r === 2) row.append(btn("⌫", key * 1.5 + gap / 2, del, null, "Delete letter"));
        kb.append(row);
      });
      clear(root).append(sceneView(paperScene), h("div", { style: { display: "flex", flexDirection: "column", gap: "24px", alignItems: "center", position: "relative", paddingTop: "12px" } },
        grid,
        message && h("div", { style: { whiteSpace: "nowrap", position: "absolute", top: "40px", left: "50%", transform: "translateX(-50%)", background: "var(--print)", color: "var(--paper)", padding: "4px 16px", borderRadius: "10px", font: `700 19px ${INK_FONT}`, zIndex: 5 } }, message),
        kb));
    }

    function endCard(e, s) {
      const close = () => { removeEventListener("hashchange", close); ov.remove(); };
      const won = isWon(e), tries = e.guesses.length, most = Math.max(1, ...s.tries);
      const stat = (label, v) => h("div", { style: { flex: 1, textAlign: "center" } }, h("div.mono", { style: { fontSize: "22px", fontWeight: 800 } }, String(v)), h("small", label));
      const ov = h("div.overlay", h("div.toycard", h("h2", won ? "You Got It!" : "Out of Tries"), h("p", won ? `In ${plural(tries, "try", "tries")}` : "The word was"),
        !won && h("div", { style: { font: `700 32px ${INK_FONT}`, color: TINT } }, e.answer.toUpperCase()),
        h("div", { style: { display: "flex", alignSelf: "stretch" } }, stat("Played", s.played), stat("Win %", winPercent(s)), stat("Win Run", s.winRun), stat("Longest", s.longestWinRun)),
        h("div.tries", s.tries.map((n, i) => h("div", { "aria-label": `${plural(n, "win")} in ${plural(i + 1, "try", "tries")}` }, String(i + 1),
          h("span", h("i" + (won && i + 1 === tries ? ".on" : ""), { style: { width: `max(22px, ${(n / most) * 100}%)` } }, String(n)))))),
        toyButton("+ New Word", () => { close(); newGame(e.answer.length); }, { kind: "main", tint: TINT }), toyButton("⌂ Done", () => { close(); engine = null; render(); })));
      addEventListener("hashchange", close);
      root.append(ov);
      sound.play(won ? "win" : "lose");
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
