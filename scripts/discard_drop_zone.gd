class_name DiscardDropZone
extends PanelContainer
## Dedicated mobile Discard Drop Zone for the `drag_drop` discard flow.
##
## Enforces a minimum drag distance threshold (`>= 56dp` / `>= 64px`) so casual taps
## or brief thumb slips can NEVER trigger an accidental discard.

signal tile_dropped_for_discard(tile_id: int)
signal drag_rejected_short_distance()

const MIN_DRAG_DISTANCE_DP := 56.0
const MIN_DRAG_DISTANCE_FLOOR_PX := 64.0

var drag_discard_enabled: bool = false
var is_dragging_risky: bool = false

var _title_label: Label
var _hint_label: Label
var _visual_state: String = "idle"


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_contents()


func _ready() -> void:
	ThemeManager.apply_min_touch_size(self, 150.0, 92.0)
	set_visual_state("idle")


func min_drag_distance_px() -> float:
	return maxf(MIN_DRAG_DISTANCE_FLOOR_PX, float(ThemeManager.dp_to_px(MIN_DRAG_DISTANCE_DP)))


func set_labels(title_text: String, hint_text: String) -> void:
	if _title_label != null:
		_title_label.text = title_text
	if _hint_label != null:
		_hint_label.text = hint_text


func set_visual_state(state: String) -> void:
	_visual_state = state
	add_theme_stylebox_override("panel", ThemeManager.make_discard_zone_stylebox(state))


func notify_rack_drag_started(risky: bool) -> void:
	is_dragging_risky = risky
	if not drag_discard_enabled:
		return
	set_visual_state("risky" if risky else "drag_ready")


func notify_rack_drag_ended() -> void:
	is_dragging_risky = false
	set_visual_state("idle")


func _build_contents() -> void:
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 4)
	add_child(vbox)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.add_theme_font_size_override("font_size", 15)
	_title_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_PRIMARY)
	vbox.add_child(_title_label)

	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
	vbox.add_child(_hint_label)


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not drag_discard_enabled:
		return false
	if not (data is Dictionary) or str(data.get("type", "")) != "rack_tile":
		return false
	set_visual_state("risky" if is_dragging_risky else "drag_hover")
	return true


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	set_visual_state("idle")
	if not drag_discard_enabled or not (data is Dictionary):
		return
	if str(data.get("type", "")) != "rack_tile":
		return

	var origin: Vector2 = data.get("origin_global_pos", Vector2.ZERO)
	var drop_global := get_global_mouse_position()
	var drag_distance := origin.distance_to(drop_global)
	if drag_distance < min_drag_distance_px():
		drag_rejected_short_distance.emit()
		return

	var tile_id := int(data.get("tile_id", -1))
	if tile_id >= 0:
		tile_dropped_for_discard.emit(tile_id)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _visual_state == "drag_hover":
		set_visual_state("risky" if is_dragging_risky else "drag_ready")
	elif what == NOTIFICATION_DRAG_END:
		notify_rack_drag_ended()
