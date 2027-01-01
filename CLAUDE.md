# Milo's Marvelous Minigames

Every game exists twice: Swift in `MiloMinigames/`, plain JavaScript in `web/`. A rule change goes into both.

- `docs/GAME_RULES.md`: the universal rules, and each game's own structure. Read it before designing or changing a game.
- `CONTEXT.md`: the vocabulary. Use its words in code, UI and docs, and update it when a game's rules change.

## Checking work

- Engines are pure Swift. Test them on macOS with `tools/test_engines.sh [filter]`. Don't run `xcodebuild test`: it boots clone simulators that crash.
- Run the app only on the iPhone 15 Pro Max simulator. Debug builds open one game directly with the launch argument `-open <gameID>`.
- The web app is static: serve `web/` (`.claude/launch.json` has the server).

## Generated files

Change the tool, rerun it, and commit what it writes for both apps.

- `tools/make_sounds.swift`: the sound effects
- `tools/make_card_art.swift`: the Library card pictures
