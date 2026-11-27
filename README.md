# Undrath Loot Rolls

A customizable replacement for Blizzard's Need / Greed / Pass loot roll frames, for WoW **Forever** (Interface 16001).

Two looks, switchable in `/ulr`:

- **Roll Duel** (default): the item name sits on a banner in its quality color, and a cooldown swipe on the icon shows the time left. The top rolls appear as class-colored bars (bar length = roll), with a lane for your own roll. Need and Greed are wide gold and silver buttons; Pass is small and dark. Decided rolls become slim rows with a small bar comparing your roll to the winner's. Right-click a row to dismiss it.
- **Compact**: a dense dark list for raids. Each open roll is two lines: the item, then dark lettered NEED / GREED / PASS keys with the leader and seconds left, over a timer bar in the item's quality color with a tick every 10 seconds. Decided rolls are single lines with a WON / LOST / LEAD column.

Text uses the EllesmereUI global font when EllesmereUI is loaded (toggle "Use EllesmereUI font"), otherwise the interface font. Open-roll icons carry a BoP / BoE / BoU tag, and with **Pawn** loaded a green arrow when Pawn calls the item an upgrade (setting "Mark upgrades (Pawn)").

There are two windows, each movable on its own:

- **Loot Rolls**: open rolls, up to 4 by default, each showing up to 4 players' rolls. Need / Greed / Pass buttons carry their icons.
- **Rolled**: once a roll you chose on closes, it moves here as a row until it's decided. Until you move it, this window sits under Loot Rolls.

- Disenchant and Transmog buttons appear when the game offers them.
- Rows you won glow gold, and rows you lost are greyed out.
- Hover a card to see everyone's roll. Shift-click the icon to link the item.
- Misclick guard: a card's buttons ignore clicks for a moment after the card moves.

With **EllesmereUI** loaded:

- Both windows show in its Unlock Mode (group "Undrath Loot Rolls"), with the sample rolls running so there's something to place.
- In Unlock Mode, Loot Rolls can be width-matched to another element (or matched to), and its cog has a Width box.
- The settings get their own "Undrath Loot Rolls" section in the EllesmereUI panel. `/ulr` opens it there; `/ulr window` still opens the addon's own window.
- The upgrade arrow's bob follows its Relaxed Animations ("Bar & Icon Effects") until you change "Animate upgrade arrow", and moves at its Animation Speed.

## Settings and preview

`/ulr` opens the settings and starts a **live preview** with sample rolls in the real window. Click a sample's buttons to watch a roll play out, and drag the header to move the window. All settings apply immediately:

- **Layout:** scale, the width of each window, how many cards and rows show, button height, grow upward, lock position.
- **Look:** Roll Duel or Compact, how many players' rolls a Roll Duel card shows, background opacity, font size and outline, the EllesmereUI font, the header.
- **Information:** item level and slot, timer seconds, roll count (3/5), Pawn upgrade arrows and their animation, keeping rolls you chose on as rows, how long decided rows stay, and auto-confirming Bind on Pickup rolls.

| Command | |
|---|---|
| `/ulr` | settings + preview (in the EllesmereUI panel when it is loaded) |
| `/ulr window` | the addon's own settings window |
| `/ulr test` | toggle the sample rolls only |
| `/ulr lock` / `/ulr unlock` | lock or unlock dragging |
| `/ulr reset` | default position |
| `/ulr debug` | print what happens to each roll in the chat |

## How it replaces Blizzard's frames

It unregisters `START_LOOT_ROLL` from Blizzard's `GameEvent` dispatch, so `GroupLootFrame`s never open. Frames Blizzard still opens after a `/reload` are made invisible and click-through. Who rolled what comes from `C_LootHistory`. Don't enable FlareUI's "Loot Roll Window" together with this addon.

## Credits

Roll session and loot history handling is adapted from FlareUI's `LootRolls` module (Malkkav, MIT), which is in turn based on ForeverLootRoll (AKIMRX, MIT). See `LICENSE`.
