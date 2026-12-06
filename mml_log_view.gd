extends Reference

# Draws the Mutation Log list into a VBoxContainer. Shared by both ways the
# mod shows its tab:
# - with Tab Manager installed: mod_main.gd registers a tab and calls fill()
#   from its build / refresh callbacks;
# - standalone: the stats_container.gd extension adds its own tab and calls fill().
#
# Keep a reference to the instance as long as the list is on screen: the
# strike-through lines are redrawn through signals connected to it.

const MML_FONT := "res://resources/fonts/actual/base/font_22.tres"
const MML_ROW_ICON_SIZE := 40
const MML_ICON_COLUMN_WIDTH := 64   # fixed so the text of all rows lines up
const MML_SMALL_FONT_SIZE := 16     # "Mutated" / "Copied" under the icons
const MML_GRAY := Color(0.6, 0.6, 0.6)
const MML_STRIKE_THICKNESS := 4.0  # px; the game uses 3.0 for its own mutation strike-through
const MML_STRIKE_ALPHA := 0.5       # 0 = invisible, 1 = solid; keeps the struck-through text readable
const MML_STRIKE_BORDER_WIDTH := 1  # px, 0 = no border
const MML_STRIKE_BORDER_COLOR := Color(0.3, 0.3, 0.3, 0.95)  # thin dark-gray outline around the line
const MML_STRIKE_CORNER_RADIUS := 3  # px; half the total height (4 + 2x1 border) = fully rounded ends

var _mml_font: Font = null
var _mml_small_font: Font = null
var _mml_color_tag_regex: RegEx = null


func _init() -> void:
	_mml_font = load(MML_FONT)


# Empties `list` and fills it with the current round's mutations of the player.
func fill(list: VBoxContainer, player_index: int) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()

	# The log only holds the current round (pruned at every wave end, see RunData).
	var log_entries: Array = RunData.mml_get_log(player_index)

	var mutant_hex: String = Utils.MUTANT_COLOR.to_html(false)
	list.add_child(_mml_make_label(
		"[center][color=#%s]%d[/color] mutations this round[/center]" % [mutant_hex, log_entries.size()]
	))

	if log_entries.empty():
		list.add_child(_mml_make_label("[center][color=#999999]No mutations this round.[/color][/center]"))
		return

	for i in range(log_entries.size() - 1, -1, -1):
		list.add_child(_mml_make_row(log_entries[i]))


# --- Rows --------------------------------------------------------------------

func _mml_make_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_PASS

	var kind: String = str(entry.get("kind", ""))
	row.add_child(_mml_make_icon_column(entry, kind))

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.mouse_filter = Control.MOUSE_FILTER_PASS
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

	# Game 1.2.0.5+: a better-tier replacement also copies one of the old item's
	# effects onto the Tumor.
	var has_copy: bool = kind == "copied" or _mml_tier_has_copy(entry)
	if kind == "tier" and has_copy:
		var copied_text := _mml_color_effect(str(entry.get("copied_effect", "")), int(entry.get("copied_sign", -1)))
		text_box.add_child(_mml_make_label("[color=#999999]%s gained:[/color] %s" % [tr("ITEM_TUMOR"), copied_text]))

	# "Copied at 34% · Cog: +4 Engineering" (scale and source of the copied effect).
	if has_copy:
		var copy_line := _mml_copy_text(entry)
		if copy_line != "":
			text_box.add_child(_mml_make_label(copy_line))

	# Before -> now of the Tumor line the copied effect merged into.
	if has_copy:
		var tumor_line := _mml_tumor_compare_text(entry)
		if tumor_line != "":
			text_box.add_child(_mml_make_label(tumor_line))
	return row


func _mml_tier_has_copy(entry: Dictionary) -> bool:
	return str(entry.get("kind", "")) == "tier" and str(entry.get("copied_effect", "")) != ""


# Left side of a row. Entries that copied an effect onto the Tumor and know
# its source show
#   [item that mutated]  Mutated     (tier: the replacement item)
#          ↓
#   [item copied from]   Copied      (tier: the replaced item)
# every other entry shows a single icon. The column has a fixed width so the
# text of all rows lines up.
func _mml_make_icon_column(entry: Dictionary, kind: String) -> Control:
	var column := VBoxContainer.new()
	column.rect_min_size.x = MML_ICON_COLUMN_WIDTH
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.alignment = BoxContainer.ALIGN_CENTER
	column.add_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var source_icon := str(entry.get("source_icon", ""))
	var has_copy: bool = kind == "copied" or _mml_tier_has_copy(entry)
	if has_copy and source_icon != "":
		var top_icon: String = str(entry.get("new_icon", "")) if kind == "tier" else str(entry.get("item_icon", ""))
		column.add_child(_mml_make_icon(top_icon))
		column.add_child(_mml_make_small_label("Mutated"))
		var arrow := MMLDownArrow.new()
		arrow.rect_min_size = Vector2(MML_ICON_COLUMN_WIDTH, 18)
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if icon_path != "" and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	return icon


func _mml_make_small_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.align = Label.ALIGN_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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


# --- Texts -------------------------------------------------------------------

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


func _mml_strip_color_tags(bbcode: String) -> String:
	if _mml_color_tag_regex == null:
		_mml_color_tag_regex = RegEx.new()
		var _err = _mml_color_tag_regex.compile("\\[/?color[^\\]]*\\]")
	return _mml_color_tag_regex.sub(bbcode, "", true)


# --- Strike-through of removed maluses ---------------------------------------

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
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _mml_font != null:
		label.add_font_override("normal_font", _mml_font)
		label.add_font_override("bold_font", _mml_font)
	label.bbcode_text = bbcode
	return label
