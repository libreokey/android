class_name TileWidget
extends MarginContainer
## Touch-friendly Okey tile or empty rack slot widget with >=48dp ergonomics,
## selection elevation, colorblind markers, 101 risk badges, hint/spotlight highlight,
## and mis-tap-safe drag support.
##
## IMPORTANT: Single tap ONLY selects/elevates a tile (or moves to an empty slot).
## It NEVER discards a tile directly under any control mode.

signal tile_tapped(row: int, col: int, tile_id: int)
signal empty_slot_tapped(row: int, col: int)
signal slot_drop_requested(from_row: int, from_col: int, to_row: int, to_col: int)
signal tile_drag_started(tile_id: int, row: int, col: int, tile_data: Dictionary)
signal tile_drag_ended()

const SLOT_WIDTH_DP := 52.0
const SLOT_HEIGHT_DP := 76.0
const TAP_MAX_MOVE_PX := 18.0
const LIFT_PX := 8

var row: int = 0
var col: int = 0
var tile_data: Dictionary = {}
var is_selected: bool = false
var is_multi_selected: bool = false
var is_risky: bool = false
var is_legal_finish: bool = false
var is_hinted: bool = false
var interactive: bool = true
var allow_drag: bool = true

var _card: PanelContainer
var _top_badge_label: Label
var _symbol_label: Label
var _value_label: Label
var _footer_label: Label

var _pointer_down: bool = false
var _press_global_pos: Vector2 = Vector2.ZERO
var _drag_active: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_visual_tree()


func _ready() -> void:
	ThemeManager.apply_min_touch_size(self, SLOT_WIDTH_DP, SLOT_HEIGHT_DP)
	_refresh_visuals()


func configure_slot(
	slot_row: int,
	slot_col: int,
	data: Dictionary,
	selected: bool = false,
	multi_selected: bool = false,
	risky: bool = false,
	legal_finish: bool = false,
	hinted: bool = false,
) -> void:
	row = slot_row
	col = slot_col
	tile_data = data
	is_selected = selected
	is_multi_selected = multi_selected
	is_risky = risky
	is_legal_finish = legal_finish
	is_hinted = hinted
	_refresh_visuals()


func has_tile() -> bool:
	return not tile_data.is_empty() and tile_data.has("id")


func get_tile_id() -> int:
	if not has_tile():
		return -1
	return int(tile_data.get("id", -1))


func _build_visual_tree() -> void:
	_card = PanelContainer.new()
	_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 0)
	_card.add_child(vbox)

	_top_badge_label = Label.new()
	_top_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_badge_label.add_theme_font_size_override("font_size", 10)
	vbox.add_child(_top_badge_label)

	_symbol_label = Label.new()
	_symbol_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_symbol_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_symbol_label.add_theme_font_size_override("font_size", 11)
	vbox.add_child(_symbol_label)

	_value_label = Label.new()
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_value_label.add_theme_font_size_override("font_size", 22)
	vbox.add_child(_value_label)

	_footer_label = Label.new()
	_footer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_label.add_theme_font_size_override("font_size", 10)
	vbox.add_child(_footer_label)


func _refresh_visuals() -> void:
	if _card == null:
		return

	var elevated := has_tile() and (is_selected or is_multi_selected or is_hinted)
	add_theme_constant_override("margin_left", 1)
	add_theme_constant_override("margin_right", 1)
	add_theme_constant_override("margin_top", 0 if elevated else LIFT_PX)
	add_theme_constant_override("margin_bottom", LIFT_PX if elevated else 0)

	if not has_tile():
		_card.add_theme_stylebox_override("panel", ThemeManager.make_empty_slot_stylebox(false))
		_top_badge_label.text = ""
		_symbol_label.text = ""
		_value_label.text = ""
		_footer_label.text = ""
		tooltip_text = ""
		return

	var kind := str(tile_data.get("kind", "numbered"))
	var is_real_okey := bool(tile_data.get("is_real_okey", false))
	var is_false_okey := bool(tile_data.get("is_false_okey", false))

	var color_key := _resolve_display_color()
	var ink_color := ThemeManager.get_tile_color(color_key)
	var symbol := ThemeManager.get_tile_symbol(color_key)

	var border_color := ThemeManager.TILE_BORDER
	var border_width := 2
	if is_hinted:
		border_color = ThemeManager.ACCENT_WARN
		border_width = 4
	elif is_multi_selected:
		border_color = ThemeManager.TILE_MULTI_BORDER
		border_width = 3
	elif is_selected:
		border_color = ThemeManager.TILE_SELECTED_BORDER
		border_width = 3
	elif is_risky:
		border_color = ThemeManager.TILE_RISKY_BORDER
		border_width = 3
	elif is_real_okey:
		border_color = ThemeManager.ACCENT_WARN
		border_width = 3

	var bg_color := Color("#FFF7DC") if is_hinted else ThemeManager.TILE_IVORY
	_card.add_theme_stylebox_override(
		"panel",
		ThemeManager.make_tile_stylebox(border_color, border_width, bg_color),
	)

	if is_hinted and is_multi_selected:
		_top_badge_label.text = "✓★"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.TILE_MULTI_BORDER)
	elif is_hinted:
		_top_badge_label.text = "▼"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
	elif is_multi_selected:
		_top_badge_label.text = "✓"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.TILE_MULTI_BORDER)
	elif is_risky:
		_top_badge_label.text = "! +101"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_ERROR)
	elif is_legal_finish:
		_top_badge_label.text = "★"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	elif is_real_okey:
		_top_badge_label.text = "★"
		_top_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
	else:
		_top_badge_label.text = ""

	_symbol_label.text = symbol
	_symbol_label.add_theme_color_override("font_color", ink_color)

	if kind == "numbered":
		_value_label.text = str(int(tile_data.get("number", 0)))
		_value_label.add_theme_font_size_override("font_size", 22)
		_value_label.add_theme_color_override("font_color", ink_color)
	else:
		_value_label.text = tr("tile.okey_badge")
		_value_label.add_theme_font_size_override("font_size", 11)
		_value_label.add_theme_color_override("font_color", ink_color)

	if is_real_okey:
		_footer_label.text = tr("tile.okey_badge")
		_footer_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
	elif is_false_okey:
		_footer_label.text = tr("tile.false_okey_short")
		_footer_label.add_theme_color_override("font_color", ThemeManager.UI_SURFACE_ELEVATED)
	else:
		_footer_label.text = ""

	tooltip_text = format_tile_label(tile_data)


func _resolve_display_color() -> String:
	var raw_color: Variant = tile_data.get("color", null)
	if raw_color != null and not str(raw_color).is_empty():
		return str(raw_color)
	var effective: Variant = tile_data.get("effective", {})
	if effective is Dictionary and effective.has("color"):
		return str(effective.get("color", "black"))
	return "black"


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pointer_down = true
			_press_global_pos = get_global_mouse_position()
		else:
			if _pointer_down and not _drag_active:
				var release_pos := get_global_mouse_position()
				if release_pos.distance_to(_press_global_pos) <= TAP_MAX_MOVE_PX:
					# Single tap ONLY selects/elevates or moves into empty slot — NEVER discards!
					if has_tile():
						tile_tapped.emit(row, col, get_tile_id())
					else:
						empty_slot_tapped.emit(row, col)
			_pointer_down = false


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not interactive or not allow_drag or not has_tile():
		return null

	_drag_active = true
	var origin := _press_global_pos
	if origin == Vector2.ZERO:
		origin = get_global_mouse_position()

	var preview := _build_drag_preview()
	set_drag_preview(preview)
	tile_drag_started.emit(get_tile_id(), row, col, tile_data)

	return {
		"type": "rack_tile",
		"tile_id": get_tile_id(),
		"row": row,
		"col": col,
		"origin_global_pos": origin,
		"tile_data": tile_data,
	}


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not interactive:
		return false
	if not (data is Dictionary):
		return false
	if str(data.get("type", "")) != "rack_tile":
		return false
	var from_row := int(data.get("row", -1))
	var from_col := int(data.get("col", -1))
	return from_row != row or from_col != col


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not (data is Dictionary):
		return
	var from_row := int(data.get("row", -1))
	var from_col := int(data.get("col", -1))
	if from_row >= 0 and from_col >= 0:
		slot_drop_requested.emit(from_row, from_col, row, col)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _drag_active:
		_drag_active = false
		_pointer_down = false
		tile_drag_ended.emit()


func _build_drag_preview() -> Control:
	var preview := PanelContainer.new()
	preview.custom_minimum_size = Vector2(56, 76)
	var border := ThemeManager.TILE_RISKY_BORDER if is_risky else ThemeManager.TILE_SELECTED_BORDER
	preview.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 3))
	preview.modulate = Color(1.0, 1.0, 1.0, 0.92)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	preview.add_child(vbox)

	var color_key := _resolve_display_color()
	var ink := ThemeManager.get_tile_color(color_key)
	var sym := ThemeManager.get_tile_symbol(color_key)

	if not sym.is_empty():
		var sym_lbl := Label.new()
		sym_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sym_lbl.add_theme_font_size_override("font_size", 11)
		sym_lbl.add_theme_color_override("font_color", ink)
		sym_lbl.text = sym
		vbox.add_child(sym_lbl)

	var num_lbl := Label.new()
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num_lbl.add_theme_color_override("font_color", ink)
	if str(tile_data.get("kind", "numbered")) == "numbered":
		num_lbl.add_theme_font_size_override("font_size", 24)
		num_lbl.text = str(int(tile_data.get("number", 0)))
	else:
		num_lbl.add_theme_font_size_override("font_size", 12)
		num_lbl.text = tr("tile.okey_badge")
	vbox.add_child(num_lbl)

	return preview


## Formats a human-readable localized tile description (e.g., "● Kırmızı 13" or "Sahte Okey").
static func format_tile_label(data: Dictionary) -> String:
	if data.is_empty():
		return "-"
	var kind := str(data.get("kind", "numbered"))
	if kind != "numbered":
		return tr("tile.false_okey")
	var color_key := str(data.get("color", "black"))
	var num := int(data.get("number", 0))
	var color_name := tr("tile.color." + color_key)
	var sym := ThemeManager.get_tile_symbol(color_key)
	var base := "%s %s %d" % [sym, color_name, num] if not sym.is_empty() else "%s %d" % [color_name, num]
	if bool(data.get("is_real_okey", false)):
		return "%s (%s)" % [base, tr("tile.okey_badge")]
	return base
