extends Node
## Lightweight tactile haptic feedback controller for critical mobile Okey actions.
## Persists `haptics_enabled` (default `true`) in `user://settings.cfg`.

signal haptics_changed(enabled: bool)

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "feedback"
const KEY_HAPTICS_ENABLED := "haptics_enabled"

## Light tap confirmation when selecting or elevating a tile on the rack.
const PULSE_SELECT_MS := 12
## Medium tactile confirmation when committing a tile discard.
const PULSE_DISCARD_MS := 25
## Strong alert pulse when the 101 move guard warns or blocks a risky (+101) discard.
const PULSE_GUARD_MS := 45
## Secondary pulse duration for the double-pulse 101 guard warning.
const PULSE_GUARD_FOLLOWUP_MS := 30
const PULSE_GUARD_GAP_SEC := 0.08
## Celebratory pulse when opening a meld, declaring gösterge, or winning a round.
const PULSE_CELEBRATION_MS := 60

var _enabled: bool = true


func _ready() -> void:
	_load_settings()


func is_enabled() -> bool:
	return _enabled


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	_save_settings()
	haptics_changed.emit(_enabled)


func toggle() -> void:
	set_enabled(not _enabled)


## Light haptic pulse (12ms) on tile selection or rack tap.
func pulse_select() -> void:
	pulse_ms(PULSE_SELECT_MS)


## Medium haptic pulse (25ms) on explicit discard confirmation.
func pulse_discard_confirm() -> void:
	pulse_ms(PULSE_DISCARD_MS)


## Strong double haptic pulse (45ms + 30ms) on 101 move-guard warning or block.
func pulse_guard_warning() -> void:
	if not _enabled:
		return
	Input.vibrate_handheld(PULSE_GUARD_MS)
	if is_inside_tree():
		var timer := get_tree().create_timer(PULSE_GUARD_GAP_SEC)
		timer.timeout.connect(_pulse_guard_followup, CONNECT_ONE_SHOT)


## Celebratory haptic pulse (60ms) on round win, gösterge, or opening melds.
func pulse_celebration() -> void:
	pulse_ms(PULSE_CELEBRATION_MS)


## Fires a handheld vibration of `duration_ms` if haptics are enabled.
func pulse_ms(duration_ms: int) -> void:
	if not _enabled or duration_ms <= 0:
		return
	Input.vibrate_handheld(duration_ms)


func _pulse_guard_followup() -> void:
	if _enabled:
		Input.vibrate_handheld(PULSE_GUARD_FOLLOWUP_MS)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_enabled = bool(cfg.get_value(SETTINGS_SECTION, KEY_HAPTICS_ENABLED, true))
	else:
		_enabled = true


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SETTINGS_SECTION, KEY_HAPTICS_ENABLED, _enabled)
	cfg.save(SETTINGS_PATH)
