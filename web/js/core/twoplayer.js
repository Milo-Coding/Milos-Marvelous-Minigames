// The screens and session every two-player board game shares: the start
// screen, the player chips and turn status above the board, the computer's
// turns, the save, the record against the computer, and the end card.
//
// An engine is a set of pure functions over a JSON-serializable state:
//   create(), apply(state, move) -> new state (or null if illegal),
//   currentPlayer(s), isFinished(s), winner(s) (seat or null),
//   hasStarted(s), isAwaitingDecision?(s), ai(state, level, rng) -> move,
//   moveSound?(old, new) -> a sound's name.
// Seat 0 always moves first; who sits in which seat is the session's business.
import { pauseAction, toyButton } from "./menus.js";
import { h, clear, toggle } from "./ui.js";
import { saves, prefs, records, cap } from "./store.js";
import { optionCard, sceneView, startView, toyPicker } from "./rungame.js";
import { paperScene, woodScene } from "./themes.js";
import { sound } from "./sound.js";
import { makeRng } from "./rng.js";

export const PLAYER_COLORS = ["var(--p1)", "var(--p2)"];
export const PLAYER_HEX = ["#0a84ff", "#ff9500"];

/** What a two-player game is played on. */
export const LOOKS = { wood: { tint: "#9e5724", scene: woodScene }, paper: { tint: "#525ccc", scene: paperScene } };

/**
 * marker(seat, player) draws the piece a seat plays with, in that player's
 * color. score(state, seat) puts points on the chips, in games that keep
 * score. options(redraw) returns choices of the game's own. remake(state)
 * deals a board like the one just played.
 */
export function twoPlayerGame(ctx, { id, look, rules, engine: E, progress, marker, renderBoard, flipsBoard = true, aiDelay = 450,
  makeEngine = () => E.create(), remake = makeEngine, options, score }) {
  const { tint, scene } = look;
  const root = ctx.root;
  const session = {
    state: null,
    opponent: { computer: "medium" },
    player1Seat: 0,
    firstMove: "first",
    thinking: false,
    generation: 0,
    get vsComputer() { return !!this.opponent.computer; },
    playerOfSeat(seat) { return seat === this.player1Seat ? 0 : 1; },
    colorOfSeat(seat) { return PLAYER_COLORS[this.playerOfSeat(seat)]; },
    hexOfSeat(seat) { return PLAYER_HEX[this.playerOfSeat(seat)]; },
    nameOfSeat(seat) {
      const p = this.playerOfSeat(seat);
      return this.vsComputer ? (p === 0 ? "You" : "Computer") : `Player ${p + 1}`;
    },
    get isComputerTurn() {
      const s = this.state;
      if (!this.vsComputer || !s || E.isFinished(s) || E.isAwaitingDecision?.(s)) return false;
      return this.playerOfSeat(E.currentPlayer(s)) === 1;
    },
    get canHumanMove() {
      const s = this.state;
      if (!s || E.isFinished(s) || E.isAwaitingDecision?.(s)) return false;
      return !this.isComputerTurn && !this.thinking;
    },
    play(move) {
      if (!this.canHumanMove) return false;
      const next = E.apply(this.state, move);
      if (!next) return false;
      sound.play(E.moveSound?.(this.state, next) ?? "bump");
      this.state = next;
      persist();
      render();
      startAI();
      return true;
    },
    /** Changes the game outside a move (answering Mills' draw offer). */
    update(change) {
      if (!this.state) return;
      this.state = change(this.state);
      persist();
      render();
      startAI();
    },
    rerender: () => render(),
  };

  let isRecorded = false, resultTimer = 0;
  let flipEachTurn = prefs.get(id + ".flipBoard", false);

  function persist() {
    const s = session.state;
    if (!s) return;
    if (E.isFinished(s)) {
      saves.delete(id);
      if (isRecorded) return;
      isRecorded = true;
      const w = E.winner(s);
      if (session.vsComputer) records.add(id, session.opponent.computer, w == null ? "drawn" : session.playerOfSeat(w) === 0 ? "won" : "lost");
    } else saves.save(id, { engine: s, opponent: session.opponent, player1Seat: session.player1Seat, firstMove: session.firstMove });
  }

  function stopAI() {
    session.generation++;
    session.thinking = false;
  }

  function startAI() {
    if (!session.isComputerTurn || session.thinking) return;
    const gen = session.generation;
    session.thinking = true;
    render();
    setTimeout(() => {
      if (gen !== session.generation) return;
      const move = E.ai(session.state, session.opponent.computer, makeRng());
      if (gen !== session.generation) return;
      session.thinking = false;
      const next = E.apply(session.state, move);
      if (next) {
        sound.play(E.moveSound?.(session.state, next) ?? "bump");
        session.state = next;
      }
      persist();
      render();
      startAI();
    }, aiDelay);
  }

  function begin(state, opponent, firstMove, seat) {
    stopAI();
    clearTimeout(resultTimer);
    playView = null;
    isRecorded = false;
    Object.assign(session, { state, opponent, firstMove, player1Seat: seat });
    persist();
    render();
    startAI();
  }
  const newGame = (state, opponent, fm) => begin(state, opponent, fm, fm === "first" ? 0 : fm === "second" ? 1 : Math.random() < 0.5 ? 0 : 1);
  /** A new game with the same settings. */
  const restart = () => newGame(remake(session.state), session.opponent, session.firstMove);

  function showStart() {
    stopAI();
    clearTimeout(resultTimer);
    session.state = null;
    render();
  }

  const levelText = (level) => { const r = records.text(id, level); return r && `On ${cap(level)}: ${r}`; };

  function setup() {
    ctx.setActions([]);
    const saved = saves.load(id);
    const vsComputer = prefs.get(id + ".vsComputer", true), level = prefs.get(id + ".aiLevel", "medium");
    const who = saved && (saved.opponent.computer ? `vs Computer (${cap(saved.opponent.computer)})` : "2 Players");
    startView(root, { id, tint, rules, scene: sceneView(scene, tint), isCompact: true, saved: saved && `${who} · ${progress(saved.engine)}`,
      onResume: () => begin(saved.engine, saved.opponent, saved.firstMove, saved.player1Seat),
      onPlay: () => newGame(makeEngine(), vsComputer ? { computer: level } : { friend: true }, prefs.get(id + ".firstMove", "first")),
      options: [
        optionCard("Opponent", vsComputer && levelText(level),
          toyPicker(id + ".vsComputer", [{ value: true, label: "Computer" }, { value: false, label: "2 Players" }], true, tint, setup),
          vsComputer ? toyPicker(id + ".aiLevel", ["easy", "medium", "hard"].map((v) => ({ value: v, label: cap(v) })), "medium", tint, setup)
            : h("div", { style: { display: "flex", alignItems: "center", gap: "12px" } }, h("span", { style: { flex: 1 } }, flipsBoard ? "Turn the board to face each player" : "Turn the names to face each player"),
              toggle(flipEachTurn, (v) => { flipEachTurn = v; prefs.set(id + ".flipBoard", v); }))),
        optionCard("Goes First", null, toyPicker(id + ".firstMove", [{ value: "first", label: vsComputer ? "You" : "Player 1" }, { value: "second", label: vsComputer ? "Computer" : "Player 2" }, { value: "random", label: "Coin Flip" }], "first", tint, setup)),
        options?.(setup)] });
  }

  const status = () => {
    const s = session.state;
    if (E.isFinished(s)) return "Game over";
    if (session.isComputerTurn) return "Computer is thinking…";
    if (session.vsComputer) return "Your turn";
    return `${session.nameOfSeat(E.currentPlayer(s))}'s turn`;
  };

  const resultTitle = () => {
    const w = E.winner(session.state);
    if (w == null) return "It's a Draw";
    if (session.vsComputer) return session.playerOfSeat(w) === 0 ? "You Win!" : "Computer Wins";
    return `${session.nameOfSeat(w)} Wins!`;
  };

  // Built once per game, so boards can keep their own DOM between moves.
  let playView = null;

  function chip(seat, s) {
    const active = !E.isFinished(s) && E.currentPlayer(s) === seat;
    return h("div.chip" + (active ? ".on" : ""), { style: { "--c": session.colorOfSeat(seat) } },
      h("span.marker", marker(seat, session.playerOfSeat(seat))), h("span", session.nameOfSeat(seat)), score && h("b.mono", String(score(s, seat))));
  }

  function playing() {
    const s = session.state;
    ctx.setActions(E.isFinished(s) ? [] : [pauseAction({ tint, canPause: () => !!session.state && !E.isFinished(session.state), summary: () => progress(session.state), rules,
      onRestart: restart, restartLosesRun: E.hasStarted(s) })]);
    if (!playView) {
      const chips = h("div.chips"), statusEl = h("div.status");
      const head = h("div.tphead", chips, statusEl), board = h("div.boardwrap"), wrap = h("div.tp", head, board);
      playView = { chips, statusEl, head, board, wrap };
      clear(root).append(sceneView(scene, tint), wrap);
    }
    const v = playView;
    clear(v.chips).append(chip(session.player1Seat, s), chip(1 - session.player1Seat, s));
    v.statusEl.textContent = status();
    const flipped = flipEachTurn && !session.vsComputer && session.playerOfSeat(E.currentPlayer(s)) === 1 && !E.isFinished(s);
    v.wrap.classList.toggle("flipped", flipsBoard && flipped);
    v.head.classList.toggle("flipped", !flipsBoard && flipped);
    renderBoard(v.board, session, s);
    if (E.isFinished(s) && !v.isDone) {
      v.isDone = true;
      resultTimer = setTimeout(endCard, 1100);
    }
  }

  function endCard() {
    const s = session.state, w = E.winner(s);
    if (!s || !root.isConnected) return;
    const close = () => { removeEventListener("hashchange", close); ov.remove(); };
    const go = (fn) => () => { close(); fn(); };
    const ov = h("div.overlay", h("div.toycard", h("h2", resultTitle()),
      score && h("div.bigscore.mono", { style: { color: tint, fontSize: "44px" } }, `${score(s, session.player1Seat)} – ${score(s, 1 - session.player1Seat)}`),
      session.vsComputer && h("p", levelText(session.opponent.computer)),
      toyButton("↺ Play Again", go(restart), { kind: "main", tint }), toyButton("⌂ Done", go(showStart))));
    addEventListener("hashchange", close);
    root.append(ov);
    sound.play(w == null ? "tap" : session.vsComputer && session.playerOfSeat(w) === 1 ? "lose" : "win");
  }

  function render() {
    if (session.state) playing();
    else {
      playView = null;
      setup();
    }
  }

  ctx.onCleanup(() => { persist(); stopAI(); clearTimeout(resultTimer); });
  render();
  return session;
}
