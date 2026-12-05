extends Node
## Runtime TR (default) + EN internationalization manager backed by Godot TranslationServer.

signal locale_changed(locale: String)

const DEFAULT_LOCALE := "tr"
const SUPPORTED_LOCALES := PackedStringArray(["tr", "en"])
const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "i18n"
const KEY_LOCALE := "locale"
const TRANSLATIONS_CSV_PATH := "res://assets/i18n/translations.csv"

var _current_locale: String = DEFAULT_LOCALE


func _ready() -> void:
	_load_csv_translations()
	_load_saved_locale()
	TranslationServer.set_locale(_current_locale)


func get_locale() -> String:
	return _current_locale


func set_locale(locale: String) -> void:
	var normalized := _normalize_locale(locale)
	if not SUPPORTED_LOCALES.has(normalized):
		normalized = DEFAULT_LOCALE
	var changed := normalized != _current_locale
	_current_locale = normalized
	TranslationServer.set_locale(_current_locale)
	_save_locale()
	if changed:
		locale_changed.emit(_current_locale)


func toggle_locale() -> void:
	set_locale("en" if _current_locale == "tr" else "tr")


func _normalize_locale(locale: String) -> String:
	var trimmed := locale.strip_edges().to_lower()
	if trimmed.begins_with("tr"):
		return "tr"
	if trimmed.begins_with("en"):
		return "en"
	return DEFAULT_LOCALE


func _load_saved_locale() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved := str(cfg.get_value(SETTINGS_SECTION, KEY_LOCALE, DEFAULT_LOCALE))
		_current_locale = _normalize_locale(saved)
	else:
		_current_locale = DEFAULT_LOCALE


func _save_locale() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value(SETTINGS_SECTION, KEY_LOCALE, _current_locale)
	cfg.save(SETTINGS_PATH)


## Loads `res://assets/i18n/translations.csv` into Godot TranslationServer so translations work
## immediately on fresh checkouts even before the Godot editor generates `.translation` binaries.
func _load_csv_translations() -> void:
	if not FileAccess.file_exists(TRANSLATIONS_CSV_PATH):
		push_warning("I18nManager: translation table missing at %s" % TRANSLATIONS_CSV_PATH)
		return

	var file := FileAccess.open(TRANSLATIONS_CSV_PATH, FileAccess.READ)
	if file == null:
		push_warning("I18nManager: unable to open %s" % TRANSLATIONS_CSV_PATH)
		return

	var header := file.get_csv_line()
	if header.size() < 2:
		return

	var translations: Dictionary = {}
	for col in range(1, header.size()):
		var locale_code := header[col].strip_edges().to_lower()
		if locale_code.is_empty():
			continue
		var translation := Translation.new()
		translation.locale = locale_code
		translations[col] = translation

	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.is_empty():
			continue
		var key := row[0].strip_edges()
		if key.is_empty():
			continue
		for col in translations.keys():
			if col < row.size():
				var translation: Translation = translations[col]
				translation.add_message(key, row[col])

	for translation: Translation in translations.values():
		TranslationServer.add_translation(translation)
