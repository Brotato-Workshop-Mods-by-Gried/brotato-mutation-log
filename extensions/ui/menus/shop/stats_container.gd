extends "res://ui/menus/shop/stats_container.gd"

# Adds a third "Mutations" tab next to PRIMARY / SECONDARY.
# StatsContainer is shared by the shop, the level-up screen, the pause menu
# and the end-of-run screen, so the tab shows up on all of them.

const MML_TAB := 2
const MML_TAB_ICON := "res://items/global/recently_mutated_icon.png"
const MML_FONT := "res://resources/fonts/actual/base/font_22.tres"
const MML_ROW_ICON_SIZE := 40
const MML_STICK_SCROLL_SPEED := 900.0

var _mml_tab_button: Button = null
var _mml_panel: ScrollContainer = null
var _mml_list: VBoxContainer = null
var _mml_font: Font = null
var _mml_player_index: int = 0
var _mml_dirty: bool = true
var _mml_scroll_remainder: float = 0.0


func _ready() -> void:
	# The base _ready() has already run (Godot 3 calls _ready base-first).
	set_process(false)
	if not _mml_is_enabled():
		return

	_mml_build_ui()

	if RunData.has_signal("mml_mutation_logged"):
		var _err = RunData.connect("mml_mutation_logged", self, "_mml_on_mutation_logged")

	# Re-apply in case the scene asked for a tab before we existed.
	update_tab(focused_tab)


func _mml_is_enabled() -> bool:
	return "primal_dread" in ProgressData.active_update_data and RunData.has_method("mml_get_log")


# --- UI construction ---------------------------------------------------------

func _mml_build_ui() -> void:
	_mml_font = load(MML_FONT)

	# The tab row is 360px wide and already full: make room for a square icon tab.
	_primary_tab.rect_min_size.x = 130
	_secondary_tab.rect_min_size.x = 160

	# Copy the Secondary button so it keeps the game's button script, theme and
	# sounds; leave out signal connections (flag 1) so it doesn't switch to Secondary.
	_mml_tab_button = _secondary_tab.duplicate(DUPLICATE_GROUPS | DUPLICATE_SCRIPTS)
	_mml_tab_button.name = "MMLMutationsTab"
	if "unique_name_in_owner" in _mml_tab_button:
		_mml_tab_button.unique_name_in_owner = false
	if _mml_tab_button.has_meta("original_flat"):
		_mml_tab_button.remove_meta("original_flat")
	_mml_tab_button.text = ""
	_mml_tab_button.icon = load(MML_TAB_ICON)
	if "expand_icon" in _mml_tab_button:
		_mml_tab_button.expand_icon = true
	_mml_tab_button.rect_min_size = Vector2(52, 0)
	_mml_tab_button.hint_tooltip = "Mutations"
	_buttons_container.add_child(_mml_tab_button)
	var _err = _mml_tab_button.connect("pressed", self, "_mml_on_tab_pressed")

	_mml_panel = ScrollContainer.new()
	_mml_panel.name = "MMLMutationsPanel"
	_mml_panel.scroll_horizontal_enabled = false
	_mml_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	_mml_panel.size_flags_vertical = SIZE_EXPAND_FILL
	# Same height as the general + primary stats, so switching tabs doesn't resize the panel.
	var height: float = _general_stats.rect_size.y + _primary_stats.rect_size.y + 15
	_mml_panel.rect_min_size.y = height if height > 200 else 560.0
	_mml_panel.hide()

	_mml_list = VBoxContainer.new()
	_mml_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_mml_list.add_constant_override("separation", 10)
	_mml_panel.add_child(_mml_list)

	_primary_stats.get_parent().add_child(_mml_panel)


# --- Tabs --------------------------------------------------------------------

func _mml_on_tab_pressed() -> void:
	update_tab(MML_TAB)


func update_tab(tab: int) -> void:
	if _mml_panel == null:
		.update_tab(tab)
		return

	if tab != MML_TAB:
		_mml_panel.hide()
		_set_flat(_mml_tab_button, false)
		set_process(false)
		.update_tab(tab)
		return

	var focus_owner = get_focus_owner()
	if focus_owner != null and focus_owner.get_parent() == _primary_stats:
		_mml_tab_button.grab_focus()

	focused_tab = tab
	_set_flat(_primary_tab, false)
	_set_flat(_secondary_tab, false)
	_set_flat(_mml_tab_button, true)
	_general_stats.hide()
	_primary_stats.hide()
	_secondary_stats.hide()
	_mml_panel.show()
	set_process(true)

	if _mml_dirty:
		_mml_refresh()

	set_focus_neighbours()


func _input(event: InputEvent) -> void:
	# Tab order (left to right): PRIMARY, SECONDARY, MUTATIONS.
	# rtrigger moves right, ltrigger moves left, both wrap around.
	#
	# The base _input() runs right after this one (Godot 3 calls every script
	# level) and always does PRIMARY -> SECONDARY, anything else -> PRIMARY.
	# It can't be suppressed, so when its result differs from the tab we want,
	# we correct it with a deferred update_tab() once it has run.
	if _mml_panel == null or not show_buttons:
		return
	if not event is InputEventJoypadButton:
		return

	var step := 0
	if event.is_action_pressed("rtrigger"):
		step = 1
	elif event.is_action_pressed("ltrigger"):
		step = -1
	if step == 0:
		return

	var order := [Tab.PRIMARY, Tab.SECONDARY, MML_TAB]
	var index := order.find(focused_tab)
	if index == -1:
		index = 0
	var target: int = order[(index + step + order.size()) % order.size()]
	var base_result: int = Tab.SECONDARY if focused_tab == Tab.PRIMARY else Tab.PRIMARY

	if target != base_result:
		call_deferred("update_tab", target)


func _process(delta: float) -> void:
	# Right stick scrolls the list for gamepad players.
	# Use the game's own helper: it reads the "rjoy_*" input actions, applies the
	# dead zone and handles the remapped device ids used for every controller
	# (and per player in co-op). Polling a raw device/axis does not work here.
	if _mml_panel == null or not _mml_panel.is_visible_in_tree():
		return
	var y: float = Utils.get_player_rjoy_vector(_mml_player_index).y
	if y == 0.0:
		_mml_scroll_remainder = 0.0
		return
	# scroll_vertical is an int: keep the fractional part so slow tilts still move.
	_mml_scroll_remainder += y * MML_STICK_SCROLL_SPEED * delta
	var step := int(_mml_scroll_remainder)
	if step != 0:
		_mml_panel.scroll_vertical += step
		_mml_scroll_remainder -= step


func set_focus_neighbours() -> void:
	.set_focus_neighbours()
	if _mml_tab_button == null:
		return
	var right = _secondary_tab.focus_neighbour_right
	_secondary_tab.focus_neighbour_right = _secondary_tab.get_path_to(_mml_tab_button)
	_mml_tab_button.focus_neighbour_left = _mml_tab_button.get_path_to(_secondary_tab)
	if right != NodePath(""):
		_mml_tab_button.focus_neighbour_right = _mml_tab_button.get_path_to(_secondary_tab.get_node(right))
	_mml_tab_button.focus_neighbour_top = _secondary_tab.focus_neighbour_top


func update_player_stats(player_index: int) -> void:
	.update_player_stats(player_index)
	if _mml_panel == null:
		return
	if player_index != _mml_player_index:
		_mml_player_index = player_index
		_mml_dirty = true
	if _mml_panel.visible:
		_mml_refresh()
	else:
		_mml_dirty = true


func _mml_on_mutation_logged(player_index: int) -> void:
	if player_index != _mml_player_index:
		return
	_mml_dirty = true
	if _mml_panel != null and _mml_panel.visible:
		_mml_refresh()


# --- List rendering ----------------------------------------------------------

func _mml_refresh() -> void:
	_mml_dirty = false
	for child in _mml_list.get_children():
		_mml_list.remove_child(child)
		child.queue_free()

	var log_entries: Array = RunData.mml_get_log(_mml_player_index)
	var this_wave := 0
	for entry in log_entries:
		if int(entry.wave) == int(RunData.current_wave):
			this_wave += 1

	var mutant_hex: String = Utils.MUTANT_COLOR.to_html(false)
	_mml_list.add_child(_mml_make_label(
		"[center][color=#%s]%d[/color] mutations this run · [color=#%s]%d[/color] this wave[/center]"
		% [mutant_hex, log_entries.size(), mutant_hex, this_wave]
	))

	if log_entries.empty():
		_mml_list.add_child(_mml_make_label("[center][color=#999999]No mutations yet.[/color][/center]"))
		return

	for i in range(log_entries.size() - 1, -1, -1):
		_mml_list.add_child(_mml_make_row(log_entries[i]))


func _mml_make_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_constant_override("separation", 10)
	row.mouse_filter = MOUSE_FILTER_PASS

	var icon_path: String = entry.get("new_icon", "") if entry.get("kind", "") == "tier" else entry.get("item_icon", "")
	var icon := TextureRect.new()
	icon.rect_min_size = Vector2(MML_ROW_ICON_SIZE, MML_ROW_ICON_SIZE)
	icon.expand = true
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = SIZE_SHRINK_CENTER
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	if icon_path != "" and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	row.add_child(icon)

	var label := _mml_make_label(_mml_entry_text(entry))
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _mml_entry_text(entry: Dictionary) -> String:
	var mutant_hex: String = Utils.MUTANT_COLOR.to_html(false)
	var wave := int(entry.get("wave", 0))
	var item_name := tr(str(entry.get("item_name", "")))
	var effect := str(entry.get("effect", ""))

	var trigger_text := "End of wave"
	match entry.get("trigger", ""):
		"shop": trigger_text = "Bought"
		"crate": trigger_text = "Crate"

	var head := "[color=#999999]Wave %d · %s[/color]" % [wave, trigger_text]
	if wave == int(RunData.current_wave):
		head += "  [color=#%s]NEW[/color]" % mutant_hex

	var body := ""
	match entry.get("kind", ""):
		"removed":
			body = "[b]%s[/b] lost a malus" % item_name
			if effect != "":
				body += "\n[s]%s[/s]" % effect
		"copied":
			body = "[b]%s[/b] mutated, [color=#%s]%s[/color] gained" % [item_name, mutant_hex, tr("ITEM_TUMOR")]
			if effect != "":
				body += "\n[color=#%s]+[/color] %s" % [mutant_hex, effect]
		"tier":
			body = "[b]%s[/b] → [b][color=#%s]%s[/color][/b]" % [item_name, mutant_hex, tr(str(entry.get("new_name", "")))]
			if effect != "":
				body += "\n[s]%s[/s]" % effect
		_:
			body = "[color=#%s]%s[/color] grew (nothing else changed)" % [mutant_hex, tr("ITEM_TUMOR")]

	return head + "\n" + body


func _mml_make_label(bbcode: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content_height = true
	label.scroll_active = false
	label.mouse_filter = MOUSE_FILTER_PASS
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	if _mml_font != null:
		label.add_font_override("normal_font", _mml_font)
		label.add_font_override("bold_font", _mml_font)
	label.bbcode_text = bbcode
	return label
