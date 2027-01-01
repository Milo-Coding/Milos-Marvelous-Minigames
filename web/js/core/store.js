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

/** The keys from when every scored game had difficulties. */
const DIFFICULTIES = ["easy", "medium", "hard"];
/** The highest score per Minigame. Most keep one Best, under "run"; a game may
 *  keep several under its own keys. */
export const bests = {
  best(gameID, key = "run") { return get(`${gameID}.best.${key}`) ?? 0; },
  /** The highest under any of the keys. */
  top(gameID, keys = ["run", ...DIFFICULTIES]) { return Math.max(0, ...keys.map((k) => this.best(gameID, k))); },
  /** Returns true when the score beats the old Best. */
  record(score, gameID, key = "run") {
    if (score <= this.best(gameID, key)) return false;
    set(`${gameID}.best.${key}`, score);
    return true;
  },
  /** For a game that dropped its difficulties: the highest of the old Bests
   *  that can still be compared becomes its only Best. */
  keepOne(gameID, difficulties = DIFFICULTIES) {
    this.record(this.top(gameID, difficulties), gameID);
    for (const d of DIFFICULTIES) remove(`${gameID}.best.${d}`);
  },
  /** Clears a Minigame's Bests once, when its rules change too much to compare old scores. */
  resetIfRulesChanged(gameID, rules) {
    if ((get(`${gameID}.bestRules`) ?? 0) >= rules) return;
    for (const d of DIFFICULTIES) remove(`${gameID}.best.${d}`);
    set(`${gameID}.bestRules`, rules);
  },
};

/** Wins, losses and draws against the computer, one record per AI Level. */
export const records = {
  get(gameID, level) { return get(`${gameID}.record.${level}`) ?? { won: 0, lost: 0, drawn: 0 }; },
  /** outcome is "won", "lost" or "drawn". */
  add(gameID, level, outcome) {
    const r = this.get(gameID, level);
    r[outcome]++;
    set(`${gameID}.record.${level}`, r);
  },
  /** "3 won · 5 lost", plus draws once there are any; null before any game. */
  text(gameID, level) {
    const r = this.get(gameID, level);
    return r.won + r.lost + r.drawn ? `${r.won} won · ${r.lost} lost${r.drawn ? ` · ${r.drawn} drawn` : ""}` : null;
  },
};

/** The shortest time, in seconds, for games played against the clock. */
export const times = {
  fastest(gameID, key = "run") { return get(`${gameID}.fastest.${key}`); },
  /** Returns true when the time beats the old one. */
  record(seconds, gameID, key = "run") {
    const old = this.fastest(gameID, key);
    if (old != null && old <= seconds) return false;
    set(`${gameID}.fastest.${key}`, seconds);
    return true;
  },
};

/** Remembered settings (difficulty, opponent…), like @AppStorage. */
export const prefs = {
  get(key, fallback) { const v = get("pref." + key); return v == null ? fallback : v; },
  set(key, value) { set("pref." + key, value); },
};

export const cap = (s) => s.charAt(0).toUpperCase() + s.slice(1);
/** "1 row", "2 rows". */
export const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`;

/** "4:05". */
export function clockText(seconds) {
  const s = Math.ceil(seconds);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

export const clone = (o) => (typeof structuredClone === "function" ? structuredClone(o) : JSON.parse(JSON.stringify(o)));
