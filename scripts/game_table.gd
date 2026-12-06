extends Control
## Mis-tap-protected mobile 2D Okey game table driving live Offline Single-Player (with
## zero-leakage `libreokey-ai` bots & 'İpucu Al' tactical hints), PIN-protected Pass-the-Device
## Hotseat, and local Klasik / 101 Okey sessions via `LibreOkeyBridge`.
##
## Ergonomics & safety guarantees:
## - Single tap on any rack tile ONLY selects & elevates it (NEVER discards!).
## - Two persisted mobile discard flows (`select_confirm` and `drag_drop` with drag threshold).
## - >=48dp minimum touch targets on every interactive button and control.
## - Display safe-area insets on all 4 edges via `DisplayServer.get_display_safe_area()`.
## - 101 Move Guard (`warn`, `block`, `off`) with visual risk badges, confirmation sheet,
##   and valid target meld highlighting.
## - Full-screen opaque PIN privacy curtain (`HotseatCurtain`) between Hotseat human turns.
## - Distinct CC0 portraits on all 4 seats, tactile Ogg Vorbis SFX (`AudioManager`), and
##   2D confetti + warm gold shimmer round-win celebration (`WinCelebration`).

const SETTINGS_PATH := "user://settings.cfg"
const SECTION_CONTROLS := "controls"
const KEY_DISCARD_MODE := "discard_mode"
const SECTION_OKEY101 := "okey101"
const KEY_GUARD_MODE := "okey101_guard_mode"

const DISCARD_MODE_SELECT_CONFIRM := "select_confirm"
const DISCARD_MODE_DRAG_DROP := "drag_drop"

const GUARD_MODE_WARN := "warn"
const GUARD_MODE_BLOCK := "block"
const GUARD_MODE_OFF := "off"

const LOBBY_SCENE_PATH := "res://scenes/main.tscn"
const LAUNCH_META_KEY := &"libreokey_launch_config"
const AI_TURN_DELAY_SEC := 0.42

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var back_button: Button = %BackButton
@onready var session_title_label: Label = %SessionTitleLabel
@onready var turn_status_label: Label = %TurnStatusLabel
@onready var mode_badge_label: Label = %ModeBadgeLabel
@onready var settings_button: Button = %SettingsButton
@onready var new_round_button: Button = %NewRoundButton

@onready var seat_south_card: PanelContainer = %SeatSouthCard
@onready var seat_south_portrait: TextureRect = %SeatSouthPortrait
@onready var seat_south_label: Label = %SeatSouthLabel
@onready var seat_east_card: PanelContainer = %SeatEastCard
@onready var seat_east_portrait: TextureRect = %SeatEastPortrait
@onready var seat_east_label: Label = %SeatEastLabel
@onready var seat_north_card: PanelContainer = %SeatNorthCard
@onready var seat_north_portrait: TextureRect = %SeatNorthPortrait
@onready var seat_north_label: Label = %SeatNorthLabel
@onready var seat_west_card: PanelContainer = %SeatWestCard
@onready var seat_west_portrait: TextureRect = %SeatWestPortrait
@onready var seat_west_label: Label = %SeatWestLabel

@onready var indicator_label: Label = %IndicatorLabel
@onready var draw_stock_button: Button = %DrawStockButton
@onready var draw_discard_button: Button = %DrawDiscardButton
@onready var discard_drop_zone: DiscardDropZone = %DiscardDropZone

@onready var melds_panel: PanelContainer = %MeldsPanel
@onready var melds_header_label: Label = %MeldsHeaderLabel
@onready var melds_flow: HFlowContainer = %MeldsFlow

@onready var status_banner_label: Label = %StatusBannerLabel
@onready var hint_banner_panel: PanelContainer = %HintBannerPanel
@onready var hint_banner_label: Label = %HintBannerLabel
@onready var hint_close_button: Button = %HintCloseButton

@onready var hint_button: Button = %HintButton
@onready var sort_runs_button: Button = %SortRunsButton
@onready var sort_sets_button: Button = %SortSetsButton
@onready var declare_indicator_button: Button = %DeclareIndicatorButton
@onready var finish_round_button: Button = %FinishRoundButton
@onready var meld_select_button: Button = %MeldSelectButton
@onready var stage_group_button: Button = %StageGroupButton
@onready var open_series_button: Button = %OpenSeriesButton
@onready var open_pairs_button: Button = %OpenPairsButton
@onready var lay_off_button: Button = %LayOffButton
@onready var confirm_discard_button: Button = %ConfirmDiscardButton

@onready var rack_view: RackView = %RackView

@onready var guard_modal_overlay: ColorRect = %GuardModalOverlay
@onready var guard_sheet: PanelContainer = %GuardSheet
@onready var guard_title_label: Label = %GuardTitleLabel
@onready var guard_body_label: Label = %GuardBodyLabel
@onready var guard_cancel_button: Button = %GuardCancelButton
@onready var guard_lay_off_button: Button = %GuardLayOffButton
@onready var guard_force_button: Button = %GuardForceButton

@onready var settings_modal_overlay: ColorRect = %SettingsModalOverlay
@onready var settings_sheet: PanelContainer = %SettingsSheet
@onready var settings_title_label: Label = %SettingsTitleLabel
@onready var discard_mode_label: Label = %DiscardModeLabel
@onready var mode_select_confirm_button: Button = %ModeSelectConfirmButton
@onready var mode_drag_drop_button: Button = %ModeDragDropButton
@onready var guard_mode_label: Label = %GuardModeLabel
@onready var guard_warn_button: Button = %GuardWarnButton
@onready var guard_block_button: Button = %GuardBlockButton
@onready var guard_off_button: Button = %GuardOffButton
@onready var haptics_toggle: CheckButton = %HapticsToggle
@onready var sfx_toggle: CheckButton = %SfxToggle
@onready var colorblind_toggle: CheckButton = %ColorblindToggle
@onready var sfx_volume_label: Label = %SfxVolumeLabel
@onready var sfx_volume_slider: HSlider = %SfxVolumeSlider
@onready var lang_tr_button: Button = %LangTrButton
@onready var lang_en_button: Button = %LangEnButton
@onready var settings_close_button: Button = %SettingsCloseButton

@onready var hotseat_curtain: HotseatCurtain = %HotseatCurtain
@onready var win_celebration: WinCelebration = %WinCelebration

var _bridge: Object = null
var _session_mode: String = "single_player"
var _variant_id: String = "classic"
var _play_mode: String = "solo"
var _folding_mode: String = "non_folding"
var _ai_difficulty: String = "medium"
var _seed: int = 42
var _hotseat_config: Dictionary = {}
var _seat_portraits: Dictionary = {}

var _discard_mode: String = DISCARD_MODE_SELECT_CONFIRM
var _guard_mode: String = GUARD_MODE_WARN

var _snapshot: Dictionary = {}
var _selected_tile_id: int = -1
var _selected_tile_data: Dictionary = {}
var _staged_groups: Array = []
var _highlighted_meld_ids: Array[int] = []
var _pending_guard_tile_id: int = -1
var _pending_guard_report: Dictionary = {}
var _last_hint_payload: Dictionary = {}
var _ai_turn_timer: Timer = null
var _celebration_shown_for_round: bool = false


func _ready() -> void:
	_load_user_settings()
	_read_launch_config()
	_init_bridge()
	_init_ai_timer()
	_apply_styles()
	_apply_touch_target_minimums()
	_apply_safe_area()
	_connect_signals()
	_sync_settings_controls()
	_start_session()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _init_ai_timer() -> void:
	_ai_turn_timer = Timer.new()
	_ai_turn_timer.one_shot = true
	_ai_turn_timer.wait_time = AI_TURN_DELAY_SEC
	_ai_turn_timer.timeout.connect(_on_ai_turn_timer_timeout)
	add_child(_ai_turn_timer)


func _read_launch_config() -> void:
	var custom_portraits: Dictionary = {}
	if get_tree() != null and get_tree().has_meta(LAUNCH_META_KEY):
		var cfg: Variant = get_tree().get_meta(LAUNCH_META_KEY)
		if cfg is Dictionary:
			_session_mode = str(cfg.get("session_mode", "single_player"))
			_variant_id = str(cfg.get("variant_id", _variant_id))
			_play_mode = str(cfg.get("play_mode", _play_mode))
			_folding_mode = str(cfg.get("folding_mode", _folding_mode))
			_ai_difficulty = str(cfg.get("ai_difficulty", _ai_difficulty))
			_seed = int(cfg.get("seed", _seed))
			var hs: Variant = cfg.get("hotseat_config", {})
			_hotseat_config = hs.duplicate(true) if hs is Dictionary else {}
			var sp: Variant = cfg.get("seat_portraits", {})
			if sp is Dictionary:
				custom_portraits = sp.duplicate(true)
	_seat_portraits = PortraitCatalog.assign_table_portraits(custom_portraits)


func _seat_portrait_id(seat_key: String) -> String:
	if _seat_portraits.has(seat_key):
		return PortraitCatalog.normalize_portrait_id(str(_seat_portraits[seat_key]))
	return PortraitCatalog.get_player_portrait()


func _apply_styles() -> void:
	hint_banner_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	guard_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_ERROR))
	settings_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.UI_SURFACE_ELEVATED))


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_target_minimums() -> void:
	var buttons: Array[Control] = [
		back_button,
		settings_button,
		new_round_button,
		draw_stock_button,
		draw_discard_button,
		hint_close_button,
		hint_button,
		sort_runs_button,
		sort_sets_button,
		declare_indicator_button,
		finish_round_button,
		meld_select_button,
		stage_group_button,
		open_series_button,
		open_pairs_button,
		lay_off_button,
		confirm_discard_button,
		guard_cancel_button,
		guard_lay_off_button,
		guard_force_button,
		mode_select_confirm_button,
		mode_drag_drop_button,
		guard_warn_button,
		guard_block_button,
		guard_off_button,
		haptics_toggle,
		sfx_toggle,
		colorblind_toggle,
		sfx_volume_slider,
		lang_tr_button,
		lang_en_button,
		settings_close_button,
	]
	for control: Control in buttons:
		ThemeManager.apply_min_touch_size(control)


func _connect_signals() -> void:
	back_button.pressed.connect(_on_back_to_lobby_pressed)
	settings_button.pressed.connect(_on_open_settings_pressed)
	new_round_button.pressed.connect(_on_new_round_pressed)

	draw_stock_button.pressed.connect(_on_draw_stock_pressed)
	draw_discard_button.pressed.connect(_on_draw_discard_pressed)

	discard_drop_zone.tile_dropped_for_discard.connect(_on_discard_zone_dropped)
	discard_drop_zone.drag_rejected_short_distance.connect(_on_drag_rejected_short_distance)

	hint_close_button.pressed.connect(_on_hint_close_pressed)
	hint_button.pressed.connect(_on_hint_pressed)

	sort_runs_button.pressed.connect(func() -> void: _on_sort_pressed("runs"))
	sort_sets_button.pressed.connect(func() -> void: _on_sort_pressed("sets"))
	declare_indicator_button.pressed.connect(_on_declare_indicator_pressed)
	finish_round_button.pressed.connect(_on_finish_classic_pressed)

	meld_select_button.toggled.connect(_on_meld_select_toggled)
	stage_group_button.pressed.connect(_on_stage_group_pressed)
	open_series_button.pressed.connect(_on_open_series_pressed)
	open_pairs_button.pressed.connect(_on_open_pairs_pressed)
	lay_off_button.pressed.connect(_on_lay_off_button_pressed)
	confirm_discard_button.pressed.connect(_on_confirm_discard_pressed)

	rack_view.tile_selection_changed.connect(_on_rack_selection_changed)
	rack_view.multi_selection_changed.connect(_on_rack_multi_selection_changed)
	rack_view.slot_move_requested.connect(_on_rack_slot_move_requested)
	rack_view.tile_drag_state_changed.connect(_on_rack_drag_state_changed)

	guard_cancel_button.pressed.connect(_on_guard_cancel_pressed)
	guard_lay_off_button.pressed.connect(_on_guard_lay_off_pressed)
	guard_force_button.pressed.connect(_on_guard_force_discard_pressed)

	mode_select_confirm_button.pressed.connect(func() -> void: _set_discard_mode(DISCARD_MODE_SELECT_CONFIRM))
	mode_drag_drop_button.pressed.connect(func() -> void: _set_discard_mode(DISCARD_MODE_DRAG_DROP))
	guard_warn_button.pressed.connect(func() -> void: _set_guard_mode(GUARD_MODE_WARN))
	guard_block_button.pressed.connect(func() -> void: _set_guard_mode(GUARD_MODE_BLOCK))
	guard_off_button.pressed.connect(func() -> void: _set_guard_mode(GUARD_MODE_OFF))
	haptics_toggle.toggled.connect(func(pressed: bool) -> void:
		AudioManager.play_select()
		Haptics.set_enabled(pressed)
	)
	sfx_toggle.toggled.connect(_on_sfx_toggled)
	sfx_volume_slider.value_changed.connect(_on_sfx_volume_changed)
	colorblind_toggle.toggled.connect(func(pressed: bool) -> void:
		AudioManager.play_select()
		ThemeManager.set_colorblind_mode(pressed)
	)
	lang_tr_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("tr")
	)
	lang_en_button.pressed.connect(func() -> void:
		AudioManager.play_select()
		I18nManager.set_locale("en")
	)
	settings_close_button.pressed.connect(_on_close_settings_pressed)

	hotseat_curtain.unlock_requested.connect(_on_hotseat_unlock_requested)
	win_celebration.play_again_requested.connect(_on_new_round_pressed)
	win_celebration.main_menu_requested.connect(_on_back_to_lobby_pressed)

	I18nManager.locale_changed.connect(_on_locale_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)
	Haptics.haptics_changed.connect(_on_haptics_changed)
	AudioManager.audio_settings_changed.connect(_on_audio_settings_changed)


func _start_session() -> void:
	if _ai_turn_timer != null:
		_ai_turn_timer.stop()
	_clear_turn_transient_state()
	_clear_hint_state()
	_celebration_shown_for_round = false
	win_celebration.hide_celebration()
	guard_modal_overlay.visible = false
	hotseat_curtain.hide_curtain()

	if _bridge == null:
		_set_banner(tr("ui.bridge_unavailable"), ThemeManager.ACCENT_WARN)
		_refresh_translations()
		return

	var raw := ""
	if _session_mode == "hotseat" and not _hotseat_config.is_empty():
		var cfg := _hotseat_config.duplicate(true)
		cfg["seed"] = _seed
		raw = str(_bridge.call("start_hotseat_session_json", JSON.stringify(cfg)))
	elif _session_mode == "single_player":
		raw = str(_bridge.call("start_single_player_session_json", _variant_id, _play_mode, _folding_mode, _ai_difficulty, _seed))
	else:
		raw = str(_bridge.call("start_session_json", _variant_id, _play_mode, _folding_mode, _seed))

	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_apply_snapshot(parsed.get("snapshot", {}))
		if _is_human_interactive():
			_set_banner(tr("table.banner.ready"), ThemeManager.ACCENT_OK)
	else:
		var err := str(parsed.get("error", "unknown")) if parsed is Dictionary else raw
		_set_banner(err, ThemeManager.ACCENT_ERROR)


func _is_human_interactive() -> bool:
	if _snapshot.is_empty():
		return false
	if bool(_snapshot.get("is_finished", false)):
		return false
	if bool(_snapshot.get("requires_curtain", false)):
		return false
	return str(_snapshot.get("current_seat_kind", "human")) == "human"


func _apply_snapshot(snapshot: Dictionary) -> void:
	if _ai_turn_timer != null:
		_ai_turn_timer.stop()
	_snapshot = snapshot
	_highlighted_meld_ids.clear()
	_refresh_translations()
	_refresh_hud()
	_refresh_seats_strip()
	_refresh_center_piles()
	_refresh_melds_panel()
	_refresh_rack()
	_refresh_action_bar()
	_refresh_round_end_overlay(true)
	_refresh_curtain_and_ai_turn()


func _refresh_curtain_and_ai_turn() -> void:
	var finished := bool(_snapshot.get("is_finished", false))
	var requires_curtain := bool(_snapshot.get("requires_curtain", false))
	var current_kind := str(_snapshot.get("current_seat_kind", "human"))

	if finished:
		hotseat_curtain.hide_curtain()
		rack_view.set_interactive(false)
		return

	if requires_curtain:
		_clear_hint_state()
		guard_modal_overlay.visible = false
		settings_modal_overlay.visible = false
		rack_view.set_interactive(false)
		var seat_key := str(_snapshot.get("current_turn", "south"))
		var seat_name := str(_snapshot.get("current_seat_name", tr("seat." + seat_key)))
		var has_pin := bool(_snapshot.get("current_seat_has_pin", false))
		hotseat_curtain.show_for_seat(seat_key, seat_name, has_pin, _seat_portrait_id(seat_key))
		return

	hotseat_curtain.hide_curtain()

	if current_kind == "ai":
		rack_view.set_interactive(false)
		var ai_name := str(_snapshot.get("current_seat_name", tr("seat." + str(_snapshot.get("current_turn", "east")))))
		_set_banner(tr("table.banner.ai_thinking") % ai_name, ThemeManager.ACCENT_INFO)
		if _ai_turn_timer != null:
			_ai_turn_timer.start()
	else:
		rack_view.set_interactive(true)


func _on_ai_turn_timer_timeout() -> void:
	if _bridge == null or _snapshot.is_empty():
		return
	if bool(_snapshot.get("is_finished", false)) or bool(_snapshot.get("requires_curtain", false)):
		return
	if str(_snapshot.get("current_seat_kind", "human")) != "ai":
		return

	var raw := str(_bridge.call("step_ai_turn_json"))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var next_snap: Dictionary = parsed.get("snapshot", {})
		var seat_key := str(parsed.get("seat", "east"))
		var seat_name := _seat_display_name(seat_key)
		var action_var: Variant = parsed.get("action", {})
		var action_dict: Dictionary = action_var if action_var is Dictionary else {}
		var narration := _format_ai_action_banner(seat_name, action_dict)
		var finished_now := bool(next_snap.get("is_finished", false))
		if not finished_now:
			_play_ai_action_sfx(action_dict)
		_clear_hint_state()
		_apply_snapshot(next_snap)
		if not narration.is_empty():
			_set_banner(narration, ThemeManager.ACCENT_INFO)
	else:
		_handle_bridge_error(parsed)


func _play_ai_action_sfx(suggested: Dictionary) -> void:
	var inner: Variant = suggested.get("action", {})
	if not (inner is Dictionary):
		return
	match str(inner.get("action", "")):
		"draw_from_stock", "draw_from_discard":
			AudioManager.play_draw()
		"discard":
			AudioManager.play_discard()
		"declare_indicator":
			AudioManager.play_indicator_declare()
		"open_series", "open_pairs", "lay_off":
			AudioManager.play_meld_open()


func _seat_display_name(seat_key: String) -> String:
	for entry: Variant in _snapshot.get("seat_summaries", []):
		if entry is Dictionary and str(entry.get("seat", "")) == seat_key:
			var nm := str(entry.get("display_name", ""))
			if not nm.is_empty():
				return nm
	return tr("seat." + seat_key)


func _format_ai_action_banner(seat_name: String, suggested: Dictionary) -> String:
	var inner: Variant = suggested.get("action", {})
	if not (inner is Dictionary):
		return ""
	var action_name := str(inner.get("action", ""))
	match action_name:
		"draw_from_stock":
			return tr("table.banner.ai_drew_stock") % seat_name
		"draw_from_discard":
			return tr("table.banner.ai_drew_discard") % seat_name
		"discard":
			return tr("table.banner.ai_discarded") % seat_name
		"declare_indicator":
			return tr("table.banner.ai_declared_indicator") % seat_name
		"finish_round":
			return tr("table.banner.ai_finished_round") % seat_name
		"open_series":
			return tr("table.banner.ai_opened_series") % seat_name
		"open_pairs":
			return tr("table.banner.ai_opened_pairs") % seat_name
		"lay_off":
			return tr("table.banner.ai_laid_off") % seat_name
		_:
			return ""


func _on_hotseat_unlock_requested(seat: String, pin: String) -> void:
	if _bridge == null:
		return
	var raw := str(_bridge.call("verify_hotseat_pin_json", seat, pin))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)) and bool(parsed.get("verified", false)):
		Haptics.pulse_discard_confirm()
		AudioManager.play_select()
		hotseat_curtain.hide_curtain()
		var unlocked_snap: Dictionary = parsed.get("snapshot", {})
		_clear_turn_transient_state()
		_apply_snapshot(unlocked_snap)
		var seat_name := str(unlocked_snap.get("current_seat_name", tr("seat." + seat)))
		_set_banner(tr("hotseat.curtain.unlocked") % seat_name, ThemeManager.ACCENT_OK)
	else:
		hotseat_curtain.show_pin_error(tr("hotseat.curtain.wrong_pin"))


func _clear_turn_transient_state() -> void:
	_selected_tile_id = -1
	_selected_tile_data = {}
	_staged_groups.clear()
	_highlighted_meld_ids.clear()
	_pending_guard_tile_id = -1
	_pending_guard_report = {}
	if is_node_ready():
		meld_select_button.set_pressed_no_signal(false)
		rack_view.set_multi_select_mode(false)
		rack_view.clear_selection()


func _clear_hint_state() -> void:
	_last_hint_payload = {}
	if is_node_ready():
		hint_banner_panel.visible = false
		hint_banner_label.text = ""
		rack_view.clear_hint_highlights()


func _refresh_translations() -> void:
	back_button.text = tr("table.back_lobby")
	settings_button.text = tr("table.settings_button")
	new_round_button.text = tr("table.new_round")

	hint_button.text = tr("table.hint_button")
	sort_runs_button.text = tr("table.sort_runs")
	sort_sets_button.text = tr("table.sort_sets")
	declare_indicator_button.text = tr("table.declare_indicator")
	finish_round_button.text = tr("table.finish_round")
	meld_select_button.text = tr("table.meld_select")
	stage_group_button.text = tr("table.stage_group")
	open_series_button.text = tr("table.open_series")
	open_pairs_button.text = tr("table.open_pairs")
	lay_off_button.text = tr("table.lay_off")

	guard_title_label.text = tr("guard.warn.title")
	guard_cancel_button.text = tr("guard.warn.cancel")
	guard_lay_off_button.text = tr("guard.warn.lay_off")
	guard_force_button.text = tr("guard.warn.force_discard")

	settings_title_label.text = tr("settings.title")
	discard_mode_label.text = tr("settings.discard_mode")
	mode_select_confirm_button.text = tr("settings.discard_select_confirm")
	mode_drag_drop_button.text = tr("settings.discard_drag_drop")
	guard_mode_label.text = tr("settings.guard_mode")
	guard_warn_button.text = tr("settings.guard_warn")
	guard_block_button.text = tr("settings.guard_block")
	guard_off_button.text = tr("settings.guard_off")
	haptics_toggle.text = tr("settings.haptics")
	sfx_toggle.text = tr("settings.sfx")
	colorblind_toggle.text = tr("ui.colorblind_mode")
	lang_tr_button.text = tr("ui.lang_tr")
	lang_en_button.text = tr("ui.lang_en")
	settings_close_button.text = tr("settings.close")

	_sync_settings_controls()
	_refresh_hint_banner_text()


func _refresh_hud() -> void:
	if _snapshot.is_empty():
		return
	var variant := str(_snapshot.get("variant_id", _variant_id))
	var mode := str(_snapshot.get("play_mode", _play_mode))
	var folding: Variant = _snapshot.get("folding_mode", null)
	var s_mode := str(_snapshot.get("session_mode", _session_mode))
	var ai_diff := str(_snapshot.get("ai_difficulty", _ai_difficulty))

	var variant_name := tr("variant." + variant + ".name")
	if variant == "okey101" and folding != null:
		var folding_key := "mode.folding" if str(folding) == "folding" else "mode.non_folding"
		variant_name = "%s (%s)" % [variant_name, tr(folding_key)]

	var mode_name := tr("mode.partnership") if mode == "partnership" else tr("mode.solo")
	var session_tag := ""
	if s_mode == "hotseat":
		session_tag = " • " + tr("lobby.hotseat_badge")
	elif s_mode == "single_player":
		session_tag = " • %s (%s)" % [tr("lobby.single_player_badge"), tr("ai.difficulty." + ai_diff)]
	session_title_label.text = "%s • %s%s" % [variant_name, mode_name, session_tag]

	var seat_key := str(_snapshot.get("current_turn", "south"))
	var seat_name := str(_snapshot.get("current_seat_name", tr("seat." + seat_key)))
	var phase := str(_snapshot.get("phase", "must_draw"))
	var turn_num := int(_snapshot.get("turn_number", 1))
	var phase_text := tr("table.phase." + phase)
	var extra_info := ""
	if variant == "okey101":
		var req_pts := int(_snapshot.get("required_series_open_points", 101))
		var req_pairs := int(_snapshot.get("required_pairs_open_count", 5))
		extra_info = " • %s: %d / %d" % [tr("table.open_threshold"), req_pts, req_pairs]

	turn_status_label.text = "%s #%d • %s • %s%s" % [
		tr("table.turn_label"),
		turn_num,
		seat_name,
		phase_text,
		extra_info,
	]

	var discard_badge := tr("settings.discard_drag_drop") if _discard_mode == DISCARD_MODE_DRAG_DROP else tr("settings.discard_select_confirm")
	if variant == "okey101":
		var guard_badge := tr("settings.guard_" + _guard_mode)
		mode_badge_label.text = "%s | %s: %s" % [discard_badge, tr("table.guard_short"), guard_badge]
	else:
		mode_badge_label.text = discard_badge


func _refresh_seats_strip() -> void:
	var summaries: Array = _snapshot.get("seat_summaries", [])
	var current_turn := str(_snapshot.get("current_turn", "south"))
	var is_partnership := str(_snapshot.get("play_mode", "solo")) == "partnership"
	var is_101 := str(_snapshot.get("variant_id", "classic")) == "okey101"

	var map := {
		"south": [seat_south_card, seat_south_label, seat_south_portrait],
		"east": [seat_east_card, seat_east_label, seat_east_portrait],
		"north": [seat_north_card, seat_north_label, seat_north_portrait],
		"west": [seat_west_card, seat_west_label, seat_west_portrait],
	}

	for entry: Variant in summaries:
		if not (entry is Dictionary):
			continue
		var seat_key := str(entry.get("seat", ""))
		if not map.has(seat_key):
			continue
		var card: PanelContainer = map[seat_key][0]
		var lbl: Label = map[seat_key][1]
		var portrait_rect: TextureRect = map[seat_key][2]
		var is_active := seat_key == current_turn
		var tile_count := int(entry.get("tile_count", 0))
		var display_name := str(entry.get("display_name", tr("seat." + seat_key)))
		var kind := str(entry.get("kind", "human"))
		var has_pin := bool(entry.get("has_pin", false))

		var pid := _seat_portrait_id(seat_key)
		portrait_rect.texture = PortraitCatalog.get_portrait_texture(pid)
		portrait_rect.tooltip_text = PortraitCatalog.get_portrait_name(pid)

		var role_tag := ""
		if kind == "ai":
			var ai_diff := str(entry.get("ai_difficulty", _ai_difficulty))
			role_tag = " [AI:%s]" % tr("ai.difficulty." + ai_diff)
		elif has_pin:
			role_tag = " 🔒"

		var team_tag := ""
		if is_partnership:
			var team_key := str(entry.get("team", "team_a"))
			team_tag = " [%s]" % tr("team." + team_key)

		var detail := "%s%s%s\n%d %s" % [
			display_name,
			role_tag,
			team_tag,
			tile_count,
			tr("ui.bridge_tiles_unit"),
		]
		if is_101:
			var opened_tag := tr("table.seat_opened") if bool(entry.get("has_opened", false)) else tr("table.seat_unopened")
			var penalty := int(entry.get("penalty_points", 0))
			detail += " • %s" % opened_tag
			if penalty > 0:
				detail += " • +%d" % penalty

		lbl.text = detail
		var border := ThemeManager.ACCENT_OK if is_active else ThemeManager.UI_SURFACE_ELEVATED
		var bg := Color(0.16, 0.28, 0.23, 1.0) if is_active else ThemeManager.UI_SURFACE
		card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if is_active else 1, bg))


func _refresh_center_piles() -> void:
	if _snapshot.is_empty():
		return
	var interactive := _is_human_interactive()
	var ind: Variant = _snapshot.get("indicator", {})
	var okey: Variant = _snapshot.get("okey_face", {})
	var ind_text := _format_face(ind) if ind is Dictionary else "-"
	var okey_text := _format_face(okey) if okey is Dictionary else "-"
	indicator_label.text = "%s: %s\n%s: %s" % [
		tr("table.indicator_short"),
		ind_text,
		tr("tile.okey_badge"),
		okey_text,
	]

	var stock_rem := int(_snapshot.get("stock_remaining", 0))
	draw_stock_button.text = "%s (%d)" % [tr("table.draw_stock"), stock_rem]
	draw_stock_button.disabled = (not interactive) or not bool(_snapshot.get("can_draw_stock", false))

	var prev_discard: Variant = _snapshot.get("prev_discard_tile", null)
	if prev_discard is Dictionary and not prev_discard.is_empty():
		draw_discard_button.text = "%s\n%s" % [
			tr("table.draw_discard"),
			TileWidget.format_tile_label(prev_discard),
		]
	else:
		draw_discard_button.text = "%s\n-" % tr("table.draw_discard")
	draw_discard_button.disabled = (not interactive) or not bool(_snapshot.get("can_draw_discard", false))

	var can_discard_now := interactive and str(_snapshot.get("phase", "")) == "must_discard"
	discard_drop_zone.drag_discard_enabled = (_discard_mode == DISCARD_MODE_DRAG_DROP) and can_discard_now
	if _discard_mode == DISCARD_MODE_DRAG_DROP:
		discard_drop_zone.set_labels(
			tr("table.drop_zone.title_drag"),
			tr("table.drop_zone.hint_drag") if can_discard_now else tr("table.drop_zone.wait_draw"),
		)
	else:
		discard_drop_zone.set_labels(
			tr("table.drop_zone.title_select"),
			tr("table.drop_zone.hint_select"),
		)


func _refresh_melds_panel() -> void:
	var is_101 := str(_snapshot.get("variant_id", "classic")) == "okey101"
	melds_panel.visible = is_101
	if not is_101:
		return

	var melds: Array = _snapshot.get("table_melds", [])
	var pairs: Array = _snapshot.get("table_pairs", [])
	melds_header_label.text = "%s (%d) • %s (%d)" % [
		tr("table.melds_header"),
		melds.size(),
		tr("table.pairs_header"),
		pairs.size(),
	]

	for child in melds_flow.get_children():
		child.queue_free()

	if melds.is_empty() and pairs.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = tr("table.melds_empty")
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
		melds_flow.add_child(empty_lbl)
		return

	for meld: Variant in melds:
		if not (meld is Dictionary):
			continue
		var meld_id := int(meld.get("id", 0))
		var highlighted := _highlighted_meld_ids.has(meld_id)
		var btn := Button.new()
		ThemeManager.apply_min_touch_size(btn, 104.0, 48.0)
		btn.add_theme_stylebox_override("normal", ThemeManager.make_meld_card_stylebox(highlighted))
		var slot_parts: PackedStringArray = []
		for slot: Variant in meld.get("slots", []):
			if slot is Dictionary:
				var face: Variant = slot.get("represented_face", {})
				if face is Dictionary:
					slot_parts.append(_format_face_compact(face, bool(slot.get("is_wildcard", false))))
		var prefix := "★ " if highlighted else ""
		btn.text = "%sM%d (%dp): %s" % [prefix, meld_id, int(meld.get("points", 0)), " ".join(slot_parts)]
		btn.pressed.connect(_on_meld_card_pressed.bind(meld_id))
		melds_flow.add_child(btn)

	for pair: Variant in pairs:
		if not (pair is Dictionary):
			continue
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", ThemeManager.make_meld_card_stylebox(false))
		var lbl := Label.new()
		lbl.add_theme_font_size_override("font_size", 12)
		var face: Variant = pair.get("represented_face", null)
		var face_str := _format_face(face) if face is Dictionary else tr("tile.okey_badge")
		lbl.text = "%s: %s ×2" % [tr("table.pair_badge"), face_str]
		panel.add_child(lbl)
		melds_flow.add_child(panel)


func _refresh_rack() -> void:
	if _snapshot.is_empty():
		return
	var rack_snap: Dictionary = _snapshot.get("rack", {})
	var risky: Array = _snapshot.get("risky_discards", [])
	var legal_finishes: Array = _snapshot.get("legal_finish_tile_ids", [])
	rack_view.update_rack(rack_snap, risky, legal_finishes)


func _refresh_action_bar() -> void:
	var variant := str(_snapshot.get("variant_id", "classic"))
	var phase := str(_snapshot.get("phase", "must_draw"))
	var is_classic := variant == "classic"
	var is_101 := variant == "okey101"
	var must_discard := phase == "must_discard"
	var interactive := _is_human_interactive()

	hint_button.disabled = not interactive
	sort_runs_button.disabled = not interactive
	sort_sets_button.disabled = not interactive

	declare_indicator_button.visible = is_classic
	declare_indicator_button.disabled = (not interactive) or not bool(_snapshot.get("can_declare_indicator", false))

	finish_round_button.visible = is_classic
	var legal_finishes: Array = _snapshot.get("legal_finish_tile_ids", [])
	var can_finish_selected := interactive and is_classic and must_discard and _selected_tile_id >= 0 and legal_finishes.has(_selected_tile_id)
	finish_round_button.disabled = not can_finish_selected

	meld_select_button.visible = is_101
	meld_select_button.disabled = (not interactive) or not must_discard
	var multi_on := rack_view.is_multi_select_mode()
	var multi_count := rack_view.get_multi_selected_ids().size()
	stage_group_button.visible = is_101 and multi_on
	stage_group_button.disabled = (not interactive) or multi_count < 2
	stage_group_button.text = "%s (%d)" % [tr("table.stage_group"), _staged_groups.size()]
	open_series_button.visible = is_101
	open_series_button.disabled = (not interactive) or (not must_discard) or (_staged_groups.is_empty() and multi_count < 3)
	open_pairs_button.visible = is_101
	open_pairs_button.disabled = (not interactive) or (not must_discard) or (_staged_groups.is_empty() and multi_count < 2)

	var can_lay_off := interactive and is_101 and must_discard and bool(_snapshot.get("has_current_seat_opened", false)) and _selected_tile_id >= 0 and not (_snapshot.get("table_melds", []) as Array).is_empty()
	lay_off_button.visible = is_101
	lay_off_button.disabled = not can_lay_off

	var show_confirm := _discard_mode == DISCARD_MODE_SELECT_CONFIRM
	confirm_discard_button.visible = show_confirm
	confirm_discard_button.disabled = (not interactive) or (not must_discard) or _selected_tile_id < 0 or multi_on
	if _selected_tile_id >= 0 and not _selected_tile_data.is_empty():
		confirm_discard_button.text = "%s (%s)" % [
			tr("table.confirm_discard"),
			TileWidget.format_tile_label(_selected_tile_data),
		]
	else:
		confirm_discard_button.text = tr("table.confirm_discard")


func _refresh_round_end_overlay(allow_trigger_effects: bool = true) -> void:
	var finished := bool(_snapshot.get("is_finished", false))
	if not finished:
		_celebration_shown_for_round = false
		win_celebration.hide_celebration()
		return

	var should_trigger := allow_trigger_effects and not _celebration_shown_for_round
	_celebration_shown_for_round = true

	var summary: Variant = _snapshot.get("round_summary", null)
	var payload := _build_win_celebration_payload(summary if summary is Dictionary else {})
	win_celebration.show_celebration(payload, should_trigger)


func _build_win_celebration_payload(summary: Dictionary) -> Dictionary:
	var outcome: Variant = summary.get("outcome", {})
	var is_win := false
	var winner_seat := ""
	var winner_name := ""
	var winner_portrait_id := ""
	var subtitle_text := ""
	var multiplier_badge := ""

	if outcome is Dictionary:
		var outcome_kind := str(outcome.get("outcome", ""))
		if outcome_kind == "won" or outcome_kind == "win":
			is_win = true
			winner_seat = str(outcome.get("winner", "south"))
			winner_name = _seat_display_name(winner_seat)
			winner_portrait_id = _seat_portrait_id(winner_seat)
			multiplier_badge = _resolve_finish_badge(outcome)

			var is_partnership := str(_snapshot.get("play_mode", "solo")) == "partnership"
			var winning_team: Variant = outcome.get("winning_team", null)
			if is_partnership and winning_team != null and not str(winning_team).is_empty():
				subtitle_text = tr("win.team_winner") % tr("team." + str(winning_team))
			else:
				subtitle_text = tr("win.winner_badge") % PortraitCatalog.get_portrait_name(winner_portrait_id)

	var summary_text := _format_round_summary(summary) if not summary.is_empty() else tr("table.round_end.generic")
	return {
		"is_win": is_win,
		"title_text": tr("win.title") if is_win else tr("win.draw_title"),
		"multiplier_badge": multiplier_badge,
		"winner_name": winner_name,
		"winner_portrait_id": winner_portrait_id,
		"subtitle_text": subtitle_text,
		"summary_text": summary_text,
		"play_again_text": tr("win.play_again"),
		"main_menu_text": tr("win.main_menu"),
	}


func _resolve_finish_badge(outcome: Dictionary) -> String:
	var finish_kind := str(outcome.get("finish_kind", "normal")).to_lower()
	var discarded_okey := bool(outcome.get("discarded_okey", false))
	var opened_pairs := bool(outcome.get("winner_opened_with_pairs", false))

	# Klasik Okey (`finish_kind`: "standard" | "pairs", `discarded_okey`: bool)
	if finish_kind == "pairs":
		return tr("win.badge.pairs_okey_4x") if discarded_okey else tr("win.badge.pairs_2x")
	if finish_kind == "standard":
		return tr("win.badge.okey_2x") if discarded_okey else tr("win.badge.normal")

	# 101 Okey (`finish_kind`: "normal" | "elden" | "okey_discard" | "elden_okey_discard", `winner_opened_with_pairs`: bool)
	match finish_kind:
		"elden_okey_discard":
			return tr("win.badge.elden_okey_pairs_8x") if opened_pairs else tr("win.badge.elden_okey_4x")
		"elden":
			return tr("win.badge.elden_pairs_4x") if opened_pairs else tr("win.badge.elden_2x")
		"okey_discard":
			return tr("win.badge.okey_pairs_4x") if opened_pairs else tr("win.badge.okey_2x")
		_:
			return tr("win.badge.pairs_2x") if opened_pairs else tr("win.badge.normal")


func _format_round_summary(summary: Dictionary) -> String:
	var outcome: Variant = summary.get("outcome", {})
	var lines: PackedStringArray = []
	if outcome is Dictionary:
		var outcome_kind := str(outcome.get("outcome", ""))
		if outcome_kind == "won" or outcome_kind == "win":
			var winner := str(outcome.get("winner", "south"))
			var badge := _resolve_finish_badge(outcome)
			lines.append("%s: %s (%s)" % [tr("table.round_end.winner"), _seat_display_name(winner), badge])
		else:
			lines.append(tr("table.round_end.draw"))

	var deltas: Variant = summary.get("score_deltas", {})
	if deltas is Dictionary:
		var mode := str(deltas.get("mode", "solo"))
		if mode == "partnership":
			lines.append("%s: %+d | %s: %+d" % [
				tr("team.team_a"),
				int(deltas.get("team_a", 0)),
				tr("team.team_b"),
				int(deltas.get("team_b", 0)),
			])
		else:
			var arr: Variant = deltas.get("deltas", deltas.get("seats", []))
			if arr is Array and arr.size() == 4:
				lines.append("%s: %+d | %s: %+d | %s: %+d | %s: %+d" % [
					_seat_display_name("south"), int(arr[0]),
					_seat_display_name("east"), int(arr[1]),
					_seat_display_name("north"), int(arr[2]),
					_seat_display_name("west"), int(arr[3]),
				])
	return "\n".join(lines)


func _on_hint_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	var raw := str(_bridge.call("get_hint_json"))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_last_hint_payload = parsed
		_refresh_hint_banner_text()
		hint_banner_panel.visible = true
		_apply_hint_visual_highlights(parsed.get("action", {}))
	else:
		_handle_bridge_error(parsed)


func _on_hint_close_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_hint_state()
	_highlighted_meld_ids.clear()
	_refresh_melds_panel()


func _refresh_hint_banner_text() -> void:
	if _last_hint_payload.is_empty():
		return
	var is_en := I18nManager.get_locale() == "en"
	var summary := str(_last_hint_payload.get("summary_en" if is_en else "summary_tr", ""))
	var confidence := int(_last_hint_payload.get("confidence", 0))
	hint_banner_label.text = "💡 %s (%s: %d%%)" % [
		summary,
		tr("table.hint.confidence"),
		confidence,
	]


func _apply_hint_visual_highlights(suggested: Variant) -> void:
	var hint_tile_ids: Array[int] = []
	_highlighted_meld_ids.clear()
	if suggested is Dictionary:
		var inner: Variant = suggested.get("action", {})
		if inner is Dictionary:
			var act_name := str(inner.get("action", ""))
			var payload_val: Variant = inner.get("payload", null)
			match act_name:
				"discard":
					if payload_val != null:
						hint_tile_ids.append(int(payload_val))
				"finish_round":
					if payload_val is Dictionary:
						hint_tile_ids.append(int(payload_val.get("discard_tile", -1)))
				"open_series":
					if payload_val is Dictionary:
						for meld: Variant in payload_val.get("melds", []):
							if meld is Array:
								for tid: Variant in meld:
									hint_tile_ids.append(int(tid))
				"open_pairs":
					if payload_val is Dictionary:
						for pair: Variant in payload_val.get("pairs", []):
							if pair is Array:
								for tid: Variant in pair:
									hint_tile_ids.append(int(tid))
				"lay_off":
					if payload_val is Dictionary:
						hint_tile_ids.append(int(payload_val.get("tile_id", -1)))
						var mid := int(payload_val.get("target_meld_id", -1))
						if mid > 0:
							_highlighted_meld_ids.append(mid)
	rack_view.set_hint_tile_ids(hint_tile_ids)
	_refresh_melds_panel()


func _on_draw_stock_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	Haptics.pulse_select()
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("draw_from_stock_json")))
	_handle_bridge_action_result(parsed, tr("table.banner.drew_stock"), "tile_draw")


func _on_draw_discard_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	Haptics.pulse_select()
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("draw_from_discard_json")))
	_handle_bridge_action_result(parsed, tr("table.banner.drew_discard"), "tile_draw")


func _on_sort_pressed(mode: String) -> void:
	if _bridge == null or not _is_human_interactive():
		return
	Haptics.pulse_select()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("sort_rack_json", mode)))
	_handle_bridge_action_result(parsed, "", "tile_sort")


func _on_declare_indicator_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("declare_indicator_json")))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		Haptics.pulse_celebration()
		AudioManager.play_indicator_declare()
		_apply_snapshot(parsed.get("snapshot", {}))
		_set_banner(tr("table.banner.indicator_declared"), ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _on_finish_classic_pressed() -> void:
	if _bridge == null or not _is_human_interactive() or _selected_tile_id < 0:
		return
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("finish_classic_round_json", _selected_tile_id)))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_clear_turn_transient_state()
		_apply_snapshot(parsed.get("snapshot", {}))
		_set_banner(tr("table.banner.round_won"), ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _on_meld_select_toggled(pressed: bool) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_staged_groups.clear()
	rack_view.set_multi_select_mode(pressed)
	_refresh_action_bar()


func _on_stage_group_pressed() -> void:
	var ids := rack_view.get_multi_selected_ids()
	if ids.size() < 2:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	_staged_groups.append(ids)
	rack_view.clear_selection()
	_set_banner(tr("table.banner.group_staged") % _staged_groups.size(), ThemeManager.ACCENT_INFO)
	_refresh_action_bar()


func _on_open_series_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	var groups := _collect_opening_groups()
	if groups.is_empty():
		return
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("open_101_series_json", JSON.stringify(groups))))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var next_snap: Dictionary = parsed.get("snapshot", {})
		if not bool(next_snap.get("is_finished", false)):
			Haptics.pulse_celebration()
			AudioManager.play_meld_open()
		_clear_turn_transient_state()
		_apply_snapshot(next_snap)
		_set_banner(tr("table.banner.series_opened"), ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _on_open_pairs_pressed() -> void:
	if _bridge == null or not _is_human_interactive():
		return
	var groups := _collect_opening_groups()
	var pairs: Array = []
	for g: Variant in groups:
		if g is Array:
			var idx := 0
			while idx + 1 < g.size():
				pairs.append([int(g[idx]), int(g[idx + 1])])
				idx += 2
	if pairs.is_empty():
		return
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("open_101_pairs_json", JSON.stringify(pairs))))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var next_snap: Dictionary = parsed.get("snapshot", {})
		if not bool(next_snap.get("is_finished", false)):
			Haptics.pulse_celebration()
			AudioManager.play_meld_open()
		_clear_turn_transient_state()
		_apply_snapshot(next_snap)
		_set_banner(tr("table.banner.pairs_opened"), ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _collect_opening_groups() -> Array:
	var groups := _staged_groups.duplicate(true)
	var current := rack_view.get_multi_selected_ids()
	if not current.is_empty():
		groups.append(current)
	return groups


func _on_lay_off_button_pressed() -> void:
	if _bridge == null or not _is_human_interactive() or _selected_tile_id < 0:
		return
	var guard_raw := str(_bridge.call("check_discard_guard_json", _selected_tile_id))
	var guard_data: Variant = JSON.parse_string(guard_raw)
	if guard_data is Dictionary and bool(guard_data.get("ok", false)):
		var report: Dictionary = guard_data.get("report", {})
		var targets: Array = report.get("playable_targets", [])
		if not targets.is_empty() and targets[0] is Dictionary:
			var target_meld_id := int(targets[0].get("meld_id", 0))
			var placement := str(targets[0].get("placement", "auto"))
			_execute_lay_off(_selected_tile_id, target_meld_id, placement)
			return
	Haptics.pulse_guard_warning()
	AudioManager.play_guard_warn()
	_set_banner(tr("table.banner.no_layoff_target"), ThemeManager.ACCENT_WARN)


func _on_meld_card_pressed(meld_id: int) -> void:
	if _bridge == null or not _is_human_interactive() or _selected_tile_id < 0:
		return
	_execute_lay_off(_selected_tile_id, meld_id, "auto")


func _execute_lay_off(tile_id: int, meld_id: int, placement: String) -> void:
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("lay_off_101_json", tile_id, meld_id, placement)))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var next_snap: Dictionary = parsed.get("snapshot", {})
		if not bool(next_snap.get("is_finished", false)):
			Haptics.pulse_celebration()
			AudioManager.play_meld_open()
		_clear_turn_transient_state()
		_apply_snapshot(next_snap)
		_set_banner(tr("table.banner.laid_off") % meld_id, ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _on_confirm_discard_pressed() -> void:
	if _discard_mode != DISCARD_MODE_SELECT_CONFIRM or not _is_human_interactive():
		return
	if _selected_tile_id < 0:
		return
	_attempt_discard_tile(_selected_tile_id)


func _on_discard_zone_dropped(tile_id: int) -> void:
	if _discard_mode != DISCARD_MODE_DRAG_DROP or not _is_human_interactive():
		return
	_attempt_discard_tile(tile_id)


func _on_drag_rejected_short_distance() -> void:
	Haptics.pulse_select()
	AudioManager.play_guard_warn()
	_set_banner(tr("table.banner.drag_too_short"), ThemeManager.ACCENT_WARN)


func _attempt_discard_tile(tile_id: int) -> void:
	if _bridge == null or tile_id < 0:
		return

	var is_101 := str(_snapshot.get("variant_id", "classic")) == "okey101"
	if is_101 and _guard_mode != GUARD_MODE_OFF:
		var check_raw := str(_bridge.call("check_discard_guard_json", tile_id))
		var check_data: Variant = JSON.parse_string(check_raw)
		if check_data is Dictionary and bool(check_data.get("ok", false)):
			var report: Dictionary = check_data.get("report", {})
			if not bool(report.get("is_safe", true)):
				Haptics.pulse_guard_warning()
				AudioManager.play_guard_warn()
				if _guard_mode == GUARD_MODE_BLOCK:
					_handle_guard_blocked(report)
					return
				_open_guard_warn_sheet(tile_id, report)
				return

	_commit_discard(tile_id, _guard_mode == GUARD_MODE_OFF)


func _handle_guard_blocked(report: Dictionary) -> void:
	_highlighted_meld_ids.clear()
	var targets: Array = report.get("playable_targets", [])
	var meld_labels: PackedStringArray = []
	for target: Variant in targets:
		if target is Dictionary:
			var mid := int(target.get("meld_id", 0))
			if mid > 0 and not _highlighted_meld_ids.has(mid):
				_highlighted_meld_ids.append(mid)
				meld_labels.append("M%d" % mid)

	_refresh_melds_panel()

	if bool(report.get("is_real_okey_discard", false)):
		_set_banner(tr("guard.block.real_okey"), ThemeManager.ACCENT_ERROR)
	elif not meld_labels.is_empty():
		_set_banner(tr("guard.block.playable_melds") % ", ".join(meld_labels), ThemeManager.ACCENT_ERROR)
	else:
		_set_banner(tr("guard.block.generic"), ThemeManager.ACCENT_ERROR)


func _open_guard_warn_sheet(tile_id: int, report: Dictionary) -> void:
	_pending_guard_tile_id = tile_id
	_pending_guard_report = report

	var penalty := int(report.get("expected_penalty", 101))
	var targets: Array = report.get("playable_targets", [])
	var meld_labels: PackedStringArray = []
	for target: Variant in targets:
		if target is Dictionary:
			var mid := int(target.get("meld_id", 0))
			if mid > 0 and not meld_labels.has("M%d" % mid):
				meld_labels.append("M%d" % mid)

	if bool(report.get("is_real_okey_discard", false)):
		guard_body_label.text = tr("guard.warn.body_okey") % penalty
	elif not meld_labels.is_empty():
		guard_body_label.text = tr("guard.warn.body_playable") % [penalty, ", ".join(meld_labels)]
	else:
		guard_body_label.text = tr("guard.warn.body_generic") % penalty

	var can_direct_layoff := bool(report.get("is_playable_on_table", false)) and bool(_snapshot.get("has_current_seat_opened", false)) and not targets.is_empty()
	guard_lay_off_button.visible = can_direct_layoff
	guard_modal_overlay.visible = true
	guard_cancel_button.grab_focus()


func _on_guard_cancel_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	guard_modal_overlay.visible = false
	_pending_guard_tile_id = -1
	_pending_guard_report = {}


func _on_guard_lay_off_pressed() -> void:
	var tile_id := _pending_guard_tile_id
	var targets: Array = _pending_guard_report.get("playable_targets", [])
	guard_modal_overlay.visible = false
	_pending_guard_tile_id = -1
	_pending_guard_report = {}
	if tile_id >= 0 and not targets.is_empty() and targets[0] is Dictionary:
		_execute_lay_off(
			tile_id,
			int(targets[0].get("meld_id", 0)),
			str(targets[0].get("placement", "auto")),
		)


func _on_guard_force_discard_pressed() -> void:
	var tile_id := _pending_guard_tile_id
	guard_modal_overlay.visible = false
	_pending_guard_tile_id = -1
	_pending_guard_report = {}
	if tile_id >= 0:
		_commit_discard(tile_id, true)


func _commit_discard(tile_id: int, force: bool) -> void:
	_clear_hint_state()
	var parsed: Variant = JSON.parse_string(str(_bridge.call("discard_tile_json", tile_id, force)))
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var next_snap: Dictionary = parsed.get("snapshot", {})
		if not bool(next_snap.get("is_finished", false)):
			Haptics.pulse_discard_confirm()
			AudioManager.play_discard()
		_clear_turn_transient_state()
		_apply_snapshot(next_snap)
		if _is_human_interactive():
			_set_banner(tr("table.banner.discarded"), ThemeManager.ACCENT_OK)
	elif parsed is Dictionary and bool(parsed.get("blocked_by_guard", false)):
		Haptics.pulse_guard_warning()
		AudioManager.play_guard_warn()
		_open_guard_warn_sheet(tile_id, parsed.get("guard_report", {}))
	else:
		_handle_bridge_error(parsed)


func _on_rack_selection_changed(tile_id: int, tile_data: Dictionary) -> void:
	_selected_tile_id = tile_id
	_selected_tile_data = tile_data
	_refresh_action_bar()


func _on_rack_multi_selection_changed(_tile_ids: Array[int]) -> void:
	_refresh_action_bar()


func _on_rack_slot_move_requested(from_row: int, from_col: int, to_row: int, to_col: int) -> void:
	if _bridge == null or not _is_human_interactive():
		return
	var parsed: Variant = JSON.parse_string(str(_bridge.call("move_rack_tile_json", from_row, from_col, to_row, to_col)))
	_handle_bridge_action_result(parsed, "")


func _on_rack_drag_state_changed(is_dragging: bool, _tile_id: int, is_risky: bool) -> void:
	if is_dragging:
		discard_drop_zone.notify_rack_drag_started(is_risky)
	else:
		discard_drop_zone.notify_rack_drag_ended()


func _on_open_settings_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_sync_settings_controls()
	settings_modal_overlay.visible = true


func _on_close_settings_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	settings_modal_overlay.visible = false


func _on_new_round_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_seed += 1
	_start_session()


func _on_back_to_lobby_pressed() -> void:
	if _ai_turn_timer != null:
		_ai_turn_timer.stop()
	Haptics.pulse_select()
	AudioManager.play_select()
	get_tree().change_scene_to_file(LOBBY_SCENE_PATH)


func _on_locale_changed(_locale: String) -> void:
	_refresh_translations()
	_refresh_hud()
	_refresh_seats_strip()
	_refresh_center_piles()
	_refresh_melds_panel()
	_refresh_rack()
	_refresh_action_bar()
	if bool(_snapshot.get("is_finished", false)):
		_refresh_round_end_overlay(false)


func _on_theme_changed(_enabled: bool) -> void:
	_sync_settings_controls()
	rack_view.refresh_theme()
	_refresh_center_piles()
	_refresh_melds_panel()


func _on_haptics_changed(_enabled: bool) -> void:
	_sync_settings_controls()


func _on_sfx_toggled(pressed: bool) -> void:
	Haptics.pulse_select()
	AudioManager.set_enabled(pressed)
	if pressed:
		AudioManager.play_select()
	_sync_settings_controls()


func _on_sfx_volume_changed(value: float) -> void:
	AudioManager.set_volume(clampf(value / 100.0, 0.0, 1.0))
	sfx_volume_label.text = tr("settings.sfx_volume") % int(round(value))


func _on_audio_settings_changed(_muted: bool, _volume: float) -> void:
	_sync_settings_controls()


func _set_discard_mode(mode: String) -> void:
	if mode != DISCARD_MODE_SELECT_CONFIRM and mode != DISCARD_MODE_DRAG_DROP:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	_discard_mode = mode
	_save_user_settings()
	_sync_settings_controls()
	_refresh_hud()
	_refresh_center_piles()
	_refresh_action_bar()


func _set_guard_mode(mode: String) -> void:
	if mode != GUARD_MODE_WARN and mode != GUARD_MODE_BLOCK and mode != GUARD_MODE_OFF:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	_guard_mode = mode
	_save_user_settings()
	_sync_settings_controls()
	_refresh_hud()


func _sync_settings_controls() -> void:
	mode_select_confirm_button.set_pressed_no_signal(_discard_mode == DISCARD_MODE_SELECT_CONFIRM)
	mode_drag_drop_button.set_pressed_no_signal(_discard_mode == DISCARD_MODE_DRAG_DROP)
	guard_warn_button.set_pressed_no_signal(_guard_mode == GUARD_MODE_WARN)
	guard_block_button.set_pressed_no_signal(_guard_mode == GUARD_MODE_BLOCK)
	guard_off_button.set_pressed_no_signal(_guard_mode == GUARD_MODE_OFF)
	haptics_toggle.set_pressed_no_signal(Haptics.is_enabled())
	sfx_toggle.set_pressed_no_signal(AudioManager.is_enabled())
	var vol_pct := int(round(AudioManager.get_volume() * 100.0))
	sfx_volume_slider.set_value_no_signal(float(vol_pct))
	sfx_volume_slider.editable = AudioManager.is_enabled()
	sfx_volume_label.text = tr("settings.sfx_volume") % vol_pct
	colorblind_toggle.set_pressed_no_signal(ThemeManager.is_colorblind_mode())
	lang_tr_button.set_pressed_no_signal(I18nManager.get_locale() == "tr")
	lang_en_button.set_pressed_no_signal(I18nManager.get_locale() == "en")


func _handle_bridge_action_result(parsed: Variant, success_banner: String, sfx_name: String = "") -> void:
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		if not sfx_name.is_empty():
			AudioManager.play(sfx_name)
		_apply_snapshot(parsed.get("snapshot", {}))
		if not success_banner.is_empty() and _is_human_interactive():
			_set_banner(success_banner, ThemeManager.ACCENT_OK)
	else:
		_handle_bridge_error(parsed)


func _handle_bridge_error(parsed: Variant) -> void:
	AudioManager.play_guard_warn()
	var err := str(parsed.get("error", "action failed")) if parsed is Dictionary else tr("table.banner.invalid_response")
	_set_banner(err, ThemeManager.ACCENT_ERROR)


func _set_banner(message: String, color: Color) -> void:
	status_banner_label.text = message
	status_banner_label.add_theme_color_override("font_color", color)


func _format_face(face: Dictionary) -> String:
	var color_key := str(face.get("color", "black"))
	var num := int(face.get("number", 0))
	var sym := ThemeManager.get_tile_symbol(color_key)
	var cname := tr("tile.color." + color_key)
	return "%s %s %d" % [sym, cname, num] if not sym.is_empty() else "%s %d" % [cname, num]


func _format_face_compact(face: Dictionary, is_wildcard: bool) -> String:
	var color_key := str(face.get("color", "black"))
	var num := int(face.get("number", 0))
	var sym := ThemeManager.get_tile_symbol(color_key, true)
	var tag := "%s%d" % [sym, num]
	return "[%s★]" % tag if is_wildcard else tag


func _load_user_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved_discard := str(cfg.get_value(SECTION_CONTROLS, KEY_DISCARD_MODE, DISCARD_MODE_SELECT_CONFIRM))
		if saved_discard == DISCARD_MODE_SELECT_CONFIRM or saved_discard == DISCARD_MODE_DRAG_DROP:
			_discard_mode = saved_discard
		var saved_guard := str(cfg.get_value(SECTION_OKEY101, KEY_GUARD_MODE, GUARD_MODE_WARN))
		if saved_guard == GUARD_MODE_WARN or saved_guard == GUARD_MODE_BLOCK or saved_guard == GUARD_MODE_OFF:
			_guard_mode = saved_guard


func _save_user_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SECTION_CONTROLS, KEY_DISCARD_MODE, _discard_mode)
	cfg.set_value(SECTION_OKEY101, KEY_GUARD_MODE, _guard_mode)
	cfg.save(SETTINGS_PATH)
