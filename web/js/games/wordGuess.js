// Word Guess: find the hidden word in 6 tries. Easy 4 letters, Medium 5, Hard 6.
import { pauseAction, isMenuOpen } from "../core/menus.js";
import { h, clear, puzzleSetup, confirmDestructive, haptic, overlayCard } from "../core/ui.js";
import { saves, prefs, cap, DIFFICULTIES } from "../core/store.js";

const ID = "wordGuess", MAX = 6;
const TINT = "rgb(92,163,92)";
const MARK_COLOR = { correct: TINT, present: "rgb(214,173,51)", absent: "rgb(122,122,122)" };
const RANK = { absent: 0, present: 1, correct: 2 };
const LENGTH = { easy: 4, medium: 5, hard: 6 };
const RULES = "Find the hidden word in 6 tries. Each guess must be a real word. Green letters are in the right spot, yellow letters are in the word but in another spot, and gray letters aren't in the word. Easy words have 4 letters, Medium 5 and Hard 6.";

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

// Stats per difficulty: played, won, Win Run, longest Win Run.
const statsKey = (d) => `${ID}.stats.${d}`;
const getStats = (d) => prefs.get(statsKey(d), { played: 0, won: 0, winRun: 0, longestWinRun: 0 });
function recordStats(won, d) {
  const s = getStats(d);
  s.played++;
  if (won) { s.won++; s.winRun++; s.longestWinRun = Math.max(s.longestWinRun, s.winRun); } else s.winRun = 0;
  prefs.set(statsKey(d), s);
  return s;
}
const winPercent = (s) => (s.played ? Math.round((s.won / s.played) * 100) : 0);
const statsLine = () => "Win Run — " + DIFFICULTIES.map((d) => { const s = getStats(d); return `${cap(d)} ${s.winRun} (best ${s.longestWinRun})`; }).join(" · ");

export default {
  mount(ctx) {
    const root = ctx.root;
    let engine = null, pending = saves.load(ID), words = null, message = null, msgTimer = null, finalStats = null, shakeRow = false;
    const persist = () => { if (!engine) return; if (isOver(engine)) saves.delete(ID); else saves.save(ID, engine); };
    ctx.onCleanup(() => { persist(); document.removeEventListener("keydown", onKey); clearTimeout(msgTimer); });

    function setup() {
      ctx.setActions([]);
      puzzleSetup(root, {
        gameID: ID, rules: RULES + "\n\n" + statsLine(),
        savedSummary: pending && `${cap(pending.difficulty)} · ${pending.answer.length} letters · Guess ${pending.guesses.length + 1} of ${MAX}`,
        startNeedsConfirmation: !!pending && pending.guesses.length > 0,
        onResume: () => start(pending),
        onStart: newGame,
      });
    }
    async function newGame(d) {
      words = await loadWords();
      const pool = words.answers[LENGTH[d]] ?? ["word"];
      start({ difficulty: d, answer: pool[Math.floor(Math.random() * pool.length)], guesses: [], current: "" });
    }
    function start(e) { pending = null; message = null; finalStats = isOver(e) ? getStats(e.difficulty) : null; engine = e; persist(); render(); loadWords().then((w) => { words = w; }); }

    function type(ch) {
      if (!engine || isOver(engine) || engine.current.length >= engine.answer.length || !/^[a-z]$/.test(ch)) return;
      engine.current += ch; persist(); render();
    }
    function del() { if (!engine || isOver(engine) || !engine.current) return; engine.current = engine.current.slice(0, -1); persist(); render(); }
    function reject(text) {
      message = text; shakeRow = true; haptic([20, 40, 20]);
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
      if (isOver(engine)) finalStats = recordStats(isWon(engine), engine.difficulty);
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
      ctx.setActions([!isOver(e) && pauseAction({
        tint: "var(--green)", canPause: () => !!engine && !isOver(engine), summary: () => `Guess ${e.guesses.length + 1} of ${MAX}`, rules: RULES, onRestart: () => { newGame(e.difficulty); }, restartLosesRun: true,
      }), { label: "New Game", onClick: async () => {
        if (e.guesses.length && !isOver(e) && !(await confirmDestructive("Abandon current game?", "Abandon Game"))) return;
        saves.delete(ID); engine = null; render();
      } }].filter(Boolean));
      const W = Math.min(window.innerWidth - 32, 420);
      const tile = Math.min(62, (W - (L - 1) * 6) / L, (window.innerHeight - 380) / MAX - 6);
      const grid = h("div", { style: { display: "flex", flexDirection: "column", gap: "6px", alignItems: "center" } });
      for (let r = 0; r < MAX; r++) {
        const word = r < e.guesses.length ? e.guesses[r] : r === e.guesses.length ? e.current : "";
        const m = r < e.guesses.length ? marks(e.guesses[r], e.answer) : null;
        const row = h("div", { style: { display: "flex", gap: "6px" } });
        for (let i = 0; i < L; i++) {
          const ch = word[i] ?? "";
          row.append(h("div", { style: {
            width: tile + "px", height: tile + "px", display: "flex", alignItems: "center", justifyContent: "center",
            fontSize: tile * 0.5 + "px", fontWeight: 800, textTransform: "uppercase", borderRadius: "6px",
            background: m ? MARK_COLOR[m[i]] : "transparent", color: m ? "#fff" : "var(--text)",
            border: m ? "none" : `2px solid ${ch ? "var(--text2)" : "rgba(120,120,128,.35)"}`, boxSizing: "border-box",
          } }, ch));
        }
        if (r === e.guesses.length && shakeRow) {
          row.animate([{ transform: "translateX(0)" }, { transform: "translateX(-8px)" }, { transform: "translateX(8px)" }, { transform: "translateX(-6px)" }, { transform: "translateX(0)" }], { duration: 350 });
        }
        grid.append(row);
      }
      shakeRow = false;
      // Keyboard
      const best = {};
      for (const g of e.guesses) marks(g, e.answer).forEach((mk, i) => { const c = g[i]; if (!best[c] || RANK[mk] > RANK[best[c]]) best[c] = mk; });
      const gap = 5, key = Math.min(44, (Math.min(window.innerWidth - 16, 520) - 9 * gap) / 10);
      const kb = h("div", { style: { display: "flex", flexDirection: "column", gap: "8px", alignItems: "center", touchAction: "manipulation" } });
      const btn = (label, w, onClick, bg, aria) => h("button", { "aria-label": aria ?? label, style: {
        width: w + "px", height: key * 1.3 + "px", border: "none", borderRadius: "6px", fontWeight: 700, fontSize: label.length > 1 ? "13px" : "17px",
        textTransform: "uppercase", background: bg ?? "rgba(120,120,128,.3)", color: bg ? "#fff" : "var(--text)", cursor: "pointer", padding: 0,
      }, on: { click: onClick } }, label);
      ["qwertyuiop", "asdfghjkl", "zxcvbnm"].forEach((letters, r) => {
        const row = h("div", { style: { display: "flex", gap: gap + "px" } });
        if (r === 2) row.append(btn("Enter", key * 1.5 + gap / 2, submit, null, "Enter guess"));
        for (const c of letters) row.append(btn(c, key, () => type(c), best[c] && MARK_COLOR[best[c]]));
        if (r === 2) row.append(btn("⌫", key * 1.5 + gap / 2, del, null, "Delete letter"));
        kb.append(row);
      });
      clear(root).append(h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", alignItems: "center", position: "relative" } },
        h("div", { style: { color: "var(--text2)", fontSize: "14px" } }, `${cap(e.difficulty)} · ${L} letters`),
        grid,
        message && h("div", { style: { whiteSpace: "nowrap", position: "absolute", top: "40px", left: "50%", transform: "translateX(-50%)", background: "var(--text)", color: "var(--bg)", padding: "8px 14px", borderRadius: "10px", fontWeight: 700, zIndex: 5 } }, message),
        kb));
      if (isOver(e)) {
        const s = finalStats ?? getStats(e.difficulty);
        const statBox = (label, v) => h("div", { style: { textAlign: "center", minWidth: "56px" } }, h("div.mono", { style: { fontSize: "24px", fontWeight: 800 } }, String(v)), h("div", { style: { fontSize: "11px", color: "var(--text2)" } }, label));
        overlayCard(root,
          h("h2", isWon(e) ? "You got it!" : "Out of tries"),
          isWon(e) ? h("p", e.guesses.length === 1 ? "In 1 try" : `In ${e.guesses.length} tries`)
            : h("div", { style: { textAlign: "center" } }, h("p", { style: { margin: 0 } }, "The word was"), h("div", { style: { fontSize: "34px", fontWeight: 900, color: TINT } }, e.answer.toUpperCase())),
          h("div", { style: { display: "flex", gap: "12px" } }, statBox("Played", s.played), statBox("Win %", winPercent(s)), statBox("Win Run", s.winRun), statBox("Longest", s.longestWinRun)),
          h("button.btn.prominent", { style: { background: TINT }, on: { click: async () => {
            words ??= await loadWords();
            const pool = words.answers[LENGTH[e.difficulty]];
            start({ difficulty: e.difficulty, answer: pool[Math.floor(Math.random() * pool.length)], guesses: [], current: "" });
          } } }, "Play Again"),
          h("button.btn", { on: { click: () => ctx.back() } }, "Back to Library")).classList.add("clear");
      }
    }

    function render() { if (engine) playing(); else setup(); }
    render();
  },
};
