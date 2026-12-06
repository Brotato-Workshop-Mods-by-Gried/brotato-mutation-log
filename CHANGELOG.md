# Changelog

All notable changes to Mutation Log. Newest version first.
Versions match the Git tags (`v1.0.7`, ...) and the Steam Workshop uploads.
Each heading says what kind of update it was: Feature, Fix or First release.

## [1.1.1] - 2026-12-06 – Fix: Game 1.2.0.5 / 1.2.0.6 support

### Fixed
- **Evolution switch (game 1.2.0.5):** the Mutations tab is shown only when
  Evolution is on for the current run. The game saves the setting with the
  run, so a resumed run keeps its tab (or stays without one) even if the
  setting changed in the menu since. Before, the tab was also shown when only
  Primal Dread was on, and with Evolution off it was always empty.
- **Better-tier mutations (game 1.2.0.5):** the game now copies one effect of
  the replaced item onto the Tumor. These rows now show that copy too: "Tumor
  gained: …", the scale and source ("Copied at X% · Old item: effect") and
  the Tumor's total before → now. The icon column shows the new item
  (Mutated) and the replaced item (Copied).
- The scale of a copied effect is taken from before the mutation, so it stays
  right when the swapped items change Evolution.

### Changed
- Manifest: `compatible_game_version` includes 1.2.0.5 and 1.2.0.6.

## [1.1.0] - 2026-11-27 – Feature: Tab Manager support

### Added
- **Tab Manager support:** if [Tab Manager](https://steamcommunity.com/sharedfiles/filedetails/?id=3845451096)
  (`GriEd-TabManager`) is installed, the Mutations tab is added through it
  instead of by Mutation Log itself. It then shares the tab row, L1/R1
  cycling, scroll arrows and co-op pages with tabs from other mods, and the
  green "new mutations" dot is drawn by Tab Manager (also on the row's
  scroll arrows). Without Tab Manager nothing changes: Mutation Log still
  adds its own tab and works on its own.

### Changed
- Tab Manager is listed as an optional dependency in the manifest, so it
  loads first when present. It is not required.
- The list drawing moved from `stats_container.gd` into `mml_log_view.gd`,
  used by both the built-in tab and the Tab Manager tab.

### Fixed
- Running Mutation Log together with Tab Manager no longer breaks L1/R1
  tab cycling (only one of them handles the tab row now).
- The "new mutations" dot updates right away when a run is started, resumed
  or a wave is retried.

## [1.0.8] - 2026-11-23 – Fix: Game 1.2.0.4 support

### Fixed
- "Copied at X%" for burn-chance effects: since game 1.2.0.4 the game shrinks
  their burn damage instead of their value. The mod showed 100% for them;
  it now shows the real percentage.

### Changed
- The "Copied" item is now identified exactly, using the source the game
  records for every copied effect since 1.2.0.4. Before, the mod had to guess
  when several items had the same effect. On 1.2.0.3 it still guesses as before.
- Scale examples in the README updated to the new 1.2.0.4 formula
  (100% now at Evolution -130, 70% at about -58).
- Manifest lists 1.2.0.4 as a compatible game version.

## [1.0.7] - 2026-11-22 – Fix: Tab hover label

### Changed
- The Mutations tab's hover label now reads "Mutation Log" and uses the same
  font and panel style as the Primary / Secondary buttons. It replaces Godot's
  default tooltip, which was oversized, used the wrong font and could run past
  the edge of the stats panel.
- The hover label also appears when the tab is selected with a controller.

## [1.0.6] - 2026-11-22 – Feature: Tumor details

### Added
- **Tumor before → now:** "Tumor gained" entries show the Tumor's total for that
  effect before and after the mutation, e.g. "Tumor: +1 Engineering → +3 Engineering",
  or "(new on Tumor)" when the Tumor didn't have that effect yet.
- **Mutated ↓ Copied:** "Tumor gained" entries show two icons: the item the
  mutation rolled on (Mutated) and the item the effect was copied from (Copied).
  These are often different items.
- **Mutation scale:** a gray line such as "Copied at 34% · Cog: +4 Engineering"
  shows how much of the original effect was copied. The percentage depends on
  your Evolution (about 22% at -1, 54% at -20, 100% at -100).

### Changed
- The icon column has a fixed width, so the text of all entries lines up.

### Notes
- Entries logged with older versions don't contain this information and are
  shown as before.

## [1.0.4] - 2026-11-22 – First release

First Workshop release.

### Added
- New **Mutations** tab (mutagen flask icon) next to Primary / Secondary in the
  stats panel: shop, level-up screen, pause menu and end-of-run screen.
- Entry types: "lost a malus", "Tumor gained", better-tier replacement
  ("A → B") and "Tumor grew".
- Each entry shows the wave and the trigger (End of wave, Bought, Crate).
- Effect lines are fully green (positive) or red (negative), using the
  positive / negative colors from the game's settings.
- Removed maluses get a red, semi-transparent, rounded strike-through with a
  thin gray border.
- The list only covers the current round: when the wave timer hits 0, entries
  from earlier waves are cleared (crates from the wave that just ended stay).
- A green dot (the game's "recently mutated" marker) on the tab shows unseen
  mutations; it disappears once the list has been on screen.
- Co-op: each player's stats carousel gets a MUTATIONS page after Secondary,
  with the green dot on the right arrow.
- Controller: R1 / L1 cycle Primary, Secondary and Mutations; the right stick
  scrolls the list.
- Primary / Secondary labels are fitted automatically (smaller font only when
  needed) so they aren't cut off next to the new tab.
- The log and the "seen" state are saved with the run and restored by
  "Retry wave".
