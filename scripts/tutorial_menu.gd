extends Control
## Mobile Tutorial Menu displaying all 7 offline interactive tutorials from `libreokey-tutorial`
## grouped into Temel Öğreticiler (3) and İleri Seviye Öğreticiler (4) with local completion
## badges persisted in `user://tutorial_progress.cfg`.

const LOBBY_SCENE_PATH := "res://scenes/main.tscn"
const TUTORIAL_PLAYER_SCENE_PATH := "res://scenes/tutorial_player.tscn"
const TUTORIAL_META_KEY := &"libreokey_tutorial_id"
const PROGRESS_PATH := "user://tutorial_progress.cfg"
const SECTION_COMPLETED := "completed"

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var back_button: Button = %BackButton
@onready var header_title_label: Label = %HeaderTitleLabel
@onready var header_subtitle_label: Label = %HeaderSubtitleLabel
@onready var progress_badge_label: Label = %ProgressBadgeLabel
@onready var lang_tr_button: Button = %LangTrButton
@onready var lang_en_button: Button = %LangEnButton

@onready var basic_section_label: Label = %BasicSectionLabel
@onready var basic_list_vbox: VBoxContainer = %BasicListVBox
@onready var advanced_section_label: Label = %AdvancedSectionLabel
@onready var advanced_list_vbox: VBoxContainer = %AdvancedListVBox

var _bridge: Object = null
var _tutorials: Array = []
var _completed_ids: Dictionary = {}


func _ready() -> void:
	_init_bridge()
	_apply_safe_area()
	_apply_touch_minimums()
	_connect_signals()
	_load_progress()
	_load_catalog()
	_refresh_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_minimums() -> void:
	ThemeManager.apply_min_touch_size(back_button)
	ThemeManager.apply_min_touch_size(lang_tr_button)
	ThemeManager.apply_min_touch_size(lang_en_button)


func _connect_signals() -> void:
	back_button.pressed.connect(_on_back_pressed)
	lang_tr_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("tr")
	)
	lang_en_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("en")
	)
	I18nManager.locale_changed.connect(_on_locale_changed)


func _load_progress() -> void:
	_completed_ids.clear()
	var cfg := ConfigFile.new()
	if cfg.load(PROGRESS_PATH) == OK and cfg.has_section(SECTION_COMPLETED):
		for key: String in cfg.get_section_keys(SECTION_COMPLETED):
			if bool(cfg.get_value(SECTION_COMPLETED, key, false)):
				_completed_ids[key] = true


func _load_catalog() -> void:
	_tutorials.clear()
	if _bridge != null:
		var raw := str(_bridge.call("list_tutorials_json"))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			var list: Variant = parsed.get("tutorials", [])
			if list is Array and not list.is_empty():
				_tutorials = list
				return
	_tutorials = _fallback_catalog()


func _refresh_all() -> void:
	_refresh_translations()
	_rebuild_lists()


func _refresh_translations() -> void:
	back_button.text = tr("table.back_lobby")
	header_title_label.text = tr("tutorial.menu.title")
	header_subtitle_label.text = tr("tutorial.menu.subtitle")
	lang_tr_button.text = tr("ui.lang_tr")
	lang_en_button.text = tr("ui.lang_en")
	lang_tr_button.set_pressed_no_signal(I18nManager.get_locale() == "tr")
	lang_en_button.set_pressed_no_signal(I18nManager.get_locale() == "en")

	var basic_count := 0
	var adv_count := 0
	var done_count := 0
	for entry: Variant in _tutorials:
		if entry is Dictionary:
			if str(entry.get("tier", "basic")) == "basic":
				basic_count += 1
			else:
				adv_count += 1
			if _completed_ids.has(str(entry.get("id", ""))):
				done_count += 1

	basic_section_label.text = "%s (%d)" % [tr("tutorial.tier.basic_heading"), basic_count]
	advanced_section_label.text = "%s (%d)" % [tr("tutorial.tier.advanced_heading"), adv_count]
	progress_badge_label.text = tr("tutorial.menu.progress_badge") % [done_count, _tutorials.size()]


func _rebuild_lists() -> void:
	for child in basic_list_vbox.get_children():
		child.queue_free()
	for child in advanced_list_vbox.get_children():
		child.queue_free()

	var is_en := I18nManager.get_locale() == "en"
	for entry: Variant in _tutorials:
		if not (entry is Dictionary):
			continue
		var card := _build_tutorial_card(entry, is_en)
		if str(entry.get("tier", "basic")) == "basic":
			basic_list_vbox.add_child(card)
		else:
			advanced_list_vbox.add_child(card)


func _build_tutorial_card(entry: Dictionary, is_en: bool) -> PanelContainer:
	var tutorial_id := str(entry.get("id", ""))
	var is_done := _completed_ids.has(tutorial_id)
	var is_basic := str(entry.get("tier", "basic")) == "basic"
	var accent := ThemeManager.ACCENT_OK if is_done else (ThemeManager.ACCENT_INFO if is_basic else ThemeManager.ACCENT_WARN)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(accent))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 4)
	row.add_child(info_vbox)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	info_vbox.add_child(title_row)

	var title_lbl := Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.text = str(entry.get("title_en" if is_en else "title_tr", tutorial_id))
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_row.add_child(title_lbl)

	var status_lbl := Label.new()
	status_lbl.add_theme_font_size_override("font_size", 12)
	if is_done:
		status_lbl.text = "✓ " + tr("tutorial.menu.completed_badge")
		status_lbl.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	else:
		status_lbl.text = tr("tutorial.menu.new_badge")
		status_lbl.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
	title_row.add_child(status_lbl)

	var summary_lbl := Label.new()
	summary_lbl.add_theme_font_size_override("font_size", 13)
	summary_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
	summary_lbl.text = str(entry.get("summary_en" if is_en else "summary_tr", ""))
	summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_vbox.add_child(summary_lbl)

	var variant_key := str(entry.get("variant_id", "classic"))
	var play_mode := str(entry.get("play_mode", "solo"))
	var step_count := int(entry.get("step_count", 0))
	var meta_lbl := Label.new()
	meta_lbl.add_theme_font_size_override("font_size", 12)
	meta_lbl.add_theme_color_override("font_color", Color(0.75, 0.82, 0.88, 1.0))
	var mode_text := tr("mode.partnership") if play_mode == "partnership" else tr("mode.solo")
	meta_lbl.text = "%s • %s • %s" % [
		tr("variant." + variant_key + ".name"),
		mode_text,
		tr("tutorial.menu.steps_count") % step_count,
	]
	info_vbox.add_child(meta_lbl)

	var launch_btn := Button.new()
	launch_btn.text = tr("tutorial.menu.replay") if is_done else tr("tutorial.menu.start")
	ThemeManager.apply_min_touch_size(launch_btn, 128.0, 48.0)
	launch_btn.pressed.connect(_on_launch_tutorial.bind(tutorial_id))
	row.add_child(launch_btn)

	return card


func _on_launch_tutorial(tutorial_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().set_meta(TUTORIAL_META_KEY, tutorial_id)
		get_tree().change_scene_to_file(TUTORIAL_PLAYER_SCENE_PATH)


func _on_back_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	get_tree().change_scene_to_file(LOBBY_SCENE_PATH)


func _on_locale_changed(_locale: String) -> void:
	_refresh_all()


func _fallback_catalog() -> Array:
	return [
		{
			"id": "classic_basics",
			"tier": "basic",
			"variant_id": "classic",
			"play_mode": "solo",
			"step_count": 4,
			"title_tr": "Klasik Okey Temelleri",
			"title_en": "Classic Okey Basics",
			"summary_tr": "Gösterge ilanı, gerçek Okey taşı, taş çekme, per/seri dizme ve eli bitirme.",
			"summary_en": "Indicator declaration, real Okey wildcard, drawing, forming sets/runs, and finishing.",
		},
		{
			"id": "okey101_basics",
			"tier": "basic",
			"variant_id": "okey101",
			"play_mode": "solo",
			"step_count": 4,
			"title_tr": "101 Okey Temelleri",
			"title_en": "101 Okey Basics",
			"summary_tr": "101 barajını geçerek el açma, masadaki ele işleme ve +101 cezadan kaçınma.",
			"summary_en": "Opening past the 101 threshold, laying off onto table melds, and avoiding +101 penalties.",
		},
		{
			"id": "partnership_mode",
			"tier": "basic",
			"variant_id": "classic",
			"play_mode": "partnership",
			"step_count": 3,
			"title_tr": "Ortili (2v2) Mod",
			"title_en": "Partnership (2v2) Mode",
			"summary_tr": "Karşı koltuktaki ortağınızla takım puanlaması ve ortak dostu taş atımı.",
			"summary_en": "Team scoring with your partner across the table and partner-friendly discarding.",
		},
		{
			"id": "tile_counting_and_reading",
			"tier": "advanced",
			"variant_id": "classic",
			"play_mode": "solo",
			"step_count": 3,
			"title_tr": "Taş Sayma ve Rakip Okuma",
			"title_en": "Tile Counting & Reading Opponents",
			"summary_tr": "Açık atılan taşları takip ederek ölü taşları ayırt etme ve rakibi beslememe.",
			"summary_en": "Tracking visible discards to identify dead outs and avoid feeding the next opponent.",
		},
		{
			"id": "pairs_and_okey_hoarding",
			"tier": "advanced",
			"variant_id": "classic",
			"play_mode": "solo",
			"step_count": 3,
			"title_tr": "Çifte Gitme ve Okey Saklama",
			"title_en": "Going for Pairs & Okey Hoarding",
			"summary_tr": "7 çift (Çifte 2x) ile el kurma ve gerçek Okey atarak 4x bitiş taktiği.",
			"summary_en": "Building 7 pairs (2x) and holding the real Okey for a 4x finishing discard.",
		},
		{
			"id": "okey101_folding_and_layoff",
			"tier": "advanced",
			"variant_id": "okey101",
			"play_mode": "solo",
			"step_count": 4,
			"title_tr": "101 Katlamalı ve İşleme Taktikleri",
			"title_en": "101 Folding & Lay-Off Tactics",
			"summary_tr": "Katlamalı barajı aşma, seri işleme ve masadaki gerçek Okey taşını takaslama.",
			"summary_en": "Beating the folding threshold, laying off tiles, and swapping a wildcard off the table.",
		},
		{
			"id": "risk_and_penalty_management",
			"tier": "advanced",
			"variant_id": "okey101",
			"play_mode": "solo",
			"step_count": 3,
			"title_tr": "Risk ve Ceza Yönetimi",
			"title_en": "Risk & Penalty Management",
			"summary_tr": "İşler taş koruyucusu, bitmeden Okey atma tuzağı ve güvenli Okey bitişi.",
			"summary_en": "Playable-tile guard, non-winning Okey traps, and executing a safe winning Okey finish.",
		},
	]
