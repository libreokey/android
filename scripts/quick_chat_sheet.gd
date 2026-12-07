class_name QuickChatSheet
extends Control
## Thumb-reachable bottom-right one-handed Quick Chat (`Kalıp Sohbet`) drawer for mobile online tables.
##
## Displays a compact 2-column grid of all 12 curated non-toxic `QuickChatPhrase::ALL` buttons
## (`>=48dp`), a live anti-spam cooldown indicator (3000ms), and per-seat `>=48dp` Mute / Sustur
## toggles synchronized with `OnlineClient`.

signal phrase_sent(phrase_id: String)
signal sheet_closed()

const DEFAULT_SEATS := PackedStringArray(["south", "east", "north", "west"])

@onready var dim_backdrop: ColorRect = %DimBackdrop
@onready var sheet_margin: MarginContainer = %SheetMargin
@onready var drawer_panel: PanelContainer = %DrawerPanel
@onready var title_label: Label = %TitleLabel
@onready var cooldown_label: Label = %CooldownLabel
@onready var close_button: Button = %CloseButton
@onready var cooldown_progress: ProgressBar = %CooldownProgress
@onready var phrases_grid: GridContainer = %PhrasesGrid
@onready var mute_section_label: Label = %MuteSectionLabel
@onready var mute_buttons_row: HBoxContainer = %MuteButtonsRow

var _phrases: Array = []
var _phrase_buttons: Array[Button] = []
var _seat_names: Dictionary = {}
var _viewer_seat: String = "south"


func _ready() -> void:
	drawer_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))
	ThemeManager.apply_min_touch_size(close_button, 48.0, 48.0)

	close_button.pressed.connect(close_sheet)
	dim_backdrop.gui_input.connect(_on_backdrop_gui_input)

	OnlineClient.mute_state_updated.connect(_on_mute_state_updated)
	I18nManager.locale_changed.connect(func(_loc: String) -> void: refresh_all())

	_phrases = OnlineClient.list_quick_chat_phrases()
	refresh_all()
	set_process(false)


func _exit_tree() -> void:
	if OnlineClient.mute_state_updated.is_connected(_on_mute_state_updated):
		OnlineClient.mute_state_updated.disconnect(_on_mute_state_updated)


func open_sheet(viewer_seat: String, seat_display_names: Dictionary = {}) -> void:
	_viewer_seat = viewer_seat if not viewer_seat.is_empty() else "south"
	_seat_names = seat_display_names.duplicate()
	if _phrases.is_empty():
		_phrases = OnlineClient.list_quick_chat_phrases()
	ThemeManager.apply_safe_area_margins(sheet_margin, 12)
	refresh_all()
	visible = true
	set_process(true)
	_update_cooldown_ui()


func close_sheet() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	visible = false
	set_process(false)
	sheet_closed.emit()


func refresh_all() -> void:
	if not is_node_ready():
		return
	title_label.text = tr("online.quick_chat.title")
	mute_section_label.text = tr("online.quick_chat.mute_section")
	_rebuild_phrase_buttons()
	_rebuild_mute_buttons()
	_update_cooldown_ui()


func _process(_delta: float) -> void:
	if not visible:
		set_process(false)
		return
	_update_cooldown_ui()


func _on_backdrop_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close_sheet()
	elif event is InputEventScreenTouch and event.pressed:
		close_sheet()


func _rebuild_phrase_buttons() -> void:
	for child in phrases_grid.get_children():
		child.queue_free()
	_phrase_buttons.clear()

	for entry: Variant in _phrases:
		if not (entry is Dictionary):
			continue
		var phrase_id := str(entry.get("id", ""))
		var i18n_key := str(entry.get("i18n_key", "quick_chat." + phrase_id))
		var fallback := str(entry.get("en", phrase_id)) if I18nManager.get_locale() == "en" else str(entry.get("tr", phrase_id))
		var label_text := tr(i18n_key)
		if label_text == i18n_key:
			label_text = fallback

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.text = label_text
		ThemeManager.apply_min_touch_size(btn, 148.0, 48.0)
		btn.add_theme_stylebox_override(
			"normal",
			ThemeManager.make_tile_stylebox(ThemeManager.UI_SURFACE_ELEVATED, 1, ThemeManager.UI_BG_DEEP),
		)
		btn.pressed.connect(_on_phrase_button_pressed.bind(phrase_id))
		phrases_grid.add_child(btn)
		_phrase_buttons.append(btn)


func _rebuild_mute_buttons() -> void:
	for child in mute_buttons_row.get_children():
		child.queue_free()

	for seat_key: String in DEFAULT_SEATS:
		if seat_key == _viewer_seat:
			continue
		var muted := OnlineClient.is_seat_muted(seat_key)
		var seat_name := str(_seat_names.get(seat_key, tr("seat." + seat_key)))
		var btn := Button.new()
		btn.toggle_mode = true
		btn.button_pressed = muted
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_min_touch_size(btn, 100.0, 48.0)
		var state_txt := tr("online.quick_chat.muted_short") if muted else tr("online.quick_chat.mute_short")
		btn.text = "%s\n%s" % [seat_name, state_txt]
		var border := ThemeManager.ACCENT_ERROR if muted else ThemeManager.UI_SURFACE_ELEVATED
		var bg := Color(0.32, 0.16, 0.16, 1.0) if muted else ThemeManager.UI_BG_DEEP
		btn.add_theme_stylebox_override("normal", ThemeManager.make_tile_stylebox(border, 2 if muted else 1, bg))
		btn.add_theme_stylebox_override("pressed", ThemeManager.make_tile_stylebox(ThemeManager.ACCENT_ERROR, 2, Color(0.32, 0.16, 0.16, 1.0)))
		btn.toggled.connect(_on_mute_toggled.bind(seat_key))
		mute_buttons_row.add_child(btn)


func _on_phrase_button_pressed(phrase_id: String) -> void:
	if OnlineClient.get_quick_chat_cooldown_remaining_ms() > 0:
		Haptics.pulse_guard_warning()
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	if OnlineClient.send_quick_chat(phrase_id):
		phrase_sent.emit(phrase_id)
		_update_cooldown_ui()


func _on_mute_toggled(pressed: bool, seat_key: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	OnlineClient.set_seat_mute(seat_key, pressed)
	_rebuild_mute_buttons()


func _on_mute_state_updated(_muted_seats: Array) -> void:
	if visible:
		_rebuild_mute_buttons()


func _update_cooldown_ui() -> void:
	var total_ms := maxi(1, OnlineClient.get_quick_chat_cooldown_ms())
	var rem_ms := OnlineClient.get_quick_chat_cooldown_remaining_ms()
	var on_cooldown := rem_ms > 0
	var ready_ratio := 1.0 - (float(rem_ms) / float(total_ms))
	cooldown_progress.value = clampf(ready_ratio * 100.0, 0.0, 100.0)

	if on_cooldown:
		var rem_sec := float(rem_ms) / 1000.0
		cooldown_label.text = tr("online.quick_chat.cooldown") % rem_sec
		cooldown_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
	else:
		cooldown_label.text = tr("online.quick_chat.ready")
		cooldown_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)

	for btn: Button in _phrase_buttons:
		btn.disabled = on_cooldown
