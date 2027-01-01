// Saves, Bests and remembered settings, all in localStorage.

const PREFIX = "mmm.";

function get(key) {
  try {
    const v = localStorage.getItem(PREFIX + key);
    return v == null ? null : JSON.parse(v);
  } catch {
    return null;
  }
}

function set(key, value) {
  try {
    localStorage.setItem(PREFIX + key, JSON.stringify(value));
  } catch {
    /* storage full or blocked: play on without saving */
  }
}

function remove(key) {
  try {
    localStorage.removeItem(PREFIX + key);
  } catch {}
}

/** Lasting progress that isn't a Save or a Best, such as levels passed. */
export const data = { get, set };

/** One in-progress game per Minigame. */
export const saves = {
  save(gameID, value) { set("save." + gameID, value); },
  load(gameID) { return get("save." + gameID); },
  has(gameID) { return get("save." + gameID) != null; },
  delete(gameID) { remove("save." + gameID); },
};

/** The highest score per Minigame and difficulty. */
export const bests = {
  best(gameID, difficulty) { return get(`${gameID}.best.${difficulty}`) ?? 0; },
  /** The highest on any difficulty. */
  top(gameID) { return Math.max(0, ...DIFFICULTIES.map((d) => this.best(gameID, d))); },
  /** Returns true when the score beats the old Best. */
  record(score, gameID, difficulty) {
    if (score <= this.best(gameID, difficulty)) return false;
    set(`${gameID}.best.${difficulty}`, score);
    return true;
  },
  /** Clears a Minigame's Bests once, when its rules change too much to compare old scores. */
  resetIfRulesChanged(gameID, rules) {
    if ((get(`${gameID}.bestRules`) ?? 0) >= rules) return;
    for (const d of DIFFICULTIES) remove(`${gameID}.best.${d}`);
    set(`${gameID}.bestRules`, rules);
  },
};

/** Remembered settings (difficulty, opponent…), like @AppStorage. */
export const prefs = {
  get(key, fallback) { const v = get("pref." + key); return v == null ? fallback : v; },
  set(key, value) { set("pref." + key, value); },
};

export const DIFFICULTIES = ["easy", "medium", "hard"];
export const cap = (s) => s.charAt(0).toUpperCase() + s.slice(1);
/** "1 row", "2 rows". */
export const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`;

/** "4:05" for a countdown. */
export function clockText(seconds) {
  const s = Math.ceil(seconds);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

export const clone = (o) => (typeof structuredClone === "function" ? structuredClone(o) : JSON.parse(JSON.stringify(o)));
