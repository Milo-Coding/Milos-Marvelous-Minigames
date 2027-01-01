// The single place games are registered. Order here is the order in the Library.
import { bests, cap, clockText, plural, prefs, records, times } from "./core/store.js";
import { levels } from "./core/levels.js";

// How far the player has come, for the card; the tagline shows before there is
// any progress.
const best = (unit, keys) => (id) => {
  const top = bests.top(id, keys);
  return top ? "Best " + (unit ? plural(top, unit) : top.toLocaleString()) : null;
};
const levelsDone = (id) => {
  const p = levels.load(id), newest = levels.newest(p);
  return newest > 1 ? `Level ${newest} · ${levels.totalStars(p)} ★` : null;
};

/** For board games: wins on the strongest AI Level beaten so far. */
const wins = (id) => {
  const level = ["hard", "medium", "easy"].find((l) => records.get(id, l).won);
  return level ? `${cap(level)}: ${records.get(id, level).won} won` : null;
};
/** The fastest time on the hardest difficulty solved. */
const sudokuTime = (id) => {
  const d = ["expert", "hard", "medium", "easy"].find((l) => times.fastest(id, l) != null);
  return d ? `${cap(d)} ${clockText(times.fastest(id, d))}` : null;
};
const fastestTime = (id) => (times.fastest(id) ? `Best ${clockText(times.fastest(id))}` : null);
const longestWinRun = (id) => {
  const n = Math.max(0, ...["easy", "medium", "hard"].map((l) => prefs.get(`${id}.stats.${l}`, {}).longestWinRun ?? 0));
  return n ? `Longest Win Run ${n}` : null;
};

export const GAMES = [
  { id: "sudoku", title: "Sudoku", tagline: "Nine of everything", progress: sudokuTime, load: () => import("./games/sudoku.js") },
  { id: "matchThree", title: "Match Three", tagline: "Swap, match, cascade", progress: levelsDone, load: () => import("./games/matchThree.js") },
  { id: "dotsAndBoxes", title: "Dots and Boxes", tagline: "Close boxes, go again", progress: wins, load: () => import("./games/dotsAndBoxes.js") },
  { id: "ticTacToe", title: "Tic Tac Toe", tagline: "Three in a row", progress: wins, load: () => import("./games/ticTacToe.js") },
  { id: "fourInARow", title: "Four in a Row", tagline: "Drop four in a line", progress: wins, load: () => import("./games/fourInARow.js") },
  { id: "mills", title: "Mills", tagline: "Line up, take a piece", progress: wins, load: () => import("./games/mills.js") },
  { id: "grillSort", title: "Grill Sort", tagline: "Sort dinner in time", progress: levelsDone, load: () => import("./games/grillSort.js") },
  { id: "antArt", title: "Ant Art", tagline: "Peel pictures, ant by ant", progress: levelsDone, load: () => import("./games/antArt.js") },
  { id: "jamBuster", title: "Jam Buster", tagline: "Unjam the lot", progress: levelsDone, load: () => import("./games/jamBuster.js") },
  { id: "paintSort", title: "Paint Sort", tagline: "One color per vial", progress: levelsDone, load: () => import("./games/paintSort.js") },
  { id: "gridBlast", title: "Grid Blast", tagline: "Fit pieces, clear lines", progress: best(), load: () => import("./games/gridBlast.js") },
  { id: "stackFall", title: "Stack Fall", tagline: "Stack tidy, fall fast", progress: best(), load: () => import("./games/stackFall.js") },
  { id: "sandFall", title: "Sand Fall", tagline: "Blocks that crumble", progress: best(null, ["3", "4", "5"]), load: () => import("./games/sandFall.js") },
  { id: "wordGuess", title: "Word Guess", tagline: "Six tries, one word", progress: longestWinRun, load: () => import("./games/wordGuess.js") },
  { id: "gateRush", title: "Gate Rush", tagline: "Grow the squad", progress: best(), load: () => import("./games/gateRush.js") },
  { id: "bowRider", title: "Bow Rider", tagline: "Ride out, defend", progress: best("wave"), load: () => import("./games/bowRider.js") },
  { id: "iceSurvive", title: "Ice Survive", tagline: "Last the winter", progress: best("night"), load: () => import("./games/iceSurvive.js") },
  { id: "arenaDraft", title: "Arena Draft", tagline: "Climb to the Champion", progress: best("Rival"), load: () => import("./games/arenaDraft.js") },
  { id: "rushRescue", title: "Rush Rescue", tagline: "Everyone on board", progress: levelsDone, load: () => import("./games/rushRescue.js") },
  { id: "catHatch", title: "Cat Hatch", tagline: "Cats go home", progress: levelsDone, load: () => import("./games/catHatch.js") },
  { id: "rollingFort", title: "Rolling Fort", tagline: "Build it, roll it", progress: best("meter"), load: () => import("./games/rollingFort.js") },
  { id: "coinBounce", title: "Coin Bounce", tagline: "Bounce to a million", progress: fastestTime, load: () => import("./games/coinBounce.js") },
];

/** Bests of games whose rules changed: see GAME_RULES.md, Fair resets. */
export function dropOutdated() {
  bests.keepOne("stackFall");
  bests.keepOne("gridBlast", ["medium"]);
  for (const id of ["rollingFort", "bowRider", "iceSurvive"]) bests.keepOne(id);
  bests.resetIfRulesChanged("sandFall", 3);
  bests.resetIfRulesChanged("gateRush", 3);
  bests.resetIfRulesChanged("arenaDraft", 2);
}
