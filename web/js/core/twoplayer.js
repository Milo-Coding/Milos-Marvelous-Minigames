// The screens and session every two-player board game shares: a setup form
// (resume, opponent, first move, start), the player chips and turn status
// above the board, the computer's turns, the save, and the end card.
//
// An engine is a set of pure functions over a JSON-serializable state:
//   create(), apply(state, move) -> new state (or null if illegal),
//   currentPlayer(s), isFinished(s), winner(s) (seat or null),
//   hasStarted(s), isAwaitingDecision?(s), ai(state, level, rng) -> move.
// Seat 0 always moves first; who sits in which seat is the session's business.
import { pauseAction } from "./menus.js";
import { h, clear, section, segmented, toggle, confirmDestructive, overlayCard } from "./ui.js";
import { saves, prefs, cap } from "./store.js";
import { makeRng } from "./rng.js";

export const PLAYER_COLORS = ["var(--p1)", "var(--p2)"];
export const PLAYER_HEX = ["#0a84ff", "#ff9500"];

export function twoPlayerGame(ctx, { id, title, rules, engine: E, progress, marker, renderBoard, flipsBoard = true, aiDelay = 450,
  makeEngine = () => E.create(), setupExtra, chipContent, endExtra, drawTitle = "It's a Draw", abandonMessage = "This game will be lost." }) {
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

  let pending = saves.load(id);
  let vsComputer = prefs.get(id + ".vsComputer", true);
  let level = prefs.get(id + ".aiLevel", "medium");
  let firstMove = prefs.get(id + ".firstMove", "first");
  let flipEachTurn = prefs.get(id + ".flipBoard", false);

  function persist() {
    const s = session.state;
    if (!s) return;
    if (E.isFinished(s)) saves.delete(id);
    else saves.save(id, { engine: s, opponent: session.opponent, player1Seat: session.player1Seat, firstMove: session.firstMove });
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
      if (next) session.state = next;
      persist();
      render();
      startAI();
    }, aiDelay);
  }

  function newGame(opponent, fm, seat) {
    stopAI();
    pending = null;
    session.opponent = opponent;
    session.firstMove = fm;
    session.player1Seat = seat ?? (fm === "first" ? 0 : fm === "second" ? 1 : (Math.random() < 0.5 ? 0 : 1));
    session.state = session.makeNext ? session.makeNext() : makeEngine();
    session.makeNext = null;
    persist();
    render();
    startAI();
  }

  function abandon() {
    stopAI();
    session.state = null;
    pending = null;
    saves.delete(id);
    render();
  }

  const needsConfirmation = () => {
    const s = session.state ?? pending?.engine;
    return !!s && E.hasStarted(s) && !E.isFinished(s);
  };

  function summary(save) {
    const who = save.opponent.computer ? `vs Computer (${cap(save.opponent.computer)})` : "2 Players";
    return `${who} · ${progress(save.engine)}`;
  }

  function setup() {
    ctx.setActions([]);
    const opponentRow = h("div");
    const drawOpponent = () => {
      clear(opponentRow);
      if (vsComputer) {
        opponentRow.append(h("div.row", segmented(["easy", "medium", "hard"].map((v) => ({ value: v, label: cap(v) })), level,
          (v) => { level = v; prefs.set(id + ".aiLevel", v); })));
      } else {
        opponentRow.append(h("div.row", h("span.grow", "Flip board each turn"),
          toggle(flipEachTurn, (v) => { flipEachTurn = v; prefs.set(id + ".flipBoard", v); drawOpponent(); })));
        if (flipEachTurn) {
          opponentRow.append(h("div.row", h("span.sub", flipsBoard
            ? "The board turns to face whoever's turn it is."
            : "The names and turn label turn to face whoever's turn it is.")));
        }
      }
    };
    drawOpponent();
    const fmFooter = h("div.footer");
    const drawFM = () => {
      fmFooter.textContent = firstMove === "first" ? (vsComputer ? "You go first." : "Player 1 goes first.")
        : firstMove === "second" ? (vsComputer ? "The computer goes first." : "Player 2 goes first.")
          : "A coin flip decides, every game.";
    };
    drawFM();
    const start = async () => {
      if (needsConfirmation() && !(await confirmDestructive("Abandon saved game?", "Start New Game"))) return;
      abandon();
      newGame(vsComputer ? { computer: level } : { friend: true }, firstMove);
    };
    clear(root).append(h("div.form",
      pending && section(null, h("button.row.button", {
        on: { click: () => {
          const s = pending;
          pending = null;
          session.opponent = s.opponent; session.player1Seat = s.player1Seat; session.firstMove = s.firstMove;
          session.state = s.engine;
          render();
          startAI();
        } },
      }, h("div", h("div", { style: { fontWeight: 600 } }, "▶︎ Resume"), h("div.sub", summary(pending))))),
      h("div.section", h("div.header", "Opponent"), h("div.body",
        h("div.row", segmented([{ value: true, label: "Computer" }, { value: false, label: "2 Players" }], vsComputer,
          (v) => { vsComputer = v; prefs.set(id + ".vsComputer", v); drawOpponent(); drawFM(); })),
        opponentRow)),
      h("div.section", h("div.header", "First Move"), h("div.body",
        h("div.row", segmented(["first", "second", "random"].map((v) => ({ value: v, label: cap(v) })), firstMove,
          (v) => { firstMove = v; prefs.set(id + ".firstMove", v); drawFM(); }))), fmFooter),
      setupExtra?.(),
      section(null, h("button.row.button.center", { on: { click: start } }, pending ? "Start New Game" : "Start"), rules)));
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
    if (w == null) return drawTitle;
    if (session.vsComputer) return session.playerOfSeat(w) === 0 ? "You Win!" : "Computer Wins";
    return `${session.nameOfSeat(w)} Wins!`;
  };

  // Built once per game, so boards can keep their own DOM between moves.
  let playView = null;

  function chip(seat, s) {
    const color = session.colorOfSeat(seat);
    const active = !E.isFinished(s) && E.currentPlayer(s) === seat;
    return h("div.chip", {
      style: {
        background: `color-mix(in srgb, ${color} ${active ? 25 : 8}%, transparent)`,
        borderColor: active ? color : "transparent",
      },
    }, chipContent ? chipContent(seat, s) : [h("span.marker", marker(seat, color)), session.nameOfSeat(seat)]);
  }

  function playing() {
    const s = session.state;
    const again = () => { const now = session.state; session.makeNext = session.again?.(now); newGame(session.opponent, session.firstMove); };
    ctx.setActions([
      !E.isFinished(s) && pauseAction({ canPause: () => !!session.state && !E.isFinished(session.state), summary: () => progress(session.state), rules, onRestart: again, restartLosesRun: true }),
      { label: "New Game", onClick: async () => {
        if (needsConfirmation() && !(await confirmDestructive("Abandon current game?", "Abandon Game", abandonMessage))) return;
        abandon();
      } },
    ].filter(Boolean));
    if (!playView) {
      const chips = h("div.chips");
      const statusEl = h("div.status");
      const head = h("div", { style: { display: "flex", flexDirection: "column", gap: "16px", transition: "transform .4s" } }, chips, statusEl);
      const board = h("div.boardwrap");
      const wrap = h("div.tp", head, board);
      playView = { chips, statusEl, head, board, wrap, endCard: null };
      clear(root).append(wrap);
    }
    const v = playView;
    clear(v.chips).append(chip(session.player1Seat, s), chip(1 - session.player1Seat, s));
    v.statusEl.textContent = status();
    v.statusEl.style.color = E.isFinished(s) ? "" : session.colorOfSeat(E.currentPlayer(s));
    const flipped = flipEachTurn && !session.vsComputer && session.playerOfSeat(E.currentPlayer(s)) === 1 && !E.isFinished(s);
    v.wrap.classList.toggle("flipped", flipsBoard && flipped);
    v.head.classList.toggle("flipped", !flipsBoard && flipped);
    renderBoard(v.board, session, s);
    v.endCard?.remove();
    v.endCard = null;
    if (E.isFinished(s)) {
      v.endCard = overlayCard(root,
        h("h2", resultTitle()),
        endExtra?.(s),
        h("button.btn.prominent", { on: { click: again } }, "Play Again"),
        h("button.btn", { on: { click: abandon } }, "Change Settings"));
      v.endCard.classList.add("clear");
    }
  }

  function render() {
    if (session.state) playing();
    else {
      playView = null;
      setup();
    }
  }

  ctx.onCleanup(() => { persist(); stopAI(); });
  render();
  return session;
}
