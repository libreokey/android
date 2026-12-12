extends Control
## Interactive touch-spotlight mobile tutorial player backed by `libreokey-tutorial` via
## `LibreOkeyBridge` (`start_tutorial_json`, `submit_tutorial_action_json`,
## `request_tutorial_hint_json`, `reset_tutorial_json`).
##
## Features:
## - Safe-area-aware mobile 2D felt table with >=48dp touch controls and mis-tap protection.
## - Distinct CC0 portraits on all 4 seats via `PortraitCatalog`.
## - Pulsing SpotlightOverlay highlighting all 8 `SpotlightTarget` variants with localized
##   "Şimdi buna dokun / Tap here now" callouts.
## - Haptic feedback and tactile Ogg Vorbis SFX (`AudioManager`) on selection, step advance,
##   wrong move, and lesson completion (`WinCelebration`).
## - Local completion persistence in `user://tutorial_progress.cfg`.

const TUTORIAL_MENU_SCENE_PATH := "res://scenes/tutorial_menu.tscn"
const TUTORIAL_META_KEY := &"libreokey_tutorial_id"
const PROGRESS_PATH := "user://tutorial_progress.cfg"
const SECTION_COMPLETED := "completed"
const SECTION_STATS := "stats"

const ORDERED_TUTORIAL_IDS := [
	"classic_basics",
	"okey101_basics",
	"partnership_mode",
	"tile_counting_and_reading",
	"pairs_and_okey_hoarding",
	"okey101_folding_and_layoff",
	"risk_and_penalty_management",
]

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var back_button: Button = %BackButton
@onready var tutorial_title_label: Label = %TutorialTitleLabel
@onready var step_counter_label: Label = %StepCounterLabel
@onready var hint_button: Button = %HintButton
@onready var reset_button: Button = %ResetButton

@onready var instruction_panel: PanelContainer = %InstructionPanel
@onready var step_title_label: Label = %StepTitleLabel
@onready var cta_badge_label: Label = %CtaBadgeLabel
@onready var instruction_body_label: Label = %InstructionBodyLabel
@onready var feedback_label: Label = %FeedbackLabel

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

@onready var indicator_card: PanelContainer = %IndicatorCard
@onready var indicator_label: Label = %IndicatorLabel
@onready var draw_stock_button: Button = %DrawStockButton
@onready var draw_discard_button: Button = %DrawDiscardButton

@onready var melds_panel: PanelContainer = %MeldsPanel
@onready var melds_header_label: Label = %MeldsHeaderLabel
@onready var melds_flow: HFlowContainer = %MeldsFlow

@onready var declare_indicator_button: Button = %DeclareIndicatorButton
@onready var finish_round_button: Button = %FinishRoundButton
@onready var meld_select_button: Button = %MeldSelectButton
@onready var stage_group_button: Button = %StageGroupButton
@onready var open_series_button: Button = %OpenSeriesButton
@onready var open_pairs_button: Button = %OpenPairsButton
@onready var lay_off_button: Button = %LayOffButton
@onready var confirm_discard_button: Button = %ConfirmDiscardButton

@onready var rack_view: RackView = %RackView
@onready var spotlight_overlay: SpotlightOverlay = %SpotlightOverlay
@onready var win_celebration: WinCelebration = %WinCelebration

var _bridge: Object = null
var _tutorial_id: String = "classic_basics"
var _descriptor: Dictionary = {}
var _progress: Dictionary = {}
var _current_step: Dictionary = {}
var _table_snapshot: Dictionary = {}
var _active_spotlight: Dictionary = {}
var _meld_buttons: Dictionary = {}
var _seat_portraits: Dictionary = {}
var _last_completion_outcome: Dictionary = {}
var _last_submitted_action_kind: String = ""

var _selected_tile_id: int = -1
var _selected_tile_data: Dictionary = {}
var _staged_groups: Array = []


func _ready() -> void:
	_read_tutorial_meta()
	_seat_portraits = PortraitCatalog.assign_table_portraits()
	_init_bridge()
	_apply_styles()
	_apply_safe_area()
	_apply_touch_minimums()
	_connect_signals()
	rack_view.set_allow_drag(false)
	_start_tutorial()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()
		call_deferred("_refresh_spotlight")


func _read_tutorial_meta() -> void:
	if get_tree() != null and get_tree().has_meta(TUTORIAL_META_KEY):
		var meta_val: Variant = get_tree().get_meta(TUTORIAL_META_KEY)
		if meta_val is String and not meta_val.is_empty():
			_tutorial_id = meta_val


func _seat_portrait_id(seat_key: String) -> String:
	if _seat_portraits.has(seat_key):
		return PortraitCatalog.normalize_portrait_id(str(_seat_portraits[seat_key]))
	return PortraitCatalog.get_player_portrait()


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _apply_styles() -> void:
	instruction_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_minimums() -> void:
	var controls: Array[Control] = [
		back_button,
		hint_button,
		reset_button,
		draw_stock_button,
		draw_discard_button,
		declare_indicator_button,
		finish_round_button,
		meld_select_button,
		stage_group_button,
		open_series_button,
		open_pairs_button,
		lay_off_button,
		confirm_discard_button,
	]
	for ctrl: Control in controls:
		ThemeManager.apply_min_touch_size(ctrl)


func _connect_signals() -> void:
	back_button.pressed.connect(_on_back_to_menu_pressed)
	hint_button.pressed.connect(_on_hint_pressed)
	reset_button.pressed.connect(_on_reset_pressed)

	draw_stock_button.pressed.connect(_on_draw_stock_pressed)
	draw_discard_button.pressed.connect(_on_draw_discard_pressed)
	declare_indicator_button.pressed.connect(_on_declare_indicator_pressed)
	finish_round_button.pressed.connect(_on_finish_round_pressed)
	meld_select_button.toggled.connect(_on_meld_select_toggled)
	stage_group_button.pressed.connect(_on_stage_group_pressed)
	open_series_button.pressed.connect(_on_open_series_pressed)
	open_pairs_button.pressed.connect(_on_open_pairs_pressed)
	lay_off_button.pressed.connect(_on_lay_off_pressed)
	confirm_discard_button.pressed.connect(_on_confirm_discard_pressed)

	rack_view.tile_selection_changed.connect(_on_rack_selection_changed)
	rack_view.multi_selection_changed.connect(_on_rack_multi_selection_changed)

	win_celebration.next_action_requested.connect(_on_next_tutorial_pressed)
	win_celebration.play_again_requested.connect(_on_reset_pressed)
	win_celebration.main_menu_requested.connect(_on_back_to_menu_pressed)

	I18nManager.locale_changed.connect(_on_locale_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)


func _start_tutorial() -> void:
	_clear_selection_state()
	_last_completion_outcome = {}
	_last_submitted_action_kind = ""
	win_celebration.hide_celebration()
	_set_feedback("", ThemeManager.ACCENT_INFO)

	if _bridge == null:
		_refresh_translations()
		instruction_body_label.text = tr("ui.bridge_unavailable")
		spotlight_overlay.clear_spotlight()
		return

	var raw := str(_bridge.call("start_tutorial_json", _tutorial_id))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_apply_tutorial_payload(parsed)
	else:
		var err := str(parsed.get("error", "tutorial start failed")) if parsed is Dictionary else raw
		_set_feedback(err, ThemeManager.ACCENT_ERROR)


func _apply_tutorial_payload(payload: Dictionary) -> void:
	_descriptor = payload.get("descriptor", {})
	_progress = payload.get("progress", {})
	var step_var: Variant = payload.get("current_step", null)
	_current_step = step_var if step_var is Dictionary else {}
	_table_snapshot = payload.get("table_snapshot", {})
	_active_spotlight = _current_step.get("spotlight", {}) if not _current_step.is_empty() else {}

	var outcome: Variant = payload.get("outcome", null)
	if outcome is Dictionary:
		_handle_step_outcome(outcome)
	else:
		_auto_configure_step_selection_mode()

	_refresh_all()


func _handle_step_outcome(outcome: Dictionary) -> void:
	var kind := str(outcome.get("outcome", ""))
	var is_en := I18nManager.get_locale() == "en"
	match kind:
		"wrong_move":
			Haptics.pulse_guard_warning()
			AudioManager.play_guard_warn()
			var fb := str(outcome.get("feedback_en" if is_en else "feedback_tr", ""))
			_set_feedback(fb, ThemeManager.ACCENT_ERROR)
			var sp: Variant = outcome.get("spotlight", null)
			if sp is Dictionary:
				_active_spotlight = sp
		"advanced":
			Haptics.pulse_discard_confirm()
			_play_step_advance_sfx(_last_submitted_action_kind)
			_clear_selection_state()
			_set_feedback(tr("tutorial.player.step_correct"), ThemeManager.ACCENT_OK)
			_auto_configure_step_selection_mode()
		"completed":
			_clear_selection_state()
			_save_completion(_tutorial_id, outcome)
			_show_completion_overlay(outcome, true)


func _play_step_advance_sfx(action_kind: String) -> void:
	match action_kind:
		"draw_from_stock", "draw_from_discard":
			AudioManager.play_draw()
		"discard":
			AudioManager.play_discard()
		"declare_indicator":
			AudioManager.play_indicator_declare()
		"open_series", "open_pairs", "lay_off", "finish_round":
			AudioManager.play_meld_open()
		_:
			AudioManager.play_select()


func _auto_configure_step_selection_mode() -> void:
	if _current_step.is_empty():
		return
	var expected: Variant = _current_step.get("expected", {})
	if expected is Dictionary and str(expected.get("match_kind", "")) == "okey101_open_series":
		meld_select_button.set_pressed_no_signal(true)
		rack_view.set_multi_select_mode(true)


func _clear_selection_state() -> void:
	_selected_tile_id = -1
	_selected_tile_data = {}
	_staged_groups.clear()
	if is_node_ready():
		meld_select_button.set_pressed_no_signal(false)
		rack_view.set_multi_select_mode(false)
		rack_view.clear_selection()
		rack_view.clear_hint_highlights()


func _refresh_all() -> void:
	_refresh_translations()
	_refresh_instruction_banner()
	_refresh_seats_strip()
	_refresh_center_piles()
	_refresh_melds_panel()
	_refresh_rack()
	_refresh_action_bar()
	call_deferred("_refresh_spotlight")


func _refresh_translations() -> void:
	back_button.text = tr("tutorial.player.back_menu")
	hint_button.text = tr("tutorial.player.hint_button")
	reset_button.text = tr("tutorial.player.reset_button")

	declare_indicator_button.text = tr("table.declare_indicator")
	finish_round_button.text = tr("table.finish_round")
	meld_select_button.text = tr("table.meld_select")
	stage_group_button.text = tr("table.stage_group")
	open_series_button.text = tr("table.open_series")
	open_pairs_button.text = tr("table.open_pairs")
	lay_off_button.text = tr("table.lay_off")


func _refresh_instruction_banner() -> void:
	var is_en := I18nManager.get_locale() == "en"
	if not _descriptor.is_empty():
		tutorial_title_label.text = str(_descriptor.get("title_en" if is_en else "title_tr", _tutorial_id))

	var step_idx := int(_progress.get("step_index", 0))
	var total_steps := maxi(1, int(_progress.get("total_steps", 1)))
	var completed := bool(_progress.get("completed", false))
	var display_step := total_steps if completed else mini(step_idx + 1, total_steps)
	step_counter_label.text = tr("tutorial.player.step_counter") % [display_step, total_steps]

	if completed or _current_step.is_empty():
		step_title_label.text = tr("tutorial.player.completed_title")
		cta_badge_label.text = "✓"
		instruction_body_label.text = tr("tutorial.player.completed_banner")
		return

	step_title_label.text = str(_current_step.get("title_en" if is_en else "title_tr", ""))
	instruction_body_label.text = str(_current_step.get("instruction_en" if is_en else "instruction_tr", ""))
	cta_badge_label.text = tr("tutorial.player.tap_here_now")


func _refresh_seats_strip() -> void:
	var summaries: Array = _table_snapshot.get("seat_summaries", [])
	var current_turn := str(_table_snapshot.get("current_turn", "south"))
	var is_partnership := str(_table_snapshot.get("play_mode", "solo")) == "partnership"
	var is_101 := str(_table_snapshot.get("variant_id", "classic")) == "okey101"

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
		var is_partner := is_partnership and seat_key == "north"

		var pid := _seat_portrait_id(seat_key)
		portrait_rect.texture = PortraitCatalog.get_portrait_texture(pid)
		portrait_rect.tooltip_text = PortraitCatalog.get_portrait_name(pid)

		var header := tr("seat." + seat_key)
		if is_partner:
			header += " • " + tr("tutorial.player.partner_badge")
		elif is_partnership:
			var team_key := str(entry.get("team", "team_a"))
			header += " [%s]" % tr("team." + team_key)

		var detail := "%s\n%d %s" % [header, int(entry.get("tile_count", 0)), tr("ui.bridge_tiles_unit")]
		if is_101:
			var opened_tag := tr("table.seat_opened") if bool(entry.get("has_opened", false)) else tr("table.seat_unopened")
			detail += " • %s" % opened_tag

		var discards: Array = entry.get("discard_tiles", [])
		if not discards.is_empty():
			var parts: PackedStringArray = []
			var start_idx := maxi(0, discards.size() - 3)
			for idx in range(start_idx, discards.size()):
				var tile_entry: Variant = discards[idx]
				if tile_entry is Dictionary:
					parts.append(TileWidget.format_tile_label(tile_entry))
			detail += "\n%s: %s" % [tr("tutorial.player.discards_short"), ", ".join(parts)]

		lbl.text = detail
		var border := ThemeManager.ACCENT_OK if is_active else (ThemeManager.ACCENT_INFO if is_partner else ThemeManager.UI_SURFACE_ELEVATED)
		var bg := Color(0.16, 0.28, 0.23, 1.0) if is_active else ThemeManager.UI_SURFACE
		card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if (is_active or is_partner) else 1, bg))


func _refresh_center_piles() -> void:
	if _table_snapshot.is_empty():
		return
	var ind: Variant = _table_snapshot.get("indicator", {})
	var okey: Variant = _table_snapshot.get("okey_face", {})
	var ind_text := _format_face(ind) if ind is Dictionary else "-"
	var okey_text := _format_face(okey) if okey is Dictionary else "-"
	indicator_label.text = "%s: %s\n%s: %s" % [
		tr("table.indicator_short"),
		ind_text,
		tr("tile.okey_badge"),
		okey_text,
	]

	var stock_rem := int(_table_snapshot.get("stock_remaining", 0))
	draw_stock_button.text = "%s (%d)" % [tr("table.draw_stock"), stock_rem]
	draw_stock_button.disabled = not bool(_table_snapshot.get("can_draw_stock", false))

	var prev_discard: Variant = _table_snapshot.get("prev_discard_tile", null)
	if prev_discard is Dictionary and not prev_discard.is_empty():
		draw_discard_button.text = "%s\n%s" % [
			tr("table.draw_discard"),
			TileWidget.format_tile_label(prev_discard),
		]
	else:
		draw_discard_button.text = "%s\n-" % tr("table.draw_discard")
	draw_discard_button.disabled = not bool(_table_snapshot.get("can_draw_discard", false))


func _refresh_melds_panel() -> void:
	var is_101 := str(_table_snapshot.get("variant_id", "classic")) == "okey101"
	melds_panel.visible = is_101
	_meld_buttons.clear()
	if not is_101:
		return

	var melds: Array = _table_snapshot.get("table_melds", [])
	var pairs: Array = _table_snapshot.get("table_pairs", [])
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

	var spotlight_meld_id := -1
	if str(_active_spotlight.get("target", "")) == "table_meld":
		spotlight_meld_id = int(_active_spotlight.get("meld_id", -1))

	for meld: Variant in melds:
		if not (meld is Dictionary):
			continue
		var meld_id := int(meld.get("id", 0))
		var highlighted := meld_id == spotlight_meld_id
		var btn := Button.new()
		ThemeManager.apply_min_touch_size(btn, 108.0, 48.0)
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
		_meld_buttons[meld_id] = btn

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
	if _table_snapshot.is_empty():
		return
	var rack_snap: Dictionary = _table_snapshot.get("rack", {})
	var risky: Array = _table_snapshot.get("risky_discards", [])
	var legal_finishes: Array = _table_snapshot.get("legal_finish_tile_ids", [])
	rack_view.update_rack(rack_snap, risky, legal_finishes)

	var hint_ids: Array[int] = []
	var target_kind := str(_active_spotlight.get("target", ""))
	if target_kind == "rack_tile":
		hint_ids.append(int(_active_spotlight.get("tile_id", -1)))
	elif target_kind == "rack_tiles":
		for tid: Variant in _active_spotlight.get("tile_ids", []):
			hint_ids.append(int(tid))
	elif target_kind == "table_meld":
		var canonical: Variant = _current_step.get("canonical_action", {})
		if canonical is Dictionary:
			var inner: Variant = canonical.get("action", {})
			if inner is Dictionary and str(inner.get("action", "")) == "lay_off":
				var payload_obj: Variant = inner.get("payload", {})
				if payload_obj is Dictionary:
					hint_ids.append(int(payload_obj.get("tile_id", -1)))
	rack_view.set_hint_tile_ids(hint_ids)


func _refresh_action_bar() -> void:
	var variant := str(_table_snapshot.get("variant_id", "classic"))
	var phase := str(_table_snapshot.get("phase", "must_draw"))
	var is_classic := variant == "classic"
	var is_101 := variant == "okey101"
	var must_discard := phase == "must_discard"
	var completed := bool(_progress.get("completed", false))

	declare_indicator_button.visible = is_classic
	declare_indicator_button.disabled = completed or not bool(_table_snapshot.get("can_declare_indicator", false))

	finish_round_button.visible = is_classic
	var legal_finishes: Array = _table_snapshot.get("legal_finish_tile_ids", [])
	var can_finish_selected := is_classic and must_discard and not legal_finishes.is_empty()
	finish_round_button.disabled = completed or not can_finish_selected

	meld_select_button.visible = is_101
	meld_select_button.disabled = completed or not must_discard
	var multi_on := rack_view.is_multi_select_mode()
	var multi_count := rack_view.get_multi_selected_ids().size()
	stage_group_button.visible = is_101 and multi_on
	stage_group_button.disabled = completed or multi_count < 2
	stage_group_button.text = "%s (%d)" % [tr("table.stage_group"), _staged_groups.size()]
	open_series_button.visible = is_101
	open_series_button.disabled = completed or (not must_discard) or (_staged_groups.is_empty() and multi_count < 3)
	open_pairs_button.visible = is_101
	open_pairs_button.disabled = completed or (not must_discard) or (_staged_groups.is_empty() and multi_count < 2)

	var has_melds := not (_table_snapshot.get("table_melds", []) as Array).is_empty()
	lay_off_button.visible = is_101
	lay_off_button.disabled = completed or (not must_discard) or _selected_tile_id < 0 or not has_melds

	confirm_discard_button.disabled = completed or (not must_discard) or _selected_tile_id < 0 or multi_on
	if _selected_tile_id >= 0 and not _selected_tile_data.is_empty():
		confirm_discard_button.text = "%s (%s)" % [
			tr("table.confirm_discard"),
			TileWidget.format_tile_label(_selected_tile_data),
		]
	else:
		confirm_discard_button.text = tr("table.confirm_discard")


func _refresh_spotlight() -> void:
	if not is_node_ready():
		return
	if bool(_progress.get("completed", false)) or _active_spotlight.is_empty():
		spotlight_overlay.clear_spotlight()
		return

	var target_kind := str(_active_spotlight.get("target", ""))
	var callout := tr("tutorial.player.tap_here_now")

	match target_kind:
		"rack_tile":
			var tid := int(_active_spotlight.get("tile_id", -1))
			# Once the learner has selected the spotlighted rack tile, point to the confirm button!
			if _selected_tile_id == tid and not confirm_discard_button.disabled:
				var legal_finishes: Array = _table_snapshot.get("legal_finish_tile_ids", [])
				var expected: Variant = _current_step.get("expected", {})
				var is_finish_step := expected is Dictionary and str(expected.get("match_kind", "")) == "classic_finish"
				if is_finish_step and _array_has_int(legal_finishes, tid) and not finish_round_button.disabled:
					spotlight_overlay.set_spotlight_control(finish_round_button, callout)
				else:
					spotlight_overlay.set_spotlight_control(confirm_discard_button, callout)
			else:
				var rect := rack_view.get_tile_global_rect(tid)
				if rect.size.x > 0.0:
					spotlight_overlay.set_spotlight_rects([rect], callout)
				else:
					spotlight_overlay.clear_spotlight()
		"rack_tiles":
			var ids: Array[int] = []
			for raw_id: Variant in _active_spotlight.get("tile_ids", []):
				ids.append(int(raw_id))
			var selected_ids := rack_view.get_multi_selected_ids()
			if _all_ids_selected(ids, selected_ids) and not open_series_button.disabled:
				spotlight_overlay.set_spotlight_control(open_series_button, callout)
			else:
				var rects := rack_view.get_tiles_global_rects(ids)
				spotlight_overlay.set_spotlight_rects(rects, callout)
		"stock_pile":
			spotlight_overlay.set_spotlight_control(draw_stock_button, callout)
		"discard_pile":
			var seat_key := str(_active_spotlight.get("seat", "west"))
			if seat_key == "west" and bool(_table_snapshot.get("can_draw_discard", false)):
				spotlight_overlay.set_spotlight_control(draw_discard_button, callout)
			else:
				var card := _seat_card_for(seat_key)
				spotlight_overlay.set_spotlight_control(card, callout)
		"indicator_tile":
			spotlight_overlay.set_spotlight_control(indicator_card, callout)
		"table_meld":
			var meld_id := int(_active_spotlight.get("meld_id", -1))
			if _meld_buttons.has(meld_id):
				var meld_btn: Control = _meld_buttons[meld_id]
				spotlight_overlay.set_spotlight_control(meld_btn, callout)
			else:
				spotlight_overlay.clear_spotlight()
		"action_button":
			var action_id := str(_active_spotlight.get("action_id", ""))
			var ctrl := _action_control_for(action_id)
			spotlight_overlay.set_spotlight_control(ctrl, callout)
		"partner_badge":
			var partner_seat := str(_active_spotlight.get("seat", "north"))
			var partner_card := _seat_card_for(partner_seat)
			spotlight_overlay.set_spotlight_control(partner_card, callout)
		_:
			spotlight_overlay.clear_spotlight()


func _all_ids_selected(required: Array[int], selected: Array[int]) -> bool:
	if required.is_empty():
		return false
	for tid: int in required:
		if not selected.has(tid):
			return false
	return true


func _seat_card_for(seat_key: String) -> Control:
	match seat_key:
		"south":
			return seat_south_card
		"east":
			return seat_east_card
		"north":
			return seat_north_card
		"west":
			return seat_west_card
		_:
			return seat_south_card


func _action_control_for(action_id: String) -> Control:
	match action_id:
		"declare_indicator":
			return declare_indicator_button
		"draw_stock":
			return draw_stock_button
		"draw_discard":
			return draw_discard_button
		"open_series":
			return open_series_button
		"open_pairs":
			return open_pairs_button
		"lay_off":
			return lay_off_button
		"finish_round":
			return finish_round_button
		"discard":
			return confirm_discard_button
		"hint":
			return hint_button
		_:
			return null


func _submit_tutorial_action(action_dict: Dictionary) -> void:
	if _bridge == null:
		return
	var inner: Variant = action_dict.get("action", {})
	_last_submitted_action_kind = str(inner.get("action", "")) if inner is Dictionary else ""
	var raw := str(_bridge.call("submit_tutorial_action_json", JSON.stringify(action_dict)))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_apply_tutorial_payload(parsed)
	else:
		Haptics.pulse_guard_warning()
		AudioManager.play_guard_warn()
		var err := str(parsed.get("error", tr("table.banner.invalid_response"))) if parsed is Dictionary else raw
		_set_feedback(err, ThemeManager.ACCENT_ERROR)


func _current_variant_slug() -> String:
	return str(_table_snapshot.get("variant_id", "classic"))


func _on_draw_stock_pressed() -> void:
	Haptics.pulse_select()
	_submit_tutorial_action({"variant": _current_variant_slug(), "action": {"action": "draw_from_stock"}})


func _on_draw_discard_pressed() -> void:
	Haptics.pulse_select()
	_submit_tutorial_action({"variant": _current_variant_slug(), "action": {"action": "draw_from_discard"}})


func _on_declare_indicator_pressed() -> void:
	Haptics.pulse_select()
	_submit_tutorial_action({"variant": "classic", "action": {"action": "declare_indicator"}})


func _array_has_int(arr: Array, target: int) -> bool:
	if target < 0:
		return false
	for val: Variant in arr:
		if int(val) == target:
			return true
	return false


func _on_finish_round_pressed() -> void:
	Haptics.pulse_select()
	var legal_finishes: Array = _table_snapshot.get("legal_finish_tile_ids", [])
	var finish_tile := _selected_tile_id
	if not _array_has_int(legal_finishes, finish_tile) and not legal_finishes.is_empty():
		finish_tile = int(legal_finishes[0])
	if finish_tile < 0:
		return
	_submit_tutorial_action({
		"variant": "classic",
		"action": {"action": "finish_round", "payload": {"discard_tile": finish_tile}},
	})


func _on_meld_select_toggled(pressed: bool) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_staged_groups.clear()
	rack_view.set_multi_select_mode(pressed)
	_refresh_action_bar()
	call_deferred("_refresh_spotlight")


func _on_stage_group_pressed() -> void:
	var ids := rack_view.get_multi_selected_ids()
	if ids.size() < 2:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	_staged_groups.append(ids)
	rack_view.clear_selection()
	_set_feedback(tr("table.banner.group_staged") % _staged_groups.size(), ThemeManager.ACCENT_INFO)
	_refresh_action_bar()


func _on_open_series_pressed() -> void:
	Haptics.pulse_select()
	var groups := _collect_opening_groups()
	if groups.is_empty():
		return
	# Mobile ergonomics helper: if the learner multi-selected all required opening tiles in one
	# flat selection without staging separate groups, partition them according to the step's
	# canonical meld structure when the exact tile set matches.
	if _staged_groups.is_empty() and groups.size() == 1:
		groups = _maybe_partition_flat_selection(groups[0])
	_submit_tutorial_action({
		"variant": "okey101",
		"action": {"action": "open_series", "payload": {"melds": groups}},
	})


func _maybe_partition_flat_selection(flat_ids: Array) -> Array:
	var canonical: Variant = _current_step.get("canonical_action", {})
	if not (canonical is Dictionary):
		return [flat_ids]
	var inner: Variant = canonical.get("action", {})
	if not (inner is Dictionary) or str(inner.get("action", "")) != "open_series":
		return [flat_ids]
	var payload_obj: Variant = inner.get("payload", {})
	if not (payload_obj is Dictionary):
		return [flat_ids]
	var canonical_melds: Variant = payload_obj.get("melds", [])
	if not (canonical_melds is Array) or canonical_melds.size() <= 1:
		return [flat_ids]

	var canonical_flat: Array[int] = []
	for meld: Variant in canonical_melds:
		if meld is Array:
			for tid: Variant in meld:
				canonical_flat.append(int(tid))

	if canonical_flat.size() != flat_ids.size():
		return [flat_ids]
	for tid: int in canonical_flat:
		if not flat_ids.has(tid):
			return [flat_ids]
	return canonical_melds


func _on_open_pairs_pressed() -> void:
	Haptics.pulse_select()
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
	_submit_tutorial_action({
		"variant": "okey101",
		"action": {"action": "open_pairs", "payload": {"pairs": pairs}},
	})


func _collect_opening_groups() -> Array:
	var groups := _staged_groups.duplicate(true)
	var current := rack_view.get_multi_selected_ids()
	if not current.is_empty():
		groups.append(current)
	return groups


func _on_meld_card_pressed(meld_id: int) -> void:
	Haptics.pulse_select()
	var tile_id := _selected_tile_id
	if tile_id < 0:
		# If learner tapped the spotlighted meld card before selecting a rack tile, guide them!
		_set_feedback(tr("tutorial.player.select_tile_for_meld"), ThemeManager.ACCENT_WARN)
		Haptics.pulse_guard_warning()
		AudioManager.play_guard_warn()
		return
	_submit_tutorial_action({
		"variant": "okey101",
		"action": {
			"action": "lay_off",
			"payload": {
				"tile_id": tile_id,
				"target_meld_id": meld_id,
				"placement": "auto",
			},
		},
	})


func _on_lay_off_pressed() -> void:
	if _selected_tile_id < 0:
		return
	Haptics.pulse_select()
	var target_meld_id := -1
	if str(_active_spotlight.get("target", "")) == "table_meld":
		target_meld_id = int(_active_spotlight.get("meld_id", -1))
	if target_meld_id < 0:
		var risky: Array = _table_snapshot.get("risky_discards", [])
		for report: Variant in risky:
			if report is Dictionary and int(report.get("tile_id", -1)) == _selected_tile_id:
				var targets: Array = report.get("playable_targets", [])
				if not targets.is_empty() and targets[0] is Dictionary:
					target_meld_id = int(targets[0].get("meld_id", -1))
					break
	if target_meld_id < 0:
		var melds: Array = _table_snapshot.get("table_melds", [])
		if not melds.is_empty() and melds[0] is Dictionary:
			target_meld_id = int(melds[0].get("id", -1))
	if target_meld_id < 0:
		return
	_submit_tutorial_action({
		"variant": "okey101",
		"action": {
			"action": "lay_off",
			"payload": {
				"tile_id": _selected_tile_id,
				"target_meld_id": target_meld_id,
				"placement": "auto",
			},
		},
	})


func _on_confirm_discard_pressed() -> void:
	if _selected_tile_id < 0:
		return
	Haptics.pulse_select()
	var legal_finishes: Array = _table_snapshot.get("legal_finish_tile_ids", [])
	var expected: Variant = _current_step.get("expected", {})
	var is_finish_step := expected is Dictionary and str(expected.get("match_kind", "")) == "classic_finish"
	if _current_variant_slug() == "classic" and is_finish_step and _array_has_int(legal_finishes, _selected_tile_id):
		_submit_tutorial_action({
			"variant": "classic",
			"action": {"action": "finish_round", "payload": {"discard_tile": _selected_tile_id}},
		})
		return
	_submit_tutorial_action({
		"variant": _current_variant_slug(),
		"action": {"action": "discard", "payload": _selected_tile_id},
	})


func _on_rack_selection_changed(tile_id: int, tile_data: Dictionary) -> void:
	_selected_tile_id = tile_id
	_selected_tile_data = tile_data
	_refresh_action_bar()
	call_deferred("_refresh_spotlight")


func _on_rack_multi_selection_changed(_tile_ids: Array[int]) -> void:
	_refresh_action_bar()
	call_deferred("_refresh_spotlight")


func _on_hint_pressed() -> void:
	if _bridge == null:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	var raw := str(_bridge.call("request_tutorial_hint_json"))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var hint: Dictionary = parsed.get("hint", {})
		_progress = parsed.get("progress", _progress)
		var is_en := I18nManager.get_locale() == "en"
		var text := str(hint.get("hint_en" if is_en else "hint_tr", ""))
		var ai_hint: Variant = hint.get("ai_hint", null)
		if ai_hint is Dictionary:
			var ai_summary := str(ai_hint.get("summary_en" if is_en else "summary_tr", ""))
			if not ai_summary.is_empty():
				text += " (%s: %s)" % [tr("tutorial.player.ai_tip_label"), ai_summary]
		_set_feedback("💡 " + text, ThemeManager.ACCENT_WARN)
		var sp: Variant = hint.get("spotlight", null)
		if sp is Dictionary:
			_active_spotlight = sp
			call_deferred("_refresh_spotlight")


func _on_reset_pressed() -> void:
	if _bridge == null:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_selection_state()
	_last_completion_outcome = {}
	_last_submitted_action_kind = ""
	win_celebration.hide_celebration()
	_set_feedback("", ThemeManager.ACCENT_INFO)
	var raw := str(_bridge.call("reset_tutorial_json"))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		_apply_tutorial_payload(parsed)


func _on_next_tutorial_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	var next_id := _next_tutorial_id(_tutorial_id)
	if next_id.is_empty():
		get_tree().change_scene_to_file(TUTORIAL_MENU_SCENE_PATH)
		return
	_tutorial_id = next_id
	if get_tree() != null:
		get_tree().set_meta(TUTORIAL_META_KEY, _tutorial_id)
	_start_tutorial()


func _next_tutorial_id(current_id: String) -> String:
	var idx := ORDERED_TUTORIAL_IDS.find(current_id)
	if idx >= 0 and idx + 1 < ORDERED_TUTORIAL_IDS.size():
		return ORDERED_TUTORIAL_IDS[idx + 1]
	return ""


func _on_back_to_menu_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	get_tree().change_scene_to_file(TUTORIAL_MENU_SCENE_PATH)


func _on_locale_changed(_locale: String) -> void:
	_refresh_all()
	if not _last_completion_outcome.is_empty() and win_celebration.visible:
		_show_completion_overlay(_last_completion_outcome, false)


func _on_theme_changed(_enabled: bool) -> void:
	rack_view.refresh_theme()
	_refresh_center_piles()
	_refresh_melds_panel()


func _show_completion_overlay(outcome: Dictionary, trigger_effects: bool = true) -> void:
	_last_completion_outcome = outcome.duplicate(true)
	var is_en := I18nManager.get_locale() == "en"
	var lesson_title := str(_descriptor.get("title_en" if is_en else "title_tr", _tutorial_id))
	var summary_text := str(outcome.get("summary_en" if is_en else "summary_tr", tr("tutorial.player.completed_banner")))
	var stats_text := tr("tutorial.player.stats_summary") % [
		int(outcome.get("total_steps", 0)),
		int(outcome.get("mistakes_made", 0)),
		int(outcome.get("hints_used", 0)),
	]
	var has_next := not _next_tutorial_id(_tutorial_id).is_empty()
	var payload := {
		"is_win": true,
		"title_text": tr("tutorial.player.completed_title"),
		"multiplier_badge": tr("win.badge.tutorial_done"),
		"winner_name": lesson_title,
		"winner_portrait_id": PortraitCatalog.get_player_portrait(),
		"subtitle_text": stats_text,
		"summary_text": summary_text,
		"next_button_text": tr("tutorial.player.next_lesson") if has_next else "",
		"play_again_text": tr("tutorial.menu.replay"),
		"main_menu_text": tr("tutorial.player.back_menu"),
	}
	spotlight_overlay.clear_spotlight()
	win_celebration.show_celebration(payload, trigger_effects)


func _save_completion(tutorial_id: String, outcome: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PROGRESS_PATH)
	cfg.set_value(SECTION_COMPLETED, tutorial_id, true)
	cfg.set_value(SECTION_STATS, tutorial_id + "_mistakes", int(outcome.get("mistakes_made", 0)))
	cfg.set_value(SECTION_STATS, tutorial_id + "_hints", int(outcome.get("hints_used", 0)))
	cfg.save(PROGRESS_PATH)


func _set_feedback(message: String, color: Color) -> void:
	feedback_label.text = message
	feedback_label.visible = not message.is_empty()
	feedback_label.add_theme_color_override("font_color", color)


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
