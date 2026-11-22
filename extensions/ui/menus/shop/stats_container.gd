extends "res://ui/menus/shop/stats_container.gd"

# Adds a third "Mutations" tab next to PRIMARY / SECONDARY.
# StatsContainer is shared by the shop, the level-up screen, the pause menu
# and the end-of-run screen, so the tab shows up on all of them.

const MML_TAB := 2
const MML_TAB_ICON := "res://items/consumables/mutation_fruit/mutation_fruit.png"  # the mutagen flask
# The flask only fills x 20-63 / y 9-76 of its 80x80 image: crop the empty border
# so it can be drawn large on the tab.
const MML_TAB_ICON_REGION := Rect2(18, 7, 47, 71)
const MML_TAB_ICON_PADDING := 3  # px between the flask and the tab button's edge
const MML_TAB_MIN_FONT_SIZE := 16  # Primary / Secondary never shrink below this when auto-fitting
const MML_FONT := "res://resources/fonts/actual/base/font_22.tres"
const MML_ROW_ICON_SIZE := 40
const MML_ICON_COLUMN_WIDTH := 64   # fixed so the text of all rows lines up
const MML_SMALL_FONT_SIZE := 16     # "Mutated" / "Copied" under the icons
const MML_GRAY := Color(0.6, 0.6, 0.6)
const MML_STICK_SCROLL_SPEED := 900.0
const MML_STRIKE_THICKNESS := 4.0  # px; the game uses 3.0 for its own mutation strike-through
const MML_STRIKE_ALPHA := 0.5       # 0 = invisible, 1 = solid; keeps the struck-through text readable
const MML_STRIKE_BORDER_WIDTH := 1  # px, 0 = no border
const MML_STRIKE_BORDER_COLOR := Color(0.3, 0.3, 0.3, 0.95)  # thin dark-gray outline around the line
const MML_STRIKE_CORNER_RADIUS := 3  # px; half the total height (4 + 2x1 border) = fully rounded ends
const MML_BADGE_SIZE := 18  # px, "new mutations" dot
# Same green dot the game shows on freshly mutated items (e.g. the Tumor) in the inventory.
const MML_BADGE_ICON := "res://items/global/recently_mutated_icon.png"

var _mml_tab_button: Button = null
var _mml_tooltip: PanelContainer = null
var _mml_tooltip_label: Label = null
var _mml_fit_width: float = -1.0   # row width the tab labels were last fitted for
var _mml_fit_base_font: Font = null
var _mml_panel: ScrollContainer = null
var _mml_list: VBoxContainer = null
var _mml_font: Font = null
var _mml_small_font: Font = null
var _mml_player_index: int = 0
var _mml_dirty: bool = true
var _mml_scroll_remainder: float = 0.0
# Co-op: the mutations-only StatsContainer this (Secondary) container added to its carousel.
var _mml_companion = null
# Red "new mutations" dot: on the Mutations tab (solo) ...
var _mml_badge: Control = null
# ... or, in co-op, on the carousel's right arrow (set on the Secondary container).
var _mml_carousel = null
var _mml_carousel_page_index: int = -1
var _mml_arrow_badge: Control = null


func _ready() -> void:
	# The base _ready() has already run (Godot 3 calls _ready base-first).
	set_process(false)
	if not _mml_is_enabled():
		return

	_mml_build_ui()

	if RunData.has_signal("mml_mutation_logged"):
		var _err = RunData.connect("mml_mutation_logged", self, "_mml_on_mutation_logged")
	if RunData.has_signal("mml_seen_changed"):
		var _err2 = RunData.connect("mml_seen_changed", self, "_mml_on_seen_changed")

	# Re-apply in case the scene asked for a tab before we existed.
	update_tab(focused_tab)

	# Co-op screens hide the tab buttons and show Primary / Secondary as two
	# separate carousel pages instead. The Secondary one adds a Mutations page.
	# Deferred: the carousel's own _ready() runs after its children's.
	if not show_buttons and focused_tab == Tab.SECONDARY:
		call_deferred("_mml_try_attach_to_carousel")


func _mml_is_enabled() -> bool:
	return "primal_dread" in ProgressData.active_update_data and RunData.has_method("mml_get_log")


# --- UI construction ---------------------------------------------------------

func _mml_build_ui() -> void:
	_mml_font = load(MML_FONT)

	# The tab row (360px) has no room for a third tab next to the game's fixed
	# 150px / 180px buttons. Drop those fixed widths; _mml_fit_tab_labels() sizes
	# them to their text once the row is laid out (shrinking the font only if needed).
	_primary_tab.rect_min_size.x = 0
	_secondary_tab.rect_min_size.x = 0
	_primary_tab.size_flags_horizontal = SIZE_EXPAND_FILL
	_secondary_tab.size_flags_horizontal = SIZE_EXPAND_FILL

	# Copy the Secondary button so it keeps the game's button script, theme and
	# sounds; leave out signal connections (flag 1) so it doesn't switch to Secondary.
	_mml_tab_button = _secondary_tab.duplicate(DUPLICATE_GROUPS | DUPLICATE_SCRIPTS)
	_mml_tab_button.name = "MMLMutationsTab"
	if "unique_name_in_owner" in _mml_tab_button:
		_mml_tab_button.unique_name_in_owner = false
	if _mml_tab_button.has_meta("original_flat"):
		_mml_tab_button.remove_meta("original_flat")
	_mml_tab_button.text = ""
	# Draw the flask as a child filling the button instead of Button.icon,
	# which Godot shrinks to fit inside the button's padding.
	_mml_tab_button.icon = null
	var flask := AtlasTexture.new()
	flask.atlas = load(MML_TAB_ICON)
	flask.region = MML_TAB_ICON_REGION
	var flask_rect := TextureRect.new()
	flask_rect.name = "MMLTabIcon"
	flask_rect.texture = flask
	flask_rect.expand = true
	flask_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	flask_rect.mouse_filter = MOUSE_FILTER_IGNORE
	flask_rect.anchor_right = 1.0
	flask_rect.anchor_bottom = 1.0
	flask_rect.margin_left = MML_TAB_ICON_PADDING
	flask_rect.margin_top = MML_TAB_ICON_PADDING
	flask_rect.margin_right = -MML_TAB_ICON_PADDING
	flask_rect.margin_bottom = -MML_TAB_ICON_PADDING
	_mml_tab_button.add_child(flask_rect)
	_mml_tab_button.rect_min_size = Vector2(52, 0)
	# No engine tooltip: Godot draws those with its default theme (big, wrong font).
	# _mml_build_tab_tooltip() adds a hover label styled like the tab buttons.
	_mml_tab_button.hint_tooltip = ""
	_buttons_container.add_child(_mml_tab_button)
	_mml_badge = _mml_make_badge()
	_mml_tab_button.add_child(_mml_badge)
	_mml_build_tab_tooltip()
	var _err = _mml_tab_button.connect("pressed", self, "_mml_on_tab_pressed")
	var _err_fit = _buttons_container.connect("resized", self, "_mml_fit_tab_labels")
	call_deferred("_mml_fit_tab_labels")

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


# --- Hover label of the Mutations tab ---------------------------------------

const MML_TOOLTIP_TEXT := "Mutation Log"


func _mml_build_tab_tooltip() -> void:
	_mml_tooltip = PanelContainer.new()
	_mml_tooltip.name = "MMLTabTooltip"
	_mml_tooltip.mouse_filter = MOUSE_FILTER_IGNORE
	var style: StyleBox = _secondary_tab.get_stylebox("normal")
	if style != null:
		_mml_tooltip.add_stylebox_override("panel", style.duplicate())

	_mml_tooltip_label = Label.new()
	_mml_tooltip_label.text = MML_TOOLTIP_TEXT
	_mml_tooltip_label.mouse_filter = MOUSE_FILTER_IGNORE
	_mml_tooltip.add_child(_mml_tooltip_label)

	_mml_tooltip.visible = false
	_mml_tab_button.add_child(_mml_tooltip)

	for signal_name in ["mouse_entered", "focus_entered"]:
		var _err = _mml_tab_button.connect(signal_name, self, "_mml_show_tab_tooltip")
	for signal_name in ["mouse_exited", "focus_exited", "pressed", "hide"]:
		var _err = _mml_tab_button.connect(signal_name, self, "_mml_hide_tab_tooltip")


func _mml_show_tab_tooltip() -> void:
	if _mml_tooltip == null or not is_instance_valid(_mml_tooltip):
		return
	# Same font and color as the Secondary button right now (incl. auto-fit).
	_mml_tooltip_label.add_font_override("font", _secondary_tab.get_font("font"))
	_mml_tooltip_label.add_color_override("font_color", _secondary_tab.get_color("font_color"))
	_mml_tooltip.visible = true
	_mml_tooltip.rect_size = _mml_tooltip.get_combined_minimum_size()
	# Below the tab, right-aligned with it so it stays inside the stats panel.
	_mml_tooltip.rect_position = Vector2(_mml_tab_button.rect_size.x - _mml_tooltip.rect_size.x, _mml_tab_button.rect_size.y + 6)
	# Draw above the list that follows the tab row.
	VisualServer.canvas_item_set_z_index(_mml_tooltip.get_canvas_item(), 10)


func _mml_hide_tab_tooltip() -> void:
	if _mml_tooltip != null and is_instance_valid(_mml_tooltip):
		_mml_tooltip.visible = false


# --- Auto-fit of the Primary / Secondary labels ------------------------------

# Measures "PRIMARY" / "SECONDARY" in the current language. If they fit next to
# the Mutations tab they keep the game's font; otherwise the font is reduced one
# point at a time (down to MML_TAB_MIN_FONT_SIZE) until they do.
func _mml_fit_tab_labels() -> void:
	if _mml_tab_button == null or not is_instance_valid(_buttons_container):
		return
	var width: float = _buttons_container.rect_size.x
	if width <= 0.0 or is_equal_approx(width, _mml_fit_width):
		return  # hidden / not laid out yet, or already fitted for this width
	_mml_fit_width = width

	var buttons := [_primary_tab, _secondary_tab]
	if _mml_fit_base_font == null:
		_mml_fit_base_font = _primary_tab.get_font("font")
	var font: Font = _mml_fit_base_font
	if font == null:
		return

	var separation: float = _buttons_container.get_constant("separation")
	var available: float = width - _mml_tab_button.rect_min_size.x - separation * (buttons.size())

	if _mml_tab_labels_width(buttons, font) > available and font is DynamicFont:
		var scaled: DynamicFont = font.duplicate()
		while scaled.size > MML_TAB_MIN_FONT_SIZE and _mml_tab_labels_width(buttons, scaled) > available:
			scaled.size -= 1
		font = scaled

	# Even at the minimum size a very long translation may not fit: then share the
	# available width (text clips, as in the game) so the row never gets wider
	# than the panel, which would re-trigger this fit through "resized".
	var total: float = _mml_tab_labels_width(buttons, font)
	var fit_scale: float = min(1.0, available / total) if total > 0.0 else 1.0

	for button in buttons:
		button.add_font_override("font", font)
		button.rect_min_size.x = floor(_mml_tab_label_width(button, font) * fit_scale)


func _mml_tab_labels_width(buttons: Array, font: Font) -> float:
	var total := 0.0
	for button in buttons:
		total += _mml_tab_label_width(button, font)
	return total


func _mml_tab_label_width(button: Button, font: Font) -> float:
	var padding: float = 0.0
	var style: StyleBox = button.get_stylebox("normal")
	if style != null:
		padding = style.get_minimum_size().x
	return ceil(font.get_string_size(tr(button.text)).x + padding + 2.0)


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
		_mml_sync_seen()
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
	_mml_sync_seen()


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
	if _mml_companion != null and is_instance_valid(_mml_companion):
		_mml_companion.update_player_stats(player_index)
	if _mml_panel == null:
		return
	if player_index != _mml_player_index:
		_mml_player_index = player_index
		_mml_dirty = true
	if _mml_panel.visible:
		_mml_refresh()
	else:
		_mml_dirty = true
	_mml_sync_seen()


func _mml_on_mutation_logged(player_index: int) -> void:
	if player_index != _mml_player_index:
		return
	_mml_dirty = true
	if _mml_panel != null and _mml_panel.visible:
		_mml_refresh()
	_mml_sync_seen()


# --- "New mutations" dot -----------------------------------------------------

func _notification(what: int) -> void:
	# Also runs when a parent (screen, carousel page) is shown or hidden.
	if what == NOTIFICATION_VISIBILITY_CHANGED and _mml_panel != null:
		call_deferred("_mml_sync_seen")


func _mml_panel_on_screen() -> bool:
	return _mml_panel != null and is_instance_valid(_mml_panel) and _mml_panel.is_visible_in_tree()


# The list counts as seen whenever it is actually on screen.
func _mml_sync_seen() -> void:
	if _mml_panel == null or not is_instance_valid(self) or not is_inside_tree():
		return
	if _mml_panel_on_screen():
		RunData.mml_mark_seen(_mml_player_index)  # emits mml_seen_changed if anything was new
	_mml_update_badges()


func _mml_on_seen_changed(player_index: int) -> void:
	if player_index == _mml_player_index:
		_mml_update_badges()


func _mml_update_badges() -> void:
	var unseen: bool = RunData.mml_get_unseen_count(_mml_player_index) > 0
	if _mml_badge != null and is_instance_valid(_mml_badge):
		_mml_badge.visible = unseen and show_buttons and not _mml_panel_on_screen()
	if _mml_arrow_badge != null and is_instance_valid(_mml_arrow_badge) and _mml_carousel != null and is_instance_valid(_mml_carousel):
		_mml_arrow_badge.visible = unseen and _mml_carousel.index != _mml_carousel_page_index


func _mml_on_carousel_index_changed(_index: int) -> void:
	if _mml_companion != null and is_instance_valid(_mml_companion):
		_mml_companion.call_deferred("_mml_sync_seen")
	call_deferred("_mml_update_badges")


# The game's "recently mutated" dot, sitting on the parent's top-right corner.
func _mml_make_badge() -> Control:
	var badge := TextureRect.new()
	badge.name = "MMLNewBadge"
	badge.texture = load(MML_BADGE_ICON)
	badge.expand = true
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	badge.anchor_left = 1.0
	badge.anchor_right = 1.0
	badge.anchor_top = 0.0
	badge.anchor_bottom = 0.0
	badge.margin_left = -MML_BADGE_SIZE * 0.75
	badge.margin_right = MML_BADGE_SIZE * 0.25
	badge.margin_top = -MML_BADGE_SIZE * 0.25
	badge.margin_bottom = MML_BADGE_SIZE * 0.75
	badge.visible = false
	return badge


# --- Co-op carousel page -----------------------------------------------------

const MML_STATS_SCENE := "res://ui/menus/shop/stats_container.tscn"
const MML_PAGE_COPY_PROPS := [
	"anchor_left", "anchor_top", "anchor_right", "anchor_bottom",
	"margin_left", "margin_top", "margin_right", "margin_bottom",
	"rect_min_size", "size_flags_horizontal", "size_flags_vertical", "mouse_filter",
]


func _mml_find_carousel():
	var node = get_parent()
	while node != null:
		if node is Carousel:
			return node
		node = node.get_parent()
	return null


func _mml_try_attach_to_carousel() -> void:
	var carousel = _mml_find_carousel()
	if carousel == null or carousel.has_meta("mml_page_added"):
		return
	var content: Node = carousel.get("_content")
	var headings: Node = carousel.get("_headings")
	if content == null or headings == null:
		return

	# The carousel page (direct child of Content) that holds this container.
	var my_page: Control = null
	for child in content.get_children():
		if child == self or child.is_a_parent_of(self):
			my_page = child
			break
	if my_page == null:
		return
	var page_index := my_page.get_index()
	if page_index >= headings.get_child_count():
		return
	carousel.set_meta("mml_page_added", true)

	# Heading: copy of this page's heading label.
	var heading: Control = headings.get_child(page_index).duplicate(DUPLICATE_GROUPS | DUPLICATE_SCRIPTS)
	heading.name = "MMLMutationsLabel"
	if "unique_name_in_owner" in heading:
		heading.unique_name_in_owner = false
	heading.visible = false
	headings.add_child(heading)
	headings.move_child(heading, page_index + 1)

	# Page: same layout as this page, holding a mutations-only StatsContainer.
	var page := CenterContainer.new()
	page.name = "MMLMutationsPage"
	for prop in MML_PAGE_COPY_PROPS:
		page.set(prop, my_page.get(prop))
	page.visible = false

	var panel = load(MML_STATS_SCENE).instance()
	panel.name = "MMLMutationsStatsContainer"
	panel.show_buttons = false
	panel.focused_tab = MML_TAB
	panel.title = "MUTATIONS"
	panel.min_height = min_height
	panel.rect_min_size = rect_min_size
	panel.theme = theme
	panel.self_modulate = self_modulate
	page.add_child(panel)

	content.add_child(page)
	content.move_child(page, page_index + 1)

	_mml_companion = panel
	panel.update_player_stats(_mml_player_index)

	_mml_carousel = carousel
	_mml_carousel_page_index = page.get_index()
	_mml_arrow_badge = _mml_make_badge()
	carousel.arrow_right.add_child(_mml_arrow_badge)
	if not carousel.is_connected("index_changed", self, "_mml_on_carousel_index_changed"):
		var _err = carousel.connect("index_changed", self, "_mml_on_carousel_index_changed")

	# Re-run the carousel's index setter: hides the new page, updates the arrows.
	carousel.index = carousel.index
	_mml_update_badges()


# --- List rendering ----------------------------------------------------------

func _mml_refresh() -> void:
	_mml_dirty = false
	for child in _mml_list.get_children():
		_mml_list.remove_child(child)
		child.queue_free()

	# The log only holds the current round (pruned at every wave end, see RunData).
	var log_entries: Array = RunData.mml_get_log(_mml_player_index)

	var mutant_hex: String = Utils.MUTANT_COLOR.to_html(false)
	_mml_list.add_child(_mml_make_label(
		"[center][color=#%s]%d[/color] mutations this round[/center]" % [mutant_hex, log_entries.size()]
	))

	if log_entries.empty():
		_mml_list.add_child(_mml_make_label("[center][color=#999999]No mutations this round.[/color][/center]"))
		return

	for i in range(log_entries.size() - 1, -1, -1):
		_mml_list.add_child(_mml_make_row(log_entries[i]))


func _mml_make_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_constant_override("separation", 10)
	row.mouse_filter = MOUSE_FILTER_PASS

	var kind: String = str(entry.get("kind", ""))
	row.add_child(_mml_make_icon_column(entry, kind))

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = SIZE_EXPAND_FILL
	text_box.mouse_filter = MOUSE_FILTER_PASS
	text_box.add_constant_override("separation", 0)
	row.add_child(text_box)

	text_box.add_child(_mml_make_label(_mml_entry_text(entry)))

	var effect := str(entry.get("effect", ""))
	if effect != "":
		var effect_sign := _mml_resolve_effect_sign(entry)
		var effect_label := _mml_make_label(_mml_color_effect(effect, effect_sign))
		text_box.add_child(effect_label)
		if kind == "removed" or kind == "tier":
			# A drawn line like the game's own mutation strike-through, but thicker
			# and red, so a removed malus stands out.
			# The line sticks out 2 px left and right of the text; RichTextLabel
			# clips its children by default, which cut off the left border.
			effect_label.rect_clip_content = false
			var _err = effect_label.connect("resized", self, "_mml_draw_strikethrough", [effect_label])
			call_deferred("_mml_draw_strikethrough", effect_label)

	# "Copied at 34% · Cog: +4 Engineering" (scale and source of the copied effect).
	if kind == "copied":
		var copy_line := _mml_copy_text(entry)
		if copy_line != "":
			text_box.add_child(_mml_make_label(copy_line))

	# Before -> now of the Tumor line the copied effect merged into.
	if kind == "copied":
		var tumor_line := _mml_tumor_compare_text(entry)
		if tumor_line != "":
			text_box.add_child(_mml_make_label(tumor_line))
	return row


# Left side of a row. "Tumor gained" entries with a known source show
#   [item that mutated]  Mutated
#          ↓
#   [item copied from]   Copied
# every other entry shows a single icon. The column has a fixed width so the
# text of all rows lines up.
func _mml_make_icon_column(entry: Dictionary, kind: String) -> Control:
	var column := VBoxContainer.new()
	column.rect_min_size.x = MML_ICON_COLUMN_WIDTH
	column.size_flags_vertical = SIZE_SHRINK_CENTER
	column.alignment = BoxContainer.ALIGN_CENTER
	column.add_constant_override("separation", 2)
	column.mouse_filter = MOUSE_FILTER_IGNORE

	var source_icon := str(entry.get("source_icon", ""))
	if kind == "copied" and source_icon != "":
		column.add_child(_mml_make_icon(str(entry.get("item_icon", ""))))
		column.add_child(_mml_make_small_label("Mutated"))
		var arrow := MMLDownArrow.new()
		arrow.rect_min_size = Vector2(MML_ICON_COLUMN_WIDTH, 18)
		arrow.mouse_filter = MOUSE_FILTER_IGNORE
		column.add_child(arrow)
		column.add_child(_mml_make_icon(source_icon))
		column.add_child(_mml_make_small_label("Copied"))
	else:
		var icon_path: String = entry.get("new_icon", "") if kind == "tier" else entry.get("item_icon", "")
		column.add_child(_mml_make_icon(icon_path))
	return column


func _mml_make_icon(icon_path: String) -> TextureRect:
	var icon := TextureRect.new()
	icon.rect_min_size = Vector2(MML_ROW_ICON_SIZE, MML_ROW_ICON_SIZE)
	icon.expand = true
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	if icon_path != "" and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	return icon


func _mml_make_small_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.align = Label.ALIGN_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_color_override("font_color", MML_GRAY)
	if _mml_small_font == null and _mml_font is DynamicFont:
		_mml_small_font = _mml_font.duplicate()
		_mml_small_font.size = MML_SMALL_FONT_SIZE
	if _mml_small_font != null:
		label.add_font_override("font", _mml_small_font)
	return label


# Down arrow between the two icons, drawn so it doesn't depend on a font glyph.
class MMLDownArrow extends Control:
	func _draw() -> void:
		var color := Color(0.63, 0.63, 0.63)
		var cx: float = rect_size.x / 2.0
		var tip: float = rect_size.y
		draw_line(Vector2(cx, 0), Vector2(cx, tip - 6), color, 3.0)
		draw_colored_polygon(PoolVector2Array([Vector2(cx - 7, tip - 8), Vector2(cx + 7, tip - 8), Vector2(cx, tip)]), color)


# "Copied at 34% · Cog: +4 Engineering" in gray; just "Copied at 34%" when the
# source item couldn't be identified; empty for entries logged before 1.0.5.
func _mml_copy_text(entry: Dictionary) -> String:
	var copy_scale := int(entry.get("copy_scale", -1))
	if copy_scale < 0:
		return ""
	var text := "Copied at %d%%" % copy_scale
	var source_name := str(entry.get("source_name", ""))
	if source_name != "":
		text += " · " + tr(source_name)
		var source_effect := _mml_strip_color_tags(str(entry.get("source_effect", "")))
		if source_effect != "":
			text += ": " + source_effect
	return "[color=#999999]%s[/color]" % text


# "Tumor: +2 Range → +3 Range" (old total gray, new total in green / red), or
# "(new on Tumor)" when the Tumor didn't have that effect yet. Empty for entries
# logged before 1.0.4 (no before / after recorded).
func _mml_tumor_compare_text(entry: Dictionary) -> String:
	var after := str(entry.get("tumor_after", ""))
	if after == "":
		return ""
	var tumor_name := tr("ITEM_TUMOR")
	var before := str(entry.get("tumor_before", ""))
	if before == "":
		return "[color=#999999](new on %s)[/color]" % tumor_name
	var now := _mml_color_effect(after, int(entry.get("tumor_after_sign", -1)))
	return "[color=#999999]%s: %s →[/color] %s" % [tumor_name, _mml_strip_color_tags(before), now]


func _mml_entry_text(entry: Dictionary) -> String:
	var mutant_hex: String = Utils.MUTANT_COLOR.to_html(false)
	var wave := int(entry.get("wave", 0))
	var item_name := tr(str(entry.get("item_name", "")))

	var trigger_text := "End of wave"
	match entry.get("trigger", ""):
		"shop": trigger_text = "Bought"
		"crate": trigger_text = "Crate"

	var head := "[color=#999999]Wave %d · %s[/color]" % [wave, trigger_text]

	var body := ""
	match entry.get("kind", ""):
		"removed":
			body = "[b]%s[/b] lost a malus" % item_name
		"copied":
			body = "[b]%s[/b] mutated, [color=#%s]%s[/color] gained" % [item_name, mutant_hex, tr("ITEM_TUMOR")]
		"tier":
			body = "[b]%s[/b] → [b][color=#%s]%s[/color][/b]" % [item_name, mutant_hex, tr(str(entry.get("new_name", "")))]
		_:
			body = "[color=#%s]%s[/color] grew (nothing else changed)" % [mutant_hex, tr("ITEM_TUMOR")]

	return head + "\n" + body


# Good/bad sign of the entry's effect line.
# - A removed effect is always a malus: mutations only remove negative effects
#   (DLC code: _get_removable_negative_effect_indexes), so it is always NEGATIVE.
# - Otherwise use the sign saved at log time (1.0.3+).
# - Entries saved by older versions have no sign: read it from the color the
#   game already put on the numbers in the saved text.
func _mml_resolve_effect_sign(entry: Dictionary) -> int:
	var kind: String = str(entry.get("kind", ""))
	if kind == "removed" or kind == "tier":
		return Effect.Sign.NEGATIVE

	var saved := int(entry.get("effect_sign", -1))
	if saved >= 0:
		return saved

	var effect := str(entry.get("effect", "")).to_lower()
	var pos := effect.find("[color=#" + _mml_sign_color_html(Effect.Sign.POSITIVE).to_lower() + "]")
	var neg := effect.find("[color=#" + _mml_sign_color_html(Effect.Sign.NEGATIVE).to_lower() + "]")
	if pos >= 0 and (neg < 0 or pos < neg):
		return Effect.Sign.POSITIVE
	if neg >= 0:
		return Effect.Sign.NEGATIVE
	return -1


# Positive effects ("+2 Range") are shown fully in the player's positive color,
# negative ones ("-10% Damage") fully in the negative color. Both colors come from
# the game's settings, so colorblind-friendly choices are respected.
# Anything else (neutral, evolution) keeps the game's own per-number coloring.
func _mml_color_effect(effect: String, effect_sign: int) -> String:
	var color := _mml_sign_color_html(effect_sign)
	if color == "":
		return effect
	return "[color=#%s]%s[/color]" % [color, _mml_strip_color_tags(effect)]


func _mml_sign_color_html(effect_sign: int) -> String:
	if effect_sign == Effect.Sign.POSITIVE:
		return str(ProgressData.settings.get("color_positive", Color.green.to_html()))
	if effect_sign == Effect.Sign.NEGATIVE:
		return str(ProgressData.settings.get("color_negative", Color.red.to_html()))
	return ""


var _mml_color_tag_regex: RegEx = null

func _mml_strip_color_tags(bbcode: String) -> String:
	if _mml_color_tag_regex == null:
		_mml_color_tag_regex = RegEx.new()
		var _err = _mml_color_tag_regex.compile("\\[/?color[^\\]]*\\]")
	return _mml_color_tag_regex.sub(bbcode, "", true)


func _mml_draw_strikethrough(label: RichTextLabel) -> void:
	if not is_instance_valid(label) or label.is_queued_for_deletion():
		return

	for child in label.get_children():
		if child.has_meta("mml_strike"):
			label.remove_child(child)
			child.queue_free()

	var font: Font = label.get_font("normal_font")
	var max_width: float = label.rect_size.x
	if font == null or max_width <= 0.0:
		return  # not laid out yet; the "resized" signal calls us again

	var color := Color(_mml_sign_color_html(Effect.Sign.NEGATIVE))
	color.a = MML_STRIKE_ALPHA

	# A Panel with a flat style: semi-transparent red fill + thin gray border.
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = MML_STRIKE_BORDER_COLOR
	style.set_border_width_all(MML_STRIKE_BORDER_WIDTH)
	style.set_corner_radius_all(MML_STRIKE_CORNER_RADIUS)
	style.anti_aliasing = true  # smooth rounded corners
	var line_height: float = font.get_height() + label.get_constant("line_separation")
	# Vertical position: same formula as the game's EffectLine._draw_strikethrough().
	var strike_y: float = font.get_height() / 2.0 - font.get_descent() + 2.0 + 3.0

	var line_index := 0
	for width in _mml_line_widths(label.text, font, max_width):
		var rect := Panel.new()
		rect.set_meta("mml_strike", true)
		rect.add_stylebox_override("panel", style)
		rect.mouse_filter = MOUSE_FILTER_IGNORE
		var height: float = MML_STRIKE_THICKNESS + MML_STRIKE_BORDER_WIDTH * 2
		rect.rect_position = Vector2(-2, line_index * line_height + strike_y - height / 2.0)
		rect.rect_size = Vector2(min(width, max_width) + 4, height)
		label.add_child(rect)
		line_index += 1


# Same word-wrap estimate the game uses for its own strike-through lines.
func _mml_line_widths(plain_text: String, font: Font, max_width: float) -> Array:
	var widths := []
	var current := ""
	for word in plain_text.split(" ", false):
		var candidate: String = word if current == "" else current + " " + word
		if current != "" and font.get_string_size(candidate).x > max_width:
			widths.append(font.get_string_size(current).x)
			current = word
		else:
			current = candidate
	if current != "":
		widths.append(font.get_string_size(current).x)
	return widths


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
