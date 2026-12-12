extends Node
## Mobile-resilient online multiplayer manager (`OnlineClient` autoload) for LibreOkey Android.
##
## Features:
## - Godot 4 `WebSocketPeer` speaking `libreokey-protocol` v1 JSON envelopes via `LibreOkeyBridge`
## - Official + custom self-hosted server selector persisted in `user://online_settings.cfg`
## - Email-less account lifecycle: `Hello`/`ServerHello`, SHA-256 PoW `RegisterAccount`,
##   one-time recovery code, `UsernameTaken` suggestions, `LoginAccount`, `ResumeSession`, `RecoverAccount`
## - Mobile network-switch (Wi-Fi <-> 4G/5G) & Android app-background reconnection resilience:
##   listens to `NOTIFICATION_APPLICATION_PAUSED`, `NOTIFICATION_APPLICATION_RESUMED`,
##   `NOTIFICATION_APPLICATION_FOCUS_OUT`, `NOTIFICATION_APPLICATION_FOCUS_IN`,
##   tracks heartbeat ping/pong RTT + half-open stale socket detection, and automatically
##   reconnects with exponential backoff + jitter -> `ResumeSession` -> `ReconnectTable`!
## - 4-ladder Ranked Queue REST client (`eligibility`, `ratings`, `queue/join`, `queue/status`,
##   `queue/leave`, auto `ReconnectTable` on `matched`) & 7/30/365 Leaderboards
## - Strictly online-only mobile touch & move-timing telemetry uploader (`POST /api/v1/telemetry/match`,
##   zero offline telemetry, private `friend_table` rooms excluded)

signal connection_state_changed(state: String, detail: String)
signal server_hello_received(hello: Dictionary)
signal registered_account(payload: Dictionary)
signal authenticated(payload: Dictionary)
signal logged_out()
signal table_list_received(tables: Array)
signal table_joined(payload: Dictionary)
signal table_updated(table: Dictionary)
signal table_left(table_id: String)
signal match_state_synced(payload: Dictionary)
signal match_events_received(payload: Dictionary)
signal table_reconnected(payload: Dictionary)
signal player_connection_changed(payload: Dictionary)
signal quick_chat_received(payload: Dictionary)
signal mute_state_updated(muted_seats: Array)
signal achievements_unlocked(payload: Dictionary)
signal protocol_error(error_payload: Dictionary)
signal reconnecting_changed(is_reconnecting: bool, attempt: int, next_retry_sec: float, reason: String)
signal latency_updated(rtt_ms: int)
signal server_settings_changed()
signal ranked_eligibility_received(eligibility: Dictionary)
signal ranked_ratings_received(ratings: Dictionary)
signal ranked_leaderboard_received(leaderboard: Dictionary)
signal ranked_queue_state_changed(state: Dictionary)
signal ranked_api_error(error_info: Dictionary)
signal ranked_match_attached(match_info: Dictionary)

const SETTINGS_PATH := "user://online_settings.cfg"
const SECTION_SERVER := "server"
const SECTION_DEVICE := "device"
const SECTION_SESSION := "session"

const OFFICIAL_SERVER_URL := "wss://play.libreokey.org/ws"
const DEFAULT_CUSTOM_SERVER_URL := "ws://127.0.0.1:8080/ws"
const CLIENT_VERSION := "0.1.0"

const STATE_DISCONNECTED := "disconnected"
const STATE_CONNECTING := "connecting"
const STATE_HANDSHAKING := "handshaking"
const STATE_CONNECTED := "connected"
const STATE_RECONNECTING := "reconnecting"

## Heartbeat cadence and stale half-open TCP socket detection thresholds (Wi-Fi -> 4G/5G handoff).
const HEARTBEAT_INTERVAL_SEC := 10.0
const HEARTBEAT_TIMEOUT_MS := 8000
const RESUME_FORCE_PING_MS := 2000
const RESUME_RECONNECT_MS := 15000
const RESUME_PONG_TIMEOUT_MS := 3500

## Exponential backoff + jitter parameters for mobile reconnection.
const RECONNECT_BASE_SEC := 1.0
const RECONNECT_MAX_SEC := 20.0
const RECONNECT_JITTER_RATIO := 0.30
const DEFAULT_CHAT_COOLDOWN_MS := 3000

## Ranked queue polling interval & online telemetry periodic flush cadence.
const RANKED_QUEUE_POLL_INTERVAL_SEC := 2.0
const TELEMETRY_FLUSH_MOVE_INTERVAL := 6

var _bridge: Object = null
var _socket: WebSocketPeer = null
var _rng := RandomNumberGenerator.new()

var _connection_state: String = STATE_DISCONNECTED
var _server_mode: String = "official" # "official" | "custom"
var _official_url: String = OFFICIAL_SERVER_URL
var _custom_url: String = DEFAULT_CUSTOM_SERVER_URL
var _saved_custom_servers: Array[String] = []
var _device_fingerprint: String = ""

var _server_hello: Dictionary = {}
var _account_id: String = ""
var _username: String = ""
var _session_token: String = ""
var _session_server_url: String = ""
var _rarest_badge: Dictionary = {}
var _unlocked_achievements: Dictionary = {} # achievement_id -> unlock payload

var _current_table: Dictionary = {}
var _active_table_id: String = ""
var _your_seat: String = ""
var _reconnect_token: String = ""
var _turn_seq: int = 0
var _latest_view: Dictionary = {}
var _active_turn_deadline_ms: int = 0
var _seat_connection_states: Dictionary = {} # seat -> SeatConnectionStatus dict
var _muted_seats: Array[String] = []

var _next_request_id: int = 1
var _last_chat_sent_ms: int = 0
var _chat_cooldown_ms: int = DEFAULT_CHAT_COOLDOWN_MS

var _want_connected: bool = false
var _auto_resume_on_hello: bool = true
var _is_reconnecting: bool = false
var _reconnect_attempt: int = 0
var _reconnect_countdown_sec: float = 0.0
var _reconnect_reason: String = ""

var _heartbeat_elapsed_sec: float = 0.0
var _awaiting_pong: bool = false
var _ping_sent_ms: int = 0
var _active_pong_timeout_ms: int = HEARTBEAT_TIMEOUT_MS
var _last_rtt_ms: int = -1
var _last_rx_ms: int = 0

var _app_backgrounded: bool = false
var _backgrounded_at_ms: int = 0

var _ranked_eligibility: Dictionary = {}
var _ranked_ratings: Dictionary = {}
var _ranked_queue_state: Dictionary = {"status": "idle"}
var _ranked_poll_timer: Timer = null
var _ranked_poll_in_flight: bool = false

var _telemetry_active: bool = false
var _telemetry_moves_since_flush: int = 0


func _ready() -> void:
	_rng.randomize()
	_init_bridge()
	_init_ranked_poll_timer()
	_load_settings()
	set_process(true)


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _init_ranked_poll_timer() -> void:
	_ranked_poll_timer = Timer.new()
	_ranked_poll_timer.one_shot = false
	_ranked_poll_timer.wait_time = RANKED_QUEUE_POLL_INTERVAL_SEC
	_ranked_poll_timer.timeout.connect(_on_ranked_poll_timer_timeout)
	add_child(_ranked_poll_timer)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_on_app_backgrounded()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_on_app_resumed()


func _on_app_backgrounded() -> void:
	if _app_backgrounded:
		return
	_app_backgrounded = true
	_backgrounded_at_ms = Time.get_ticks_msec()
	# Persist active session and table reconnect tokens before Android potentially freezes/kills process.
	_save_settings()


func _on_app_resumed() -> void:
	if not _app_backgrounded:
		return
	_app_backgrounded = false
	var now_ms := Time.get_ticks_msec()
	var away_ms := maxi(0, now_ms - _backgrounded_at_ms)

	if not _want_connected and not has_saved_session() and _active_table_id.is_empty():
		return

	if not _want_connected:
		return

	var socket_open := _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN
	if not socket_open or away_ms >= RESUME_RECONNECT_MS:
		_trigger_immediate_reconnect("app_resumed")
		return

	if away_ms >= RESUME_FORCE_PING_MS:
		# Probe immediately with a short pong timeout to detect silent Wi-Fi <-> 4G/5G half-open sockets.
		_send_heartbeat_ping(RESUME_PONG_TIMEOUT_MS)


func _process(delta: float) -> void:
	if _is_reconnecting:
		_reconnect_countdown_sec -= delta
		if _reconnect_countdown_sec <= 0.0:
			_open_socket()
		return

	if _socket == null:
		return

	_socket.poll()
	var ready_state := _socket.get_ready_state()

	match ready_state:
		WebSocketPeer.STATE_CONNECTING:
			pass
		WebSocketPeer.STATE_OPEN:
			if _connection_state == STATE_CONNECTING or _connection_state == STATE_RECONNECTING:
				_on_socket_opened()
			while _socket != null and _socket.get_available_packet_count() > 0:
				var raw_packet := _socket.get_packet().get_string_from_utf8()
				_handle_incoming_frame(raw_packet)
			_tick_heartbeat(delta)
		WebSocketPeer.STATE_CLOSING:
			pass
		WebSocketPeer.STATE_CLOSED:
			var close_code := _socket.get_close_code()
			var close_reason := _socket.get_close_reason()
			_socket = null
			_awaiting_pong = false
			if _want_connected:
				_schedule_reconnect("socket_closed_%d" % close_code)
			else:
				_set_connection_state(STATE_DISCONNECTED, close_reason)


func _tick_heartbeat(delta: float) -> void:
	if _connection_state != STATE_CONNECTED:
		return
	var now_ms := Time.get_ticks_msec()
	if _awaiting_pong:
		if now_ms - _ping_sent_ms >= _active_pong_timeout_ms:
			# Half-open TCP socket detected (e.g. mobile Wi-Fi -> 4G/5G network switch).
			_awaiting_pong = false
			_trigger_immediate_reconnect("heartbeat_timeout")
			return
	else:
		_heartbeat_elapsed_sec += delta
		if _heartbeat_elapsed_sec >= HEARTBEAT_INTERVAL_SEC:
			_heartbeat_elapsed_sec = 0.0
			_send_heartbeat_ping(HEARTBEAT_TIMEOUT_MS)


func _send_heartbeat_ping(timeout_ms: int = HEARTBEAT_TIMEOUT_MS) -> void:
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var now_ms := Time.get_ticks_msec()
	_ping_sent_ms = now_ms
	_awaiting_pong = true
	_active_pong_timeout_ms = timeout_ms
	_send_client_message({
		"type": "heartbeat_ping",
		"payload": {
			"client_time_ms": now_ms,
		},
	})


# ------------------------------------------------------------------------------
# Server Selector & Persistent Settings (`user://online_settings.cfg`)
# ------------------------------------------------------------------------------

func get_server_mode() -> String:
	return _server_mode


func get_official_server_url() -> String:
	return _official_url


func get_custom_server_url() -> String:
	return _custom_url


func get_saved_custom_servers() -> Array[String]:
	return _saved_custom_servers.duplicate()


func get_active_server_url() -> String:
	if _server_mode == "custom" and not _custom_url.strip_edges().is_empty():
		return _normalize_ws_url(_custom_url)
	return _official_url


func get_http_base_url() -> String:
	var ws_url := get_active_server_url()
	if _bridge != null:
		var raw := str(_bridge.call("derive_http_base_url", ws_url))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			var derived := str(parsed.get("base_url", ""))
			if not derived.is_empty():
				return derived
	var fallback := ws_url.strip_edges()
	var q_idx := fallback.find("?")
	if q_idx >= 0:
		fallback = fallback.substr(0, q_idx)
	if fallback.begins_with("wss://"):
		fallback = "https://" + fallback.substr(6)
	elif fallback.begins_with("ws://"):
		fallback = "http://" + fallback.substr(5)
	while fallback.ends_with("/"):
		fallback = fallback.substr(0, fallback.length() - 1)
	if fallback.ends_with("/ws"):
		fallback = fallback.substr(0, fallback.length() - 3)
	return fallback


func is_using_official_server() -> bool:
	return _server_mode == "official"


func set_server_selection(mode: String, custom_url: String = "") -> void:
	var prev_url := get_active_server_url()
	_server_mode = "custom" if mode == "custom" else "official"
	if not custom_url.strip_edges().is_empty():
		_custom_url = _normalize_ws_url(custom_url)
		if not _saved_custom_servers.has(_custom_url):
			_saved_custom_servers.push_front(_custom_url)
			if _saved_custom_servers.size() > 6:
				_saved_custom_servers.resize(6)
	var next_url := get_active_server_url()
	if prev_url != next_url:
		# Switching servers invalidates active table/session context tied to the old server.
		_server_hello = {}
		_stop_ranked_poll_timer()
		_ranked_eligibility = {}
		_ranked_ratings = {}
		_ranked_queue_state = {"status": "idle"}
		stop_online_match_telemetry(false)
		_clear_active_table_state()
		if _session_server_url != next_url:
			_account_id = ""
			_username = ""
			_session_token = ""
			_rarest_badge = {}
		disconnect_from_server(false)
	_save_settings()
	server_settings_changed.emit()


func _normalize_ws_url(raw: String) -> String:
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		return DEFAULT_CUSTOM_SERVER_URL
	if trimmed.begins_with("https://"):
		trimmed = "wss://" + trimmed.substr(8)
	elif trimmed.begins_with("http://"):
		trimmed = "ws://" + trimmed.substr(7)
	elif not trimmed.begins_with("ws://") and not trimmed.begins_with("wss://"):
		trimmed = "wss://" + trimmed
	if not trimmed.ends_with("/ws") and trimmed.find("/", 6) == -1:
		trimmed += "/ws"
	return trimmed


# ------------------------------------------------------------------------------
# Connection & Reconnection Lifecycle
# ------------------------------------------------------------------------------

func get_connection_state() -> String:
	return _connection_state


func is_connected_to_server() -> bool:
	return _connection_state == STATE_CONNECTED


func is_authenticated() -> bool:
	return is_connected_to_server() and not _account_id.is_empty() and not _session_token.is_empty()


func has_saved_session() -> bool:
	return not _session_token.is_empty() and _session_server_url == get_active_server_url()


func get_server_hello() -> Dictionary:
	return _server_hello.duplicate(true)


func get_pow_difficulty() -> int:
	return int(_server_hello.get("pow_difficulty", 0))


func get_last_rtt_ms() -> int:
	return _last_rtt_ms


func get_account_id() -> String:
	return _account_id


func get_username() -> String:
	return _username


func get_rarest_badge() -> Dictionary:
	return _rarest_badge.duplicate(true)


func get_unlocked_achievements() -> Dictionary:
	return _unlocked_achievements.duplicate(true)


func get_current_table() -> Dictionary:
	return _current_table.duplicate(true)


func get_active_table_id() -> String:
	return _active_table_id


func get_your_seat() -> String:
	return _your_seat


func get_latest_view() -> Dictionary:
	return _latest_view.duplicate(true)


func get_turn_seq() -> int:
	return _turn_seq


func get_seat_connection_states() -> Dictionary:
	return _seat_connection_states.duplicate(true)


func get_muted_seats() -> Array[String]:
	return _muted_seats.duplicate()


func is_seat_muted(seat: String) -> bool:
	return _muted_seats.has(seat)


func is_table_host() -> bool:
	if _current_table.is_empty() or _account_id.is_empty():
		return false
	return str(_current_table.get("host_account_id", "")) == _account_id


func get_ranked_eligibility() -> Dictionary:
	return _ranked_eligibility.duplicate(true)


func get_ranked_ratings() -> Dictionary:
	return _ranked_ratings.duplicate(true)


func get_ranked_queue_state() -> Dictionary:
	return _ranked_queue_state.duplicate(true)


func connect_to_server(auto_resume: bool = true) -> int:
	_want_connected = true
	_auto_resume_on_hello = auto_resume
	_is_reconnecting = false
	_reconnect_attempt = 0
	_reconnect_reason = ""
	reconnecting_changed.emit(false, 0, 0.0, "")
	return _open_socket()


func disconnect_from_server(clear_want_connected: bool = true) -> void:
	if clear_want_connected:
		_want_connected = false
	_is_reconnecting = false
	_awaiting_pong = false
	_heartbeat_elapsed_sec = 0.0
	if _socket != null:
		if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_socket.close(1000, "client_disconnect")
		_socket = null
	_set_connection_state(STATE_DISCONNECTED, "")
	reconnecting_changed.emit(false, 0, 0.0, "")


func _open_socket() -> int:
	_is_reconnecting = false
	_awaiting_pong = false
	_heartbeat_elapsed_sec = 0.0
	if _socket != null:
		_socket.close(1000, "reconnect")
		_socket = null

	var url := get_active_server_url()
	_socket = WebSocketPeer.new()
	var err := _socket.connect_to_url(url)
	if err != OK:
		_socket = null
		if _want_connected:
			_schedule_reconnect("connect_error_%d" % err)
		else:
			_set_connection_state(STATE_DISCONNECTED, "connect_failed")
		return err

	_set_connection_state(STATE_CONNECTING, url)
	return OK


func _trigger_immediate_reconnect(reason: String) -> void:
	if _socket != null:
		_socket.close(1001, reason)
		_socket = null
	_awaiting_pong = false
	_heartbeat_elapsed_sec = 0.0
	_is_reconnecting = true
	_reconnect_reason = reason
	_reconnect_attempt = maxi(1, _reconnect_attempt + 1)
	# Fast 0.2s reconnect on initial mobile resume / network switch before exponential backoff kicks in.
	var delay := 0.2 if _reconnect_attempt == 1 else _compute_backoff_delay(_reconnect_attempt)
	_reconnect_countdown_sec = delay
	_set_connection_state(STATE_RECONNECTING, reason)
	reconnecting_changed.emit(true, _reconnect_attempt, delay, reason)


func _schedule_reconnect(reason: String) -> void:
	_is_reconnecting = true
	_reconnect_reason = reason
	_reconnect_attempt += 1
	var delay := _compute_backoff_delay(_reconnect_attempt)
	_reconnect_countdown_sec = delay
	_set_connection_state(STATE_RECONNECTING, reason)
	reconnecting_changed.emit(true, _reconnect_attempt, delay, reason)


func _compute_backoff_delay(attempt: int) -> float:
	var exp_delay := minf(RECONNECT_BASE_SEC * pow(2.0, float(maxi(0, attempt - 1))), RECONNECT_MAX_SEC)
	var jitter := _rng.randf_range(0.0, exp_delay * RECONNECT_JITTER_RATIO)
	return exp_delay + jitter


func _on_socket_opened() -> void:
	_set_connection_state(STATE_HANDSHAKING, get_active_server_url())
	var locale_tag := "en-US" if I18nManager.get_locale() == "en" else "tr-TR"
	_send_client_message({
		"type": "hello",
		"payload": {
			"client_platform": "android",
			"client_version": CLIENT_VERSION,
			"locale": locale_tag,
			"device_fingerprint": _device_fingerprint,
		},
	})


func _set_connection_state(next_state: String, detail: String) -> void:
	if _connection_state == next_state and detail.is_empty():
		return
	_connection_state = next_state
	connection_state_changed.emit(_connection_state, detail)


# ------------------------------------------------------------------------------
# Email-Less Account Lifecycle (PoW Register, Login, Resume, Recover, Logout)
# ------------------------------------------------------------------------------

func register_account(username: String, password: String) -> Dictionary:
	var clean_user := username.strip_edges()
	var difficulty := get_pow_difficulty()
	var pow_nonce := 0
	if _bridge != null:
		var pow_raw := str(_bridge.call("solve_registration_pow", clean_user, difficulty))
		var pow_parsed: Variant = JSON.parse_string(pow_raw)
		if pow_parsed is Dictionary and bool(pow_parsed.get("ok", false)):
			pow_nonce = int(pow_parsed.get("pow_nonce", 0))
		else:
			return {
				"ok": false,
				"error": str(pow_parsed.get("error", "PoW failed")) if pow_parsed is Dictionary else pow_raw,
			}

	var sent := _send_client_message({
		"type": "register_account",
		"payload": {
			"username": clean_user,
			"password": password,
			"pow_nonce": pow_nonce,
			"device_fingerprint": _device_fingerprint,
		},
	})
	return {"ok": sent, "pow_nonce": pow_nonce}


func login_account(username: String, password: String) -> bool:
	return _send_client_message({
		"type": "login_account",
		"payload": {
			"username": username.strip_edges(),
			"password": password,
			"device_fingerprint": _device_fingerprint,
		},
	})


func resume_saved_session() -> bool:
	if not has_saved_session():
		return false
	return _send_client_message({
		"type": "resume_session",
		"payload": {
			"session_token": _session_token,
			"device_fingerprint": _device_fingerprint,
		},
	})


func recover_account(username: String, recovery_code: String, new_password: String) -> bool:
	return _send_client_message({
		"type": "recover_account",
		"payload": {
			"username": username.strip_edges(),
			"recovery_code": recovery_code.strip_edges(),
			"new_password": new_password,
			"device_fingerprint": _device_fingerprint,
		},
	})


func logout() -> void:
	stop_online_match_telemetry(true)
	_stop_ranked_poll_timer()
	_ranked_eligibility = {}
	_ranked_ratings = {}
	_ranked_queue_state = {"status": "idle"}
	if not _active_table_id.is_empty() and is_connected_to_server():
		leave_table()
	_account_id = ""
	_username = ""
	_session_token = ""
	_session_server_url = ""
	_rarest_badge = {}
	_clear_active_table_state()
	_save_settings()
	disconnect_from_server(true)
	logged_out.emit()


# ------------------------------------------------------------------------------
# Lobby, Table Browser & Friend Tables (`OKY-XXXX`)
# ------------------------------------------------------------------------------

func validate_room_code(code: String) -> Dictionary:
	if _bridge != null:
		var raw := str(_bridge.call("validate_room_code", code))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			return parsed
	var normalized := code.strip_edges().to_upper()
	var valid := normalized.begins_with("OKY-") and normalized.length() == 8
	return {"ok": valid, "valid": valid, "normalized": normalized}


func list_tables(filter: Dictionary = {}) -> bool:
	return _send_client_message({
		"type": "list_tables",
		"payload": {
			"filter": filter,
		},
	})


func create_table(
	table_name: String,
	kind: String,
	variant_id: String,
	play_mode: String,
	folding_mode: String,
	fill_empty_with_ai: bool,
	ai_difficulty: String = "medium",
	password: String = "",
	turn_timeout_secs: int = 30,
) -> bool:
	var wire_kind := kind
	if kind == "friend":
		wire_kind = "friend_table"
	elif kind == "casual":
		wire_kind = "public_casual"

	var rules: Dictionary = {
		"variant_id": variant_id,
		"play_mode": play_mode,
		"fill_empty_with_ai": fill_empty_with_ai,
		"ai_difficulty": ai_difficulty,
		"turn_timeout_secs": turn_timeout_secs,
	}
	if variant_id == "classic":
		rules["classic_config"] = {
			"play_mode": play_mode,
			"starting_score": 20,
			"allow_indicator_declaration": true,
		}
	else:
		rules["okey101_config"] = {
			"play_mode": play_mode,
			"folding": folding_mode,
			"min_series_open": 101,
			"min_pairs_open": 5,
			"foul_penalty": 101,
			"unopened_penalty": 202,
			"win_bonus": -101,
		}

	var payload: Dictionary = {
		"name": table_name.strip_edges(),
		"kind": wire_kind,
		"rules": rules,
	}
	if not password.strip_edges().is_empty():
		payload["password"] = password.strip_edges()

	return _send_client_message({
		"type": "create_table",
		"payload": payload,
	})


func join_table(table_id: String, password: String = "") -> bool:
	var payload: Dictionary = {
		"table_id": table_id,
	}
	if not password.strip_edges().is_empty():
		payload["password"] = password.strip_edges()
	return _send_client_message({
		"type": "join_table",
		"payload": payload,
	})


func join_by_room_code(room_code: String, password: String = "") -> Dictionary:
	var check := validate_room_code(room_code)
	if not bool(check.get("valid", false)):
		return check
	var normalized := str(check.get("normalized", room_code.strip_edges().to_upper()))
	var payload: Dictionary = {
		"room_code": normalized,
	}
	if not password.strip_edges().is_empty():
		payload["password"] = password.strip_edges()
	var sent := _send_client_message({
		"type": "join_by_room_code",
		"payload": payload,
	})
	return {"ok": sent, "valid": true, "normalized": normalized}


func leave_table() -> bool:
	stop_online_match_telemetry(true)
	if _active_table_id.is_empty():
		return false
	var sent := _send_client_message({
		"type": "leave_table",
		"payload": {
			"table_id": _active_table_id,
		},
	})
	if not sent:
		_clear_active_table_state()
		_save_settings()
	return sent


func start_table_match() -> bool:
	if _active_table_id.is_empty():
		return false
	return _send_client_message({
		"type": "start_table_match",
		"payload": {
			"table_id": _active_table_id,
		},
	})


func reconnect_active_table() -> bool:
	if _active_table_id.is_empty() or _reconnect_token.is_empty():
		return false
	return _send_client_message({
		"type": "reconnect_table",
		"payload": {
			"table_id": _active_table_id,
			"reconnect_token": _reconnect_token,
		},
	})


# ------------------------------------------------------------------------------
# Ranked Queue, Training-Tier Eligibility, Ratings & 7/30/365 Leaderboards (REST)
# ------------------------------------------------------------------------------

func list_ranked_catalog() -> Dictionary:
	if _bridge != null:
		var raw := str(_bridge.call("list_ranked_ladders_json"))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			return parsed
	return {
		"ok": true,
		"ladders": [
			{"id": "classic_solo", "variant_id": "classic", "play_mode": "solo", "allows_duo": false},
			{"id": "classic_partnership", "variant_id": "classic", "play_mode": "partnership", "allows_duo": true},
			{"id": "okey101_solo", "variant_id": "okey101", "play_mode": "solo", "allows_duo": false},
			{"id": "okey101_partnership", "variant_id": "okey101", "play_mode": "partnership", "allows_duo": true},
		],
		"windows": [
			{"id": "7d", "days": 7, "min_matches_required": 3},
			{"id": "30d", "days": 30, "min_matches_required": 10},
			{"id": "365d", "days": 365, "min_matches_required": 30},
		],
	}


func fetch_ranked_eligibility() -> bool:
	if _session_token.is_empty():
		return false
	var url := "%s/api/v1/ranked/eligibility" % get_http_base_url()
	return _send_http_json_request(
		HTTPClient.METHOD_GET,
		url,
		"",
		true,
		func(ok: bool, status_code: int, body_text: String) -> void:
			if not ok:
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			var parsed: Variant = JSON.parse_string(body_text)
			if parsed is Dictionary:
				_ranked_eligibility = parsed.duplicate(true)
				ranked_eligibility_received.emit(_ranked_eligibility.duplicate(true))
	)


func fetch_ranked_ratings(account_id: String = "") -> bool:
	var target_id := account_id.strip_edges()
	if target_id.is_empty():
		target_id = _account_id
	if target_id.is_empty():
		return false
	var url := "%s/api/v1/ranked/ratings/%s" % [get_http_base_url(), target_id.uri_encode()]
	return _send_http_json_request(
		HTTPClient.METHOD_GET,
		url,
		"",
		false,
		func(ok: bool, status_code: int, body_text: String) -> void:
			if not ok:
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			var parsed: Variant = JSON.parse_string(body_text)
			if parsed is Dictionary:
				if target_id == _account_id:
					_ranked_ratings = parsed.duplicate(true)
				ranked_ratings_received.emit(parsed.duplicate(true))
	)


func fetch_ranked_leaderboard(ladder: String, window: String, limit: int = 50, offset: int = 0) -> bool:
	var clamped_limit := clampi(limit, 1, 100)
	var clamped_offset := maxi(0, offset)
	var url := "%s/api/v1/ranked/leaderboards/%s/%s?limit=%d&offset=%d" % [
		get_http_base_url(),
		ladder.uri_encode(),
		window.uri_encode(),
		clamped_limit,
		clamped_offset,
	]
	return _send_http_json_request(
		HTTPClient.METHOD_GET,
		url,
		"",
		false,
		func(ok: bool, status_code: int, body_text: String) -> void:
			if not ok:
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			var parsed: Variant = JSON.parse_string(body_text)
			if parsed is Dictionary:
				ranked_leaderboard_received.emit(parsed.duplicate(true))
	)


func join_ranked_queue(ladder: String, partner_account_id: String = "") -> Dictionary:
	if _session_token.is_empty():
		var auth_err := format_ranked_api_error(JSON.stringify({"error": "unauthorized"}), 401)
		ranked_api_error.emit(auth_err)
		return {"ok": false, "error": auth_err}

	var body_json := ""
	if _bridge != null:
		var built_raw := str(_bridge.call("build_ranked_queue_join_json", ladder, partner_account_id))
		var built: Variant = JSON.parse_string(built_raw)
		if built is Dictionary and bool(built.get("ok", false)):
			body_json = str(built.get("body_json", ""))
		else:
			var err_payload := built if built is Dictionary else {"error": "invalid_ladder"}
			var formatted := format_ranked_api_error(JSON.stringify(err_payload), 400)
			ranked_api_error.emit(formatted)
			return {"ok": false, "error": formatted}
	else:
		var req_dict: Dictionary = {"ladder": ladder}
		if not partner_account_id.strip_edges().is_empty():
			req_dict["partner_account_id"] = partner_account_id.strip_edges()
		body_json = JSON.stringify(req_dict)

	var url := "%s/api/v1/ranked/queue/join" % get_http_base_url()
	var sent := _send_http_json_request(
		HTTPClient.METHOD_POST,
		url,
		body_json,
		true,
		func(ok: bool, status_code: int, body_text: String) -> void:
			if not ok:
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			var parsed: Variant = JSON.parse_string(body_text)
			if parsed is Dictionary:
				_handle_ranked_queue_state(parsed)
	)
	return {"ok": sent}


func poll_ranked_queue_status() -> bool:
	if _session_token.is_empty() or _ranked_poll_in_flight:
		return false
	_ranked_poll_in_flight = true
	var url := "%s/api/v1/ranked/queue/status" % get_http_base_url()
	var sent := _send_http_json_request(
		HTTPClient.METHOD_GET,
		url,
		"",
		true,
		func(ok: bool, status_code: int, body_text: String) -> void:
			_ranked_poll_in_flight = false
			if not ok:
				if status_code == 401:
					_stop_ranked_poll_timer()
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			var parsed: Variant = JSON.parse_string(body_text)
			if parsed is Dictionary:
				_handle_ranked_queue_state(parsed)
	)
	if not sent:
		_ranked_poll_in_flight = false
	return sent


func leave_ranked_queue() -> bool:
	_stop_ranked_poll_timer()
	if _session_token.is_empty():
		return false
	var url := "%s/api/v1/ranked/queue/leave" % get_http_base_url()
	return _send_http_json_request(
		HTTPClient.METHOD_POST,
		url,
		"{}",
		true,
		func(ok: bool, status_code: int, body_text: String) -> void:
			if not ok:
				ranked_api_error.emit(format_ranked_api_error(body_text, status_code))
				return
			_ranked_queue_state = {"status": "idle"}
			ranked_queue_state_changed.emit(_ranked_queue_state.duplicate(true))
	)


func _on_ranked_poll_timer_timeout() -> void:
	if str(_ranked_queue_state.get("status", "idle")) != "queued":
		_stop_ranked_poll_timer()
		return
	poll_ranked_queue_status()


func _start_ranked_poll_timer() -> void:
	if _ranked_poll_timer != null and _ranked_poll_timer.is_stopped():
		_ranked_poll_timer.start()


func _stop_ranked_poll_timer() -> void:
	if _ranked_poll_timer != null and not _ranked_poll_timer.is_stopped():
		_ranked_poll_timer.stop()


func _handle_ranked_queue_state(state: Dictionary) -> void:
	_ranked_queue_state = state.duplicate(true)
	var status := str(state.get("status", "idle"))
	match status:
		"queued":
			_start_ranked_poll_timer()
			ranked_queue_state_changed.emit(_ranked_queue_state.duplicate(true))
		"matched":
			_stop_ranked_poll_timer()
			ranked_queue_state_changed.emit(_ranked_queue_state.duplicate(true))
			_attach_to_matched_ranked_table(state)
		_:
			_stop_ranked_poll_timer()
			ranked_queue_state_changed.emit(_ranked_queue_state.duplicate(true))


func _attach_to_matched_ranked_table(match_state: Dictionary) -> void:
	var table_id := str(match_state.get("table_id", ""))
	var seat := str(match_state.get("seat", ""))
	var token := str(match_state.get("reconnect_token", ""))
	if table_id.is_empty() or token.is_empty():
		return

	_active_table_id = table_id
	_your_seat = seat
	_reconnect_token = token
	_turn_seq = 0
	_latest_view = {}
	_muted_seats.clear()
	_save_settings()
	ranked_match_attached.emit(match_state.duplicate(true))

	# Attach immediately over the active WebSocket via ReconnectTable { table_id, reconnect_token }.
	if is_authenticated():
		reconnect_active_table()
	elif is_connected_to_server() and has_saved_session():
		resume_saved_session()
	else:
		connect_to_server(true)


func format_ranked_api_error(raw_body: String, http_status: int) -> Dictionary:
	var locale := I18nManager.get_locale()
	if _bridge != null:
		var formatted_raw := str(_bridge.call("format_ranked_error_json", raw_body, http_status, locale))
		var parsed: Variant = JSON.parse_string(formatted_raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			return parsed
	var body_parsed: Variant = JSON.parse_string(raw_body)
	var fallback_msg := tr("ranked.error.generic")
	var err_code := "ranked_request_failed"
	if body_parsed is Dictionary:
		err_code = str(body_parsed.get("error", body_parsed.get("code", err_code)))
		fallback_msg = format_protocol_error(body_parsed)
	return {
		"ok": true,
		"error_code": err_code,
		"localized_message": fallback_msg,
		"details": {},
	}


func _send_http_json_request(
	method: HTTPClient.Method,
	url: String,
	body_json: String,
	require_auth: bool,
	callback: Callable,
) -> bool:
	if require_auth and _session_token.is_empty():
		return false

	var req := HTTPRequest.new()
	req.timeout = 12.0
	add_child(req)

	var headers := PackedStringArray([
		"Accept: application/json",
	])
	if not body_json.is_empty():
		headers.append("Content-Type: application/json")
	if require_auth:
		headers.append("Authorization: Bearer %s" % _session_token)

	req.request_completed.connect(func(
		result: int,
		response_code: int,
		_response_headers: PackedStringArray,
		body: PackedByteArray,
	) -> void:
		req.queue_free()
		var body_text := body.get_string_from_utf8()
		var ok := result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300
		var reported_status := response_code if result == HTTPRequest.RESULT_SUCCESS else 0
		if callback.is_valid():
			callback.call(ok, reported_status, body_text)
	)

	var err := req.request(url, headers, method, body_json)
	if err != OK:
		req.queue_free()
		return false
	return true


# ------------------------------------------------------------------------------
# Strictly Online-Only Mobile Touch & Move-Timing Telemetry (`libreokey-telemetry`)
# ------------------------------------------------------------------------------

func begin_online_match_telemetry(
	table_id: String,
	match_id: String,
	seat: String,
	table_kind: String,
) -> bool:
	# Strictly exclude private friend rooms and unauthenticated / incomplete contexts.
	if _bridge == null or _session_token.is_empty():
		stop_online_match_telemetry(false)
		return false
	if table_kind == "friend_table" or table_id.is_empty() or seat.is_empty():
		stop_online_match_telemetry(false)
		return false

	var effective_match_id := match_id if not match_id.is_empty() else table_id
	var raw := str(_bridge.call(
		"start_telemetry_session_json",
		"online",
		table_id,
		effective_match_id,
		seat,
		table_kind,
	))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)) and bool(parsed.get("active", false)):
		_telemetry_active = true
		_telemetry_moves_since_flush = 0
		return true

	_telemetry_active = false
	_telemetry_moves_since_flush = 0
	return false


func stop_online_match_telemetry(flush_first: bool = true) -> void:
	if flush_first and _telemetry_active:
		flush_online_match_telemetry(true)
	_telemetry_active = false
	_telemetry_moves_since_flush = 0
	if _bridge != null:
		_bridge.call("stop_telemetry_session_json")


func is_online_telemetry_active() -> bool:
	return _telemetry_active


func record_online_move_timing(turn_seq: int, think_time_ms: int, action_kind: String) -> void:
	if not _telemetry_active or _bridge == null:
		return
	var raw := str(_bridge.call("record_telemetry_move_json", turn_seq, maxi(0, think_time_ms), action_kind))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("recorded", false)):
		_telemetry_moves_since_flush += 1
		if _telemetry_moves_since_flush >= TELEMETRY_FLUSH_MOVE_INTERVAL:
			if flush_online_match_telemetry(true):
				_telemetry_moves_since_flush = 0


func record_online_touch_sample(
	x_norm: float,
	y_norm: float,
	t_ms: int,
	contact_duration_ms: int,
	pressure: float = -1.0,
) -> void:
	if not _telemetry_active or _bridge == null:
		return
	_bridge.call(
		"record_telemetry_touch_json",
		clampf(x_norm, 0.0, 1.0),
		clampf(y_norm, 0.0, 1.0),
		maxi(0, t_ms),
		maxi(0, contact_duration_ms),
		pressure,
	)


func flush_online_match_telemetry(clear_after_flush: bool = true) -> bool:
	if not _telemetry_active or _bridge == null or _session_token.is_empty():
		return false
	var raw := str(_bridge.call("flush_telemetry_batch_json", clear_after_flush))
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary and bool(parsed.get("ok", false)) and bool(parsed.get("has_batch", false))):
		return false

	var batch_json := str(parsed.get("batch_json", ""))
	if batch_json.is_empty():
		return false

	var url := "%s/api/v1/telemetry/match" % get_http_base_url()
	return _send_http_json_request(
		HTTPClient.METHOD_POST,
		url,
		batch_json,
		true,
		func(_ok: bool, _status_code: int, _body_text: String) -> void:
			# Silently accept 202 Accepted or ignore transient network failures without disrupting play.
			pass
	)


# ------------------------------------------------------------------------------
# Online Gameplay, Quick Chat & Achievements Helpers
# ------------------------------------------------------------------------------

func submit_classic_action(action_payload: Dictionary) -> bool:
	if _active_table_id.is_empty():
		return false
	return _send_client_message({
		"type": "submit_action",
		"payload": {
			"table_id": _active_table_id,
			"turn_seq": _turn_seq,
			"action": {
				"variant": "classic",
				"action": action_payload,
			},
		},
	})


func submit_okey101_action(action_payload: Dictionary) -> bool:
	if _active_table_id.is_empty():
		return false
	return _send_client_message({
		"type": "submit_action",
		"payload": {
			"table_id": _active_table_id,
			"turn_seq": _turn_seq,
			"action": {
				"variant": "okey101",
				"action": action_payload,
			},
		},
	})


func project_current_view_snapshot() -> Dictionary:
	if _latest_view.is_empty() or _bridge == null:
		return {}
	var view_json := JSON.stringify(_latest_view)
	var table_json := JSON.stringify(_current_table) if not _current_table.is_empty() else ""
	var raw := str(_bridge.call("project_online_view_json", view_json, table_json))
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and bool(parsed.get("ok", false)):
		var snap: Variant = parsed.get("snapshot", {})
		if snap is Dictionary:
			return snap
	return {}


func list_quick_chat_phrases() -> Array:
	if _bridge != null:
		var raw := str(_bridge.call("list_quick_chat_phrases_json"))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			_chat_cooldown_ms = int(parsed.get("cooldown_ms", DEFAULT_CHAT_COOLDOWN_MS))
			var phrases: Variant = parsed.get("phrases", [])
			if phrases is Array:
				return phrases
	return []


func get_quick_chat_cooldown_ms() -> int:
	return _chat_cooldown_ms


func get_quick_chat_cooldown_remaining_ms() -> int:
	if _last_chat_sent_ms <= 0:
		return 0
	var elapsed := Time.get_ticks_msec() - _last_chat_sent_ms
	return maxi(0, _chat_cooldown_ms - elapsed)


func send_quick_chat(phrase_id: String) -> bool:
	if _active_table_id.is_empty():
		return false
	if get_quick_chat_cooldown_remaining_ms() > 0:
		return false
	var sent := _send_client_message({
		"type": "send_quick_chat",
		"payload": {
			"table_id": _active_table_id,
			"phrase": phrase_id,
		},
	})
	if sent:
		_last_chat_sent_ms = Time.get_ticks_msec()
	return sent


func set_seat_mute(target_seat: String, muted: bool) -> bool:
	if _active_table_id.is_empty():
		return false
	var sent := _send_client_message({
		"type": "set_seat_mute",
		"payload": {
			"table_id": _active_table_id,
			"target_seat": target_seat,
			"muted": muted,
		},
	})
	if sent:
		if muted and not _muted_seats.has(target_seat):
			_muted_seats.append(target_seat)
		elif not muted:
			_muted_seats.erase(target_seat)
		mute_state_updated.emit(_muted_seats.duplicate())
	return sent


func list_achievements_catalog() -> Array:
	if _bridge != null:
		var raw := str(_bridge.call("list_achievements_catalog_json"))
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and bool(parsed.get("ok", false)):
			var list: Variant = parsed.get("achievements", [])
			if list is Array:
				return list
	return []


func format_rarest_badge_label(badge: Dictionary) -> String:
	if badge.is_empty():
		return ""
	var ach_id := str(badge.get("achievement_id", ""))
	if ach_id.is_empty():
		return ""
	var title_key := "achievement.%s.title" % ach_id
	var title := tr(title_key)
	var tier := str(badge.get("tier", "bronze"))
	var tier_label := tr("achievement.tier." + tier)
	var rate_pct := compute_unlock_rate_percent(badge.get("unlock_rate", {}))
	return "★ %s [%s • %.1f%%]" % [title, tier_label, rate_pct]


func compute_unlock_rate_percent(unlock_rate: Variant) -> float:
	if not (unlock_rate is Dictionary):
		return 0.0
	var active := float(unlock_rate.get("active_players", 0))
	var unlocked := float(unlock_rate.get("unlocked_players", 0))
	if active <= 0.0:
		return 0.0
	return clampf((unlocked * 100.0) / active, 0.0, 100.0)


func format_protocol_error(err: Dictionary) -> String:
	if _bridge != null:
		var formatted_raw := str(_bridge.call(
			"format_ranked_error_json",
			JSON.stringify(err),
			400,
			I18nManager.get_locale(),
		))
		var formatted: Variant = JSON.parse_string(formatted_raw)
		if formatted is Dictionary and bool(formatted.get("ok", false)):
			var msg := str(formatted.get("localized_message", ""))
			if not msg.is_empty():
				return msg

	var key := str(err.get("i18n_key", ""))
	if not key.is_empty():
		var translated := tr(key)
		if translated != key:
			return translated
	if I18nManager.get_locale() == "en":
		var en := str(err.get("fallback_en", ""))
		if not en.is_empty():
			return en
	var tr_msg := str(err.get("fallback_tr", ""))
	if not tr_msg.is_empty():
		return tr_msg
	return str(err.get("code", err.get("error", "error")))


# ------------------------------------------------------------------------------
# Envelope Codec & Inbound Dispatch
# ------------------------------------------------------------------------------

func _send_client_message(message_dict: Dictionary) -> bool:
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var req_id := _next_request_id
	_next_request_id += 1

	var wire_json := ""
	if _bridge != null:
		var encoded_raw := str(_bridge.call("encode_client_envelope_json", req_id, JSON.stringify(message_dict)))
		var encoded: Variant = JSON.parse_string(encoded_raw)
		if encoded is Dictionary and bool(encoded.get("ok", false)):
			wire_json = str(encoded.get("wire_json", ""))
		else:
			push_warning("OnlineClient: envelope encode failed: %s" % encoded_raw)
			return false
	else:
		wire_json = JSON.stringify({
			"protocol_version": 1,
			"request_id": req_id,
			"message": message_dict,
		})

	return _socket.send_text(wire_json) == OK


func _handle_incoming_frame(raw_json: String) -> void:
	_last_rx_ms = Time.get_ticks_msec()
	var envelope: Dictionary = {}

	if _bridge != null:
		var decoded_raw := str(_bridge.call("decode_server_envelope_json", raw_json))
		var decoded: Variant = JSON.parse_string(decoded_raw)
		if not (decoded is Dictionary and bool(decoded.get("ok", false))):
			push_warning("OnlineClient: invalid server frame: %s" % decoded_raw)
			return
		var env_var: Variant = decoded.get("envelope", {})
		if not (env_var is Dictionary):
			return
		envelope = env_var
	else:
		var parsed: Variant = JSON.parse_string(raw_json)
		if not (parsed is Dictionary):
			return
		envelope = parsed

	var msg_var: Variant = envelope.get("message", {})
	if not (msg_var is Dictionary):
		return
	var msg_type := str(msg_var.get("type", ""))
	var payload_var: Variant = msg_var.get("payload", {})
	var payload: Dictionary = payload_var if payload_var is Dictionary else {}

	match msg_type:
		"server_hello":
			_handle_server_hello(payload)
		"registered_account":
			_handle_registered_account(payload)
		"authenticated":
			_handle_authenticated(payload)
		"table_list":
			var tables: Variant = payload.get("tables", [])
			table_list_received.emit(tables if tables is Array else [])
		"table_joined":
			_handle_table_joined(payload)
		"table_updated":
			var tbl: Variant = payload.get("table", {})
			if tbl is Dictionary:
				_current_table = tbl.duplicate(true)
				_sync_seat_connections_from_table(_current_table)
				table_updated.emit(_current_table.duplicate(true))
		"table_left":
			var left_id := str(payload.get("table_id", ""))
			stop_online_match_telemetry(false)
			_clear_active_table_state()
			_save_settings()
			table_left.emit(left_id)
		"match_state_sync":
			_handle_match_state_sync(payload)
		"match_events_broadcast":
			_turn_seq = maxi(_turn_seq, int(payload.get("turn_seq", _turn_seq)))
			match_events_received.emit(payload.duplicate(true))
		"reconnected":
			_handle_reconnected(payload)
		"player_connection_changed":
			_handle_player_connection_changed(payload)
		"quick_chat_broadcast":
			var sender_seat := str(payload.get("from_seat", ""))
			if not is_seat_muted(sender_seat):
				quick_chat_received.emit(payload.duplicate(true))
		"mute_state_updated":
			var muted: Array[String] = []
			for entry: Variant in payload.get("muted_seats", []):
				muted.append(str(entry))
			_muted_seats = muted
			mute_state_updated.emit(_muted_seats.duplicate())
		"achievements_unlocked":
			_handle_achievements_unlocked(payload)
		"heartbeat_pong":
			_handle_heartbeat_pong(payload)
		"error":
			_handle_protocol_error(payload)


func _handle_server_hello(payload: Dictionary) -> void:
	_server_hello = payload.duplicate(true)
	_reconnect_attempt = 0
	_reconnect_reason = ""
	_is_reconnecting = false
	_set_connection_state(STATE_CONNECTED, str(payload.get("server_name", "")))
	reconnecting_changed.emit(false, 0, 0.0, "")
	server_hello_received.emit(_server_hello.duplicate(true))

	if _auto_resume_on_hello and has_saved_session():
		resume_saved_session()


func _handle_registered_account(payload: Dictionary) -> void:
	_account_id = str(payload.get("account_id", ""))
	_username = str(payload.get("username", ""))
	_session_token = str(payload.get("session_token", ""))
	_session_server_url = get_active_server_url()
	_rarest_badge = {}
	_save_settings()
	registered_account.emit(payload.duplicate(true))


func _handle_authenticated(payload: Dictionary) -> void:
	_account_id = str(payload.get("account_id", ""))
	_username = str(payload.get("username", ""))
	_session_token = str(payload.get("session_token", ""))
	_session_server_url = get_active_server_url()
	var badge: Variant = payload.get("rarest_badge", null)
	_rarest_badge = badge.duplicate(true) if badge is Dictionary else {}
	_save_settings()
	authenticated.emit(payload.duplicate(true))

	# Seamlessly reclaim active online table seat after backgrounding, Wi-Fi <-> 4G/5G handoff,
	# or a Ranked Queue match pop!
	if not _active_table_id.is_empty() and not _reconnect_token.is_empty():
		reconnect_active_table()


func _handle_table_joined(payload: Dictionary) -> void:
	var tbl: Variant = payload.get("table", {})
	if tbl is Dictionary:
		_current_table = tbl.duplicate(true)
		_active_table_id = str(_current_table.get("table_id", ""))
		_sync_seat_connections_from_table(_current_table)
	_your_seat = str(payload.get("your_seat", ""))
	_reconnect_token = str(payload.get("reconnect_token", ""))
	_turn_seq = 0
	_latest_view = {}
	_muted_seats.clear()
	_save_settings()
	table_joined.emit(payload.duplicate(true))


func _handle_match_state_sync(payload: Dictionary) -> void:
	var tbl_id := str(payload.get("table_id", ""))
	if not tbl_id.is_empty():
		_active_table_id = tbl_id
	_turn_seq = int(payload.get("turn_seq", _turn_seq))
	var view_var: Variant = payload.get("view", {})
	if view_var is Dictionary:
		_latest_view = view_var.duplicate(true)
	_active_turn_deadline_ms = int(payload.get("active_turn_deadline_ms", 0))
	match_state_synced.emit(payload.duplicate(true))


func _handle_reconnected(payload: Dictionary) -> void:
	var tbl: Variant = payload.get("table", {})
	if tbl is Dictionary:
		_current_table = tbl.duplicate(true)
		_active_table_id = str(_current_table.get("table_id", ""))
		_sync_seat_connections_from_table(_current_table)
	_your_seat = str(payload.get("your_seat", _your_seat))
	_turn_seq = int(payload.get("turn_seq", _turn_seq))
	var view_var: Variant = payload.get("view", {})
	if view_var is Dictionary:
		_latest_view = view_var.duplicate(true)
	_active_turn_deadline_ms = int(payload.get("active_turn_deadline_ms", 0))
	_reconnect_attempt = 0
	_is_reconnecting = false
	_save_settings()
	reconnecting_changed.emit(false, 0, 0.0, "")
	table_reconnected.emit(payload.duplicate(true))
	match_state_synced.emit({
		"table_id": _active_table_id,
		"turn_seq": _turn_seq,
		"view": _latest_view.duplicate(true),
		"active_turn_deadline_ms": _active_turn_deadline_ms,
	})


func _handle_player_connection_changed(payload: Dictionary) -> void:
	var seat := str(payload.get("seat", ""))
	var status_var: Variant = payload.get("status", {})
	if not seat.is_empty() and status_var is Dictionary:
		_seat_connection_states[seat] = status_var.duplicate(true)
	player_connection_changed.emit(payload.duplicate(true))


func _handle_achievements_unlocked(payload: Dictionary) -> void:
	var unlocks: Variant = payload.get("unlocks", [])
	if unlocks is Array:
		for entry: Variant in unlocks:
			if entry is Dictionary:
				var ach_id := str(entry.get("achievement_id", entry.get("id", "")))
				if not ach_id.is_empty():
					_unlocked_achievements[ach_id] = entry.duplicate(true)
	var updated_badge: Variant = payload.get("updated_rarest_badge", null)
	if updated_badge is Dictionary and not updated_badge.is_empty():
		_rarest_badge = updated_badge.duplicate(true)
	_save_settings()
	achievements_unlocked.emit(payload.duplicate(true))


func _handle_heartbeat_pong(payload: Dictionary) -> void:
	_awaiting_pong = false
	_active_pong_timeout_ms = HEARTBEAT_TIMEOUT_MS
	var client_ts := int(payload.get("client_time_ms", _ping_sent_ms))
	var now_ms := Time.get_ticks_msec()
	_last_rtt_ms = maxi(0, now_ms - client_ts)
	latency_updated.emit(_last_rtt_ms)


func _handle_protocol_error(payload: Dictionary) -> void:
	var code := str(payload.get("code", ""))
	if code == "session_expired":
		_session_token = ""
		_account_id = ""
		_stop_ranked_poll_timer()
		_save_settings()
	elif code == "reconnect_token_invalid" or code == "reconnect_window_expired" or code == "table_not_found":
		if not _active_table_id.is_empty() and _latest_view.is_empty():
			_clear_active_table_state()
			_save_settings()
	elif code == "chat_cooldown_active":
		var retry_ms := int(payload.get("retry_after_ms", _chat_cooldown_ms))
		_last_chat_sent_ms = Time.get_ticks_msec() - maxi(0, _chat_cooldown_ms - retry_ms)
	protocol_error.emit(payload.duplicate(true))


func _sync_seat_connections_from_table(table: Dictionary) -> void:
	var seats: Variant = table.get("seats", [])
	if not (seats is Array):
		return
	for entry: Variant in seats:
		if not (entry is Dictionary):
			continue
		var seat := str(entry.get("seat", ""))
		var occ: Variant = entry.get("occupant", {})
		if seat.is_empty() or not (occ is Dictionary):
			continue
		var occ_type := str(occ.get("type", ""))
		if occ_type == "human":
			if bool(occ.get("connected", true)):
				_seat_connection_states[seat] = {"status": "connected"}
			elif not _seat_connection_states.has(seat):
				_seat_connection_states[seat] = {"status": "disconnected_grace", "grace_ends_ms": 0}
		elif occ_type == "ai_bot":
			if occ.get("replacing_account_id", null) != null:
				_seat_connection_states[seat] = {
					"status": "ai_takeover",
					"ai_difficulty": str(occ.get("difficulty", "medium")),
				}
			else:
				_seat_connection_states[seat] = {"status": "connected"}


func _clear_active_table_state() -> void:
	_current_table = {}
	_active_table_id = ""
	_your_seat = ""
	_reconnect_token = ""
	_turn_seq = 0
	_latest_view = {}
	_active_turn_deadline_ms = 0
	_seat_connection_states.clear()
	_muted_seats.clear()


# ------------------------------------------------------------------------------
# Persistence (`user://online_settings.cfg`)
# ------------------------------------------------------------------------------

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_server_mode = str(cfg.get_value(SECTION_SERVER, "mode", "official"))
		if _server_mode != "official" and _server_mode != "custom":
			_server_mode = "official"
		_official_url = str(cfg.get_value(SECTION_SERVER, "official_url", OFFICIAL_SERVER_URL))
		_custom_url = str(cfg.get_value(SECTION_SERVER, "custom_url", DEFAULT_CUSTOM_SERVER_URL))
		var saved_list: Variant = cfg.get_value(SECTION_SERVER, "saved_custom_servers", [])
		_saved_custom_servers.clear()
		if saved_list is Array:
			for u: Variant in saved_list:
				var s := str(u).strip_edges()
				if not s.is_empty() and not _saved_custom_servers.has(s):
					_saved_custom_servers.append(s)

		_device_fingerprint = str(cfg.get_value(SECTION_DEVICE, "device_fingerprint", ""))

		_session_server_url = str(cfg.get_value(SECTION_SESSION, "server_url", ""))
		_account_id = str(cfg.get_value(SECTION_SESSION, "account_id", ""))
		_username = str(cfg.get_value(SECTION_SESSION, "username", ""))
		_session_token = str(cfg.get_value(SECTION_SESSION, "session_token", ""))
		_active_table_id = str(cfg.get_value(SECTION_SESSION, "active_table_id", ""))
		_reconnect_token = str(cfg.get_value(SECTION_SESSION, "reconnect_token", ""))
		_your_seat = str(cfg.get_value(SECTION_SESSION, "your_seat", ""))

		var badge_raw := str(cfg.get_value(SECTION_SESSION, "rarest_badge_json", ""))
		if not badge_raw.is_empty():
			var parsed_badge: Variant = JSON.parse_string(badge_raw)
			if parsed_badge is Dictionary:
				_rarest_badge = parsed_badge

		var unlocked_raw := str(cfg.get_value(SECTION_SESSION, "unlocked_achievements_json", ""))
		if not unlocked_raw.is_empty():
			var parsed_unlocked: Variant = JSON.parse_string(unlocked_raw)
			if parsed_unlocked is Dictionary:
				_unlocked_achievements = parsed_unlocked

	if _device_fingerprint.is_empty():
		_device_fingerprint = _generate_device_fingerprint()
		_save_settings()


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)

	cfg.set_value(SECTION_SERVER, "mode", _server_mode)
	cfg.set_value(SECTION_SERVER, "official_url", _official_url)
	cfg.set_value(SECTION_SERVER, "custom_url", _custom_url)
	cfg.set_value(SECTION_SERVER, "saved_custom_servers", _saved_custom_servers)

	cfg.set_value(SECTION_DEVICE, "device_fingerprint", _device_fingerprint)

	cfg.set_value(SECTION_SESSION, "server_url", _session_server_url)
	cfg.set_value(SECTION_SESSION, "account_id", _account_id)
	cfg.set_value(SECTION_SESSION, "username", _username)
	cfg.set_value(SECTION_SESSION, "session_token", _session_token)
	cfg.set_value(SECTION_SESSION, "active_table_id", _active_table_id)
	cfg.set_value(SECTION_SESSION, "reconnect_token", _reconnect_token)
	cfg.set_value(SECTION_SESSION, "your_seat", _your_seat)
	cfg.set_value(
		SECTION_SESSION,
		"rarest_badge_json",
		JSON.stringify(_rarest_badge) if not _rarest_badge.is_empty() else "",
	)
	cfg.set_value(
		SECTION_SESSION,
		"unlocked_achievements_json",
		JSON.stringify(_unlocked_achievements) if not _unlocked_achievements.is_empty() else "",
	)

	cfg.save(SETTINGS_PATH)


func _generate_device_fingerprint() -> String:
	var crypto := Crypto.new()
	var entropy := crypto.generate_random_bytes(32)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update("libreokey-android-device-v1:".to_utf8_buffer())
	ctx.update(entropy)
	return "and_" + ctx.finish().hex_encode().substr(0, 32)
