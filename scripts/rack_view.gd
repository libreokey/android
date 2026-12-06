class_name RackView
extends PanelContainer
## Mobile 2-row Turkish Okey rack (`ıstaka`) renderer supporting:
## - 2x14 (Klasik) and 2x15 (101 Okey) layouts with >=48dp tile slots
## - Single-tap selection & elevation (NEVER discards on single tap!)
## - Drag-and-drop rack rearrangement AND tap-tile-then-tap-empty-slot rearrangement
## - Visual 101 move-guard risk badges (`! +101`) for `işler taş` and non-winning Okeys
## - Hint / tutorial spotlight tile highlights & global rect lookup for SpotlightOverlay
## - Multi-select mode for 101 series/pairs opening

signal tile_selection_changed(tile_id: int, tile_data: Dictionary)
signal multi_selection_changed(tile_ids: Array[int])
signal slot_move_requested(from_row: int, from_col: int, to_row: int, to_col: int)
signal tile_drag_state_changed(is_dragging: bool, tile_id: int, is_risky: bool)

var _scroll: ScrollContainer
var _rows_vbox: VBoxContainer
var _row_containers: Array[HBoxContainer] = []
var _slot_widgets: Array[TileWidget] = []

var _rows: int = 2
var _cols: int = 14
var _slots_data: Array = []
var _risky_ids: Dictionary = {}
var _legal_finish_ids: Dictionary = {}
var _hint_tile_ids: Dictionary = {}
var _interactive: bool = true
var _allow_drag: bool = true

var _selected_tile_id: int = -1
var _selected_slot: Vector2i = Vector2i(-1, -1)
var _multi_select_mode: bool = false
var _multi_selected_ids: Array[int] = []


func _init() -> void:
	_build_layout()


func _ready() -> void:
	_apply_rack_style()


func _build_layout() -> void:
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	add_child(_scroll)

	var center_wrapper := HBoxContainer.new()
	center_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_wrapper.alignment = BoxContainer.ALIGNMENT_CENTER
	_scroll.add_child(center_wrapper)

	_rows_vbox = VBoxContainer.new()
	_rows_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_rows_vbox.add_theme_constant_override("separation", 6)
	center_wrapper.add_child(_rows_vbox)


func _apply_rack_style() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#34241A")
	box.border_color = Color("#5A3E2B")
	box.set_border_width_all(2)
	box.set_corner_radius_all(14)
	box.content_margin_left = 10.0
	box.content_margin_right = 10.0
	box.content_margin_top = 8.0
	box.content_margin_bottom = 8.0
	add_theme_stylebox_override("panel", box)


func set_interactive(enabled: bool) -> void:
	_interactive = enabled
	for widget: TileWidget in _slot_widgets:
		widget.interactive = enabled


func set_allow_drag(enabled: bool) -> void:
	_allow_drag = enabled
	for widget: TileWidget in _slot_widgets:
		widget.allow_drag = enabled


func set_hint_tile_ids(tile_ids: Array[int]) -> void:
	_hint_tile_ids.clear()
	for tid: int in tile_ids:
		if tid >= 0:
			_hint_tile_ids[tid] = true
	_refresh_slot_widgets()


func clear_hint_highlights() -> void:
	if _hint_tile_ids.is_empty():
		return
	_hint_tile_ids.clear()
	_refresh_slot_widgets()


func get_tile_global_rect(tile_id: int) -> Rect2:
	for widget: TileWidget in _slot_widgets:
		if widget.get_tile_id() == tile_id:
			return widget.get_global_rect()
	return Rect2()


func get_tiles_global_rects(tile_ids: Array[int]) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for tid: int in tile_ids:
		var r := get_tile_global_rect(tid)
		if r.size.x > 0.0 and r.size.y > 0.0:
			rects.append(r)
	return rects


func set_multi_select_mode(enabled: bool) -> void:
	if _multi_select_mode == enabled:
		return
	_multi_select_mode = enabled
	_multi_selected_ids.clear()
	if enabled:
		_selected_tile_id = -1
		_selected_slot = Vector2i(-1, -1)
		tile_selection_changed.emit(-1, {})
	multi_selection_changed.emit(_multi_selected_ids.duplicate())
	_refresh_slot_widgets()


func is_multi_select_mode() -> bool:
	return _multi_select_mode


func get_selected_tile_id() -> int:
	return _selected_tile_id


func get_selected_tile_data() -> Dictionary:
	if _selected_tile_id < 0:
		return {}
	for entry: Variant in _slots_data:
		if entry is Dictionary and int(entry.get("id", -1)) == _selected_tile_id:
			return entry
	return {}


func get_multi_selected_ids() -> Array[int]:
	return _multi_selected_ids.duplicate()


func clear_selection() -> void:
	_selected_tile_id = -1
	_selected_slot = Vector2i(-1, -1)
	_multi_selected_ids.clear()
	tile_selection_changed.emit(-1, {})
	multi_selection_changed.emit(_multi_selected_ids.duplicate())
	_refresh_slot_widgets()


func update_rack(
	rack_snapshot: Dictionary,
	risky_reports: Array,
	legal_finish_ids: Array = [],
) -> void:
	var new_rows := int(rack_snapshot.get("rows", 2))
	var new_cols := int(rack_snapshot.get("cols", 14))
	_slots_data = rack_snapshot.get("slots", [])

	_risky_ids.clear()
	for report: Variant in risky_reports:
		if report is Dictionary and not bool(report.get("is_safe", true)):
			_risky_ids[int(report.get("tile_id", -1))] = report

	_legal_finish_ids.clear()
	for tile_id_var: Variant in legal_finish_ids:
		_legal_finish_ids[int(tile_id_var)] = true

	if new_rows != _rows or new_cols != _cols or _slot_widgets.size() != new_rows * new_cols:
		_rows = new_rows
		_cols = new_cols
		_rebuild_grid()

	# Keep selection only if the selected tile is still present on the rack.
	if _selected_tile_id >= 0:
		var found_slot := _find_tile_slot(_selected_tile_id)
		if found_slot.x < 0:
			_selected_tile_id = -1
			_selected_slot = Vector2i(-1, -1)
			tile_selection_changed.emit(-1, {})
		else:
			_selected_slot = found_slot

	# Prune multi-selected tiles that left the rack.
	if not _multi_selected_ids.is_empty():
		var retained: Array[int] = []
		for tid: int in _multi_selected_ids:
			if _find_tile_slot(tid).x >= 0:
				retained.append(tid)
		if retained.size() != _multi_selected_ids.size():
			_multi_selected_ids = retained
			multi_selection_changed.emit(_multi_selected_ids.duplicate())

	_refresh_slot_widgets()


func refresh_theme() -> void:
	_refresh_slot_widgets()


func _rebuild_grid() -> void:
	for child in _rows_vbox.get_children():
		child.queue_free()
	_row_containers.clear()
	_slot_widgets.clear()

	for r in range(_rows):
		var hbox := HBoxContainer.new()
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.add_theme_constant_override("separation", 4)
		_rows_vbox.add_child(hbox)
		_row_containers.append(hbox)

		for c in range(_cols):
			var widget := TileWidget.new()
			widget.interactive = _interactive
			widget.allow_drag = _allow_drag
			widget.tile_tapped.connect(_on_tile_tapped)
			widget.empty_slot_tapped.connect(_on_empty_slot_tapped)
			widget.slot_drop_requested.connect(_on_slot_drop_requested)
			widget.tile_drag_started.connect(_on_tile_drag_started)
			widget.tile_drag_ended.connect(_on_tile_drag_ended)
			hbox.add_child(widget)
			_slot_widgets.append(widget)


func _refresh_slot_widgets() -> void:
	var total := _rows * _cols
	for idx in range(mini(total, _slot_widgets.size())):
		var r := idx / _cols
		var c := idx % _cols
		var entry: Variant = _slots_data[idx] if idx < _slots_data.size() else null
		var data: Dictionary = entry if entry is Dictionary else {}
		var tid := int(data.get("id", -1)) if not data.is_empty() else -1
		var selected := (not _multi_select_mode) and tid >= 0 and tid == _selected_tile_id
		var multi_selected := _multi_select_mode and tid >= 0 and _multi_selected_ids.has(tid)
		var risky := tid >= 0 and _risky_ids.has(tid)
		var legal_finish := tid >= 0 and _legal_finish_ids.has(tid)
		var hinted := tid >= 0 and _hint_tile_ids.has(tid)
		_slot_widgets[idx].configure_slot(
			r,
			c,
			data,
			selected,
			multi_selected,
			risky,
			legal_finish,
			hinted,
		)


func _find_tile_slot(tile_id: int) -> Vector2i:
	for idx in range(_slots_data.size()):
		var entry: Variant = _slots_data[idx]
		if entry is Dictionary and int(entry.get("id", -1)) == tile_id:
			return Vector2i(idx / _cols, idx % _cols)
	return Vector2i(-1, -1)


func _on_tile_tapped(row: int, col: int, tile_id: int) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if _multi_select_mode:
		if _multi_selected_ids.has(tile_id):
			_multi_selected_ids.erase(tile_id)
		else:
			_multi_selected_ids.append(tile_id)
		multi_selection_changed.emit(_multi_selected_ids.duplicate())
		_refresh_slot_widgets()
		return

	# Toggle selection/elevation — NEVER discards on single tap!
	if _selected_tile_id == tile_id:
		_selected_tile_id = -1
		_selected_slot = Vector2i(-1, -1)
		tile_selection_changed.emit(-1, {})
	else:
		_selected_tile_id = tile_id
		_selected_slot = Vector2i(row, col)
		tile_selection_changed.emit(tile_id, get_selected_tile_data())
	_refresh_slot_widgets()


func _on_empty_slot_tapped(row: int, col: int) -> void:
	if _multi_select_mode or _selected_tile_id < 0 or _selected_slot.x < 0:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	var from_row := _selected_slot.x
	var from_col := _selected_slot.y
	_selected_tile_id = -1
	_selected_slot = Vector2i(-1, -1)
	tile_selection_changed.emit(-1, {})
	slot_move_requested.emit(from_row, from_col, row, col)


func _on_slot_drop_requested(from_row: int, from_col: int, to_row: int, to_col: int) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	slot_move_requested.emit(from_row, from_col, to_row, to_col)


func _on_tile_drag_started(tile_id: int, row: int, col: int, tile_data: Dictionary) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_tile_id = tile_id
	_selected_slot = Vector2i(row, col)
	tile_selection_changed.emit(tile_id, tile_data)
	_refresh_slot_widgets()
	tile_drag_state_changed.emit(true, tile_id, _risky_ids.has(tile_id))


func _on_tile_drag_ended() -> void:
	tile_drag_state_changed.emit(false, -1, false)
