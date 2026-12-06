extends Node
## Built-in lightweight CC0 mobile portrait catalog with localized names,
## persistent player portrait selection (`user://settings.cfg`), safe SVG texture loading,
## and distinct portrait assignment across all 4 table seats (Single-Player & Hotseat).

signal player_portrait_changed(portrait_id: String)

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "profile"
const KEY_PORTRAIT_ID := "portrait_id"
const DEFAULT_PORTRAIT_ID := "portrait_01"

const PORTRAIT_IDS := PackedStringArray([
	"portrait_01",
	"portrait_02",
	"portrait_03",
	"portrait_04",
	"portrait_05",
	"portrait_06",
	"portrait_07",
	"portrait_08",
])

const SEAT_ORDER := PackedStringArray(["south", "east", "north", "west"])

var _player_portrait_id: String = DEFAULT_PORTRAIT_ID
var _texture_cache: Dictionary = {}


func _ready() -> void:
	_load_settings()


func get_player_portrait() -> String:
	return _player_portrait_id


func set_player_portrait(portrait_id: String) -> void:
	var normalized := normalize_portrait_id(portrait_id)
	if normalized == _player_portrait_id:
		return
	_player_portrait_id = normalized
	_save_settings()
	player_portrait_changed.emit(_player_portrait_id)


func normalize_portrait_id(portrait_id: String) -> String:
	var trimmed := portrait_id.strip_edges().to_lower()
	if PORTRAIT_IDS.has(trimmed):
		return trimmed
	return DEFAULT_PORTRAIT_ID


func get_portrait_path(portrait_id: String) -> String:
	var normalized := normalize_portrait_id(portrait_id)
	return "res://assets/portraits/%s.svg" % normalized


func get_portrait_name(portrait_id: String) -> String:
	var normalized := normalize_portrait_id(portrait_id)
	return tr("portrait." + normalized)


func get_all_portraits() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for pid: String in PORTRAIT_IDS:
		items.append({
			"id": pid,
			"name": get_portrait_name(pid),
			"path": get_portrait_path(pid),
			"texture": get_portrait_texture(pid),
		})
	return items


func get_next_portrait_id(current_id: String, step: int = 1) -> String:
	var normalized := normalize_portrait_id(current_id)
	var idx := PORTRAIT_IDS.find(normalized)
	if idx < 0:
		idx = 0
	var count := PORTRAIT_IDS.size()
	var next_idx := (idx + step) % count
	if next_idx < 0:
		next_idx += count
	return PORTRAIT_IDS[next_idx]


## Returns a cached `Texture2D` for `portrait_id`, supporting both imported resources
## and direct runtime SVG decoding on fresh unimported checkouts.
func get_portrait_texture(portrait_id: String) -> Texture2D:
	var normalized := normalize_portrait_id(portrait_id)
	if _texture_cache.has(normalized):
		return _texture_cache[normalized] as Texture2D

	var path := get_portrait_path(normalized)
	var tex: Texture2D = null

	if ResourceLoader.exists(path):
		var loaded := load(path)
		if loaded is Texture2D:
			tex = loaded

	if tex == null and FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var img := Image.new()
			if img.load_svg_from_buffer(bytes, 2.0) == OK:
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_texture_cache[normalized] = tex
	return tex


## Assigns 4 distinct portrait IDs across `south`, `east`, `north`, and `west`.
## Uses `custom_seat_portraits` when supplied (e.g. Hotseat setup) and fills any
## missing or duplicate seats deterministically without repeating portraits.
func assign_table_portraits(custom_seat_portraits: Dictionary = {}) -> Dictionary:
	var assigned: Dictionary = {}
	var used: Dictionary = {}

	# Honor explicit valid selections first (South defaults to saved player portrait).
	for seat_key: String in SEAT_ORDER:
		var candidate := ""
		if custom_seat_portraits.has(seat_key):
			candidate = str(custom_seat_portraits.get(seat_key, ""))
		elif seat_key == "south":
			candidate = _player_portrait_id

		if not candidate.is_empty():
			var normalized := normalize_portrait_id(candidate)
			if not used.has(normalized):
				assigned[seat_key] = normalized
				used[normalized] = true

	# Assign distinct remaining portraits deterministically using a well-spaced stride.
	var base_idx := maxi(0, PORTRAIT_IDS.find(_player_portrait_id))
	var cursor := (base_idx + 2) % PORTRAIT_IDS.size()
	for seat_key: String in SEAT_ORDER:
		if assigned.has(seat_key):
			continue
		for _attempt in range(PORTRAIT_IDS.size()):
			var pid := PORTRAIT_IDS[cursor]
			cursor = (cursor + 1) % PORTRAIT_IDS.size()
			if not used.has(pid):
				assigned[seat_key] = pid
				used[pid] = true
				break

	return assigned


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved := str(cfg.get_value(SETTINGS_SECTION, KEY_PORTRAIT_ID, DEFAULT_PORTRAIT_ID))
		_player_portrait_id = normalize_portrait_id(saved)
	else:
		_player_portrait_id = DEFAULT_PORTRAIT_ID


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SETTINGS_SECTION, KEY_PORTRAIT_ID, _player_portrait_id)
	cfg.save(SETTINGS_PATH)
