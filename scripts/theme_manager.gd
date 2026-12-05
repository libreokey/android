extends Node
## Eye-friendly matte palette, optional Okabe-Ito colorblind mode, and mobile ergonomics helpers.

signal theme_changed(colorblind_enabled: bool)

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "display"
const KEY_COLORBLIND := "colorblind_mode"

## Android Material / mobile minimum touch target size in density-independent pixels (dp).
const MIN_TOUCH_TARGET_DP := 48
const BASELINE_ANDROID_DPI := 160.0

## Deep matte slate UI palette
const UI_BG_DEEP := Color("#1E242B")
const UI_SURFACE := Color("#27303A")
const UI_SURFACE_ELEVATED := Color("#35414F")
const UI_TEXT_PRIMARY := Color("#E6ECF2")
const UI_TEXT_MUTED := Color("#9BA9B8")

## Matte felt green table palette
const TABLE_FELT_DARK := Color("#1F4A38")
const TABLE_FELT_LIGHT := Color("#265943")

## Warm ivory Okey tile palette
const TILE_IVORY := Color("#F4EFE6")
const TILE_BORDER := Color("#D8CEBE")

## Accent feedback colors
const ACCENT_OK := Color("#46A37A")
const ACCENT_WARN := Color("#C9963A")
const ACCENT_ERROR := Color("#D15C56")

## Standard eye-friendly softened tile ink colors (glare-free on #F4EFE6 ivory)
const STANDARD_TILE_COLORS := {
	"red": Color("#C2413B"),
	"yellow": Color("#B87D14"),
	"blue": Color("#2864A8"),
	"black": Color("#262D35"),
}

## Okabe-Ito-inspired high-contrast colorblind-safe tile ink colors on #F4EFE6 ivory
const COLORBLIND_TILE_COLORS := {
	"red": Color("#C44D00"),    # Vermilion
	"yellow": Color("#9A6B00"), # Deep Amber/Gold
	"blue": Color("#00639E"),   # Okabe-Ito Blue
	"black": Color("#1B222A"),  # Deep Ink
}

## Geometric tile markers paired with each tile color for colorblind accessibility
const TILE_SYMBOLS := {
	"red": "●",
	"yellow": "▲",
	"blue": "◆",
	"black": "■",
}

var _colorblind_enabled: bool = false


func _ready() -> void:
	_load_settings()


func is_colorblind_mode() -> bool:
	return _colorblind_enabled


func set_colorblind_mode(enabled: bool) -> void:
	if _colorblind_enabled == enabled:
		return
	_colorblind_enabled = enabled
	_save_settings()
	theme_changed.emit(_colorblind_enabled)


func toggle_colorblind_mode() -> void:
	set_colorblind_mode(not _colorblind_enabled)


## Returns the tile ink color for `"red"`, `"yellow"`, `"blue"`, or `"black"`.
func get_tile_color(color_key: String) -> Color:
	var key := color_key.strip_edges().to_lower()
	var palette := COLORBLIND_TILE_COLORS if _colorblind_enabled else STANDARD_TILE_COLORS
	return palette.get(key, UI_TEXT_PRIMARY)


## Returns the geometric color marker (`●`, `▲`, `◆`, `■`) when colorblind mode is enabled,
## or an empty string in standard mode unless `always_include` is true.
func get_tile_symbol(color_key: String, always_include: bool = false) -> String:
	if not _colorblind_enabled and not always_include:
		return ""
	var key := color_key.strip_edges().to_lower()
	return str(TILE_SYMBOLS.get(key, ""))


## Converts density-independent pixels (dp) into logical pixels with sensible bounds.
func dp_to_px(dp: float) -> int:
	var dpi := float(DisplayServer.screen_get_dpi())
	if dpi <= 0.0:
		dpi = BASELINE_ANDROID_DPI
	var scale := clampf(dpi / BASELINE_ANDROID_DPI, 1.0, 2.5)
	return int(roundf(dp * scale))


## Returns the minimum interactive touch target size (`>= 48dp`).
func min_touch_target_px() -> int:
	return maxi(MIN_TOUCH_TARGET_DP, dp_to_px(float(MIN_TOUCH_TARGET_DP)))


## Builds a warm-ivory StyleBoxFlat suitable for rendering an Okey tile card.
func make_tile_stylebox(highlight_color: Color = TILE_BORDER, border_width: int = 2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = TILE_IVORY
	box.border_color = highlight_color
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(10)
	box.content_margin_left = 10.0
	box.content_margin_right = 10.0
	box.content_margin_top = 8.0
	box.content_margin_bottom = 8.0
	return box


## Applies mobile display safe-area insets (cutouts, rounded corners, gesture bars) to a MarginContainer.
func apply_safe_area_margins(container: MarginContainer, base_padding: int = 16) -> void:
	if container == null:
		return

	var left_pad := base_padding
	var top_pad := base_padding
	var right_pad := base_padding
	var bottom_pad := base_padding

	var safe_area := DisplayServer.get_display_safe_area()
	var window_size := DisplayServer.window_get_size()
	var viewport_size := Vector2(1280.0, 720.0)
	if container.get_viewport() != null:
		viewport_size = container.get_viewport().get_visible_rect().size

	if safe_area.size.x > 0 and safe_area.size.y > 0 and window_size.x > 0 and window_size.y > 0:
		var scale_x := viewport_size.x / float(window_size.x)
		var scale_y := viewport_size.y / float(window_size.y)

		var inset_left := maxi(0, safe_area.position.x)
		var inset_top := maxi(0, safe_area.position.y)
		var inset_right := maxi(0, window_size.x - (safe_area.position.x + safe_area.size.x))
		var inset_bottom := maxi(0, window_size.y - (safe_area.position.y + safe_area.size.y))

		left_pad += int(ceilf(float(inset_left) * scale_x))
		top_pad += int(ceilf(float(inset_top) * scale_y))
		right_pad += int(ceilf(float(inset_right) * scale_x))
		bottom_pad += int(ceilf(float(inset_bottom) * scale_y))

	container.add_theme_constant_override("margin_left", left_pad)
	container.add_theme_constant_override("margin_top", top_pad)
	container.add_theme_constant_override("margin_right", right_pad)
	container.add_theme_constant_override("margin_bottom", bottom_pad)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_colorblind_enabled = bool(cfg.get_value(SETTINGS_SECTION, KEY_COLORBLIND, false))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SETTINGS_SECTION, KEY_COLORBLIND, _colorblind_enabled)
	cfg.save(SETTINGS_PATH)
