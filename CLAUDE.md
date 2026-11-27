# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Undrath Loot Rolls is a World of Warcraft addon for **WoW Forever** (`## Interface: 16001`) that replaces Blizzard's Need / Greed / Pass loot roll frames. Plain Lua, no libraries, no build step.

## Developing and checking

- There are no tests and no linter. Check syntax with `luac -p *.lua`; `luac` is installed locally (`C:\Users\delwi\AppData\Local\Programs\Lua\bin`).
- The repo is symlinked into the game as `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Undrath_LootRolls`. Edits go live with `/reload` in game. Real behaviour can only be checked in game, so say so instead of claiming a change works.
- In game: `/ulr test` shows sample rolls (the preview), and `/ulr debug` prints each roll's start, item, loot-history match (`bind ...`), close, result and removal to the chat. Ask for that log when roll behaviour looks wrong.
- Optional dependencies (`## OptionalDeps: EllesmereUI, Pawn`) can be read from the AddOns folder above. EllesmereUI there is a junction to `E:\Code\EllesmereUI`.

## Release

Pushing a `v*` tag runs `.github/workflows/release.yml` (BigWigs packager, `.pkgmeta`): it zips the addon as `Undrath_LootRolls` and uploads it to CurseForge. It needs the `CF_API_KEY` secret and `## X-Curse-Project-ID` in `Undrath_LootRolls.toc` (still commented out). `## Version: @project-version@` is filled in by the packager. `CHANGELOG.md` is the manual changelog the packager publishes, so keep it current.

## Architecture

Files load in `.toc` order and share the addon namespace `ns` (also exported as the global `Undrath_LootRolls`). `Core.lua` holds `ns.DEFAULTS`, shared helpers and boot. At `PLAYER_LOGIN` it runs `InitWindow`, `InitRolls`, `InitConfig` and `InitEllesmere`.

**Roll sessions (`Rolls.lua`).** Each `START_LOOT_ROLL` creates a session in `ns.sessions` (by rollID) and `ns.order` (arrival order).
- A session's `status` moves from `rolling` (a card with buttons) to `waiting` (closed, you chose, the result is pending: a row) to `done`. `Settle` then removes it after `db.holdTime`.
- Your choice is `s.pending` until the roll closes, then `s.choice`. A choice of `0` (pass or timeout) hides the roll.
- Results come from `C_LootHistory`. A drop is matched to a session in `Pick` / `Fits` and bound for good in `bound` (`"encounterID:lootListKey"`). Several rolls open at once, or the same item twice, is the hard case: the rules in `Fits` stop one roll taking another's drop. Change them carefully and keep `/ulr debug` output in mind.
- Values from the game can be secret on this client. Read them through `ns.Safe(value)`, which returns nil for values addon code may not read, and `ns.StateType(state)`, which maps a loot-history roll state to a roll type.
- Blizzard's frames: `START_LOOT_ROLL` is unregistered from `GameEvent`, and any `GroupLootFrame` that still opens is made transparent and click-through. Never `Hide()` their container from addon code: that taints the bottom managed frames.
- Preview samples are sessions with `s.sample = true`. They never touch the roll API, and every real-roll path skips them.

**Windows and looks (`Window.lua`, `Duel.lua`, `Compact.lua`).**
- Two windows: `win` (cards for open rolls) and `rwin` (rows for closed rolls).
- `ns.Refresh()` rebuilds both from `ns.order` on every change: frames are taken from per-kind pools, filled, placed and released. Call `ns.Refresh()` after changing session state; don't update frames directly.
- A look registers `ns.LOOKS[name] = { card = { kind, New, Layout, Fill }, row = { ... } }` and builds on the shared parts in `ns.UI`.
- `Fill` links a frame and its session both ways (`f.session`, `s.frame`). `Layout` only reruns when `ns.layoutVersion` changes.

**Settings.**
- Everything reads `ns.db` (the SavedVariable `Undrath_LootRollsDB`) live. `ns.ApplySettings()` bumps the layout version, restyles and refreshes.
- A new setting needs its default in `ns.DEFAULTS` and a control in both settings UIs: `Config.lua` (the addon's own window, `/ulr window`) and `Ellesmere.lua` `BuildPage` (the EllesmereUI panel; `/ulr` opens it when EllesmereUI is loaded).
- A `nil` default means the value is derived until the player sets it. `animateUpgrade` follows EllesmereUI's Relaxed Animations through `ns.UpgradeMotion()`.

**EllesmereUI (`Ellesmere.lua`, optional).**
- Provides Unlock Mode movers with width matching, a plugin settings page, and its global font.
- Animations follow its Relaxed Animations (`EllesmereUI.Motion`): `ns.EuiMotion(category)` reads a category and the Animation Speed.
- Add to its `Motion.setters` list with `list[#list + 1] = fn`, never `table.insert`.
- Its motion rules: nothing that contains text slides, and only text-free textures (like the upgrade arrow) may move.
- Use only its public API. When something is missing, prefer a small upstream PR to `E:\Code\EllesmereUI` over touching underscore-prefixed internals. The Unlock Mode cog's `elementOptions` came from such a PR.

**Pawn (optional).** `ns.CheckUpgrade` calls `PawnShouldItemLinkHaveUpgradeArrow(link, true)`. It returns `nil` both while item data loads and when Pawn is over its time budget, so `nil` means "ask again" (it retries every 0.25 s), not "no".

## Credits

Session and loot-history handling is adapted from FlareUI's `LootRolls` (MIT), itself based on ForeverLootRoll (MIT); see `LICENSE` and the comment at the top of `Rolls.lua`.
