class_name WinCelebration
extends CanvasLayer
## Battery-friendly mobile 2D win celebration overlay (`CanvasLayer` + `CPUParticles2D`
## confetti bursts + procedural `_draw()` warm gold shimmer + tweened safe-area card).
##
## Displays the winner portrait, player name, finish multiplier badge (`Çifte 2x`,
## `Okey Atarak 2x`, `Elden Bitme`, `4x`), score summary, and >=48dp action buttons
## (**Tekrar Oyna / Play Again**, **Ana Menü / Main Menu**, and optional **Sonraki Ders**).

signal play_again_requested()
signal main_menu_requested()
signal next_action_requested()

const SHIMMER_DURATION_SEC := 4.2
const CONFETTI_PALETTE := [
	Color("#E6B84C"), # Warm gold
	Color("#46A37A"), # Matte emerald
	Color("#C2413B"), # Soft crimson
	Color("#3B8FD4"), # Soft cobalt
	Color("#F4EFE6"), # Warm ivory
]

@onready var overlay_root: Control = %OverlayRoot
@onready var shimmer_layer: Control = %ShimmerLayer
@onready var confetti_left: CPUParticles2D = %ConfettiLeft
@onready var confetti_right: CPUParticles2D = %ConfettiRight
@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var celebration_card: PanelContainer = %CelebrationCard

@onready var multiplier_badge_panel: PanelContainer = %MultiplierBadgePanel
@onready var multiplier_badge_label: Label = %MultiplierBadgeLabel
@onready var title_label: Label = %TitleLabel
@onready var winner_row: HBoxContainer = %WinnerRow
@onready var winner_portrait_panel: PanelContainer = %WinnerPortraitPanel
@onready var winner_portrait_rect: TextureRect = %WinnerPortraitRect
@onready var winner_name_label: Label = %WinnerNameLabel
@onready var winner_subtitle_label: Label = %WinnerSubtitleLabel
@onready var score_summary_label: Label = %ScoreSummaryLabel

@onready var next_action_button: Button = %NextActionButton
@onready var play_again_button: Button = %PlayAgainButton
@onready var main_menu_button: Button = %MainMenuButton

var _active_tween: Tween = null
var _shimmer_elapsed: float = 0.0
var _shimmer_active: bool = false
var _is_win_mode: bool = true
var _sparkles: Array[Dictionary] = []
var _last_payload: Dictionary = {}


func _ready() -> void:
	visible = false
	set_process(false)
	_apply_styles()
	_apply_safe_area()
	_apply_touch_minimums()
	_configure_particles()
	_init_sparkles()

	shimmer_layer.draw.connect(_on_shimmer_draw)
	next_action_button.pressed.connect(_on_next_action_pressed)
	play_again_button.pressed.connect(_on_play_again_pressed)
	main_menu_button.pressed.connect(_on_main_menu_pressed)
	I18nManager.locale_changed.connect(_on_locale_changed)
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)


func _process(delta: float) -> void:
	if not _shimmer_active or not visible:
		set_process(false)
		return
	_shimmer_elapsed += delta
	shimmer_layer.queue_redraw()
	if _shimmer_elapsed >= SHIMMER_DURATION_SEC:
		_shimmer_active = false
		set_process(false)
		shimmer_layer.queue_redraw()


## Shows the celebration overlay with localized winner details, finish multiplier badge,
## score summary, portrait, celebratory haptic pulse, SFX, confetti, and warm gold shimmer.
func show_celebration(payload: Dictionary, trigger_effects: bool = true) -> void:
	_last_payload = payload.duplicate(true)
	_is_win_mode = bool(payload.get("is_win", true))

	var is_loss := bool(payload.get("is_loss", false))
	var accent := Color("#C9963A") if _is_win_mode else ThemeManager.UI_SURFACE_ELEVATED
	celebration_card.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(accent))

	var avatar_box := StyleBoxFlat.new()
	avatar_box.bg_color = ThemeManager.UI_BG_DEEP
	avatar_box.border_color = Color("#E6B84C") if _is_win_mode else ThemeManager.UI_SURFACE_ELEVATED
	avatar_box.set_border_width_all(2)
	avatar_box.set_corner_radius_all(38)
	avatar_box.content_margin_left = 4.0
	avatar_box.content_margin_right = 4.0
	avatar_box.content_margin_top = 4.0
	avatar_box.content_margin_bottom = 4.0
	winner_portrait_panel.add_theme_stylebox_override("panel", avatar_box)

	var title_text := str(payload.get("title_text", tr("win.title") if _is_win_mode else tr("table.round_end.title")))
	title_label.text = title_text
	var title_color := Color("#F3CB68") if _is_win_mode else (ThemeManager.ACCENT_ERROR if is_loss else ThemeManager.UI_TEXT_PRIMARY)
	title_label.add_theme_color_override("font_color", title_color)

	var badge_text := str(payload.get("multiplier_badge", ""))
	multiplier_badge_panel.visible = not badge_text.is_empty()
	multiplier_badge_label.text = "★ %s ★" % badge_text if not badge_text.is_empty() else ""

	var winner_name := str(payload.get("winner_name", ""))
	var subtitle_text := str(payload.get("subtitle_text", ""))
	var portrait_id := str(payload.get("winner_portrait_id", ""))
	winner_row.visible = not winner_name.is_empty() or not portrait_id.is_empty()
	winner_name_label.text = winner_name
	winner_subtitle_label.text = subtitle_text
	winner_subtitle_label.visible = not subtitle_text.is_empty()

	if not portrait_id.is_empty():
		winner_portrait_rect.texture = PortraitCatalog.get_portrait_texture(portrait_id)
		winner_portrait_panel.visible = true
	else:
		winner_portrait_panel.visible = false

	score_summary_label.text = str(payload.get("summary_text", ""))

	var next_text := str(payload.get("next_button_text", ""))
	next_action_button.visible = not next_text.is_empty()
	next_action_button.text = next_text

	play_again_button.text = str(payload.get("play_again_text", tr("win.play_again")))
	main_menu_button.text = str(payload.get("main_menu_text", tr("win.main_menu")))

	_apply_safe_area()
	_position_emitters()
	visible = true

	if trigger_effects:
		_play_entrance_animation()
		if _is_win_mode:
			_fire_celebration_effects()


func hide_celebration() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null
	_shimmer_active = false
	set_process(false)
	if is_node_ready():
		confetti_left.emitting = false
		confetti_right.emitting = false
		shimmer_layer.queue_redraw()
	visible = false


func _apply_styles() -> void:
	celebration_card.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))

	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = Color(0.28, 0.22, 0.09, 0.95)
	badge_box.border_color = Color("#E6B84C")
	badge_box.set_border_width_all(2)
	badge_box.set_corner_radius_all(12)
	badge_box.content_margin_left = 14.0
	badge_box.content_margin_right = 14.0
	badge_box.content_margin_top = 6.0
	badge_box.content_margin_bottom = 6.0
	multiplier_badge_panel.add_theme_stylebox_override("panel", badge_box)

	var avatar_box := StyleBoxFlat.new()
	avatar_box.bg_color = ThemeManager.UI_BG_DEEP
	avatar_box.border_color = Color("#E6B84C")
	avatar_box.set_border_width_all(2)
	avatar_box.set_corner_radius_all(38)
	avatar_box.content_margin_left = 4.0
	avatar_box.content_margin_right = 4.0
	avatar_box.content_margin_top = 4.0
	avatar_box.content_margin_bottom = 4.0
	winner_portrait_panel.add_theme_stylebox_override("panel", avatar_box)


func _apply_safe_area() -> void:
	if safe_area_container != null:
		ThemeManager.apply_safe_area_margins(safe_area_container, 20)


func _apply_touch_minimums() -> void:
	ThemeManager.apply_min_touch_size(next_action_button, 140.0, 48.0)
	ThemeManager.apply_min_touch_size(play_again_button, 150.0, 48.0)
	ThemeManager.apply_min_touch_size(main_menu_button, 150.0, 48.0)


func _configure_particles() -> void:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	ramp.colors = PackedColorArray(CONFETTI_PALETTE)

	for emitter: CPUParticles2D in [confetti_left, confetti_right]:
		emitter.emitting = false
		emitter.one_shot = true
		emitter.amount = 34
		emitter.lifetime = 2.4
		emitter.explosiveness = 0.78
		emitter.randomness = 0.35
		emitter.gravity = Vector2(0.0, 260.0)
		emitter.initial_velocity_min = 190.0
		emitter.initial_velocity_max = 380.0
		emitter.angular_velocity_min = -180.0
		emitter.angular_velocity_max = 180.0
		emitter.scale_amount_min = 5.0
		emitter.scale_amount_max = 10.0
		emitter.color_initial_ramp = ramp

	confetti_left.direction = Vector2(0.75, -0.65).normalized()
	confetti_left.spread = 38.0
	confetti_right.direction = Vector2(-0.75, -0.65).normalized()
	confetti_right.spread = 38.0


func _position_emitters() -> void:
	var vp_size := Vector2(1280.0, 720.0)
	if get_viewport() != null:
		vp_size = get_viewport().get_visible_rect().size
	confetti_left.position = Vector2(vp_size.x * 0.14, vp_size.y * 0.26)
	confetti_right.position = Vector2(vp_size.x * 0.86, vp_size.y * 0.26)


func _init_sparkles() -> void:
	_sparkles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012026
	for idx in range(24):
		_sparkles.append({
			"nx": rng.randf_range(0.12, 0.88),
			"ny": rng.randf_range(0.14, 0.84),
			"phase": rng.randf_range(0.0, TAU),
			"speed": rng.randf_range(2.2, 4.4),
			"radius": rng.randf_range(3.0, 7.0),
			"color": CONFETTI_PALETTE[idx % CONFETTI_PALETTE.size()],
		})


func _play_entrance_animation() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	celebration_card.pivot_offset = celebration_card.size * 0.5
	celebration_card.scale = Vector2(0.86, 0.86)
	celebration_card.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.tween_property(celebration_card, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(celebration_card, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _fire_celebration_effects() -> void:
	Haptics.pulse_celebration()
	if is_inside_tree():
		var follow := get_tree().create_timer(0.14)
		follow.timeout.connect(func() -> void: Haptics.pulse_ms(32), CONNECT_ONE_SHOT)
	AudioManager.play_round_win()

	confetti_left.restart()
	confetti_right.restart()
	confetti_left.emitting = true
	confetti_right.emitting = true

	_shimmer_elapsed = 0.0
	_shimmer_active = true
	set_process(true)
	shimmer_layer.queue_redraw()


func _on_shimmer_draw() -> void:
	if not _shimmer_active or not _is_win_mode:
		return
	var sz := shimmer_layer.size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return

	var progress := clampf(_shimmer_elapsed / SHIMMER_DURATION_SEC, 0.0, 1.0)
	var envelope := sin(minf(progress * 4.0, 1.0) * PI * 0.5) * (1.0 - smoothstep(0.62, 1.0, progress))
	var center := sz * 0.5
	var max_r := minf(sz.x, sz.y) * 0.44

	# Subtle warm gold shimmer halo behind the celebration card
	for ring in range(3):
		var r := max_r * (0.55 + float(ring) * 0.20) + sin(_shimmer_elapsed * 2.5 + float(ring)) * 8.0
		var ring_alpha := (0.14 - float(ring) * 0.035) * envelope
		if ring_alpha > 0.005:
			shimmer_layer.draw_arc(
				center,
				r,
				0.0,
				TAU,
				48,
				Color(0.92, 0.75, 0.32, ring_alpha),
				2.5,
				true,
			)

	# Lightweight twinkling 4-point gold/palette sparkles
	for sp: Dictionary in _sparkles:
		var phase: float = float(sp["phase"])
		var speed: float = float(sp["speed"])
		var twinkle := 0.35 + 0.65 * maxf(0.0, sin(_shimmer_elapsed * speed + phase))
		var alpha := twinkle * envelope * 0.85
		if alpha <= 0.02:
			continue
		var drift_y := -_shimmer_elapsed * 10.0 * (0.5 + 0.5 * sin(phase))
		var pos := Vector2(float(sp["nx"]) * sz.x, float(sp["ny"]) * sz.y + drift_y)
		var rad := float(sp["radius"]) * (0.7 + 0.4 * twinkle)
		var col: Color = sp["color"]
		col.a = alpha
		shimmer_layer.draw_line(pos - Vector2(rad, 0.0), pos + Vector2(rad, 0.0), col, 2.0, true)
		shimmer_layer.draw_line(pos - Vector2(0.0, rad), pos + Vector2(0.0, rad), col, 2.0, true)
		shimmer_layer.draw_circle(pos, rad * 0.32, col)


func _on_viewport_resized() -> void:
	if is_node_ready():
		_apply_safe_area()
		_position_emitters()


func _on_locale_changed(_locale: String) -> void:
	if not visible or _last_payload.is_empty():
		return
	if not _last_payload.has("play_again_text"):
		play_again_button.text = tr("win.play_again")
	if not _last_payload.has("main_menu_text"):
		main_menu_button.text = tr("win.main_menu")


func _on_next_action_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	hide_celebration()
	next_action_requested.emit()


func _on_play_again_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	hide_celebration()
	play_again_requested.emit()


func _on_main_menu_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	hide_celebration()
	main_menu_requested.emit()
