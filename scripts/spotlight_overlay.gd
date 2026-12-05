class_name SpotlightOverlay
extends Control
## Non-blocking mobile touch Spotlight Overlay that highlights one or more UI controls
## (tiles, piles, indicator, table melds, action buttons, or partner badge) with a pulsing
## ring and a floating "Şimdi buna dokun / Tap here now" callout pill.
##
## `mouse_filter = MOUSE_FILTER_IGNORE` ensures all touches pass directly through to the
## spotlighted control underneath.

const PULSE_SPEED := 4.2
const RING_PADDING := 6.0
const CALLOUT_MARGIN := 12.0

var _target_rects: Array[Rect2] = []
var _callout_text: String = ""
var _accent_color: Color = Color("#E8B24A")
var _pulse_time: float = 0.0
var _callout_panel: PanelContainer
var _callout_label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_callout()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _build_callout() -> void:
	_callout_panel = PanelContainer.new()
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.visible = false
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.10, 0.14, 0.18, 0.96)
	box.border_color = _accent_color
	box.set_border_width_all(2)
	box.set_corner_radius_all(12)
	box.content_margin_left = 12.0
	box.content_margin_right = 12.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	_callout_panel.add_theme_stylebox_override("panel", box)
	add_child(_callout_panel)

	_callout_label = Label.new()
	_callout_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_label.add_theme_font_size_override("font_size", 14)
	_callout_label.add_theme_color_override("font_color", Color("#FFF3D1"))
	_callout_panel.add_child(_callout_label)


func set_spotlight_rects(
	global_rects: Array[Rect2],
	callout: String,
	accent: Color = Color("#E8B24A"),
) -> void:
	_target_rects.clear()
	for r: Rect2 in global_rects:
		if r.size.x > 0.0 and r.size.y > 0.0:
			_target_rects.append(r)

	_callout_text = callout.strip_edges()
	_accent_color = accent

	if _target_rects.is_empty():
		clear_spotlight()
		return

	visible = true
	_update_callout_layout()
	queue_redraw()


func set_spotlight_control(
	control: Control,
	callout: String,
	accent: Color = Color("#E8B24A"),
) -> void:
	if control == null or not control.is_visible_in_tree():
		clear_spotlight()
		return
	var rects: Array[Rect2] = [control.get_global_rect()]
	set_spotlight_rects(rects, callout, accent)


func clear_spotlight() -> void:
	_target_rects.clear()
	_callout_text = ""
	if _callout_panel != null:
		_callout_panel.visible = false
	visible = false
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or _target_rects.is_empty():
		return
	_pulse_time += delta * PULSE_SPEED
	queue_redraw()


func _draw() -> void:
	if _target_rects.is_empty():
		return

	var overlay_origin := global_position
	var pulse := 0.5 + 0.5 * sin(_pulse_time)
	var expand := RING_PADDING + pulse * 5.0

	# Draw a light vignette around the union bounding box so focus pulls naturally to the target.
	var union_rect := _compute_local_union(overlay_origin).grow(RING_PADDING)
	var vp := size
	var scrim := Color(0.03, 0.05, 0.07, 0.28)
	# Top strip
	if union_rect.position.y > 0.0:
		draw_rect(Rect2(0.0, 0.0, vp.x, union_rect.position.y), scrim, true)
	# Bottom strip
	var bottom_y := union_rect.position.y + union_rect.size.y
	if bottom_y < vp.y:
		draw_rect(Rect2(0.0, bottom_y, vp.x, vp.y - bottom_y), scrim, true)
	# Left strip
	if union_rect.position.x > 0.0:
		draw_rect(Rect2(0.0, union_rect.position.y, union_rect.position.x, union_rect.size.y), scrim, true)
	# Right strip
	var right_x := union_rect.position.x + union_rect.size.x
	if right_x < vp.x:
		draw_rect(Rect2(right_x, union_rect.position.y, vp.x - right_x, union_rect.size.y), scrim, true)

	# Draw pulsing rings on each spotlighted rect.
	for r: Rect2 in _target_rects:
		var local_rect := Rect2(r.position - overlay_origin, r.size)
		var outer_rect := local_rect.grow(expand)
		var inner_rect := local_rect.grow(3.0)
		var outer_col := Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.28 + 0.35 * (1.0 - pulse))
		var inner_col := Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.95)
		draw_rect(outer_rect, outer_col, false, 4.0)
		draw_rect(inner_rect, inner_col, false, 3.0)


func _compute_local_union(overlay_origin: Vector2) -> Rect2:
	var first := Rect2(_target_rects[0].position - overlay_origin, _target_rects[0].size)
	for idx in range(1, _target_rects.size()):
		var next_r := Rect2(_target_rects[idx].position - overlay_origin, _target_rects[idx].size)
		first = first.merge(next_r)
	return first


func _update_callout_layout() -> void:
	if _callout_panel == null or _callout_label == null:
		return
	if _callout_text.is_empty() or _target_rects.is_empty():
		_callout_panel.visible = false
		return

	_callout_label.text = "👉 " + _callout_text
	_callout_panel.visible = true
	_callout_panel.reset_size()
	var panel_size := _callout_panel.get_combined_minimum_size()

	var union_rect := _compute_local_union(global_position)
	var center_x := union_rect.position.x + union_rect.size.x * 0.5
	var pos_x := clampf(center_x - panel_size.x * 0.5, CALLOUT_MARGIN, maxf(CALLOUT_MARGIN, size.x - panel_size.x - CALLOUT_MARGIN))

	# Prefer placing the callout above the spotlighted control; fall back below if near the top edge.
	var pos_y := union_rect.position.y - panel_size.y - 14.0
	if pos_y < CALLOUT_MARGIN:
		pos_y = union_rect.position.y + union_rect.size.y + 14.0
	pos_y = clampf(pos_y, CALLOUT_MARGIN, maxf(CALLOUT_MARGIN, size.y - panel_size.y - CALLOUT_MARGIN))

	_callout_panel.position = Vector2(pos_x, pos_y)
	_callout_panel.size = panel_size
