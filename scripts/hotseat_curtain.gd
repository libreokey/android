class_name HotseatCurtain
extends Control
## Full-screen opaque matte-slate privacy curtain for Pass-the-Device Hotseat turns.
##
## Completely hides the previous/next player's rack until the target human player either
## enters their 4–6 digit PIN on the touch-friendly >=48dp on-screen numeric keypad or taps
## "Hazırım — Elimi Göster / Ready — Show Hand" when no PIN is configured.

signal unlock_requested(seat: String, pin: String)

const MIN_PIN_LEN := 4
const MAX_PIN_LEN := 6

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var curtain_sheet: PanelContainer = %CurtainSheet
@onready var curtain_badge_label: Label = %CurtainBadgeLabel
@onready var player_portrait_panel: PanelContainer = %PlayerPortraitPanel
@onready var player_portrait_rect: TextureRect = %PlayerPortraitRect
@onready var player_title_label: Label = %PlayerTitleLabel
@onready var privacy_note_label: Label = %PrivacyNoteLabel

@onready var pin_section_vbox: VBoxContainer = %PinSectionVBox
@onready var pin_prompt_label: Label = %PinPromptLabel
@onready var pin_dots_label: Label = %PinDotsLabel
@onready var pin_error_label: Label = %PinErrorLabel

@onready var key_1_button: Button = %Key1Button
@onready var key_2_button: Button = %Key2Button
@onready var key_3_button: Button = %Key3Button
@onready var key_4_button: Button = %Key4Button
@onready var key_5_button: Button = %Key5Button
@onready var key_6_button: Button = %Key6Button
@onready var key_7_button: Button = %Key7Button
@onready var key_8_button: Button = %Key8Button
@onready var key_9_button: Button = %Key9Button
@onready var key_0_button: Button = %Key0Button
@onready var key_clear_button: Button = %KeyClearButton
@onready var key_backspace_button: Button = %KeyBackspaceButton
@onready var pin_confirm_button: Button = %PinConfirmButton
@onready var ready_no_pin_button: Button = %ReadyNoPinButton

var _seat: String = "south"
var _player_name: String = ""
var _portrait_id: String = ""
var _has_pin: bool = false
var _entered_pin: String = ""


func _ready() -> void:
	curtain_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	var avatar_box := StyleBoxFlat.new()
	avatar_box.bg_color = ThemeManager.UI_BG_DEEP
	avatar_box.border_color = ThemeManager.ACCENT_WARN
	avatar_box.set_border_width_all(2)
	avatar_box.set_corner_radius_all(38)
	avatar_box.content_margin_left = 4.0
	avatar_box.content_margin_right = 4.0
	avatar_box.content_margin_top = 4.0
	avatar_box.content_margin_bottom = 4.0
	player_portrait_panel.add_theme_stylebox_override("panel", avatar_box)

	_apply_safe_area()
	_apply_touch_minimums()
	_connect_keypad()
	I18nManager.locale_changed.connect(_on_locale_changed)
	_refresh_translations()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_minimums() -> void:
	var keypad_buttons: Array[Control] = [
		key_1_button,
		key_2_button,
		key_3_button,
		key_4_button,
		key_5_button,
		key_6_button,
		key_7_button,
		key_8_button,
		key_9_button,
		key_clear_button,
		key_0_button,
		key_backspace_button,
	]
	for btn: Control in keypad_buttons:
		ThemeManager.apply_min_touch_size(btn, 72.0, 48.0)
	ThemeManager.apply_min_touch_size(pin_confirm_button, 220.0, 52.0)
	ThemeManager.apply_min_touch_size(ready_no_pin_button, 240.0, 54.0)


func _connect_keypad() -> void:
	var digit_map := {
		key_0_button: "0",
		key_1_button: "1",
		key_2_button: "2",
		key_3_button: "3",
		key_4_button: "4",
		key_5_button: "5",
		key_6_button: "6",
		key_7_button: "7",
		key_8_button: "8",
		key_9_button: "9",
	}
	for btn: Button in digit_map.keys():
		var digit: String = digit_map[btn]
		btn.pressed.connect(_on_digit_pressed.bind(digit))

	key_clear_button.pressed.connect(_on_clear_pressed)
	key_backspace_button.pressed.connect(_on_backspace_pressed)
	pin_confirm_button.pressed.connect(_on_pin_confirm_pressed)
	ready_no_pin_button.pressed.connect(_on_ready_no_pin_pressed)


func show_for_seat(seat: String, player_name: String, has_pin: bool, portrait_id: String = "") -> void:
	_seat = seat
	_player_name = player_name
	_has_pin = has_pin
	_portrait_id = portrait_id
	_entered_pin = ""
	if is_node_ready():
		pin_error_label.visible = false
		pin_error_label.text = ""
		pin_section_vbox.visible = _has_pin
		ready_no_pin_button.visible = not _has_pin
		var resolved_pid := _portrait_id if not _portrait_id.is_empty() else PortraitCatalog.get_player_portrait()
		player_portrait_rect.texture = PortraitCatalog.get_portrait_texture(resolved_pid)
		player_portrait_panel.visible = player_portrait_rect.texture != null
		_refresh_translations()
		_refresh_pin_dots()
	visible = true


func hide_curtain() -> void:
	_entered_pin = ""
	if is_node_ready():
		pin_error_label.visible = false
		pin_error_label.text = ""
	visible = false


func show_pin_error(message: String = "") -> void:
	Haptics.pulse_guard_warning()
	AudioManager.play_guard_warn()
	_entered_pin = ""
	if is_node_ready():
		pin_error_label.text = message if not message.is_empty() else tr("hotseat.curtain.wrong_pin")
		pin_error_label.visible = true
		_refresh_pin_dots()


func _on_digit_pressed(digit: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if _entered_pin.length() >= MAX_PIN_LEN:
		return
	_entered_pin += digit
	pin_error_label.visible = false
	_refresh_pin_dots()


func _on_clear_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_entered_pin = ""
	pin_error_label.visible = false
	_refresh_pin_dots()


func _on_backspace_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if not _entered_pin.is_empty():
		_entered_pin = _entered_pin.substr(0, _entered_pin.length() - 1)
	pin_error_label.visible = false
	_refresh_pin_dots()


func _on_pin_confirm_pressed() -> void:
	if _entered_pin.length() < MIN_PIN_LEN:
		show_pin_error(tr("hotseat.curtain.pin_too_short"))
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	unlock_requested.emit(_seat, _entered_pin)


func _on_ready_no_pin_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	unlock_requested.emit(_seat, "")


func _on_locale_changed(_locale: String) -> void:
	_refresh_translations()


func _refresh_translations() -> void:
	curtain_badge_label.text = tr("hotseat.curtain.pass_device")
	var display := _player_name if not _player_name.is_empty() else tr("seat." + _seat)
	player_title_label.text = tr("hotseat.curtain.player_turn") % [display, tr("seat." + _seat)]
	privacy_note_label.text = tr("hotseat.curtain.privacy_note")
	pin_prompt_label.text = tr("hotseat.curtain.pin_prompt")
	pin_confirm_button.text = tr("hotseat.curtain.confirm_pin")
	ready_no_pin_button.text = tr("hotseat.curtain.ready_show")
	key_clear_button.text = tr("hotseat.curtain.clear")


func _refresh_pin_dots() -> void:
	var slots := maxi(MIN_PIN_LEN, _entered_pin.length())
	var parts: PackedStringArray = []
	for idx in range(slots):
		parts.append("●" if idx < _entered_pin.length() else "○")
	pin_dots_label.text = " ".join(parts)
	pin_confirm_button.disabled = _entered_pin.length() < MIN_PIN_LEN
