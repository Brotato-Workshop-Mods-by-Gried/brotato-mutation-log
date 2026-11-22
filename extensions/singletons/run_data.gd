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
						mml_mutation_log[i].push_back(e)

	mml_seen_counts = [0, 0, 0, 0]
	var saved_seen = state.get(MML_SEEN_STATE_KEY, null)
	for i in mml_seen_counts.size():
		if saved_seen is Array and i < saved_seen.size():
			mml_seen_counts[i] = int(saved_seen[i])
		else:
			# Save from before 1.0.4: treat everything already logged as seen.
			mml_seen_counts[i] = mml_mutation_log[i].size()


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
	_mml_pending = {"tumor_called": false, "copied": "", "copied_sign": -1}

	var result = .mutate_item(item_to_mutate, player_index)

	var pending: Dictionary = _mml_pending
	_mml_pending = outer_pending

	var dlc_data = ItemService.get_dlc_data_by_id("primal_dread")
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
	elif result != null and not is_tumor_result and result.mutation_removed_effects.size() > source_removed:
		entry.kind = "removed"
		_mml_set_effect(entry, result.mutation_removed_effects.back(), player_index)
	elif pending.copied != "":
		entry.kind = "copied"
		entry.effect = pending.copied
		entry.effect_sign = pending.copied_sign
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

	return ._add_mutation_to_tumor(copied_effect, player_index, dlc_data)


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
	}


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
