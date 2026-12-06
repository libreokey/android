extends Control
## Main mobile Home Menu offering 4 clear >=48dp paths:
## 1. Single Player (100% offline & account-free: Klasik / 101 Non-Folding / 101 Folding, Solo / 2v2, AI)
## 2. Play Online (Official + Self-Hosted servers, email-less auth, OKY-XXXX friend tables, quick chat, achievements)
## 3. Hotseat (100% offline Pass & Play / Elden Ele with optional per-seat PINs & AI fill)
## 4. Touch Spotlight Tutorial Menu (100% offline 3 Basic + 4 Advanced lessons with local progress)
##
## Also includes a >=48dp CC0 player portrait picker, quick SFX mute toggle,
## eye-friendly / colorblind tile palette preview, and LibreOkeyBridge diagnostics.

const GAME_TABLE_SCENE_PATH := "res://scenes/game_table.tscn"
const HOTSEAT_SETUP_SCENE_PATH := "res://scenes/hotseat_setup.tscn"
const TUTORIAL_MENU_SCENE_PATH := "res://scenes/tutorial_menu.tscn"
const ONLINE_AUTH_SCENE_PATH := "res://scenes/online_auth.tscn"
const ONLINE_LOBBY_SCENE_PATH := "res://scenes/online_lobby.tscn"
const LAUNCH_META_KEY := &"libreokey_launch_config"
const TUTORIAL_PROGRESS_PATH := "user://tutorial_progress.cfg"
const SECTION_COMPLETED := "completed"
const TOTAL_TUTORIALS := 7

const PREVIEW_TILES := [
	{"kind": "numbered", "color": "red", "number": 7},
	{"kind": "numbered", "color": "yellow", "number": 13},
	{"kind": "numbered", "color": "blue", "number": 1},
	{"kind": "numbered", "color": "black", "number": 10},
	{"kind": "false_okey", "color": "yellow", "number": 0},
]

const VARIANT_CYCLE := ["classic", "okey101"]

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var app_title_label: Label = %AppTitleLabel
@onready var app_subtitle_label: Label = %AppSubtitleLabel
@onready var audio_mute_button: Button = %AudioMuteButton
@onready var lang_tr_button: Button = %LangTrButton
@onready var lang_en_button: Button = %LangEnButton
@onready var colorblind_toggle: CheckButton = %ColorblindToggle

@onready var single_player_panel: PanelContainer = %SinglePlayerPanel
@onready var launch_title_label: Label = %LaunchTitleLabel
@onready var launch_guard_hint_label: Label = %LaunchGuardHintLabel
@onready var variant_classic_button: Button = %VariantClassicButton
@onready var variant_101_non_fold_button: Button = %Variant101NonFoldButton
@onready var variant_101_fold_button: Button = %Variant101FoldButton
@onready var mode_solo_button: Button = %ModeSoloButton
@onready var mode_partnership_button: Button = %ModePartnershipButton
@onready var ai_easy_button: Button = %AiEasyButton
@onready var ai_medium_button: Button = %AiMediumButton
@onready var ai_hard_button: Button = %AiHardButton
@onready var start_table_button: Button = %StartTableButton

@onready var online_card_panel: PanelContainer = %OnlineCardPanel
@onready var online_card_title_label: Label = %OnlineCardTitleLabel
@onready var online_card_status_label: Label = %OnlineCardStatusLabel
@onready var online_card_desc_label: Label = %OnlineCardDescLabel
@onready var open_online_button: Button = %OpenOnlineButton

@onready var portrait_picker_panel: PanelContainer = %PortraitPickerPanel
@onready var portrait_picker_title_label: Label = %PortraitPickerTitleLabel
@onready var portrait_selected_label: Label = %PortraitSelectedLabel
@onready var portrait_picker_hint_label: Label = %PortraitPickerHintLabel
@onready var portrait_buttons_row: HBoxContainer = %PortraitButtonsRow

@onready var hotseat_card_panel: PanelContainer = %HotseatCardPanel
@onready var hotseat_card_title_label: Label = %HotseatCardTitleLabel
@onready var hotseat_card_desc_label: Label = %HotseatCardDescLabel
@onready var open_hotseat_button: Button = %OpenHotseatButton

@onready var tutorial_card_panel: PanelContainer = %TutorialCardPanel
@onready var tutorial_card_title_label: Label = %TutorialCardTitleLabel
@onready var tutorial_progress_label: Label = %TutorialProgressLabel
@onready var tutorial_card_desc_label: Label = %TutorialCardDescLabel
@onready var open_tutorial_button: Button = %OpenTutorialButton

@onready var tile_preview_title_label: Label = %TilePreviewTitleLabel
@onready var palette_mode_label: Label = %PaletteModeLabel
@onready var tile_preview_hint_label: Label = %TilePreviewHintLabel
@onready var tile_preview_row: HBoxContainer = %TilePreviewRow
@onready var indicator_demo_label: Label = %IndicatorDemoLabel
@onready var switch_variant_button: Button = %SwitchVariantButton
@onready var refresh_deal_button: Button = %RefreshDealButton

@onready var bridge_title_label: Label = %BridgeTitleLabel
@onready var bridge_status_label: Label = %BridgeStatusLabel
@onready var bridge_details_label: RichTextLabel = %BridgeDetailsLabel
@onready var footer_label: Label = %FooterLabel

var _bridge: Object = null
var _variant_index: int = 0
var _deal_seed: int = 42

var _selected_variant_id: String = "classic"
var _selected_folding_mode: String = "non_folding"
var _selected_play_mode: String = "solo"
var _selected_ai_difficulty: String = "medium"


func _ready() -> void:
	_init_bridge()
	_apply_card_styles()
	_apply_touch_target_minimums()
	_apply_safe_area()

	audio_mute_button.toggled.connect(_on_audio_mute_toggled)
	lang_tr_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("tr")
	)
	lang_en_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("en")
	)
	colorblind_toggle.toggled.connect(func(pressed: bool) -> void:
		AudioManager.play_select()
		ThemeManager.set_colorblind_mode(pressed)
	)
	switch_variant_button.pressed.connect(_on_switch_variant_pressed)
	refresh_deal_button.pressed.connect(_on_refresh_deal_pressed)

	variant_classic_button.pressed.connect(func() -> void: _select_table_variant("classic", "non_folding"))
	variant_101_non_fold_button.pressed.connect(func() -> void: _select_table_variant("okey101", "non_folding"))
	variant_101_fold_button.pressed.connect(func() -> void: _select_table_variant("okey101", "folding"))
	mode_solo_button.pressed.connect(func() -> void: _select_play_mode("solo"))
	mode_partnership_button.pressed.connect(func() -> void: _select_play_mode("partnership"))
	ai_easy_button.pressed.connect(func() -> void: _select_ai_difficulty("easy"))
	ai_medium_button.pressed.connect(func() -> void: _select_ai_difficulty("medium"))
	ai_hard_button.pressed.connect(func() -> void: _select_ai_difficulty("hard"))
	start_table_button.pressed.connect(_on_start_table_pressed)

	open_online_button.pressed.connect(_on_open_online_pressed)
	open_hotseat_button.pressed.connect(_on_open_hotseat_pressed)
	open_tutorial_button.pressed.connect(_on_open_tutorial_pressed)

	I18nManager.locale_changed.connect(_on_locale_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)
	AudioManager.audio_settings_changed.connect(_on_audio_settings_changed)
	PortraitCatalog.player_portrait_changed.connect(_on_player_portrait_changed)

	colorblind_toggle.set_pressed_no_signal(ThemeManager.is_colorblind_mode())
	_sync_launch_selector_buttons()
	_refresh_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _apply_card_styles() -> void:
	single_player_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_OK))
	online_card_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))
	portrait_picker_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.UI_SURFACE_ELEVATED))
	hotseat_card_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	tutorial_card_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_target_minimums() -> void:
	var controls: Array[Control] = [
		audio_mute_button,
		lang_tr_button,
		lang_en_button,
		colorblind_toggle,
		variant_classic_button,
		variant_101_non_fold_button,
		variant_101_fold_button,
		mode_solo_button,
		mode_partnership_button,
		ai_easy_button,
		ai_medium_button,
		ai_hard_button,
		start_table_button,
		open_online_button,
		open_hotseat_button,
		open_tutorial_button,
		switch_variant_button,
		refresh_deal_button,
	]
	for control: Control in controls:
		ThemeManager.apply_min_touch_size(control)


func _on_audio_mute_toggled(pressed: bool) -> void:
	Haptics.pulse_select()
	AudioManager.set_enabled(pressed)
	if pressed:
		AudioManager.play_select()
	_sync_audio_button()


func _on_audio_settings_changed(_muted: bool, _volume: float) -> void:
	_sync_audio_button()


func _sync_audio_button() -> void:
	var enabled := AudioManager.is_enabled()
	audio_mute_button.set_pressed_no_signal(enabled)
	audio_mute_button.text = tr("ui.sfx_on") if enabled else tr("ui.sfx_off")


func _on_player_portrait_changed(_portrait_id: String) -> void:
	_refresh_portrait_picker()


func _on_portrait_selected(portrait_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	PortraitCatalog.set_player_portrait(portrait_id)
	_refresh_portrait_picker()


func _select_table_variant(variant_id: String, folding_mode: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_variant_id = variant_id
	_selected_folding_mode = folding_mode
	_variant_index = 0 if variant_id == "classic" else 1
	_sync_launch_selector_buttons()
	_refresh_bridge_readout()


func _select_play_mode(play_mode: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_play_mode = play_mode
	_sync_launch_selector_buttons()


func _select_ai_difficulty(difficulty: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_ai_difficulty = difficulty
	_sync_launch_selector_buttons()


func _sync_launch_selector_buttons() -> void:
	variant_classic_button.set_pressed_no_signal(_selected_variant_id == "classic")
	variant_101_non_fold_button.set_pressed_no_signal(
		_selected_variant_id == "okey101" and _selected_folding_mode == "non_folding"
	)
	variant_101_fold_button.set_pressed_no_signal(
		_selected_variant_id == "okey101" and _selected_folding_mode == "folding"
	)
	mode_solo_button.set_pressed_no_signal(_selected_play_mode == "solo")
	mode_partnership_button.set_pressed_no_signal(_selected_play_mode == "partnership")
	ai_easy_button.set_pressed_no_signal(_selected_ai_difficulty == "easy")
	ai_medium_button.set_pressed_no_signal(_selected_ai_difficulty == "medium")
	ai_hard_button.set_pressed_no_signal(_selected_ai_difficulty == "hard")


func _on_start_table_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().set_meta(
			LAUNCH_META_KEY,
			{
				"session_mode": "single_player",
				"variant_id": _selected_variant_id,
				"play_mode": _selected_play_mode,
				"folding_mode": _selected_folding_mode,
				"ai_difficulty": _selected_ai_difficulty,
				"seed": _deal_seed,
				"seat_portraits": PortraitCatalog.assign_table_portraits(),
			},
		)
		get_tree().change_scene_to_file(GAME_TABLE_SCENE_PATH)


func _on_open_online_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		var target := ONLINE_LOBBY_SCENE_PATH if OnlineClient.is_authenticated() else ONLINE_AUTH_SCENE_PATH
		get_tree().change_scene_to_file(target)


func _on_open_hotseat_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().change_scene_to_file(HOTSEAT_SETUP_SCENE_PATH)


func _on_open_tutorial_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().change_scene_to_file(TUTORIAL_MENU_SCENE_PATH)


func _on_locale_changed(_locale: String) -> void:
	_refresh_all()


func _on_theme_changed(enabled: bool) -> void:
	colorblind_toggle.set_pressed_no_signal(enabled)
	_refresh_palette_and_tiles()


func _on_switch_variant_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_variant_index = (_variant_index + 1) % VARIANT_CYCLE.size()
	_selected_variant_id = VARIANT_CYCLE[_variant_index]
	_sync_launch_selector_buttons()
	_refresh_bridge_readout()


func _on_refresh_deal_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_deal_seed += 1
	_refresh_bridge_readout()


func _refresh_all() -> void:
	_refresh_translations()
	_sync_audio_button()
	_refresh_online_card_status()
	_refresh_portrait_picker()
	_refresh_tutorial_progress_badge()
	_refresh_palette_and_tiles()
	_refresh_bridge_readout()


func _refresh_online_card_status() -> void:
	if OnlineClient.is_authenticated():
		var uname := OnlineClient.get_username()
		online_card_status_label.text = "%s • %s" % [uname, tr("online.status.connected")]
		online_card_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	elif OnlineClient.has_saved_session():
		var uname := OnlineClient.get_username()
		online_card_status_label.text = "%s • %s" % [uname, tr("online.server.official_tag") if OnlineClient.is_using_official_server() else tr("online.server.community_tag")]
		online_card_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO)
	else:
		online_card_status_label.text = tr("lobby.online_servers_badge")
		online_card_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO)


func _refresh_translations() -> void:
	app_title_label.text = tr("app.title")
	app_subtitle_label.text = tr("app.subtitle")
	lang_tr_button.text = tr("ui.lang_tr")
	lang_en_button.text = tr("ui.lang_en")
	lang_tr_button.set_pressed_no_signal(I18nManager.get_locale() == "tr")
	lang_en_button.set_pressed_no_signal(I18nManager.get_locale() == "en")

	colorblind_toggle.text = tr("ui.colorblind_mode")
	launch_title_label.text = tr("lobby.single_player_title")
	launch_guard_hint_label.text = tr("lobby.launch_hint")
	variant_classic_button.text = tr("lobby.variant_classic")
	variant_101_non_fold_button.text = tr("lobby.variant_101_non_folding")
	variant_101_fold_button.text = tr("lobby.variant_101_folding")
	mode_solo_button.text = tr("mode.solo")
	mode_partnership_button.text = tr("mode.partnership")
	ai_easy_button.text = tr("ai.difficulty.easy")
	ai_medium_button.text = tr("ai.difficulty.medium")
	ai_hard_button.text = tr("ai.difficulty.hard")
	start_table_button.text = tr("lobby.start_single_player")

	online_card_title_label.text = tr("lobby.online_title")
	online_card_desc_label.text = tr("lobby.online_desc")
	open_online_button.text = tr("lobby.online_open")

	portrait_picker_title_label.text = tr("portrait.picker_title")
	portrait_picker_hint_label.text = tr("portrait.picker_hint")

	hotseat_card_title_label.text = tr("lobby.hotseat_title")
	hotseat_card_desc_label.text = tr("lobby.hotseat_desc")
	open_hotseat_button.text = tr("lobby.hotseat_open")

	tutorial_card_title_label.text = tr("lobby.tutorial_title")
	tutorial_card_desc_label.text = tr("lobby.tutorial_desc")
	open_tutorial_button.text = tr("lobby.tutorial_open")

	tile_preview_title_label.text = tr("ui.tile_preview_title")
	tile_preview_hint_label.text = tr("ui.tile_preview_hint")
	switch_variant_button.text = tr("ui.switch_variant_button")
	refresh_deal_button.text = tr("ui.preview_deal_button")
	bridge_title_label.text = tr("ui.bridge_title")
	footer_label.text = tr("ui.touch_budget_note")


func _refresh_portrait_picker() -> void:
	var selected_id := PortraitCatalog.get_player_portrait()
	portrait_selected_label.text = tr("portrait.selected_label") % PortraitCatalog.get_portrait_name(selected_id)

	for child in portrait_buttons_row.get_children():
		child.queue_free()

	for pid: String in PortraitCatalog.PORTRAIT_IDS:
		var is_selected := pid == selected_id
		var btn := Button.new()
		btn.toggle_mode = true
		btn.button_pressed = is_selected
		btn.expand_icon = true
		btn.icon = PortraitCatalog.get_portrait_texture(pid)
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.tooltip_text = PortraitCatalog.get_portrait_name(pid)
		ThemeManager.apply_min_touch_size(btn, 64.0, 64.0)

		var border := ThemeManager.ACCENT_OK if is_selected else ThemeManager.UI_SURFACE_ELEVATED
		var bg := Color(0.16, 0.30, 0.24, 1.0) if is_selected else ThemeManager.UI_BG_DEEP
		var style := ThemeManager.make_tile_stylebox(border, 3 if is_selected else 1, bg)
		style.set_corner_radius_all(12)
		style.content_margin_left = 6.0
		style.content_margin_right = 6.0
		style.content_margin_top = 6.0
		style.content_margin_bottom = 6.0
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("pressed", style)
		btn.pressed.connect(_on_portrait_selected.bind(pid))
		portrait_buttons_row.add_child(btn)


func _refresh_tutorial_progress_badge() -> void:
	var completed := 0
	var cfg := ConfigFile.new()
	if cfg.load(TUTORIAL_PROGRESS_PATH) == OK and cfg.has_section(SECTION_COMPLETED):
		for key: String in cfg.get_section_keys(SECTION_COMPLETED):
			if bool(cfg.get_value(SECTION_COMPLETED, key, false)):
				completed += 1
	tutorial_progress_label.text = tr("tutorial.menu.progress_badge") % [completed, TOTAL_TUTORIALS]


func _refresh_palette_and_tiles() -> void:
	palette_mode_label.text = tr("ui.colorblind_on") if ThemeManager.is_colorblind_mode() else tr("ui.colorblind_off")

	for child in tile_preview_row.get_children():
		child.queue_free()

	for spec: Dictionary in PREVIEW_TILES:
		tile_preview_row.add_child(_build_tile_card(spec))


func _build_tile_card(spec: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(92, 124)
	card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox())

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var kind := str(spec.get("kind", "numbered"))
	var color_key := str(spec.get("color", "black"))
	var ink_color := ThemeManager.get_tile_color(color_key)
	var symbol := ThemeManager.get_tile_symbol(color_key)

	var marker_label := Label.new()
	marker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker_label.add_theme_font_size_override("font_size", 16)
	marker_label.add_theme_color_override("font_color", ink_color)
	marker_label.text = symbol if not symbol.is_empty() else " "
	vbox.add_child(marker_label)

	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 30 if kind == "numbered" else 15)
	value_label.add_theme_color_override("font_color", ink_color)
	value_label.text = str(spec.get("number", 0)) if kind == "numbered" else tr("tile.okey_badge")
	vbox.add_child(value_label)

	var caption_label := Label.new()
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.add_theme_font_size_override("font_size", 12)
	caption_label.add_theme_color_override("font_color", ThemeManager.UI_SURFACE_ELEVATED)
	caption_label.text = tr("tile.color." + color_key) if kind == "numbered" else tr("tile.false_okey")
	vbox.add_child(caption_label)

	return card


func _refresh_bridge_readout() -> void:
	if _bridge == null:
		bridge_status_label.text = tr("ui.bridge_unavailable")
		bridge_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
		indicator_demo_label.text = "%s: %s 13 -> %s 1" % [
			tr("ui.indicator_demo_label"),
			tr("tile.color.yellow"),
			tr("tile.color.yellow"),
		]
		bridge_details_label.text = (
			"%s: %s\n%s: arm64-v8a, armeabi-v7a"
			% [
				tr("ui.bridge_deck_label"),
				"106 " + tr("ui.bridge_tiles_unit"),
				tr("ui.bridge_abis_label"),
			]
		)
		return

	bridge_status_label.text = tr("ui.bridge_connected")
	bridge_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)

	var version := str(_bridge.call("core_version"))
	var deck_size := int(_bridge.call("standard_deck_size"))
	var abis: PackedStringArray = _bridge.call("target_android_abis")
	var variants_raw := str(_bridge.call("default_variant_descriptors_json"))
	var indicator_raw := str(_bridge.call("resolve_indicator_json", "yellow", 13))
	var current_variant: String = VARIANT_CYCLE[_variant_index]
	var deal_raw := str(_bridge.call("preview_deal_json", current_variant, _deal_seed))

	var indicator_data: Variant = JSON.parse_string(indicator_raw)
	if indicator_data is Dictionary and bool(indicator_data.get("ok", false)):
		var ind: Dictionary = indicator_data["indicator"]
		var okey: Dictionary = indicator_data["okey_face"]
		indicator_demo_label.text = "%s: %s %d -> %s %d" % [
			tr("ui.indicator_demo_label"),
			_format_color_name(str(ind.get("color", ""))),
			int(ind.get("number", 0)),
			_format_color_name(str(okey.get("color", ""))),
			int(okey.get("number", 0)),
		]

	var lines: PackedStringArray = []
	lines.append("%s: v%s" % [tr("ui.bridge_version_label"), version])
	lines.append("%s: %d %s" % [tr("ui.bridge_deck_label"), deck_size, tr("ui.bridge_tiles_unit")])
	lines.append("%s: %s" % [tr("ui.bridge_abis_label"), ", ".join(abis)])

	var variants_data: Variant = JSON.parse_string(variants_raw)
	if variants_data is Array:
		var variant_names: PackedStringArray = []
		for entry: Variant in variants_data:
			if entry is Dictionary:
				var name_key := str(entry.get("name_key", entry.get("id", "")))
				variant_names.append(tr(name_key))
		lines.append("%s (%d): %s" % [tr("ui.bridge_variants_label"), variants_data.size(), ", ".join(variant_names)])

	var deal_data: Variant = JSON.parse_string(deal_raw)
	if deal_data is Dictionary and bool(deal_data.get("ok", false)):
		var ind: Dictionary = deal_data["indicator"]
		var okey: Dictionary = deal_data["okey_face"]
		var remaining := int(deal_data.get("remaining_deck", 0))
		var counts: Array = deal_data.get("hand_counts", [])
		lines.append("")
		lines.append("%s [%s | seed=%d]" % [
			tr("ui.bridge_deal_label"),
			tr("variant." + current_variant + ".name"),
			_deal_seed,
		])
		lines.append("  • %s: %s %d -> %s %d" % [
			tr("ui.indicator_demo_label"),
			_format_color_name(str(ind.get("color", ""))),
			int(ind.get("number", 0)),
			_format_color_name(str(okey.get("color", ""))),
			int(okey.get("number", 0)),
		])
		lines.append("  • %s: %d %s | %s" % [
			tr("ui.bridge_remaining_label"),
			remaining,
			tr("ui.bridge_tiles_unit"),
			str(counts),
		])

	bridge_details_label.text = "\n".join(lines)


func _format_color_name(color_key: String) -> String:
	var localized := tr("tile.color." + color_key)
	var sym := ThemeManager.get_tile_symbol(color_key)
	return "%s %s" % [sym, localized] if not sym.is_empty() else localized
