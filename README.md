# Mutation Log (Brotato, Primal Dread)

Adds a **Mutations** tab (mutagen flask icon) next to PRIMARY / SECONDARY in the
stats panel. It appears on every screen that has that panel: the shop, the
level-up screen after a wave, the pause menu and the end-of-run screen.

The list only shows the **current round**, newest first: when a wave's timer
hits 0, mutations from earlier waves are cleared (crates opened during the
wave that just ended stay), then the mutagen flasks, the level-up screen and
the shop add the new ones. This keeps the list short in late waves.

Entry types:

- **Lost a malus**: which item mutated and the removed negative effect (red, with a thick red strike-through)
- **Tumor gained**: the effect that was copied onto the Tumor, plus the Tumor's total
  before and after (e.g. "Tumor: +2 Range → +3 Range"), or "(new on Tumor)".
  The icons show which item **Mutated** and which item the effect was **Copied** from,
  and a gray line shows the mutation scale: "Copied at 34% · Cog: +4 Engineering".
  Copied effects are shrunk to that percentage; it grows the more negative your
  Evolution is (game 1.2.0.4: about 18% at -1, 45% at -20, 70% at -58,
  100% at -130).
- **A → B**: better-tier replacement (Variant-style mutations). Since game
  1.2.0.5 one of A's effects is also copied onto the Tumor. The row then shows it
  like a "Tumor gained" entry (copied effect, scale, source = A, Tumor before → now)
- **Tumor grew**: a mutation with nothing to mutate (only the -1 Evolution)

Effect lines use the game's positive / negative colors from the settings
(green for e.g. "+2 Range", red for e.g. "-10% Damage").

A green dot (the same one the game puts on freshly mutated items) marks new mutations you haven't looked at yet: on the Mutations
tab (solo) or on the carousel's right arrow (co-op, per player). It disappears
as soon as the list has been on screen; this is saved with the run.

Each row shows the wave and the trigger (End of wave / Bought / Crate).
The list is saved with the run, so it survives quitting and resuming,
and "retry wave" rolls it back too.

Co-op: each player's stats carousel gets an extra MUTATIONS page after
SECONDARY (switch pages with the arrows or L1/R1), showing that player's mutations.

The tab is only shown when **Evolution** is on for the current run (game 1.2.0.5
lets you turn it off in Item Sets; the setting is saved with the run, so a
resumed run keeps its own setting).

Gamepad: R1 moves one tab right, L1 one tab left (Primary, Secondary, Mutations, wrapping around); the right stick scrolls.

## Tab Manager (optional)

Mutation Log works on its own. If **Tab Manager** (`GriEd-TabManager`) is also
installed, the Mutations tab is registered through it instead: it then sits in
the same tab row as other mods' tabs (L1/R1 cycling, `<` `>` scroll arrows when
the row is full, co-op pages), and Tab Manager draws the green dot. The list
itself looks the same either way. Tab Manager is an optional dependency, not a
required one.

## Files
- `mod_main.gd` picks the mode: registers the tab with Tab Manager when it is
  installed, otherwise installs the built-in tab extension
- `mml_log_view.gd` draws the list (used in both modes)
- `extensions/singletons/run_data.gd` hooks `RunData.mutate_item()` and `_add_mutation_to_tumor()`
- `extensions/ui/menus/shop/stats_container.gd` the built-in tab (only without Tab Manager)

Built against Brotato 1.2.0.3 / ModLoader 6.3.0; supports 1.2.0.4, 1.2.0.5 and 1.2.0.6.
