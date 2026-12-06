extends Control
## Safe-area-padded mobile Online Auth & Official/Self-Hosted Server Selector screen.
##
## Features:
## - Official vs Custom Self-Hosted WebSocket server picker persisted via `OnlineClient`
## - Email-less Sign In, Create Account (SHA-256 PoW), Resume Session, and Recover Account tabs
## - One-tap >=48dp username suggestion chips when the server returns `UsernameTaken`
## - One-time recovery code copy sheet after registration with haptic confirmation

const MAIN_SCENE_PATH := "res://scenes/main.tscn"
const ONLINE_LOBBY_SCENE_PATH := "res://scenes/online_lobby.tscn"

const TAB_LOGIN := "login"
const TAB_REGISTER := "register"
const TAB_RECOVER := "recover"

@onready var safe_area_container: MarginContainer = %SafeAreaContainer
@onready var back_home_button: Button = %BackHomeButton
@onready var title_label: Label = %TitleLabel
@onready var subtitle_label: Label = %SubtitleLabel
@onready var connection_badge_label: Label = %ConnectionBadgeLabel

@onready var server_card_panel: PanelContainer = %ServerCardPanel
@onready var server_title_label: Label = %ServerTitleLabel
@onready var official_server_button: Button = %OfficialServerButton
@onready var custom_server_button: Button = %CustomServerButton
@onready var custom_url_row: HBoxContainer = %CustomUrlRow
@onready var custom_url_input: LineEdit = %CustomUrlInput
@onready var connect_server_button: Button = %ConnectServerButton
@onready var server_info_label: Label = %ServerInfoLabel

@onready var auth_card_panel: PanelContainer = %AuthCardPanel
@onready var tab_login_button: Button = %TabLoginButton
@onready var tab_register_button: Button = %TabRegisterButton
@onready var tab_recover_button: Button = %TabRecoverButton
@onready var auth_hint_label: Label = %AuthHintLabel
@onready var username_input: LineEdit = %UsernameInput
@onready var password_input: LineEdit = %PasswordInput
@onready var recovery_code_input: LineEdit = %RecoveryCodeInput
@onready var new_password_input: LineEdit = %NewPasswordInput
@onready var suggestions_panel: PanelContainer = %SuggestionsPanel
@onready var suggestions_title_label: Label = %SuggestionsTitleLabel
@onready var suggestions_flow: HFlowContainer = %SuggestionsFlow
@onready var auth_status_label: Label = %AuthStatusLabel
@onready var submit_auth_button: Button = %SubmitAuthButton
@onready var resume_session_button: Button = %ResumeSessionButton

@onready var recovery_modal_overlay: ColorRect = %RecoveryModalOverlay
@onready var recovery_sheet: PanelContainer = %RecoverySheet
@onready var recovery_title_label: Label = %RecoveryTitleLabel
@onready var recovery_warning_label: Label = %RecoveryWarningLabel
@onready var recovery_code_box: PanelContainer = %RecoveryCodeBox
@onready var recovery_code_value_label: Label = %RecoveryCodeValueLabel
@onready var recovery_copied_label: Label = %RecoveryCopiedLabel
@onready var copy_recovery_button: Button = %CopyRecoveryButton
@onready var confirm_saved_button: Button = %ConfirmSavedButton

var _active_tab: String = TAB_LOGIN
var _pending_recovery_code: String = ""
var _pending_auth_after_connect: bool = false


func _ready() -> void:
	_apply_styles()
	_apply_touch_target_minimums()
	_apply_safe_area()
	_connect_signals()

	custom_url_input.text = OnlineClient.get_custom_server_url()
	username_input.text = OnlineClient.get_username()
	_sync_server_selector()
	_sync_auth_tab()
	_refresh_translations()
	_refresh_connection_status()

	if not OnlineClient.is_connected_to_server():
		OnlineClient.connect_to_server(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _apply_styles() -> void:
	server_card_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_INFO))
	auth_card_panel.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_OK))
	suggestions_panel.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(ThemeManager.ACCENT_WARN, 2, ThemeManager.UI_BG_DEEP))
	recovery_sheet.add_theme_stylebox_override("panel", ThemeManager.make_sheet_stylebox(ThemeManager.ACCENT_OK))
	recovery_code_box.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox(ThemeManager.ACCENT_WARN, 2, ThemeManager.UI_BG_DEEP))


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_target_minimums() -> void:
	var controls: Array[Control] = [
		back_home_button,
		official_server_button,
		custom_server_button,
		custom_url_input,
		connect_server_button,
		tab_login_button,
		tab_register_button,
		tab_recover_button,
		username_input,
		password_input,
		recovery_code_input,
		new_password_input,
		submit_auth_button,
		resume_session_button,
		copy_recovery_button,
		confirm_saved_button,
	]
	for ctrl: Control in controls:
		ThemeManager.apply_min_touch_size(ctrl)


func _connect_signals() -> void:
	back_home_button.pressed.connect(_on_back_home_pressed)
	official_server_button.pressed.connect(func() -> void: _select_server_mode("official"))
	custom_server_button.pressed.connect(func() -> void: _select_server_mode("custom"))
	connect_server_button.pressed.connect(_on_connect_server_pressed)

	tab_login_button.pressed.connect(func() -> void: _select_auth_tab(TAB_LOGIN))
	tab_register_button.pressed.connect(func() -> void: _select_auth_tab(TAB_REGISTER))
	tab_recover_button.pressed.connect(func() -> void: _select_auth_tab(TAB_RECOVER))
	submit_auth_button.pressed.connect(_on_submit_auth_pressed)
	resume_session_button.pressed.connect(_on_resume_session_pressed)

	copy_recovery_button.pressed.connect(_on_copy_recovery_pressed)
	confirm_saved_button.pressed.connect(_on_confirm_saved_pressed)

	OnlineClient.connection_state_changed.connect(_on_connection_state_changed)
	OnlineClient.server_hello_received.connect(_on_server_hello_received)
	OnlineClient.registered_account.connect(_on_registered_account)
	OnlineClient.authenticated.connect(_on_authenticated)
	OnlineClient.protocol_error.connect(_on_protocol_error)
	I18nManager.locale_changed.connect(func(_loc: String) -> void: _refresh_translations())


func _exit_tree() -> void:
	if OnlineClient.connection_state_changed.is_connected(_on_connection_state_changed):
		OnlineClient.connection_state_changed.disconnect(_on_connection_state_changed)
	if OnlineClient.server_hello_received.is_connected(_on_server_hello_received):
		OnlineClient.server_hello_received.disconnect(_on_server_hello_received)
	if OnlineClient.registered_account.is_connected(_on_registered_account):
		OnlineClient.registered_account.disconnect(_on_registered_account)
	if OnlineClient.authenticated.is_connected(_on_authenticated):
		OnlineClient.authenticated.disconnect(_on_authenticated)
	if OnlineClient.protocol_error.is_connected(_on_protocol_error):
		OnlineClient.protocol_error.disconnect(_on_protocol_error)


func _select_server_mode(mode: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	OnlineClient.set_server_selection(mode, custom_url_input.text)
	_sync_server_selector()
	_refresh_connection_status()
	OnlineClient.connect_to_server(true)


func _sync_server_selector() -> void:
	var is_official := OnlineClient.is_using_official_server()
	official_server_button.set_pressed_no_signal(is_official)
	custom_server_button.set_pressed_no_signal(not is_official)
	custom_url_row.visible = not is_official
	resume_session_button.visible = OnlineClient.has_saved_session()


func _select_auth_tab(tab_id: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_active_tab = tab_id
	_clear_suggestions()
	_set_auth_status("", ThemeManager.UI_TEXT_MUTED)
	_sync_auth_tab()
	_refresh_translations()


func _sync_auth_tab() -> void:
	tab_login_button.set_pressed_no_signal(_active_tab == TAB_LOGIN)
	tab_register_button.set_pressed_no_signal(_active_tab == TAB_REGISTER)
	tab_recover_button.set_pressed_no_signal(_active_tab == TAB_RECOVER)

	var is_recover := _active_tab == TAB_RECOVER
	password_input.visible = not is_recover
	recovery_code_input.visible = is_recover
	new_password_input.visible = is_recover


func _on_connect_server_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	var mode := "official" if OnlineClient.is_using_official_server() else "custom"
	OnlineClient.set_server_selection(mode, custom_url_input.text)
	_sync_server_selector()
	OnlineClient.connect_to_server(true)
	_set_auth_status(tr("online.status.connecting"), ThemeManager.ACCENT_INFO)


func _on_submit_auth_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	_clear_suggestions()

	var username := username_input.text.strip_edges()
	if username.is_empty():
		_set_auth_status(tr("online.auth.err_empty_username"), ThemeManager.ACCENT_WARN)
		return

	if _active_tab == TAB_RECOVER:
		if recovery_code_input.text.strip_edges().is_empty() or new_password_input.text.is_empty():
			_set_auth_status(tr("online.auth.err_empty_recovery"), ThemeManager.ACCENT_WARN)
			return
	elif password_input.text.is_empty():
		_set_auth_status(tr("online.auth.err_empty_password"), ThemeManager.ACCENT_WARN)
		return

	if not OnlineClient.is_connected_to_server():
		_pending_auth_after_connect = true
		var mode := "official" if OnlineClient.is_using_official_server() else "custom"
		OnlineClient.set_server_selection(mode, custom_url_input.text)
		OnlineClient.connect_to_server(false)
		_set_auth_status(tr("online.status.connecting"), ThemeManager.ACCENT_INFO)
		return

	_dispatch_auth_request()


func _dispatch_auth_request() -> void:
	var username := username_input.text.strip_edges()
	match _active_tab:
		TAB_LOGIN:
			_set_auth_status(tr("online.auth.logging_in"), ThemeManager.ACCENT_INFO)
			OnlineClient.login_account(username, password_input.text)
		TAB_REGISTER:
			var diff := OnlineClient.get_pow_difficulty()
			_set_auth_status(tr("online.auth.solving_pow") % diff, ThemeManager.ACCENT_INFO)
			var res := OnlineClient.register_account(username, password_input.text)
			if not bool(res.get("ok", false)):
				_set_auth_status(str(res.get("error", tr("online.auth.register_failed"))), ThemeManager.ACCENT_ERROR)
		TAB_RECOVER:
			_set_auth_status(tr("online.auth.recovering"), ThemeManager.ACCENT_INFO)
			OnlineClient.recover_account(username, recovery_code_input.text.strip_edges(), new_password_input.text)


func _on_resume_session_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if not OnlineClient.is_connected_to_server():
		OnlineClient.connect_to_server(true)
	else:
		OnlineClient.resume_saved_session()
	_set_auth_status(tr("online.auth.resuming"), ThemeManager.ACCENT_INFO)


func _on_connection_state_changed(_state: String, _detail: String) -> void:
	_refresh_connection_status()


func _on_server_hello_received(_hello: Dictionary) -> void:
	_refresh_connection_status()
	_sync_server_selector()
	if _pending_auth_after_connect:
		_pending_auth_after_connect = false
		_dispatch_auth_request()


func _on_registered_account(payload: Dictionary) -> void:
	Haptics.pulse_celebration()
	AudioManager.play_meld_open()
	_pending_recovery_code = str(payload.get("recovery_code", ""))
	recovery_code_value_label.text = _pending_recovery_code
	recovery_copied_label.text = ""
	recovery_modal_overlay.visible = true
	_set_auth_status(tr("online.auth.registered_ok"), ThemeManager.ACCENT_OK)


func _on_authenticated(_payload: Dictionary) -> void:
	if recovery_modal_overlay.visible:
		return
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().change_scene_to_file(ONLINE_LOBBY_SCENE_PATH)


func _on_protocol_error(err: Dictionary) -> void:
	_pending_auth_after_connect = false
	Haptics.pulse_guard_warning()
	AudioManager.play_guard_warn()
	_set_auth_status(OnlineClient.format_protocol_error(err), ThemeManager.ACCENT_ERROR)

	var code := str(err.get("code", ""))
	var suggestions: Variant = err.get("suggestions", [])
	if code == "username_taken" and suggestions is Array and not suggestions.is_empty():
		_show_username_suggestions(suggestions)
	else:
		_clear_suggestions()


func _show_username_suggestions(suggestions: Array) -> void:
	for child in suggestions_flow.get_children():
		child.queue_free()

	for item: Variant in suggestions:
		var candidate := str(item).strip_edges()
		if candidate.is_empty():
			continue
		var chip := Button.new()
		chip.text = candidate
		ThemeManager.apply_min_touch_size(chip, 112.0, 48.0)
		chip.add_theme_stylebox_override(
			"normal",
			ThemeManager.make_tile_stylebox(ThemeManager.ACCENT_OK, 2, Color(0.15, 0.28, 0.23, 1.0)),
		)
		chip.pressed.connect(_on_suggestion_chip_pressed.bind(candidate))
		suggestions_flow.add_child(chip)

	suggestions_panel.visible = suggestions_flow.get_child_count() > 0


func _on_suggestion_chip_pressed(candidate: String) -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	username_input.text = candidate
	_clear_suggestions()
	_set_auth_status(tr("online.auth.suggestion_applied") % candidate, ThemeManager.ACCENT_OK)


func _clear_suggestions() -> void:
	suggestions_panel.visible = false
	for child in suggestions_flow.get_children():
		child.queue_free()


func _on_copy_recovery_pressed() -> void:
	Haptics.pulse_discard_confirm()
	AudioManager.play_select()
	if not _pending_recovery_code.is_empty():
		DisplayServer.clipboard_set(_pending_recovery_code)
	recovery_copied_label.text = tr("online.recovery.copied")


func _on_confirm_saved_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	recovery_modal_overlay.visible = false
	if get_tree() != null:
		get_tree().change_scene_to_file(ONLINE_LOBBY_SCENE_PATH)


func _on_back_home_pressed() -> void:
	Haptics.pulse_select()
	AudioManager.play_select()
	if get_tree() != null:
		get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _refresh_connection_status() -> void:
	var state := OnlineClient.get_connection_state()
	match state:
		OnlineClient.STATE_CONNECTED:
			connection_badge_label.text = tr("online.status.connected")
			connection_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)
		OnlineClient.STATE_CONNECTING, OnlineClient.STATE_HANDSHAKING:
			connection_badge_label.text = tr("online.status.connecting")
			connection_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_INFO)
		OnlineClient.STATE_RECONNECTING:
			connection_badge_label.text = tr("online.status.reconnecting")
			connection_badge_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
		_:
			connection_badge_label.text = tr("online.status.disconnected")
			connection_badge_label.add_theme_color_override("font_color", ThemeManager.UI_TEXT_MUTED)

	var hello := OnlineClient.get_server_hello()
	if not hello.is_empty():
		var srv_name := str(hello.get("server_name", OnlineClient.get_active_server_url()))
		var tag := tr("online.server.official_tag") if bool(hello.get("is_official", false)) else tr("online.server.community_tag")
		var pow_diff := int(hello.get("pow_difficulty", 0))
		server_info_label.text = "%s (%s) • %s • PoW: %d" % [
			srv_name,
			tag,
			OnlineClient.get_active_server_url(),
			pow_diff,
		]
	else:
		server_info_label.text = "%s: %s" % [tr("online.server.endpoint_label"), OnlineClient.get_active_server_url()]


func _set_auth_status(text: String, color: Color) -> void:
	auth_status_label.text = text
	auth_status_label.add_theme_color_override("font_color", color)


func _refresh_translations() -> void:
	back_home_button.text = tr("win.main_menu")
	title_label.text = tr("online.auth.title")
	subtitle_label.text = tr("online.auth.subtitle")

	server_title_label.text = tr("online.server.selector_title")
	official_server_button.text = tr("online.server.official")
	custom_server_button.text = tr("online.server.custom")
	custom_url_input.placeholder_text = tr("online.server.custom_placeholder")
	connect_server_button.text = tr("online.server.connect")

	tab_login_button.text = tr("online.auth.tab_login")
	tab_register_button.text = tr("online.auth.tab_register")
	tab_recover_button.text = tr("online.auth.tab_recover")
	username_input.placeholder_text = tr("online.auth.username_placeholder")
	password_input.placeholder_text = tr("online.auth.password_placeholder")
	recovery_code_input.placeholder_text = tr("online.auth.recovery_code_placeholder")
	new_password_input.placeholder_text = tr("online.auth.new_password_placeholder")
	suggestions_title_label.text = tr("online.auth.suggestions_title")
	resume_session_button.text = tr("online.auth.resume_session")

	match _active_tab:
		TAB_LOGIN:
			auth_hint_label.text = tr("online.auth.hint_login")
			submit_auth_button.text = tr("online.auth.tab_login")
		TAB_REGISTER:
			auth_hint_label.text = tr("online.auth.hint_register")
			submit_auth_button.text = tr("online.auth.tab_register")
		TAB_RECOVER:
			auth_hint_label.text = tr("online.auth.hint_recover")
			submit_auth_button.text = tr("online.auth.tab_recover")

	recovery_title_label.text = tr("online.recovery.title")
	recovery_warning_label.text = tr("online.recovery.warning")
	copy_recovery_button.text = tr("online.recovery.copy_button")
	confirm_saved_button.text = tr("online.recovery.confirm_button")

	_refresh_connection_status()
