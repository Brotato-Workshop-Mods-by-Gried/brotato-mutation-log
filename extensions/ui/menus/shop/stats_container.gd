extends "res://ui/menus/shop/stats_container.gd"

# Adds a third "Mutations" tab next to PRIMARY / SECONDARY.
# StatsContainer is shared by the shop, the level-up screen, the pause menu
# and the end-of-run screen, so the tab shows up on all of them.
#
# Standalone mode only: mod_main.gd installs this extension when Tab Manager
# (GriEd-TabManager) is NOT installed. With Tab Manager, mod_main.gd registers
# the tab there instead and this file isn't used. The list itself is drawn by
# mml_log_view.gd in both cases.

const MML_TAB := 2
const MML_TAB_ICON := "res://items/consumables/mutation_fruit/mutation_fruit.png"  # the mutagen flask
# The flask only fills x 20-63 / y 9-76 of its 80x80 image: crop the empty border
# so it can be drawn large on the tab.
const MML_TAB_ICON_REGION := Rect2(18, 7, 47, 71)
const MML_TAB_ICON_PADDING := 3  # px between the flask and the tab button's edge
const MML_TAB_MIN_FONT_SIZE := 16  # Primary / Secondary never shrink below this when auto-fitting
const MML_LOG_VIEW := "res://mods-unpacked/GriEd-MutationLog/mml_log_view.gd"
const MML_STICK_SCROLL_SPEED := 900.0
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
var _mml_view = null   # mml_log_view.gd instance, draws the list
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
	# Evolution on for the run being shown (game 1.2.0.5+ has a switch for it).
	return RunData.has_method("mml_is_evolution_active") and RunData.mml_is_evolution_active()


# --- UI construction ---------------------------------------------------------

func _mml_build_ui() -> void:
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


# --- List -------------------------------------------------------------------

func _mml_refresh() -> void:
	_mml_dirty = false
	if _mml_view == null:
		_mml_view = load(MML_LOG_VIEW).new()
	_mml_view.fill(_mml_list, _mml_player_index)
