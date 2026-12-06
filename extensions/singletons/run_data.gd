extends "res://singletons/run_data.gd"

# Records mutations as plain dictionaries (strings / ints only) so the log can
# ride along in RunData.get_state() and be written into the run save untouched.
#
# Entry keys:
#   wave       int     wave the mutation happened in
#   trigger    String  "wave_end" | "shop" | "crate"
#   kind       String  "removed" | "copied" | "tier" | "tumor_only"
#   item_name  String  translation key of the item that mutated
#   item_icon  String  res:// path of its icon
#   new_name   String  (tier) translation key of the replacement item
#   new_icon   String  (tier) icon path of the replacement item
#   effect     String  bbcode text of the removed / copied effect
#   effect_sign int    Effect.Sign of that effect (POSITIVE / NEGATIVE / ...), -1 if none
#   copied_effect String (tier, game 1.2.0.5+) effect of the replaced item copied onto the Tumor, "" if none
#   copied_sign  int     (tier) Effect.Sign of copied_effect, -1 if none
#   tumor_before String (copied / tier) the Tumor's matching line before the merge, "" if the effect is new on it
#   tumor_after  String (copied / tier) the Tumor's matching line after the merge
#   tumor_after_sign int Effect.Sign of tumor_after
#   copy_scale   int     (copied / tier) mutation scale in %, applied to the copied value; -1 if unknown
#   source_name  String  (copied / tier) translation key of the item the effect was copied from
#   source_icon  String  (copied / tier) icon path of that item
#   source_effect String (copied / tier) that item's original effect text
# For "copied" the Tumor's new effect is in effect / effect_sign. For "tier"
# those hold the malus the replacement lost, so its Tumor copy uses copied_effect.

signal mml_mutation_logged(player_index)
signal mml_seen_changed(player_index)

const MML_STATE_KEY := "mml_mutation_log"
const MML_SEEN_STATE_KEY := "mml_seen_counts"
const MML_TUMOR_ICON := "res://items/all/04_primal_dread/tumor/tumor_icon.png"

var mml_mutation_log: Array = [[], [], [], []]
# How many log entries each player has already looked at (drives the red "new" dot).
var mml_seen_counts: Array = [0, 0, 0, 0]
var _mml_trigger: String = ""
var _mml_pending = null


# Evolution on for THIS run. Since game 1.2.0.5 players can turn Evolution off
# in Item Sets. The run takes a snapshot of the switches when it starts and
# keeps it in the save (active_dlc_stats), so a resumed run keeps its own
# setting even if the menu changed since. Without Evolution nothing can mutate.
func mml_is_evolution_active() -> bool:
	var run_stats = get("active_dlc_stats")        # game 1.2.0.5+
	if run_stats is Array:
		return run_stats.has("evolution")          # [] = all switches off
	# Game 1.2.0.4: no switch, the DLC decides (the run's ids first).
	var ids = get("active_update_data_ids")
	if ids is Array and not ids.empty():
		return "primal_dread" in ids
	return "primal_dread" in ProgressData.active_update_data


func mml_get_log(player_index: int) -> Array:
	if player_index < 0 or player_index >= mml_mutation_log.size():
		return []
	return mml_mutation_log[player_index]


func mml_get_unseen_count(player_index: int) -> int:
	if player_index < 0 or player_index >= mml_seen_counts.size():
		return 0
	return int(max(0, mml_get_log(player_index).size() - int(mml_seen_counts[player_index])))


func mml_mark_seen(player_index: int) -> void:
	if player_index < 0 or player_index >= mml_seen_counts.size():
		return
	var size: int = mml_get_log(player_index).size()
	if int(mml_seen_counts[player_index]) == size:
		return
	mml_seen_counts[player_index] = size
	emit_signal("mml_seen_changed", player_index)


# --- Run lifecycle -----------------------------------------------------------

func reset(restart: bool = false) -> void:
	.reset(restart)
	mml_mutation_log = [[], [], [], []]
	mml_seen_counts = [0, 0, 0, 0]
	_mml_emit_all_changed()


func get_state() -> Dictionary:
	var state: Dictionary = .get_state()
	state[MML_STATE_KEY] = mml_mutation_log.duplicate(true)
	state[MML_SEEN_STATE_KEY] = mml_seen_counts.duplicate()
	return state


func resume_from_state(state: Dictionary) -> void:
	.resume_from_state(state)
	mml_mutation_log = [[], [], [], []]
	if state.has(MML_STATE_KEY) and state[MML_STATE_KEY] is Array:
		var saved: Array = state[MML_STATE_KEY]
		for i in min(saved.size(), mml_mutation_log.size()):
			if saved[i] is Array:
				for entry in saved[i]:
					if entry is Dictionary:
						var e: Dictionary = entry.duplicate(true)
						e["wave"] = int(e.get("wave", 0))  # JSON turns ints into floats
						e["effect_sign"] = int(e.get("effect_sign", -1))
						e["copied_sign"] = int(e.get("copied_sign", -1))
						e["tumor_after_sign"] = int(e.get("tumor_after_sign", -1))
						e["copy_scale"] = int(e.get("copy_scale", -1))
						mml_mutation_log[i].push_back(e)

	mml_seen_counts = [0, 0, 0, 0]
	var saved_seen = state.get(MML_SEEN_STATE_KEY, null)
	for i in mml_seen_counts.size():
		if saved_seen is Array and i < saved_seen.size():
			mml_seen_counts[i] = int(saved_seen[i])
		else:
			# Save from before 1.0.4: treat everything already logged as seen.
			mml_seen_counts[i] = mml_mutation_log[i].size()
	_mml_emit_all_changed()


# The whole log was replaced (new run, resumed run, retried wave): lets open
# lists and "new" dots catch up.
func _mml_emit_all_changed() -> void:
	for player_index in mml_mutation_log.size():
		emit_signal("mml_mutation_logged", player_index)
		emit_signal("mml_seen_changed", player_index)


# --- Trigger context ---------------------------------------------------------

func on_wave_end() -> void:
	# New round: the list only covers "end of last wave -> end of this wave".
	# Drop everything from earlier waves, but keep what happened during the wave
	# that just ended (crates); the flask / end-of-wave mutations follow below.
	_mml_prune_to_wave(int(current_wave))
	_mml_trigger = "wave_end"
	.on_wave_end()
	_mml_trigger = ""


func _mml_prune_to_wave(wave: int) -> void:
	for player_index in mml_mutation_log.size():
		var kept := []
		for entry in mml_mutation_log[player_index]:
			if int(entry.get("wave", -1)) == wave:
				kept.push_back(entry)
		var removed: int = mml_mutation_log[player_index].size() - kept.size()
		if removed == 0:
			continue
		mml_mutation_log[player_index] = kept
		# Removed entries are the oldest ones, at the front of the list.
		mml_seen_counts[player_index] = int(max(0, int(mml_seen_counts[player_index]) - removed))
		emit_signal("mml_mutation_logged", player_index)  # lets open lists refresh
		emit_signal("mml_seen_changed", player_index)


func try_mutate_item_on_equip(item: ItemParentData, player_index: int):
	var previous := _mml_trigger
	_mml_trigger = _mml_equip_trigger()
	var result = .try_mutate_item_on_equip(item, player_index)
	_mml_trigger = previous
	return result


func _mml_equip_trigger() -> String:
	var scene = get_tree().current_scene if is_inside_tree() else null
	if scene != null and "shop" in scene.filename.to_lower():
		return "shop"
	return "crate"


# --- Mutation hooks ----------------------------------------------------------

func mutate_item(item_to_mutate: ItemParentData, player_index: int):
	if item_to_mutate == null:
		return .mutate_item(item_to_mutate, player_index)

	var source_id: String = item_to_mutate.my_id
	var source_name: String = item_to_mutate.name
	var source_icon: String = _mml_icon_path(item_to_mutate)
	var source_removed: int = item_to_mutate.mutation_removed_effects.size()

	var outer_pending = _mml_pending
	var dlc_data = ItemService.get_dlc_data_by_id("primal_dread")
	# Game 1.2.0.5+: a better-tier replacement copies an effect of the replaced
	# item onto the Tumor. That item is no longer in the inventory when the copy
	# reaches the Tumor, so remember it (the object stays valid), and remember
	# the scale from before anything changed: both game paths copy at that scale.
	var scale_before: float = -1.0
	if dlc_data != null and dlc_data.has_method("get_mutation_scale"):
		scale_before = dlc_data.get_mutation_scale(player_index)
	_mml_pending = {"tumor_called": false, "copied": "", "copied_sign": -1, "tumor_before": "", "tumor_after": "", "tumor_after_sign": -1, "copy_scale": -1, "source_name": "", "source_icon": "", "source_effect": "", "source_item": item_to_mutate, "scale_before": scale_before}

	var result = .mutate_item(item_to_mutate, player_index)

	var pending: Dictionary = _mml_pending
	_mml_pending = outer_pending

	if dlc_data == null or not pending.tumor_called:
		return result  # nothing actually mutated (no DLC data)

	var entry := _mml_new_entry(source_name, source_icon)
	var is_tumor_result: bool = result != null and dlc_data.is_tumor(result)

	if result != null and not is_tumor_result and result.my_id != source_id:
		entry.kind = "tier"
		entry.new_name = result.name
		entry.new_icon = _mml_icon_path(result)
		if result.mutation_removed_effects.size() > 0:
			_mml_set_effect(entry, result.mutation_removed_effects.back(), player_index)
		# Game 1.2.0.5+: one of the replaced item's effects went onto the Tumor.
		if pending.copied != "":
			entry.copied_effect = pending.copied
			entry.copied_sign = pending.copied_sign
			_mml_set_copy_details(entry, pending)
	elif result != null and not is_tumor_result and result.mutation_removed_effects.size() > source_removed:
		entry.kind = "removed"
		_mml_set_effect(entry, result.mutation_removed_effects.back(), player_index)
	elif pending.copied != "":
		entry.kind = "copied"
		entry.effect = pending.copied
		entry.effect_sign = pending.copied_sign
		_mml_set_copy_details(entry, pending)
	else:
		entry.kind = "tumor_only"

	_mml_push(entry, player_index)
	return result


func _add_mutation_to_tumor(copied_effect: Effect, player_index: int, dlc_data) -> ItemParentData:
	if _mml_pending != null:
		_mml_pending.tumor_called = true
		if copied_effect != null:
			_mml_pending.copied = _mml_effect_text(copied_effect, player_index)
			_mml_pending.copied_sign = _mml_effect_sign(copied_effect, player_index)
	else:
		# Called directly by mutate_random_item() when no item could mutate
		# (e.g. Variant's end-of-wave mutation): only the Tumor grows.
		var entry := _mml_new_entry("ITEM_TUMOR", MML_TUMOR_ICON)
		entry.kind = "tumor_only"
		_mml_push(entry, player_index)

	# Before -> now: the Tumor's line the copied effect merges into (the game
	# adds the values up, e.g. +2 Range and +1 Range become +3 Range).
	var before: Effect = null
	if _mml_pending != null and copied_effect != null:
		before = _mml_find_tumor_line(copied_effect, player_index, dlc_data)
		_mml_pending.tumor_before = _mml_effect_text(before, player_index) if before != null else ""

		# Scale and source. Use the scale taken before the game mutated anything:
		# a better-tier swap may already have changed Evolution here (old or new
		# item giving Evolution), but the game copied the effect before the swap.
		var base_scale: float = float(_mml_pending.get("scale_before", -1.0))
		var scale: float = _mml_copy_scale(copied_effect, player_index, dlc_data, base_scale)
		if scale >= 0.0:
			_mml_pending.copy_scale = int(round(scale * 100.0))
		var source: Array = _mml_find_copy_source(copied_effect, scale, player_index, dlc_data, _mml_pending.get("source_item"))
		if not source.empty():
			_mml_pending.source_name = source[0].name
			_mml_pending.source_icon = _mml_icon_path(source[0])
			_mml_pending.source_effect = _mml_effect_text(source[1], player_index)

	var new_tumor = ._add_mutation_to_tumor(copied_effect, player_index, dlc_data)

	if _mml_pending != null and copied_effect != null:
		var after: Effect = _mml_find_tumor_line(copied_effect, player_index, dlc_data)
		if after != null:
			_mml_pending.tumor_after = _mml_effect_text(after, player_index)
			_mml_pending.tumor_after_sign = _mml_effect_sign(after, player_index)

	return new_tumor


# Same rules as the DLC's _scale_copied_effect(): value 0 and "unscaled" keys
# are copied at 100%, everything else at get_mutation_scale().
# Since game 1.2.0.4, burn chance effects are scaled through their burn damage
# (even with value 0). That version is recognized by the effect's new
# mutation_source_hash field, so the mod stays correct on 1.2.0.3 as well.
# base_scale: the mutation scale when the copy was made (< 0 = read it now).
func _mml_copy_scale(effect: Effect, player_index: int, dlc_data, base_scale: float = -1.0) -> float:
	if dlc_data == null or not dlc_data.has_method("get_mutation_scale"):
		return -1.0
	if base_scale < 0.0:
		base_scale = dlc_data.get_mutation_scale(player_index)
	var unscaled = dlc_data.get("mutation_unscaled_keys")
	if unscaled is Array and (unscaled.has(effect.key_hash) or unscaled.has(effect.custom_key_hash)):
		return 1.0
	var scales_burning: bool = effect.get("mutation_source_hash") != null and effect is BurnChanceEffect and effect.get("burning_data") != null
	if scales_burning:
		return base_scale
	if effect.value == 0:
		return 1.0
	return base_scale


# The item effect a copied effect came from: [item, effect], or [] if none is found.
# The copy is marked added_by_mutation, which the game's merge check compares,
# so compare against a probe with that flag cleared. If several items match,
# prefer the one whose value, scaled, gives exactly the copied value.
# mutated_item: the item that mutated. It is checked first because a
# better-tier replacement (game 1.2.0.5+) copies from it after it has already
# left the inventory.
func _mml_find_copy_source(copied: Effect, scale: float, player_index: int, dlc_data, mutated_item = null) -> Array:
	# Game 1.2.0.4+: the copy remembers its source as a hash of the source
	# effect's serialized data. An exact match identifies the item for sure.
	# Read with get(): the field doesn't exist on 1.2.0.3 (get() returns null there).
	var source_hash = copied.get("mutation_source_hash")
	if source_hash != null and int(source_hash) != Keys.empty_hash:
		var candidates: Array = []
		if mutated_item is ItemParentData and is_instance_valid(mutated_item):
			candidates.push_back(mutated_item)
		candidates.append_array(get_player_items(player_index))
		for item in candidates:
			if dlc_data != null and dlc_data.is_tumor(item):
				continue
			for effect in item.effects:
				if Keys.generate_hash(to_json(effect.serialize())) == int(source_hash):
					return [item, effect]

	# Older game versions, or the source effect changed since: best match.
	if dlc_data == null or not dlc_data.has_method("_can_merge_tumor_effects"):
		return []
	var probe: Effect = copied.duplicate()
	probe.added_by_mutation = false

	var first_match := []
	for item in get_player_items(player_index):
		if dlc_data.is_tumor(item):
			continue
		for effect in item.effects:
			if effect.added_by_mutation or not dlc_data._can_merge_tumor_effects(effect, probe):
				continue
			if first_match.empty():
				first_match = [item, effect]
			if scale >= 0.0 and _mml_scaled_value(effect.value, scale) == copied.value:
				return [item, effect]
	return first_match


func _mml_scaled_value(value: int, scale: float) -> int:
	if value == 0:
		return 0
	return int(sign(value)) * int(ceil(abs(value) * scale))


# The Tumor effect the game would merge `effect` into (same check as the game's
# add_effect_to_tumor_effects(): first line that _can_merge_tumor_effects()).
func _mml_find_tumor_line(effect: Effect, player_index: int, dlc_data) -> Effect:
	if dlc_data == null or not dlc_data.has_method("_can_merge_tumor_effects"):
		return null
	for item in players_data[player_index].items:
		if not dlc_data.is_tumor(item):
			continue
		for tumor_effect in item.effects:
			if dlc_data._can_merge_tumor_effects(tumor_effect, effect):
				return tumor_effect
		return null
	return null


# --- Helpers -----------------------------------------------------------------

func _mml_new_entry(item_name: String, item_icon: String) -> Dictionary:
	return {
		"wave": int(current_wave),
		"trigger": _mml_trigger if _mml_trigger != "" else "wave_end",
		"kind": "",
		"item_name": item_name,
		"item_icon": item_icon,
		"new_name": "",
		"new_icon": "",
		"effect": "",
		"effect_sign": -1,
		"copied_effect": "",
		"copied_sign": -1,
		"tumor_before": "",
		"tumor_after": "",
		"tumor_after_sign": -1,
		"copy_scale": -1,
		"source_name": "",
		"source_icon": "",
		"source_effect": "",
	}


# Tumor before / after, scale and source of a copied effect.
func _mml_set_copy_details(entry: Dictionary, pending: Dictionary) -> void:
	entry.tumor_before = pending.tumor_before
	entry.tumor_after = pending.tumor_after
	entry.tumor_after_sign = pending.tumor_after_sign
	entry.copy_scale = pending.copy_scale
	entry.source_name = pending.source_name
	entry.source_icon = pending.source_icon
	entry.source_effect = pending.source_effect


func _mml_push(entry: Dictionary, player_index: int) -> void:
	if player_index < 0 or player_index >= mml_mutation_log.size():
		return
	mml_mutation_log[player_index].push_back(entry)
	emit_signal("mml_mutation_logged", player_index)


func _mml_icon_path(item: ItemParentData) -> String:
	if item == null or item.icon == null:
		return ""
	return item.icon.resource_path


func _mml_set_effect(entry: Dictionary, effect: Effect, player_index: int) -> void:
	entry.effect = _mml_effect_text(effect, player_index)
	entry.effect_sign = _mml_effect_sign(effect, player_index)


# Same rule Effect.get_text() uses to color the numbers (first argument's sign).
func _mml_effect_sign(effect: Effect, player_index: int) -> int:
	if effect == null:
		return -1
	var applied = effect.get_applied_value(player_index)
	if typeof(applied) != TYPE_INT and typeof(applied) != TYPE_REAL:
		applied = effect.value
	return effect.get_sign(effect.effect_sign, int(applied))


func _mml_effect_text(effect: Effect, player_index: int) -> String:
	if effect == null:
		return ""
	var text := effect.get_text(player_index)
	if text == "[EMPTY]":
		return ""
	return text
