# Mutation Log (Brotato, Primal Dread)

Adds a **Mutations** tab (green flask icon) next to PRIMARY / SECONDARY in the
stats panel. It appears on every screen that has that panel: the shop, the
level-up screen after a wave, the pause menu and the end-of-run screen.

Each mutation of the run is listed, newest first:

- **Lost a malus**: which item mutated and the removed negative effect (struck through)
- **Tumor gained**: the effect that was copied onto the Tumor
- **A → B**: better-tier replacement (Variant-style mutations)
- **Tumor grew**: a mutation with nothing to mutate (only the -1 Evolution)

Each row shows the wave and the trigger (End of wave / Bought / Crate).
Rows from the current wave are tagged NEW. The log is saved with the run,
so it survives quitting and resuming, and "retry wave" rolls it back too.

Co-op: each player's stats carousel gets an extra MUTATIONS page after
SECONDARY (switch pages with the arrows or L1/R1), showing that player's mutations.

Gamepad: R1 moves one tab right, L1 one tab left (Primary, Secondary, Mutations, wrapping around); the right stick scrolls.

## Files
- `extensions/singletons/run_data.gd` hooks `RunData.mutate_item()` and `_add_mutation_to_tumor()`
- `extensions/ui/menus/shop/stats_container.gd` adds the tab and the list

Built against Brotato 1.2.0.3 / ModLoader 6.3.0.
