extends Control
## Mobile Online Lobby, 4-Ladder Ranked Queue, 7/30/365 Leaderboards, Table Browser,
## Friend Table (`OKY-XXXX`), Waiting Room, and Achievements Catalog Modal for LibreOkey Android.
##
## Features:
## - Profile header with CC0 portrait, username, active server + RTT indicator, and rarest online
##   achievement badge (tier + active-player unlock rarity %)
## - 4-ladder Ranked Queue (Solo + 2v2 Solo/Pre-Made Duo), 10-match Training-Tier progress gate,
##   same-network policy notice, OpenSkill MMR ratings summary, queue polling, and automatic
##   WebSocket `ReconnectTable` attach on match pop
## - Rolling 7 / 30 / 365-day Leaderboards per ladder with rarest online badges, display MMR,
##   net game points, wins/matches, minimum match threshold (3/10/30), and total eligible count
## - Touch-friendly Table Browser with variant / availability / search filters & >=48dp Join cards
## - Friend Table (`OKY-XXXX`): quick validated room code join + create custom/friend/ranked table
## - Waiting Room with large copyable `OKY-XXXX` code card and 4 seat cards
## - Achievements Catalog Modal listing all 27 achievements from `libreokey-achievements`

const MAIN_SCENE_PATH := "res://scenes/main.tscn"
const ONLINE_AUTH_SCENE_PATH := "res://scenes/online_auth.tscn"
const GAME_TABLE_SCENE_PATH := "res://scenes/game_table.tscn"
const LAUNCH_META_KEY := &"libreokey_launch_config"

const TAB_BROWSER := "browser"
const TAB_RANKED := "ranked"
const TAB_LEADERBOARD := "leaderboard"
const TAB_FRIEND := "friend"
const TAB_WAITING := "waiting"

const ACH_FILTER_ALL := "all"
const ACH_FILTER_ONLINE := "online"
const ACH_FILTER_UNLOCKED := "unlocked"

const LADDER_CLASSIC_SOLO := "classic_solo"
const LADDER_CLASSIC_PARTNER := "classic_partnership"
const LADDER_101_SOLO := "okey101_solo"
const LADDER_101_PARTNER := "okey101_partnership"

const WINDOW_7D := "7d"
const WINDOW_30D := "30d"
const WINDOW_365D := "365d"

const WINDOW_MIN_MATCHES := {
	WINDOW_7D: 3,
	WINDOW_30D: 10,
	WINDOW_365D: 30,
}

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var profile_header_panel: PanelContainer = %ProfileHeaderPanel
@onready var back_home_button: Button = %BackHomeButton
@onready var profile_portrait: TextureRect = %ProfilePortrait
@onready var profile_username_label: Label = %ProfileUsernameLabel
@onready var server_badge_label: Label = %ServerBadgeLabel
@onready var rarest_badge_label: Label = %RarestBadgeLabel
@onready var achievements_button: Button = %AchievementsButton
@onready var logout_button: Button = %LogoutButton

@onready var reconnect_banner_panel: PanelContainer = %ReconnectBannerPanel
@onready var reconnect_banner_label: Label = %ReconnectBannerLabel

@onready var tab_browser_button: Button = %TabBrowserButton
@onready var tab_ranked_button: Button = %TabRankedButton
@onready var tab_leaderboard_button: Button = %TabLeaderboardButton
@onready var tab_friend_button: Button = %TabFriendButton
@onready var tab_waiting_button: Button = %TabWaitingButton
@onready var status_label: Label = %StatusLabel

@onready var browser_section: VBoxContainer = %BrowserSection
@onready var filters_panel: PanelContainer = %FiltersPanel
@onready var filter_all_variant_button: Button = %FilterAllVariantButton
@onready var filter_classic_button: Button = %FilterClassicButton
@onready var filter_101_button: Button = %Filter101Button
@onready var filter_hide_full_toggle: CheckButton = %FilterHideFullToggle
@onready var filter_search_input: LineEdit = %FilterSearchInput
@onready var refresh_tables_button: Button = %RefreshTablesButton
@onready var tables_empty_label: Label = %TablesEmptyLabel
@onready var tables_list_vbox: VBoxContainer = %TablesListVBox

@onready var ranked_section: VBoxContainer = %RankedSection
@onready var training_tier_panel: PanelContainer = %TrainingTierPanel
@onready var training_title_label: Label = %TrainingTitleLabel
@onready var refresh_ranked_button: Button = %RefreshRankedButton
@onready var training_progress_bar: ProgressBar = %TrainingProgressBar
@onready var training_progress_label: Label = %TrainingProgressLabel
@onready var same_network_notice_label: Label = %SameNetworkNoticeLabel
@onready var ratings_summary_panel: PanelContainer = %RatingsSummaryPanel
@onready var ratings_title_label: Label = %RatingsTitleLabel
@onready var ratings_grid: GridContainer = %RatingsGrid
@onready var ranked_queue_panel: PanelContainer = %RankedQueuePanel
@onready var ranked_queue_title_label: Label = %RankedQueueTitleLabel
@onready var ladder_classic_solo_button: Button = %LadderClassicSoloButton
@onready var ladder_classic_partner_button: Button = %LadderClassicPartnerButton
@onready var ladder_101_solo_button: Button = %Ladder101SoloButton
@onready var ladder_101_partner_button: Button = %Ladder101PartnerButton
@onready var duo_controls_vbox: VBoxContainer = %DuoControlsVBox
@onready var queue_mode_solo_button: Button = %QueueModeSoloButton
@onready var queue_mode_duo_button: Button = %QueueModeDuoButton
@onready var duo_partner_input: LineEdit = %DuoPartnerInput
@onready var duo_hint_label: Label = %DuoHintLabel
@onready var queue_status_label: Label = %QueueStatusLabel
@onready var ranked_error_label: Label = %RankedErrorLabel
@onready var join_queue_button: Button = %JoinQueueButton
@onready var leave_queue_button: Button = %LeaveQueueButton

@onready var leaderboard_section: VBoxContainer = %LeaderboardSection
@onready var leaderboard_filters_panel: PanelContainer = %LeaderboardFiltersPanel
@onready var lb_classic_solo_button: Button = %LbClassicSoloButton
@onready var lb_classic_partner_button: Button = %LbClassicPartnerButton
@onready var lb_101_solo_button: Button = %Lb101SoloButton
@onready var lb_101_partner_button: Button = %Lb101PartnerButton
@onready var lb_window_7d_button: Button = %LbWindow7dButton
@onready var lb_window_30d_button: Button = %LbWindow30dButton
@onready var lb_window_365d_button: Button = %LbWindow365dButton
@onready var lb_refresh_button: Button = %LbRefreshButton
@onready var lb_meta_label: Label = %LbMetaLabel
@onready var lb_empty_label: Label = %LbEmptyLabel
@onready var lb_entries_vbox: VBoxContainer = %LbEntriesVBox

@onready var friend_section: VBoxContainer = %FriendSection
@onready var join_code_panel: PanelContainer = %JoinCodePanel
@onready var join_code_title_label: Label = %JoinCodeTitleLabel
@onready var room_code_input: LineEdit = %RoomCodeInput
@onready var room_code_password_input: LineEdit = %RoomCodePasswordInput
@onready var join_code_button: Button = %JoinCodeButton
@onready var room_code_hint_label: Label = %RoomCodeHintLabel

@onready var create_table_panel: PanelContainer = %CreateTablePanel
@onready var create_title_label: Label = %CreateTitleLabel
@onready var create_table_name_input: LineEdit = %CreateTableNameInput
@onready var create_table_password_input: LineEdit = %CreateTablePasswordInput
@onready var create_kind_friend_button: Button = %CreateKindFriendButton
@onready var create_kind_casual_button: Button = %CreateKindCasualButton
@onready var create_kind_ranked_button: Button = %CreateKindRankedButton
@onready var create_classic_button: Button = %CreateClassicButton
@onready var create_101_non_fold_button: Button = %Create101NonFoldButton
@onready var create_101_fold_button: Button = %Create101FoldButton
@onready var create_solo_button: Button = %CreateSoloButton
@onready var create_partnership_button: Button = %CreatePartnershipButton
@onready var create_ai_fill_toggle: CheckButton = %CreateAiFillToggle
@onready var create_table_button: Button = %CreateTableButton

@onready var waiting_section: VBoxContainer = %WaitingSection
@onready var room_code_banner_panel: PanelContainer = %RoomCodeBannerPanel
@onready var waiting_table_name_label: Label = %WaitingTableNameLabel
@onready var waiting_rules_label: Label = %WaitingRulesLabel
@onready var waiting_room_code_label: Label = %WaitingRoomCodeLabel
@onready var copy_room_code_button: Button = %CopyRoomCodeButton
@onready var waiting_seats_grid: GridContainer = %WaitingSeatsGrid
@onready var start_match_button: Button = %StartMatchButton
@onready var leave_table_button: Button = %LeaveTableButton

@onready var password_modal_overlay: ColorRect = %PasswordModalOverlay
@onready var password_sheet: PanelContainer = %PasswordSheet
@onready var password_title_label: Label = %PasswordTitleLabel
@onready var password_prompt_input: LineEdit = %PasswordPromptInput
@onready var password_cancel_button: Button = %PasswordCancelButton
@onready var password_submit_button: Button = %PasswordSubmitButton

@onready var achievements_modal_overlay: ColorRect = %AchievementsModalOverlay
@onready var achievements_sheet: PanelContainer = %AchievementsSheet
@onready var achievements_title_label: Label = %AchievementsTitleLabel
@onready var achievements_close_button: Button = %AchievementsCloseButton
@onready var achievements_rarest_label: Label = %AchievementsRarestLabel
@onready var ach_filter_all_button: Button = %AchFilterAllButton
@onready var ach_filter_online_button: Button = %AchFilterOnlineButton
@onready var ach_filter_unlocked_button: Button = %AchFilterUnlockedButton
@onready var achievements_list_vbox: VBoxContainer = %AchievementsListVBox

var _active_tab: String = TAB_BROWSER
var _filter_variant: String = "" # "" | "classic" | "okey101"
var _tables_cache: Array = []

var _selected_ranked_ladder: String = LADDER_CLASSIC_SOLO
var _ranked_use_duo: bool = false
var _ranked_eligibility_cache: Dictionary = {}
var _ranked_ratings_cache: Dictionary = {}
var _ranked_queue_state: Dictionary = {"status": "idle"}

var _selected_lb_ladder: String = LADDER_CLASSIC_SOLO
var _selected_lb_window: String = WINDOW_7D
var _leaderboard_cache: Dictionary = {}

var _create_kind: String = "friend_table" # "friend_table" | "public_casual" | "ranked"
var _create_variant: String = "classic" # "classic" | "okey101"
var _create_folding: String = "non_folding" # "non_folding" | "folding"
var _create_play_mode: String = "solo" # "solo" | "partnership"

var _pending_password_table_id: String = ""
var _ach_filter: String = ACH_FILTER_ALL
var _achievements_catalog: Array = []


func _ready() -> void:
	_apply_styles()
	_apply_touch_target_minimums()
	_apply_safe_area()
	_connect_signals()

	_achievements_catalog = OnlineClient.list_achievements_catalog()
	_ranked_eligibility_cache = OnlineClient.get_ranked_eligibility()
	_ranked_ratings_cache = OnlineClient.get_ranked_ratings()
	_ranked_queue_state = OnlineClient.get_ranked_queue_state()

	if not OnlineClient.get_current_table().is_empty():
		_active_tab = TAB_WAITING
	_sync_tabs()
	_sync_filter_buttons()
	_sync_ranked_controls()
	_sync_leaderboard_buttons()
	_sync_create_buttons()
	_sync_ach_filter_buttons()
	_refresh_all()

	if OnlineClient.is_authenticated():
		_request_table_list()
		_refresh_ranked_data()
	elif OnlineClient.has_saved_session():
		if not OnlineClient.is_connected_to_server():
			OnlineClient.connect_to_server(true)
		else:
			OnlineClient.resume_saved_session()
	else:
		_set_status(tr("online.lobby.not_signed_in"), ThemeManager.ACCENT_WARN)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _exit_tree() -> void:
	if OnlineClient.table_list_received.is_connected(_on_table_list_received):
		OnlineClient.table_list_received.disconnect(_on_table_list_received)
	if OnlineClient.table_joined.is_connected(_on_table_joined):
		OnlineClient.table_joined.disconnect(_on_table_joined)
	if OnlineClient.table_updated.is_connected(_on_table_updated):
		OnlineClient.table_updated.disconnect(_on_table_updated)
	if OnlineClient.table_left.is_connected(_on_table_left):
		OnlineClient.table_left.disconnect(_on_table_left)
	if OnlineClient.match_state_synced.is_connected(_on_match_state_synced):
		OnlineClient.match_state_synced.disconnect(_on_match_state_synced)
	if OnlineClient.authenticated.is_connected(_on_authenticated):
		OnlineClient.authenticated.disconnect(_on_authenticated)
	if OnlineClient.logged_out.is_connected(_on_logged_out):
		OnlineClient.logged_out.disconnect(_on_logged_out)
	if OnlineClient.protocol_error.is_connected(_on_protocol_error):
		OnlineClient.protocol_error.disconnect(_on_protocol_error)
	if OnlineClient.reconnecting_changed.is_connected(_on_reconnecting_changed):
		OnlineClient.reconnecting_changed.disconnect(_on_reconnecting_changed)
	if OnlineClient.latency_updated.is_connected(_on_latency_updated):
		OnlineClient.latency_updated.disconnect(_on_latency_updated)
	if OnlineClient.achievements_unlocked.is_connected(_on_achievements_unlocked):
		OnlineClient.achievements_unlocked.disconnect(_on_achievements_unlocked)
	if OnlineClient.ranked_eligibility_received.is_connected(_on_ranked_eligibility_received):
		OnlineClient.ranked_eligibility_received.disconnect(_on_ranked_eligibility_received)
	if OnlineClient.ranked_ratings_received.is_connected(_on_ranked_ratings_received):
		OnlineClient.ranked_ratings_received.disconnect(_on_ranked_ratings_received)
	if OnlineClient.ranked_leaderboard_received.is_connected(_on_ranked_leaderboard_received):
		OnlineClient.ranked_leaderboard_received.disconnect(_on_ranked_leaderboard_received)
	if OnlineClient.ranked_queue_state_changed.is_connected(_on_ranked_queue_state_changed):
		OnlineClient.ranked_queue_state_changed.disconnect(_on_ranked_queue_state_changed)
	if OnlineClient.ranked_api_error.is_connected(_on_ranked_api_error):
		OnlineClient.ranked_api_error.disconnect(_on_ranked_api_error)
	if OnlineClient.ranked_match_attached.is_connected(_on_ranked_match_attached):
		OnlineClient.ranked_match_attached.disconnect(_on_ranked_match_attached)


func _apply_styles() -> void:
	profile_header_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))
	reconnect_banner_panel.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(ThemeManager.ACCENT_WARN, 2, Color(0.28, 0.22, 0.12, 0.95)))
	filters_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.UI_SURFACE_ELEVATED))
	training_tier_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	ratings_summary_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.UI_SURFACE_ELEVATED))
	ranked_queue_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_OK))
	leaderboard_filters_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))
	join_code_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	create_table_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_OK))
	room_code_banner_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	password_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_WARN))
	achievements_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_target_minimums() -> void:
	var controls: Array[Control] = [
		back_home_button,
		achievements_button,
		logout_button,
		tab_browser_button,
		tab_ranked_button,
		tab_leaderboard_button,
		tab_friend_button,
		tab_waiting_button,
		filter_all_variant_button,
		filter_classic_button,
		filter_101_button,
		filter_hide_full_toggle,
		filter_search_input,
		refresh_tables_button,
		refresh_ranked_button,
		ladder_classic_solo_button,
		ladder_classic_partner_button,
		ladder_101_solo_button,
		ladder_101_partner_button,
		queue_mode_solo_button,
		queue_mode_duo_button,
		duo_partner_input,
		join_queue_button,
		leave_queue_button,
		lb_classic_solo_button,
		lb_classic_partner_button,
		lb_101_solo_button,
		lb_101_partner_button,
		lb_window_7d_button,
		lb_window_30d_button,
		lb_window_365d_button,
		lb_refresh_button,
		room_code_input,
		room_code_password_input,
		join_code_button,
		create_table_name_input,
		create_table_password_input,
		create_kind_friend_button,
		create_kind_casual_button,
		create_kind_ranked_button,
		create_classic_button,
		create_101_non_fold_button,
		create_101_fold_button,
		create_solo_button,
		create_partnership_button,
		create_ai_fill_toggle,
		create_table_button,
		copy_room_code_button,
		start_match_button,
		leave_table_button,
		password_prompt_input,
		password_cancel_button,
		password_submit_button,
		achievements_close_button,
		ach_filter_all_button,
		ach_filter_online_button,
		ach_filter_unlocked_button,
	]
	for ctrl: Control in controls:
		ThemeManager.apply_min_touch_size(ctrl)


func _connect_signals() -> void:
	back_home_button.pressed.connect(_on_back_home_pressed)
	achievements_button.pressed.connect(_on_open_achievements_pressed)
	logout_button.pressed.connect(_on_logout_pressed)

	tab_browser_button.pressed.connect(func() -> void: _select_tab(TAB_BROWSER))
	tab_ranked_button.pressed.connect(func() -> void: _select_tab(TAB_RANKED))
	tab_leaderboard_button.pressed.connect(func() -> void: _select_tab(TAB_LEADERBOARD))
	tab_friend_button.pressed.connect(func() -> void: _select_tab(TAB_FRIEND))
	tab_waiting_button.pressed.connect(func() -> void: _select_tab(TAB_WAITING))

	filter_all_variant_button.pressed.connect(func() -> void: _set_filter_variant(""))
	filter_classic_button.pressed.connect(func() -> void: _set_filter_variant("classic"))
	filter_101_button.pressed.connect(func() -> void: _set_filter_variant("okey101"))
	filter_hide_full_toggle.toggled.connect(func(_p: bool) -> void: _request_table_list())
	filter_search_input.text_changed.connect(func(_t: String) -> void: _render_tables_list())
	refresh_tables_button.pressed.connect(_on_refresh_tables_pressed)

	refresh_ranked_button.pressed.connect(_on_refresh_ranked_pressed)
	ladder_classic_solo_button.pressed.connect(func() -> void: _select_ranked_ladder(LADDER_CLASSIC_SOLO))
	ladder_classic_partner_button.pressed.connect(func() -> void: _select_ranked_ladder(LADDER_CLASSIC_PARTNER))
	ladder_101_solo_button.pressed.connect(func() -> void: _select_ranked_ladder(LADDER_101_SOLO))
	ladder_101_partner_button.pressed.connect(func() -> void: _select_ranked_ladder(LADDER_101_PARTNER))
	queue_mode_solo_button.pressed.connect(func() -> void: _set_ranked_duo_mode(false))
	queue_mode_duo_button.pressed.connect(func() -> void: _set_ranked_duo_mode(true))
	join_queue_button.pressed.connect(_on_join_ranked_queue_pressed)
	leave_queue_button.pressed.connect(_on_leave_ranked_queue_pressed)

	lb_classic_solo_button.pressed.connect(func() -> void: _select_leaderboard_ladder(LADDER_CLASSIC_SOLO))
	lb_classic_partner_button.pressed.connect(func() -> void: _select_leaderboard_ladder(LADDER_CLASSIC_PARTNER))
	lb_101_solo_button.pressed.connect(func() -> void: _select_leaderboard_ladder(LADDER_101_SOLO))
	lb_101_partner_button.pressed.connect(func() -> void: _select_leaderboard_ladder(LADDER_101_PARTNER))
	lb_window_7d_button.pressed.connect(func() -> void: _select_leaderboard_window(WINDOW_7D))
	lb_window_30d_button.pressed.connect(func() -> void: _select_leaderboard_window(WINDOW_30D))
	lb_window_365d_button.pressed.connect(func() -> void: _select_leaderboard_window(WINDOW_365D))
	lb_refresh_button.pressed.connect(_on_refresh_leaderboard_pressed)

	room_code_input.text_changed.connect(_on_room_code_text_changed)
	join_code_button.pressed.connect(_on_join_code_pressed)

	create_kind_friend_button.pressed.connect(func() -> void: _set_create_kind("friend_table"))
	create_kind_casual_button.pressed.connect(func() -> void: _set_create_kind("public_casual"))
	create_kind_ranked_button.pressed.connect(func() -> void: _set_create_kind("ranked"))
	create_classic_button.pressed.connect(func() -> void: _set_create_variant("classic", "non_folding"))
	create_101_non_fold_button.pressed.connect(func() -> void: _set_create_variant("okey101", "non_folding"))
	create_101_fold_button.pressed.connect(func() -> void: _set_create_variant("okey101", "folding"))
	create_solo_button.pressed.connect(func() -> void: _set_create_play_mode("solo"))
	create_partnership_button.pressed.connect(func() -> void: _set_create_play_mode("partnership"))
	create_table_button.pressed.connect(_on_create_table_pressed)

	copy_room_code_button.pressed.connect(_on_copy_room_code_pressed)
	start_match_button.pressed.connect(_on_start_match_pressed)
	leave_table_button.pressed.connect(_on_leave_table_pressed)

	password_cancel_button.pressed.connect(func() -> void:
		Haptics.pulse_select()
		AudioManager.play_select()
		password_modal_overlay.visible = false
		_pending_password_table_id = ""
	)
	password_submit_button.pressed.connect(_on_password_submit_pressed)

	achievements_close_button.pressed.connect(func() -> void:
		Haptics.pulse_select()
		AudioManager.play_select()
		achievements_modal_overlay.visible = false
	)
	ach_filter_all_button.pressed.connect(func() -> void: _set_ach_filter(ACH_FILTER_ALL))
	ach_filter_online_button.pressed.connect(func() -> void: _set_ach_filter(ACH_FILTER_ONLINE))
	ach_filter_unlocked_button.pressed.connect(func() -> void: _set_ach_filter(ACH_FILTER_UNLOCKED))

	OnlineClient.table_list_received.connect(_on_table_list_received)
	OnlineClient.table_joined.connect(_on_table_joined)
	OnlineClient.table_updated.connect(_on_table_updated)
	OnlineClient.table_left.connect(_on_table_left)
	OnlineClient.match_state_synced.connect(_on_match_state_synced)
	OnlineClient.authenticated.connect(_on_authenticated)
	OnlineClient.logged_out.connect(_on_logged_out)
	OnlineClient.protocol_error.connect(_on_protocol_error)
	OnlineClient.reconnecting_changed.connect(_on_reconnecting_changed)
	OnlineClient.latency_updated.connect(_on_latency_updated)
	OnlineClient.achievements_unlocked.connect(_on_achievements_unlocked)
	OnlineClient.ranked_eligibility_received.connect(_on_ranked_eligibility_received)
	OnlineClient.ranked_ratings_received.connect(_on_ranked_ratings_received)
	OnlineClient.ranked_leaderboard_received.connect(_on_ranked_leaderboard_received)
	OnlineClient.ranked_queue_state_changed.connect(_on_ranked_queue_state_changed)
	OnlineClient.ranked_api_error.connect(_on_ranked_api_error)
	OnlineClient.ranked_match_attached.connect(_on_ranked_match_attached)

	I18nManager.locale_changed.connect(func(_loc: String) -> void: _refresh_all())
	PortraitCatalog.player_portrait_changed.connect(func(_pid: String) -> void: _refresh_profile_header())


func _select_tab(tab_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_active_tab = tab_id
	_sync_tabs()
	match _active_tab:
		TAB_BROWSER:
			_request_table_list()
		TAB_RANKED:
			_refresh_ranked_data()
		TAB_LEADERBOARD:
			_request_leaderboard()
		TAB_WAITING:
			_render_waiting_room()


func _sync_tabs() -> void:
	var has_table := not OnlineClient.get_current_table().is_empty()
	tab_waiting_button.disabled = not has_table
	if _active_tab == TAB_WAITING and not has_table:
		_active_tab = TAB_BROWSER

	tab_browser_button.set_pressed_no_signal(_active_tab == TAB_BROWSER)
	tab_ranked_button.set_pressed_no_signal(_active_tab == TAB_RANKED)
	tab_leaderboard_button.set_pressed_no_signal(_active_tab == TAB_LEADERBOARD)
	tab_friend_button.set_pressed_no_signal(_active_tab == TAB_FRIEND)
	tab_waiting_button.set_pressed_no_signal(_active_tab == TAB_WAITING)

	browser_section.visible = _active_tab == TAB_BROWSER
	ranked_section.visible = _active_tab == TAB_RANKED
	leaderboard_section.visible = _active_tab == TAB_LEADERBOARD
	friend_section.visible = _active_tab == TAB_FRIEND
	waiting_section.visible = _active_tab == TAB_WAITING


func _set_filter_variant(variant_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_filter_variant = variant_id
	_sync_filter_buttons()
	_request_table_list()


func _sync_filter_buttons() -> void:
	filter_all_variant_button.set_pressed_no_signal(_filter_variant.is_empty())
	filter_classic_button.set_pressed_no_signal(_filter_variant == "classic")
	filter_101_button.set_pressed_no_signal(_filter_variant == "okey101")


func _set_create_kind(kind: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_create_kind = kind
	_sync_create_buttons()


func _set_create_variant(variant_id: String, folding: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_create_variant = variant_id
	_create_folding = folding
	_sync_create_buttons()


func _set_create_play_mode(mode: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_create_play_mode = mode
	_sync_create_buttons()


func _sync_create_buttons() -> void:
	create_kind_friend_button.set_pressed_no_signal(_create_kind == "friend_table")
	create_kind_casual_button.set_pressed_no_signal(_create_kind == "public_casual")
	create_kind_ranked_button.set_pressed_no_signal(_create_kind == "ranked")
	create_classic_button.set_pressed_no_signal(_create_variant == "classic")
	create_101_non_fold_button.set_pressed_no_signal(_create_variant == "okey101" and _create_folding == "non_folding")
	create_101_fold_button.set_pressed_no_signal(_create_variant == "okey101" and _create_folding == "folding")
	create_solo_button.set_pressed_no_signal(_create_play_mode == "solo")
	create_partnership_button.set_pressed_no_signal(_create_play_mode == "partnership")


func _is_partnership_ladder(ladder: String) -> bool:
	return ladder == LADDER_CLASSIC_PARTNER or ladder == LADDER_101_PARTNER


func _select_ranked_ladder(ladder: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_ranked_ladder = ladder
	if not _is_partnership_ladder(ladder):
		_ranked_use_duo = false
		duo_partner_input.text = ""
	_clear_ranked_error()
	_sync_ranked_controls()


func _set_ranked_duo_mode(use_duo: bool) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if not _is_partnership_ladder(_selected_ranked_ladder):
		_ranked_use_duo = false
	else:
		_ranked_use_duo = use_duo
	_clear_ranked_error()
	_sync_ranked_controls()


func _sync_ranked_controls() -> void:
	var allows_duo := _is_partnership_ladder(_selected_ranked_ladder)
	if not allows_duo:
		_ranked_use_duo = false

	var q_status := str(_ranked_queue_state.get("status", "idle"))
	var in_queue := q_status == "queued"
	var is_matched := q_status == "matched"

	ladder_classic_solo_button.set_pressed_no_signal(_selected_ranked_ladder == LADDER_CLASSIC_SOLO)
	ladder_classic_partner_button.set_pressed_no_signal(_selected_ranked_ladder == LADDER_CLASSIC_PARTNER)
	ladder_101_solo_button.set_pressed_no_signal(_selected_ranked_ladder == LADDER_101_SOLO)
	ladder_101_partner_button.set_pressed_no_signal(_selected_ranked_ladder == LADDER_101_PARTNER)

	ladder_classic_solo_button.disabled = in_queue or is_matched
	ladder_classic_partner_button.disabled = in_queue or is_matched
	ladder_101_solo_button.disabled = in_queue or is_matched
	ladder_101_partner_button.disabled = in_queue or is_matched

	queue_mode_solo_button.set_pressed_no_signal(not _ranked_use_duo)
	queue_mode_duo_button.set_pressed_no_signal(_ranked_use_duo)
	queue_mode_solo_button.disabled = in_queue or is_matched
	queue_mode_duo_button.disabled = (not allows_duo) or in_queue or is_matched
	queue_mode_duo_button.visible = allows_duo

	duo_partner_input.visible = allows_duo and _ranked_use_duo
	duo_partner_input.editable = not (in_queue or is_matched)

	if not allows_duo:
		duo_hint_label.text = tr("ranked.duo.solo_only_hint")
	elif _ranked_use_duo:
		duo_hint_label.text = tr("ranked.duo.partner_uuid_hint")
	else:
		duo_hint_label.text = tr("ranked.duo.partnership_solo_hint")

	var has_elig := not _ranked_eligibility_cache.is_empty()
	var is_eligible := bool(_ranked_eligibility_cache.get("is_ranked_eligible", true)) if has_elig else true

	join_queue_button.disabled = (not OnlineClient.is_authenticated()) or (not is_eligible) or in_queue or is_matched
	leave_queue_button.visible = in_queue
	leave_queue_button.disabled = not in_queue


func _refresh_ranked_data() -> void:
	if not OnlineClient.is_authenticated():
		_render_ranked_section()
		return
	OnlineClient.fetch_ranked_eligibility()
	OnlineClient.fetch_ranked_ratings()
	OnlineClient.poll_ranked_queue_status()


func _on_refresh_ranked_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_ranked_error()
	_set_status(tr("ranked.status.refreshing"), ThemeManager.ACCENT_INFO)
	_refresh_ranked_data()


func _on_join_ranked_queue_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_ranked_error()

	if not _ranked_eligibility_cache.is_empty() and not bool(_ranked_eligibility_cache.get("is_ranked_eligible", false)):
		var req := int(_ranked_eligibility_cache.get("training_matches_required", 10))
		var rem := int(_ranked_eligibility_cache.get("remaining_matches", req))
		var done := int(_ranked_eligibility_cache.get("clean_training_matches", 0))
		Haptics.pulse_guard_warning()
		AudioManager.play_guard_warn()
		_show_ranked_error(tr("ranked.training.gated_notice") % [done, req, rem])
		return

	var partner_id := ""
	if _is_partnership_ladder(_selected_ranked_ladder) and _ranked_use_duo:
		partner_id = duo_partner_input.text.strip_edges()
		if partner_id.is_empty():
			Haptics.pulse_guard_warning()
			AudioManager.play_guard_warn()
			_show_ranked_error(tr("ranked.duo.partner_required"))
			return

	var res := OnlineClient.join_ranked_queue(_selected_ranked_ladder, partner_id)
	if bool(res.get("ok", false)):
		_set_status(tr("ranked.queue.joining"), ThemeManager.ACCENT_INFO)


func _on_leave_ranked_queue_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_ranked_error()
	if OnlineClient.leave_ranked_queue():
		_set_status(tr("ranked.queue.leaving"), ThemeManager.UI_TEXT_MUTED)


func _select_leaderboard_ladder(ladder: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_lb_ladder = ladder
	_sync_leaderboard_buttons()
	_request_leaderboard()


func _select_leaderboard_window(window_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_selected_lb_window = window_id
	_sync_leaderboard_buttons()
	_request_leaderboard()


func _sync_leaderboard_buttons() -> void:
	lb_classic_solo_button.set_pressed_no_signal(_selected_lb_ladder == LADDER_CLASSIC_SOLO)
	lb_classic_partner_button.set_pressed_no_signal(_selected_lb_ladder == LADDER_CLASSIC_PARTNER)
	lb_101_solo_button.set_pressed_no_signal(_selected_lb_ladder == LADDER_101_SOLO)
	lb_101_partner_button.set_pressed_no_signal(_selected_lb_ladder == LADDER_101_PARTNER)

	lb_window_7d_button.set_pressed_no_signal(_selected_lb_window == WINDOW_7D)
	lb_window_30d_button.set_pressed_no_signal(_selected_lb_window == WINDOW_30D)
	lb_window_365d_button.set_pressed_no_signal(_selected_lb_window == WINDOW_365D)


func _request_leaderboard() -> void:
	_set_status(tr("ranked.leaderboard.loading"), ThemeManager.ACCENT_INFO)
	OnlineClient.fetch_ranked_leaderboard(_selected_lb_ladder, _selected_lb_window, 50, 0)


func _on_refresh_leaderboard_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_request_leaderboard()


func _request_table_list() -> void:
	if not OnlineClient.is_connected_to_server():
		return
	var filter: Dictionary = {
		"hide_full": filter_hide_full_toggle.button_pressed,
	}
	if not _filter_variant.is_empty():
		filter["variant_id"] = _filter_variant
	OnlineClient.list_tables(filter)


func _on_refresh_tables_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_set_status(tr("online.lobby.refreshing"), ThemeManager.ACCENT_INFO)
	_request_table_list()


func _on_room_code_text_changed(new_text: String) -> void:
	var trimmed := new_text.strip_edges()
	if trimmed.is_empty():
		room_code_hint_label.text = tr("online.friend.code_hint")
		room_code_hint_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
		return
	var check := OnlineClient.validate_room_code(trimmed)
	if bool(check.get("valid", false)):
		room_code_hint_label.text = tr("online.friend.code_valid") % str(check.get("normalized", trimmed.to_upper()))
		room_code_hint_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	else:
		room_code_hint_label.text = tr("online.friend.code_invalid")
		room_code_hint_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)


func _on_join_code_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	var res := OnlineClient.join_by_room_code(room_code_input.text, room_code_password_input.text)
	if not bool(res.get("valid", false)):
		Haptics.pulse_guard_warning()
		AudioManager.play_guard_warn()
		_set_status(tr("online.friend.code_invalid"), ThemeManager.ACCENT_ERROR)
		return
	if not bool(res.get("ok", false)):
		_set_status(tr("online.status.disconnected"), ThemeManager.ACCENT_ERROR)
		return
	_set_status(tr("online.lobby.joining"), ThemeManager.ACCENT_INFO)


func _on_create_table_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	var table_name := create_table_name_input.text.strip_edges()
	if table_name.is_empty():
		var user := OnlineClient.get_username()
		table_name = tr("online.friend.default_table_name") % (user if not user.is_empty() else "LibreOkey")
	var sent := OnlineClient.create_table(
		table_name,
		_create_kind,
		_create_variant,
		_create_play_mode,
		_create_folding,
		create_ai_fill_toggle.button_pressed,
		"medium",
		create_table_password_input.text,
	)
	if sent:
		_set_status(tr("online.lobby.creating"), ThemeManager.ACCENT_INFO)
	else:
		_set_status(tr("online.status.disconnected"), ThemeManager.ACCENT_ERROR)


func _on_join_table_card_pressed(table_id: String, has_password: bool) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if has_password:
		_pending_password_table_id = table_id
		password_prompt_input.text = ""
		password_modal_overlay.visible = true
		password_prompt_input.grab_focus()
		return
	if OnlineClient.join_table(table_id):
		_set_status(tr("online.lobby.joining"), ThemeManager.ACCENT_INFO)
	else:
		_set_status(tr("online.status.disconnected"), ThemeManager.ACCENT_ERROR)


func _on_password_submit_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	var tid := _pending_password_table_id
	var pwd := password_prompt_input.text
	password_modal_overlay.visible = false
	_pending_password_table_id = ""
	if not tid.is_empty():
		OnlineClient.join_table(tid, pwd)
		_set_status(tr("online.lobby.joining"), ThemeManager.ACCENT_INFO)


func _on_copy_room_code_pressed() -> void:
	var tbl := OnlineClient.get_current_table()
	var code := str(tbl.get("room_code", ""))
	if code.is_empty():
		return
	Haptics.pulse_discard_confirm()
	AudioManager.play_select()
	DisplayServer.clipboard_set(code)
	_set_status(tr("online.waiting.code_copied") % code, ThemeManager.ACCENT_OK)


func _on_start_match_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if OnlineClient.start_table_match():
		_set_status(tr("online.waiting.starting"), ThemeManager.ACCENT_INFO)


func _on_leave_table_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	OnlineClient.leave_table()


func _on_open_achievements_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_achievements_catalog = OnlineClient.list_achievements_catalog()
	_render_achievements_modal()
	achievements_modal_overlay.visible = true


func _set_ach_filter(filter_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_ach_filter = filter_id
	_sync_ach_filter_buttons()
	_render_achievements_modal()


func _sync_ach_filter_buttons() -> void:
	ach_filter_all_button.set_pressed_no_signal(_ach_filter == ACH_FILTER_ALL)
	ach_filter_online_button.set_pressed_no_signal(_ach_filter == ACH_FILTER_ONLINE)
	ach_filter_unlocked_button.set_pressed_no_signal(_ach_filter == ACH_FILTER_UNLOCKED)


func _on_logout_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	OnlineClient.logout()


func _on_back_home_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _on_authenticated(_payload: Dictionary) -> void:
	_refresh_profile_header()
	_request_table_list()
	_refresh_ranked_data()


func _on_logged_out() -> void:
	if get_tree() != null:
		get_tree().change_scene_to_file(ONLINE_AUTH_SCENE_PATH)


func _on_table_list_received(tables: Array) -> void:
	_tables_cache = tables.duplicate(true)
	_render_tables_list()
	_set_status(tr("online.lobby.tables_count") % _tables_cache.size(), ThemeManager.UI_TEXT_MUTED)


func _on_table_joined(_payload: Dictionary) -> void:
	Haptics.pulse_celebration()
	AudioManager.play_meld_open()
	_active_tab = TAB_WAITING
	_sync_tabs()
	_render_waiting_room()
	_set_status(tr("online.waiting.joined"), ThemeManager.ACCENT_OK)


func _on_table_updated(_table: Dictionary) -> void:
	_sync_tabs()
	_render_waiting_room()


func _on_table_left(_table_id: String) -> void:
	_active_tab = TAB_BROWSER
	_sync_tabs()
	_request_table_list()
	_set_status(tr("online.waiting.left"), ThemeManager.UI_TEXT_MUTED)


func _on_match_state_synced(_payload: Dictionary) -> void:
	var tbl := OnlineClient.get_current_table()
	var rules: Variant = tbl.get("rules", {})
	var variant_id := "classic"
	var play_mode := "solo"
	if rules is Dictionary:
		variant_id = str(rules.get("variant_id", "classic"))
		play_mode = str(rules.get("play_mode", "solo"))
	if get_tree() != null:
		get_tree().set_meta(
			LAUNCH_META_KEY,
			{
				"session_mode": "online",
				"variant_id": variant_id,
				"play_mode": play_mode,
				"seat_portraits": PortraitCatalog.assign_table_portraits(),
			},
		)
		get_tree().change_scene_to_file(GAME_TABLE_SCENE_PATH)


func _on_protocol_error(err: Dictionary) -> void:
	Haptics.pulse_guard_warning()
	AudioManager.play_guard_warn()
	var msg := OnlineClient.format_protocol_error(err)
	_set_status(msg, ThemeManager.ACCENT_ERROR)
	if _active_tab == TAB_RANKED:
		_show_ranked_error(msg)


func _on_ranked_eligibility_received(eligibility: Dictionary) -> void:
	_ranked_eligibility_cache = eligibility.duplicate(true)
	_render_ranked_section()
	if _active_tab == TAB_RANKED:
		_set_status(tr("ranked.status.updated"), ThemeManager.UI_TEXT_MUTED)


func _on_ranked_ratings_received(ratings: Dictionary) -> void:
	_ranked_ratings_cache = ratings.duplicate(true)
	_render_ratings_grid()


func _on_ranked_leaderboard_received(leaderboard: Dictionary) -> void:
	_leaderboard_cache = leaderboard.duplicate(true)
	_render_leaderboard()
	var total := int(leaderboard.get("total_eligible", 0))
	_set_status(tr("ranked.leaderboard.loaded") % total, ThemeManager.UI_TEXT_MUTED)


func _on_ranked_queue_state_changed(state: Dictionary) -> void:
	_ranked_queue_state = state.duplicate(true)
	var status := str(state.get("status", "idle"))
	if status == "queued" or status == "matched":
		_clear_ranked_error()
	_render_ranked_section()


func _on_ranked_match_attached(match_info: Dictionary) -> void:
	Haptics.pulse_celebration()
	AudioManager.play_meld_open()
	var ladder_id := str(match_info.get("ladder", _selected_ranked_ladder))
	var ladder_label := tr("ranked.ladder." + ladder_id)
	_set_status(tr("ranked.queue.match_found") % ladder_label, ThemeManager.ACCENT_OK)


func _on_ranked_api_error(error_info: Dictionary) -> void:
	Haptics.pulse_guard_warning()
	AudioManager.play_guard_warn()
	var msg := str(error_info.get("localized_message", tr("ranked.error.generic")))
	_show_ranked_error(msg)
	_set_status(msg, ThemeManager.ACCENT_ERROR)


func _on_reconnecting_changed(is_reconnecting: bool, attempt: int, next_retry_sec: float, _reason: String) -> void:
	reconnect_banner_panel.visible = is_reconnecting
	if is_reconnecting:
		reconnect_banner_label.text = tr("online.reconnect.banner") % [attempt, int(ceilf(next_retry_sec))]


func _on_latency_updated(_rtt_ms: int) -> void:
	_refresh_profile_header()


func _on_achievements_unlocked(_payload: Dictionary) -> void:
	_refresh_profile_header()
	if achievements_modal_overlay.visible:
		_render_achievements_modal()


func _refresh_all() -> void:
	_refresh_translations()
	_refresh_profile_header()
	_render_tables_list()
	_render_ranked_section()
	_render_leaderboard()
	_render_waiting_room()
	if achievements_modal_overlay.visible:
		_render_achievements_modal()


func _refresh_profile_header() -> void:
	profile_portrait.texture = PortraitCatalog.get_portrait_texture(PortraitCatalog.get_player_portrait())
	var uname := OnlineClient.get_username()
	profile_username_label.text = uname if not uname.is_empty() else tr("online.lobby.guest_placeholder")

	var server_tag := tr("online.server.official_tag") if OnlineClient.is_using_official_server() else tr("online.server.community_tag")
	var rtt := OnlineClient.get_last_rtt_ms()
	var rtt_part := (" • %d ms" % rtt) if rtt >= 0 else ""
	server_badge_label.text = "%s (%s)%s" % [server_tag, OnlineClient.get_active_server_url(), rtt_part]

	var badge := OnlineClient.get_rarest_badge()
	var badge_text := OnlineClient.format_rarest_badge_label(badge)
	if badge_text.is_empty():
		rarest_badge_label.text = tr("online.badge.none")
	else:
		rarest_badge_label.text = "%s: %s" % [tr("online.badge.rarest_label"), badge_text]


func _render_ranked_section() -> void:
	_render_training_tier()
	_render_ratings_grid()
	_render_queue_status()
	_sync_ranked_controls()


func _render_training_tier() -> void:
	if _ranked_eligibility_cache.is_empty():
		training_progress_bar.max_value = 10.0
		training_progress_bar.value = 0.0
		training_progress_label.text = tr("ranked.training.loading")
		training_progress_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
		same_network_notice_label.visible = false
		return

	var done := int(_ranked_eligibility_cache.get("clean_training_matches", 0))
	var req := maxi(1, int(_ranked_eligibility_cache.get("training_matches_required", 10)))
	var rem := maxi(0, int(_ranked_eligibility_cache.get("remaining_matches", maxi(0, req - done))))
	var eligible := bool(_ranked_eligibility_cache.get("is_ranked_eligible", rem == 0))
	var enforce_net := bool(_ranked_eligibility_cache.get("enforce_same_network_ranked_block", false))

	training_progress_bar.max_value = float(req)
	training_progress_bar.value = float(mini(done, req))

	if eligible:
		training_progress_label.text = tr("ranked.training.eligible") % [done, req]
		training_progress_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
	else:
		training_progress_label.text = tr("ranked.training.progress") % [done, req, rem]
		training_progress_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)

	same_network_notice_label.visible = enforce_net
	if enforce_net:
		same_network_notice_label.text = tr("ranked.policy.same_network_notice")


func _render_ratings_grid() -> void:
	for child in ratings_grid.get_children():
		child.queue_free()

	var by_ladder: Dictionary = {}
	var ratings_list: Variant = _ranked_ratings_cache.get("ratings", [])
	if ratings_list is Array:
		for entry: Variant in ratings_list:
			if entry is Dictionary:
				var lid := str(entry.get("ladder", ""))
				if not lid.is_empty():
					by_ladder[lid] = entry

	for ladder_id: String in [
		LADDER_CLASSIC_SOLO,
		LADDER_CLASSIC_PARTNER,
		LADDER_101_SOLO,
		LADDER_101_PARTNER,
	]:
		var entry: Dictionary = by_ladder.get(ladder_id, {})
		var mmr := int(round(float(entry.get("display_mmr", 1500))))
		var matches := int(entry.get("matches_played", 0))

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var is_sel := ladder_id == _selected_ranked_ladder
		var border := ThemeManager.ACCENT_OK if is_sel else ThemeManager.UI_SURFACE_ELEVATED
		card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if is_sel else 1, ThemeManager.UI_SURFACE))

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 2)
		card.add_child(vbox)

		var name_lbl := Label.new()
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.text = tr("ranked.ladder." + ladder_id)
		vbox.add_child(name_lbl)

		var stat_lbl := Label.new()
		stat_lbl.add_theme_font_size_override("font_size", 15)
		stat_lbl.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO if matches > 0 else ThemeManager.UI_TEXT_MUTED)
		stat_lbl.text = tr("ranked.rating.card_stat") % [mmr, matches]
		vbox.add_child(stat_lbl)

		ratings_grid.add_child(card)


func _render_queue_status() -> void:
	var status := str(_ranked_queue_state.get("status", "idle"))
	match status:
		"queued":
			var ladder_id := str(_ranked_queue_state.get("ladder", _selected_ranked_ladder))
			var pos := int(_ranked_queue_state.get("position", 1))
			var qsize := int(_ranked_queue_state.get("queue_size", 1))
			var wait_s := int(_ranked_queue_state.get("wait_secs", 0))
			var is_duo := bool(_ranked_queue_state.get("is_duo", false))
			var mode_tag := tr("ranked.queue.mode_duo") if is_duo else tr("ranked.queue.mode_solo")
			queue_status_label.text = tr("ranked.queue.status_queued") % [
				tr("ranked.ladder." + ladder_id),
				mode_tag,
				pos,
				qsize,
				wait_s,
			]
			queue_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO)
		"matched":
			var ladder_id := str(_ranked_queue_state.get("ladder", _selected_ranked_ladder))
			queue_status_label.text = tr("ranked.queue.match_found") % tr("ranked.ladder." + ladder_id)
			queue_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
		_:
			if not _ranked_eligibility_cache.is_empty() and not bool(_ranked_eligibility_cache.get("is_ranked_eligible", true)):
				var req := int(_ranked_eligibility_cache.get("training_matches_required", 10))
				var rem := int(_ranked_eligibility_cache.get("remaining_matches", req))
				var done := int(_ranked_eligibility_cache.get("clean_training_matches", 0))
				queue_status_label.text = tr("ranked.training.gated_notice") % [done, req, rem]
				queue_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
			else:
				queue_status_label.text = tr("ranked.queue.status_idle")
				queue_status_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)


func _render_leaderboard() -> void:
	for child in lb_entries_vbox.get_children():
		child.queue_free()

	var default_min := int(WINDOW_MIN_MATCHES.get(_selected_lb_window, 3))
	var min_matches := int(_leaderboard_cache.get("min_matches_required", default_min))
	var total_eligible := int(_leaderboard_cache.get("total_eligible", 0))
	var window_label := tr("ranked.window." + _selected_lb_window)
	var ladder_label := tr("ranked.ladder." + _selected_lb_ladder)
	lb_meta_label.text = tr("ranked.leaderboard.meta") % [ladder_label, window_label, min_matches, total_eligible]

	var entries_var: Variant = _leaderboard_cache.get("entries", [])
	var entries: Array = entries_var if entries_var is Array else []
	lb_empty_label.visible = entries.is_empty()

	var my_account_id := OnlineClient.get_account_id()
	for raw_entry: Variant in entries:
		if raw_entry is Dictionary:
			lb_entries_vbox.add_child(_build_leaderboard_card(raw_entry, my_account_id))


func _build_leaderboard_card(entry: Dictionary, my_account_id: String) -> PanelContainer:
	var rank_num := int(entry.get("rank", 0))
	var acc_id := str(entry.get("account_id", ""))
	var uname := str(entry.get("username", tr("online.lobby.guest_placeholder")))
	var matches := int(entry.get("matches_played", 0))
	var wins := int(entry.get("wins", 0))
	var net_pts := int(entry.get("net_game_points", 0))
	var mmr := int(round(float(entry.get("display_mmr", 1500))))
	var is_me := (not my_account_id.is_empty()) and acc_id == my_account_id

	var border := ThemeManager.ACCENT_OK if is_me else ThemeManager.UI_SURFACE_ELEVATED
	if rank_num == 1:
		border = Color(0.95, 0.78, 0.30, 1.0)
	elif rank_num == 2:
		border = Color(0.76, 0.80, 0.86, 1.0)
	elif rank_num == 3:
		border = Color(0.82, 0.56, 0.34, 1.0)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if (is_me or rank_num <= 3) else 1, ThemeManager.UI_SURFACE))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var rank_lbl := Label.new()
	rank_lbl.custom_minimum_size = Vector2(54, 0)
	rank_lbl.add_theme_font_size_override("font_size", 18)
	rank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rank_lbl.text = "#%d" % rank_num
	if rank_num <= 3:
		rank_lbl.add_theme_color_override("font_color", border)
	row.add_child(rank_lbl)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 2)
	row.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.text = ("%s (%s)" % [uname, tr("online.waiting.you_badge")]) if is_me else uname
	info_vbox.add_child(name_lbl)

	var badge_var: Variant = entry.get("rarest_badge", null)
	if badge_var is Dictionary and not badge_var.is_empty():
		var badge_str := OnlineClient.format_rarest_badge_label(badge_var)
		if not badge_str.is_empty():
			var badge_lbl := Label.new()
			badge_lbl.add_theme_font_size_override("font_size", 12)
			badge_lbl.add_theme_color_override("font_color", Color(0.92, 0.74, 0.34, 1.0))
			badge_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			badge_lbl.text = badge_str
			info_vbox.add_child(badge_lbl)

	var stats_vbox := VBoxContainer.new()
	stats_vbox.add_theme_constant_override("separation", 2)
	row.add_child(stats_vbox)

	var mmr_lbl := Label.new()
	mmr_lbl.add_theme_font_size_override("font_size", 16)
	mmr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mmr_lbl.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO)
	mmr_lbl.text = "%d MMR" % mmr
	stats_vbox.add_child(mmr_lbl)

	var sign_prefix := "+" if net_pts > 0 else ""
	var sub_lbl := Label.new()
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sub_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
	sub_lbl.text = tr("ranked.leaderboard.row_stats") % [wins, matches, sign_prefix, net_pts]
	stats_vbox.add_child(sub_lbl)

	return card


func _show_ranked_error(message: String) -> void:
	ranked_error_label.text = message
	ranked_error_label.visible = not message.is_empty()


func _clear_ranked_error() -> void:
	ranked_error_label.text = ""
	ranked_error_label.visible = false


func _render_tables_list() -> void:
	for child in tables_list_vbox.get_children():
		child.queue_free()

	var query := filter_search_input.text.strip_edges().to_lower()
	var shown := 0

	for entry: Variant in _tables_cache:
		if not (entry is Dictionary):
			continue
		var name_str := str(entry.get("name", ""))
		var room_code := str(entry.get("room_code", ""))
		if not query.is_empty():
			if not name_str.to_lower().contains(query) and not room_code.to_lower().contains(query):
				continue

		shown += 1
		tables_list_vbox.add_child(_build_table_card(entry))

	tables_empty_label.visible = shown == 0


func _build_table_card(entry: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(ThemeManager.UI_SURFACE_ELEVATED, 1, ThemeManager.UI_SURFACE))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)

	var table_id := str(entry.get("table_id", ""))
	var table_name := str(entry.get("name", table_id))
	var kind := str(entry.get("kind", "public_casual"))
	var has_password := bool(entry.get("has_password", false))
	var lock_tag := " 🔒" if has_password else ""
	var code_str := str(entry.get("room_code", ""))
	var code_tag := (" • %s" % code_str) if not code_str.is_empty() else ""

	var title_lbl := Label.new()
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.text = "%s%s%s" % [table_name, lock_tag, code_tag]
	info.add_child(title_lbl)

	var rules: Variant = entry.get("rules", {})
	var variant_id := str(entry.get("variant_id", rules.get("variant_id", "classic") if rules is Dictionary else "classic"))
	var play_mode := str(entry.get("play_mode", rules.get("play_mode", "solo") if rules is Dictionary else "solo"))
	var human_count := int(entry.get("human_count", 0))
	var ai_count := int(entry.get("ai_count", 0))
	var in_progress := bool(entry.get("in_progress", false))
	var status_str := "in_progress" if in_progress else "waiting"

	var meta_lbl := Label.new()
	meta_lbl.add_theme_font_size_override("font_size", 12)
	meta_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
	meta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta_lbl.text = "%s • %s • %s • %d/4 (%d AI) • %s" % [
		tr("online.table.kind." + kind),
		tr("variant." + variant_id + ".name"),
		tr("mode." + play_mode),
		human_count,
		ai_count,
		tr("online.table.status." + status_str),
	]
	info.add_child(meta_lbl)

	var join_btn := Button.new()
	ThemeManager.apply_min_touch_size(join_btn, 108.0, 48.0)
	join_btn.text = tr("online.lobby.join_button")
	join_btn.disabled = status_str != "waiting" or human_count >= 4
	join_btn.pressed.connect(_on_join_table_card_pressed.bind(table_id, has_password))
	row.add_child(join_btn)

	return card


func _render_waiting_room() -> void:
	var tbl := OnlineClient.get_current_table()
	if tbl.is_empty():
		return

	waiting_table_name_label.text = str(tbl.get("name", ""))
	var rules: Variant = tbl.get("rules", {})
	var variant_id := str(rules.get("variant_id", "classic")) if rules is Dictionary else "classic"
	var play_mode := str(rules.get("play_mode", "solo")) if rules is Dictionary else "solo"
	var ai_fill := bool(rules.get("fill_empty_with_ai", true)) if rules is Dictionary else true
	var ai_tag := tr("online.waiting.ai_fill_on") if ai_fill else tr("online.waiting.ai_fill_off")
	waiting_rules_label.text = "%s • %s • %s" % [
		tr("variant." + variant_id + ".name"),
		tr("mode." + play_mode),
		ai_tag,
	]

	var room_code := str(tbl.get("room_code", ""))
	waiting_room_code_label.visible = not room_code.is_empty()
	copy_room_code_button.visible = not room_code.is_empty()
	waiting_room_code_label.text = room_code

	var is_host := OnlineClient.is_table_host()
	start_match_button.visible = is_host
	start_match_button.disabled = not is_host

	for child in waiting_seats_grid.get_children():
		child.queue_free()

	var assigned_portraits := PortraitCatalog.assign_table_portraits()
	var host_id := str(tbl.get("host_account_id", ""))
	var seats: Variant = tbl.get("seats", [])
	if seats is Array:
		for entry: Variant in seats:
			if entry is Dictionary:
				waiting_seats_grid.add_child(_build_waiting_seat_card(entry, host_id, assigned_portraits))


func _build_waiting_seat_card(entry: Dictionary, host_id: String, portraits: Dictionary) -> PanelContainer:
	var seat_key := str(entry.get("seat", "south"))
	var occ: Variant = entry.get("occupant", {})
	var occ_type := str(occ.get("type", "empty")) if occ is Dictionary else "empty"
	var is_me := seat_key == OnlineClient.get_your_seat()

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var border := ThemeManager.ACCENT_OK if is_me else ThemeManager.UI_SURFACE_ELEVATED
	card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if is_me else 1, ThemeManager.UI_SURFACE))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(44, 44)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var pid := str(portraits.get(seat_key, PortraitCatalog.DEFAULT_PORTRAIT_ID))
	portrait.texture = PortraitCatalog.get_portrait_texture(pid)
	row.add_child(portrait)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	row.add_child(vbox)

	var seat_title := Label.new()
	seat_title.add_theme_font_size_override("font_size", 14)

	var sub_lbl := Label.new()
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	match occ_type:
		"human":
			var uname := str(occ.get("username", tr("seat." + seat_key)))
			var acc_id := str(occ.get("account_id", ""))
			var host_tag := (" • " + tr("online.waiting.host_badge")) if acc_id == host_id else ""
			var me_tag := (" (" + tr("online.waiting.you_badge") + ")") if is_me else ""
			seat_title.text = "%s: %s%s%s" % [tr("seat." + seat_key), uname, me_tag, host_tag]

			var badge_var: Variant = occ.get("rarest_badge", null)
			var badge_str := OnlineClient.format_rarest_badge_label(badge_var) if badge_var is Dictionary else ""
			if not badge_str.is_empty():
				sub_lbl.text = badge_str
				sub_lbl.add_theme_color_override("font_color", Color(0.92, 0.74, 0.34, 1.0))
			else:
				var conn_str := tr("online.status.connected") if bool(occ.get("connected", true)) else tr("online.status.reconnecting")
				sub_lbl.text = conn_str
				sub_lbl.add_theme_color_override("font_color", ThemeManager.ACCENT_OK if bool(occ.get("connected", true)) else ThemeManager.ACCENT_WARN)
		"ai_bot":
			var diff := str(occ.get("difficulty", "medium"))
			seat_title.text = "%s: AI (%s)" % [tr("seat." + seat_key), tr("ai.difficulty." + diff)]
			sub_lbl.text = tr("hotseat.seat.ai")
			sub_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
		_:
			seat_title.text = "%s: %s" % [tr("seat." + seat_key), tr("online.waiting.empty_seat")]
			sub_lbl.text = tr("online.waiting.open_slot")
			sub_lbl.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)

	vbox.add_child(seat_title)
	vbox.add_child(sub_lbl)
	return card


func _render_achievements_modal() -> void:
	for child in achievements_list_vbox.get_children():
		child.queue_free()

	var unlocked_map := OnlineClient.get_unlocked_achievements()
	var rarest := OnlineClient.get_rarest_badge()
	var rarest_id := str(rarest.get("achievement_id", ""))
	var rarest_str := OnlineClient.format_rarest_badge_label(rarest)
	achievements_rarest_label.text = (
		"%s: %s" % [tr("online.badge.rarest_label"), rarest_str]
		if not rarest_str.is_empty()
		else tr("online.badge.none")
	)

	var total := _achievements_catalog.size()
	achievements_title_label.text = tr("online.achievements.title") % [unlocked_map.size(), total]

	for entry: Variant in _achievements_catalog:
		if not (entry is Dictionary):
			continue
		var ach_id := str(entry.get("id", ""))
		var is_unlocked := unlocked_map.has(ach_id)
		var is_online := bool(entry.get("online_eligible", false))

		if _ach_filter == ACH_FILTER_ONLINE and not is_online:
			continue
		if _ach_filter == ACH_FILTER_UNLOCKED and not is_unlocked:
			continue

		var card := PanelContainer.new()
		var is_rarest := (not rarest_id.is_empty()) and ach_id == rarest_id
		var border := ThemeManager.ACCENT_WARN if is_rarest else (ThemeManager.ACCENT_OK if is_unlocked else ThemeManager.UI_SURFACE_ELEVATED)
		var bg := Color(0.16, 0.25, 0.21, 1.0) if is_unlocked else ThemeManager.UI_BG_DEEP
		card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(border, 2 if (is_unlocked or is_rarest) else 1, bg))

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 3)
		card.add_child(vbox)

		var title_key := str(entry.get("title_key", "achievement.%s.title" % ach_id))
		var desc_key := str(entry.get("description_key", "achievement.%s.description" % ach_id))
		var tier := str(entry.get("tier", "bronze"))
		var scope := str(entry.get("scope", "both"))

		var head := Label.new()
		head.add_theme_font_size_override("font_size", 14)
		var status_prefix := "★ " if is_rarest else ("✓ " if is_unlocked else "○ ")
		head.text = "%s%s  [%s • %s]" % [
			status_prefix,
			tr(title_key),
			tr("achievement.tier." + tier),
			tr("achievement.scope." + scope),
		]
		if is_rarest:
			head.add_theme_color_override("font_color", Color(0.95, 0.78, 0.34, 1.0))
		elif is_unlocked:
			head.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
		vbox.add_child(head)

		var desc := Label.new()
		desc.add_theme_font_size_override("font_size", 12)
		desc.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.text = tr(desc_key)
		vbox.add_child(desc)

		achievements_list_vbox.add_child(card)


func _set_status(text: String, color: Color) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", color)


func _refresh_translations() -> void:
	back_home_button.text = tr("win.main_menu")
	achievements_button.text = tr("online.achievements.button")
	logout_button.text = tr("online.lobby.logout")

	tab_browser_button.text = tr("online.lobby.tab_browser")
	tab_ranked_button.text = tr("online.lobby.tab_ranked")
	tab_leaderboard_button.text = tr("online.lobby.tab_leaderboard")
	tab_friend_button.text = tr("online.lobby.tab_friend")
	tab_waiting_button.text = tr("online.lobby.tab_waiting")

	filter_all_variant_button.text = tr("online.filter.all")
	filter_classic_button.text = tr("lobby.variant_classic")
	filter_101_button.text = tr("variant.okey101.name")
	filter_hide_full_toggle.text = tr("online.filter.hide_full")
	filter_search_input.placeholder_text = tr("online.filter.search_placeholder")
	refresh_tables_button.text = tr("online.lobby.refresh")
	tables_empty_label.text = tr("online.lobby.empty")

	training_title_label.text = tr("ranked.training.title")
	refresh_ranked_button.text = tr("online.lobby.refresh")
	ratings_title_label.text = tr("ranked.ratings.title")
	ranked_queue_title_label.text = tr("ranked.queue.title")
	ladder_classic_solo_button.text = tr("ranked.ladder.classic_solo")
	ladder_classic_partner_button.text = tr("ranked.ladder.classic_partnership")
	ladder_101_solo_button.text = tr("ranked.ladder.okey101_solo")
	ladder_101_partner_button.text = tr("ranked.ladder.okey101_partnership")
	queue_mode_solo_button.text = tr("ranked.queue.mode_solo")
	queue_mode_duo_button.text = tr("ranked.queue.mode_duo")
	duo_partner_input.placeholder_text = tr("ranked.duo.partner_placeholder")
	join_queue_button.text = tr("ranked.queue.join_button")
	leave_queue_button.text = tr("ranked.queue.leave_button")

	lb_classic_solo_button.text = tr("ranked.ladder.classic_solo")
	lb_classic_partner_button.text = tr("ranked.ladder.classic_partnership")
	lb_101_solo_button.text = tr("ranked.ladder.okey101_solo")
	lb_101_partner_button.text = tr("ranked.ladder.okey101_partnership")
	lb_window_7d_button.text = tr("ranked.window.7d")
	lb_window_30d_button.text = tr("ranked.window.30d")
	lb_window_365d_button.text = tr("ranked.window.365d")
	lb_refresh_button.text = tr("online.lobby.refresh")
	lb_empty_label.text = tr("ranked.leaderboard.empty")

	join_code_title_label.text = tr("online.friend.join_title")
	room_code_input.placeholder_text = tr("online.friend.code_placeholder")
	room_code_password_input.placeholder_text = tr("online.friend.password_placeholder")
	join_code_button.text = tr("online.lobby.join_button")
	room_code_hint_label.text = tr("online.friend.code_hint")

	create_title_label.text = tr("online.friend.create_title")
	create_table_name_input.placeholder_text = tr("online.friend.table_name_placeholder")
	create_table_password_input.placeholder_text = tr("online.friend.password_placeholder")
	create_kind_friend_button.text = tr("online.table.kind.friend_table")
	create_kind_casual_button.text = tr("online.table.kind.public_casual")
	create_kind_ranked_button.text = tr("online.table.kind.ranked")
	create_classic_button.text = tr("lobby.variant_classic")
	create_101_non_fold_button.text = tr("lobby.variant_101_non_folding")
	create_101_fold_button.text = tr("lobby.variant_101_folding")
	create_solo_button.text = tr("mode.solo")
	create_partnership_button.text = tr("mode.partnership")
	create_ai_fill_toggle.text = tr("online.friend.ai_fill")
	create_table_button.text = tr("online.friend.create_button")

	copy_room_code_button.text = tr("online.waiting.copy_code")
	start_match_button.text = tr("online.waiting.start_match")
	leave_table_button.text = tr("online.waiting.leave_table")

	password_title_label.text = tr("online.password.title")
	password_prompt_input.placeholder_text = tr("online.friend.password_placeholder")
	password_cancel_button.text = tr("guard.warn.cancel")
	password_submit_button.text = tr("online.lobby.join_button")

	achievements_close_button.text = tr("settings.close")
	ach_filter_all_button.text = tr("online.filter.all")
	ach_filter_online_button.text = tr("online.achievements.filter_online")
	ach_filter_unlocked_button.text = tr("online.achievements.filter_unlocked")
