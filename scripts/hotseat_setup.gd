extends Control
## Mobile Hotseat (Pass & Play / Elden Ele) setup screen with safe-area margins and >=48dp
## touch controls allowing 1..=4 Human seats (with display name and optional 4–6 digit PIN)
## plus AI-filled remaining seats with configurable Easy / Medium / Hard difficulty.

const LOBBY_SCENE_PATH := "res://scenes/main.tscn"
const GAME_TABLE_SCENE_PATH := "res://scenes/game_table.tscn"
const LAUNCH_META_KEY := &"libreokey_launch_config"

const SEAT_KEYS := ["south", "east", "north", "west"]
const DIFFICULTIES := ["easy", "medium", "hard"]

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var back_button: Button = %BackButton
@onready var header_title_label: Label = %HeaderTitleLabel
@onready var header_subtitle_label: Label = %HeaderSubtitleLabel
@onready var lang_tr_button: Button = %LangTrButton
@onready var lang_en_button: Button = %LangEnButton

@onready var rules_title_label: Label = %RulesTitleLabel
@onready var variant_classic_button: Button = %VariantClassicButton
@onready var variant_101_non_fold_button: Button = %Variant101NonFoldButton
@onready var variant_101_fold_button: Button = %Variant101FoldButton
@onready var mode_solo_button: Button = %ModeSoloButton
@onready var mode_partnership_button: Button = %ModePartnershipButton
@onready var ai_easy_button: Button = %AiEasyButton
@onready var ai_medium_button: Button = %AiMediumButton
@onready var ai_hard_button: Button = %AiHardButton

@onready var seats_section_label: Label = %SeatsSectionLabel
@onready var seats_grid: GridContainer = %SeatsGrid
@onready var validation_label: Label = %ValidationLabel
@onready var start_hotseat_button: Button = %StartHotseatButton

var _variant_id: String = "classic"
var _folding_mode: String = "non_folding"
var _play_mode: String = "solo"
var _default_ai_difficulty: String = "medium"
var _seed: int = 42

var _seat_configs: Dictionary = {
	"south": {"kind": "human", "name": "Oyuncu 1", "pin": "", "ai_difficulty": "medium"},
	"east": {"kind": "ai", "name": "Bot Doğu", "pin": "", "ai_difficulty": "medium"},
	"north": {"kind": "human", "name": "Oyuncu 2", "pin": "", "ai_difficulty": "medium"},
	"west": {"kind": "ai", "name": "Bot Batı", "pin": "", "ai_difficulty": "medium"},
}


func _ready() -> void:
	_seed = int(Time.get_unix_time_from_system()) % 100000 + 101
	_apply_safe_area()
	_apply_touch_minimums()
	_connect_signals()
	_sync_rule_buttons()
	_rebuild_seat_cards()
	_refresh_translations()
	_validate_configuration()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()
		_update_grid_columns()


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _update_grid_columns() -> void:
	if seats_grid == null or get_viewport() == null:
		return
	var width := get_viewport().get_visible_rect().size.x
	seats_grid.columns = 1 if width < 760.0 else 2


func _apply_touch_minimums() -> void:
	var controls: Array[Control] = [
		back_button,
		lang_tr_button,
		lang_en_button,
		variant_classic_button,
		variant_101_non_fold_button,
		variant_101_fold_button,
		mode_solo_button,
		mode_partnership_button,
		ai_easy_button,
		ai_medium_button,
		ai_hard_button,
		start_hotseat_button,
	]
	for ctrl: Control in controls:
		ThemeManager.apply_min_touch_size(ctrl)


func _connect_signals() -> void:
	back_button.pressed.connect(_on_back_pressed)
	lang_tr_button.pressed.connect(func() -> void: I18nManager.set_locale("tr"))
	lang_en_button.pressed.connect(func() -> void: I18nManager.set_locale("en"))

	variant_classic_button.pressed.connect(func() -> void: _select_variant("classic", "non_folding"))
	variant_101_non_fold_button.pressed.connect(func() -> void: _select_variant("okey101", "non_folding"))
	variant_101_fold_button.pressed.connect(func() -> void: _select_variant("okey101", "folding"))
	mode_solo_button.pressed.connect(func() -> void: _select_play_mode("solo"))
	mode_partnership_button.pressed.connect(func() -> void: _select_play_mode("partnership"))

	ai_easy_button.pressed.connect(func() -> void: _select_default_ai("easy"))
	ai_medium_button.pressed.connect(func() -> void: _select_default_ai("medium"))
	ai_hard_button.pressed.connect(func() -> void: _select_default_ai("hard"))

	start_hotseat_button.pressed.connect(_on_start_hotseat_pressed)
	I18nManager.locale_changed.connect(_on_locale_changed)


func _select_variant(variant_id: String, folding: String) -> void:
	Haptics.pulse_select()
	_variant_id = variant_id
	_folding_mode = folding
	_sync_rule_buttons()


func _select_play_mode(play_mode: String) -> void:
	Haptics.pulse_select()
	_play_mode = play_mode
	_sync_rule_buttons()
	_rebuild_seat_cards()


func _select_default_ai(difficulty: String) -> void:
	Haptics.pulse_select()
	_default_ai_difficulty = difficulty
	for seat_key: String in SEAT_KEYS:
		var cfg: Dictionary = _seat_configs[seat_key]
		cfg["ai_difficulty"] = difficulty
	_sync_rule_buttons()
	_rebuild_seat_cards()


func _sync_rule_buttons() -> void:
	variant_classic_button.set_pressed_no_signal(_variant_id == "classic")
	variant_101_non_fold_button.set_pressed_no_signal(_variant_id == "okey101" and _folding_mode == "non_folding")
	variant_101_fold_button.set_pressed_no_signal(_variant_id == "okey101" and _folding_mode == "folding")
	mode_solo_button.set_pressed_no_signal(_play_mode == "solo")
	mode_partnership_button.set_pressed_no_signal(_play_mode == "partnership")
	ai_easy_button.set_pressed_no_signal(_default_ai_difficulty == "easy")
	ai_medium_button.set_pressed_no_signal(_default_ai_difficulty == "medium")
	ai_hard_button.set_pressed_no_signal(_default_ai_difficulty == "hard")


func _rebuild_seat_cards() -> void:
	_update_grid_columns()
	for child in seats_grid.get_children():
		child.queue_free()

	for seat_key: String in SEAT_KEYS:
		seats_grid.add_child(_build_seat_card(seat_key))


func _build_seat_card(seat_key: String) -> PanelContainer:
	var cfg: Dictionary = _seat_configs[seat_key]
	var is_human := str(cfg.get("kind", "human")) == "human"

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var accent := ThemeManager.ACCENT_OK if is_human else ThemeManager.UI_SURFACE_ELEVATED
	card.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(accent))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	# Title + Human/AI toggle row
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	var team_suffix := ""
	if _play_mode == "partnership":
		var team_key := "team_a" if (seat_key == "south" or seat_key == "north") else "team_b"
		team_suffix = " [%s]" % tr("team." + team_key)

	var title_lbl := Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.text = "%s%s" % [tr("seat." + seat_key), team_suffix]
	top_row.add_child(title_lbl)

	var human_btn := Button.new()
	human_btn.toggle_mode = true
	human_btn.button_pressed = is_human
	human_btn.text = tr("hotseat.seat.human")
	ThemeManager.apply_min_touch_size(human_btn, 88.0, 48.0)
	human_btn.pressed.connect(_on_seat_kind_selected.bind(seat_key, "human"))
	top_row.add_child(human_btn)

	var ai_btn := Button.new()
	ai_btn.toggle_mode = true
	ai_btn.button_pressed = not is_human
	ai_btn.text = tr("hotseat.seat.ai")
	ThemeManager.apply_min_touch_size(ai_btn, 76.0, 48.0)
	ai_btn.pressed.connect(_on_seat_kind_selected.bind(seat_key, "ai"))
	top_row.add_child(ai_btn)

	# Player / Bot Display Name input
	var name_input := LineEdit.new()
	name_input.text = str(cfg.get("name", ""))
	name_input.placeholder_text = tr("hotseat.seat.name_placeholder")
	name_input.max_length = 24
	ThemeManager.apply_min_touch_size(name_input, 180.0, 48.0)
	name_input.text_changed.connect(_on_seat_name_changed.bind(seat_key))
	vbox.add_child(name_input)

	if is_human:
		var pin_row := HBoxContainer.new()
		pin_row.add_theme_constant_override("separation", 8)
		vbox.add_child(pin_row)

		var pin_input := LineEdit.new()
		pin_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin_input.text = str(cfg.get("pin", ""))
		pin_input.placeholder_text = tr("hotseat.seat.pin_placeholder")
		pin_input.secret = true
		pin_input.max_length = 6
		pin_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		ThemeManager.apply_min_touch_size(pin_input, 160.0, 48.0)
		pin_input.text_changed.connect(_on_seat_pin_changed.bind(seat_key))
		pin_row.add_child(pin_input)

		var clear_pin_btn := Button.new()
		clear_pin_btn.text = tr("hotseat.seat.clear_pin")
		ThemeManager.apply_min_touch_size(clear_pin_btn, 76.0, 48.0)
		clear_pin_btn.pressed.connect(_on_clear_seat_pin.bind(seat_key))
		pin_row.add_child(clear_pin_btn)
	else:
		var ai_row := HBoxContainer.new()
		ai_row.add_theme_constant_override("separation", 6)
		vbox.add_child(ai_row)

		var current_diff := str(cfg.get("ai_difficulty", _default_ai_difficulty))
		for diff: String in DIFFICULTIES:
			var diff_btn := Button.new()
			diff_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			diff_btn.toggle_mode = true
			diff_btn.button_pressed = current_diff == diff
			diff_btn.text = tr("ai.difficulty." + diff)
			ThemeManager.apply_min_touch_size(diff_btn, 72.0, 48.0)
			diff_btn.pressed.connect(_on_seat_ai_diff_selected.bind(seat_key, diff))
			ai_row.add_child(diff_btn)

	return card


func _on_seat_kind_selected(seat_key: String, kind: String) -> void:
	Haptics.pulse_select()
	var cfg: Dictionary = _seat_configs[seat_key]
	cfg["kind"] = kind
	if kind == "ai":
		cfg["pin"] = ""
		if str(cfg.get("name", "")).begins_with("Oyuncu") or str(cfg.get("name", "")).begins_with("Player"):
			cfg["name"] = "Bot " + tr("seat." + seat_key)
	else:
		if str(cfg.get("name", "")).begins_with("Bot "):
			cfg["name"] = tr("seat." + seat_key)
	_rebuild_seat_cards()
	_validate_configuration()


func _on_seat_name_changed(new_text: String, seat_key: String) -> void:
	var cfg: Dictionary = _seat_configs[seat_key]
	cfg["name"] = new_text


func _on_seat_pin_changed(new_text: String, seat_key: String) -> void:
	var cfg: Dictionary = _seat_configs[seat_key]
	cfg["pin"] = new_text.strip_edges()
	_validate_configuration()


func _on_clear_seat_pin(seat_key: String) -> void:
	Haptics.pulse_select()
	var cfg: Dictionary = _seat_configs[seat_key]
	cfg["pin"] = ""
	_rebuild_seat_cards()
	_validate_configuration()


func _on_seat_ai_diff_selected(seat_key: String, diff: String) -> void:
	Haptics.pulse_select()
	var cfg: Dictionary = _seat_configs[seat_key]
	cfg["ai_difficulty"] = diff
	_rebuild_seat_cards()


func _validate_configuration() -> bool:
	var human_count := 0
	var pin_count := 0
	for seat_key: String in SEAT_KEYS:
		var cfg: Dictionary = _seat_configs[seat_key]
		if str(cfg.get("kind", "human")) == "human":
			human_count += 1
			var pin := str(cfg.get("pin", "")).strip_edges()
			if not pin.is_empty():
				if not _is_valid_pin(pin):
					validation_label.text = tr("hotseat.setup.invalid_pin") % tr("seat." + seat_key)
					validation_label.add_theme_color_override("font_color", ThemeManager.ACCENT_ERROR)
					start_hotseat_button.disabled = true
					return false
				pin_count += 1

	if human_count < 1:
		validation_label.text = tr("hotseat.setup.need_human")
		validation_label.add_theme_color_override("font_color", ThemeManager.ACCENT_ERROR)
		start_hotseat_button.disabled = true
		return false

	validation_label.text = tr("hotseat.setup.ready_summary") % [human_count, 4 - human_count, pin_count]
	validation_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	start_hotseat_button.disabled = false
	return true


func _is_valid_pin(pin: String) -> bool:
	if pin.length() < 4 or pin.length() > 6:
		return false
	for i in range(pin.length()):
		var ch := pin.unicode_at(i)
		if ch < 48 or ch > 57:
			return false
	return true


func _on_start_hotseat_pressed() -> void:
	if not _validate_configuration():
		Haptics.pulse_guard_warning()
		return
	Haptics.pulse_select()

	var seats_payload: Array = []
	for seat_key: String in SEAT_KEYS:
		var cfg: Dictionary = _seat_configs[seat_key]
		var entry := {
			"seat": seat_key,
			"kind": str(cfg.get("kind", "human")),
			"name": str(cfg.get("name", "")).strip_edges(),
			"ai_difficulty": str(cfg.get("ai_difficulty", _default_ai_difficulty)),
		}
		var pin := str(cfg.get("pin", "")).strip_edges()
		if entry["kind"] == "human" and not pin.is_empty():
			entry["pin"] = pin
		seats_payload.append(entry)

	var hotseat_cfg := {
		"variant_id": _variant_id,
		"play_mode": _play_mode,
		"folding_mode": _folding_mode,
		"seed": _seed,
		"ai_difficulty": _default_ai_difficulty,
		"seats": seats_payload,
	}

	if get_tree() != null:
		get_tree().set_meta(
			LAUNCH_META_KEY,
			{
				"session_mode": "hotseat",
				"variant_id": _variant_id,
				"play_mode": _play_mode,
				"folding_mode": _folding_mode,
				"ai_difficulty": _default_ai_difficulty,
				"seed": _seed,
				"hotseat_config": hotseat_cfg,
			},
		)
		get_tree().change_scene_to_file(GAME_TABLE_SCENE_PATH)


func _on_back_pressed() -> void:
	Haptics.pulse_select()
	get_tree().change_scene_to_file(LOBBY_SCENE_PATH)


func _on_locale_changed(_locale: String) -> void:
	_refresh_translations()
	_rebuild_seat_cards()
	_validate_configuration()


func _refresh_translations() -> void:
	back_button.text = tr("table.back_lobby")
	header_title_label.text = tr("hotseat.setup.title")
	header_subtitle_label.text = tr("hotseat.setup.subtitle")
	lang_tr_button.text = tr("ui.lang_tr")
	lang_en_button.text = tr("ui.lang_en")
	lang_tr_button.set_pressed_no_signal(I18nManager.get_locale() == "tr")
	lang_en_button.set_pressed_no_signal(I18nManager.get_locale() == "en")

	rules_title_label.text = tr("hotseat.setup.rules_title")
	variant_classic_button.text = tr("lobby.variant_classic")
	variant_101_non_fold_button.text = tr("lobby.variant_101_non_folding")
	variant_101_fold_button.text = tr("lobby.variant_101_folding")
	mode_solo_button.text = tr("mode.solo")
	mode_partnership_button.text = tr("mode.partnership")
	ai_easy_button.text = tr("ai.difficulty.easy")
	ai_medium_button.text = tr("ai.difficulty.medium")
	ai_hard_button.text = tr("ai.difficulty.hard")

	seats_section_label.text = tr("hotseat.setup.seats_title")
	start_hotseat_button.text = tr("hotseat.setup.start_button")
