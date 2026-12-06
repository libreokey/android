extends Node
## Lightweight pooled Ogg Vorbis mobile SFX manager.
## Persists `sfx_muted` and `sfx_volume` in `user://settings.cfg` and loads all 8 CC0
## `.ogg` streams safely via Godot ResourceLoader or `AudioStreamOggVorbis.load_from_file`.

signal audio_settings_changed(muted: bool, volume: float)

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "audio"
const KEY_MUTED := "sfx_muted"
const KEY_VOLUME := "sfx_volume"

const POOL_SIZE := 6
const DEFAULT_VOLUME := 0.85

const SFX_PATHS := {
	"tile_select": "res://assets/audio/tile_select.ogg",
	"tile_draw": "res://assets/audio/tile_draw.ogg",
	"tile_discard": "res://assets/audio/tile_discard.ogg",
	"tile_sort": "res://assets/audio/tile_sort.ogg",
	"meld_open": "res://assets/audio/meld_open.ogg",
	"guard_warn": "res://assets/audio/guard_warn.ogg",
	"indicator_declare": "res://assets/audio/indicator_declare.ogg",
	"round_win": "res://assets/audio/round_win.ogg",
}

var _muted: bool = false
var _volume: float = DEFAULT_VOLUME
var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player_idx: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_load_settings()
	_build_player_pool()
	_preload_streams()


func is_muted() -> bool:
	return _muted


func is_enabled() -> bool:
	return not _muted


func set_muted(muted: bool) -> void:
	if _muted == muted:
		return
	_muted = muted
	_save_settings()
	if _muted:
		stop_all()
	audio_settings_changed.emit(_muted, _volume)


func set_enabled(enabled: bool) -> void:
	set_muted(not enabled)


func toggle_muted() -> void:
	set_muted(not _muted)


func get_volume() -> float:
	return _volume


func set_volume(volume: float) -> void:
	var clamped := clampf(volume, 0.0, 1.0)
	if is_equal_approx(_volume, clamped):
		return
	_volume = clamped
	_save_settings()
	_apply_volume_to_pool()
	audio_settings_changed.emit(_muted, _volume)


func stop_all() -> void:
	for player: AudioStreamPlayer in _players:
		if player != null and player.playing:
			player.stop()


## Plays a named SFX (`tile_select`, `tile_draw`, `tile_discard`, `tile_sort`,
## `meld_open`, `guard_warn`, `indicator_declare`, `round_win`) from the player pool.
func play(sfx_name: String, pitch_jitter: float = 0.025, volume_scale: float = 1.0) -> void:
	if _muted or _volume <= 0.001 or _players.is_empty():
		return
	var stream := _get_or_load_stream(sfx_name)
	if stream == null:
		return

	var player := _acquire_player()
	if player == null:
		return

	player.stream = stream
	var effective_linear := clampf(_volume * volume_scale, 0.001, 1.0)
	player.volume_db = linear_to_db(effective_linear)
	if pitch_jitter > 0.0:
		player.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	else:
		player.pitch_scale = 1.0
	player.play()


func play_select() -> void:
	play("tile_select", 0.03, 0.85)


func play_draw() -> void:
	play("tile_draw", 0.025, 0.95)


func play_discard() -> void:
	play("tile_discard", 0.025, 1.0)


func play_sort() -> void:
	play("tile_sort", 0.015, 0.92)


func play_meld_open() -> void:
	play("meld_open", 0.01, 1.0)


func play_guard_warn() -> void:
	play("guard_warn", 0.0, 1.0)


func play_indicator_declare() -> void:
	play("indicator_declare", 0.0, 1.0)


func play_round_win() -> void:
	play("round_win", 0.0, 1.0)


func _build_player_pool() -> void:
	for idx in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % idx
		player.bus = &"Master"
		player.volume_db = linear_to_db(maxf(_volume, 0.001))
		add_child(player)
		_players.append(player)


func _apply_volume_to_pool() -> void:
	var db := linear_to_db(maxf(_volume, 0.001))
	for player: AudioStreamPlayer in _players:
		if player != null:
			player.volume_db = db


func _acquire_player() -> AudioStreamPlayer:
	for player: AudioStreamPlayer in _players:
		if player != null and not player.playing:
			return player
	var chosen := _players[_next_player_idx % _players.size()]
	_next_player_idx = (_next_player_idx + 1) % _players.size()
	return chosen


func _preload_streams() -> void:
	for key: String in SFX_PATHS.keys():
		_get_or_load_stream(key)


func _get_or_load_stream(sfx_name: String) -> AudioStream:
	if _streams.has(sfx_name):
		return _streams[sfx_name] as AudioStream
	if not SFX_PATHS.has(sfx_name):
		return null

	var path: String = SFX_PATHS[sfx_name]
	var stream: AudioStream = null

	if ResourceLoader.exists(path):
		var res := load(path)
		if res is AudioStream:
			stream = res

	if stream == null and FileAccess.file_exists(path):
		stream = AudioStreamOggVorbis.load_from_file(path)
		if stream == null:
			var raw_bytes := FileAccess.get_file_as_bytes(path)
			if not raw_bytes.is_empty():
				stream = AudioStreamOggVorbis.load_from_buffer(raw_bytes)

	if stream != null:
		_streams[sfx_name] = stream
	return stream


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_muted = bool(cfg.get_value(SETTINGS_SECTION, KEY_MUTED, false))
		_volume = clampf(float(cfg.get_value(SETTINGS_SECTION, KEY_VOLUME, DEFAULT_VOLUME)), 0.0, 1.0)
	else:
		_muted = false
		_volume = DEFAULT_VOLUME


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SETTINGS_SECTION, KEY_MUTED, _muted)
	cfg.set_value(SETTINGS_SECTION, KEY_VOLUME, _volume)
	cfg.save(SETTINGS_PATH)
