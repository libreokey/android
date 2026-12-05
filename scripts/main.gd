extends Control
## Main mobile shell scene demonstrating safe-area insets, >=48dp touch controls,
## TR+EN runtime localization, eye-friendly / colorblind tile palettes, and LibreOkeyBridge diagnostics.

const PREVIEW_TILES := [
	{"kind": "numbered", "color": "red", "number": 7},
	{"kind": "numbered", "color": "yellow", "number": 13},
	{"kind": "numbered", "color": "blue", "number": 1},
	{"kind": "numbered", "color": "black", "number": 10},
	{"kind": "false_okey", "color": "yellow", "number": 0},
]

const VARIANT_CYCLE := ["classic", "okey101"]

@onready var safe_area_container: MarginContainer = $SafeAreaContainer
@onready var app_title_label: Label = $SafeAreaContainer/RootVBox/HeaderPanel/HeaderRow/BrandTitles/AppTitleLabel
@onready var app_subtitle_label: Label = $SafeAreaContainer/RootVBox/HeaderPanel/HeaderRow/BrandTitles/AppSubtitleLabel
@onready var lang_tr_button: Button = $SafeAreaContainer/RootVBox/HeaderPanel/HeaderRow/ControlsRow/LangTrButton
@onready var lang_en_button: Button = $SafeAreaContainer/RootVBox/HeaderPanel/HeaderRow/ControlsRow/LangEnButton
@onready var colorblind_toggle: CheckButton = $SafeAreaContainer/RootVBox/HeaderPanel/HeaderRow/ControlsRow/ColorblindToggle

@onready var tile_preview_title_label: Label = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TableHeaderRow/TilePreviewTitleLabel
@onready var palette_mode_label: Label = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TableHeaderRow/PaletteModeLabel
@onready var tile_preview_hint_label: Label = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TilePreviewHintLabel
@onready var tile_preview_row: HBoxContainer = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TilePreviewRow
@onready var indicator_demo_label: Label = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/IndicatorDemoLabel
@onready var switch_variant_button: Button = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TableActionsRow/SwitchVariantButton
@onready var refresh_deal_button: Button = $SafeAreaContainer/RootVBox/ContentRow/TablePanel/TableVBox/TableActionsRow/RefreshDealButton

@onready var bridge_title_label: Label = $SafeAreaContainer/RootVBox/ContentRow/BridgePanel/BridgeVBox/BridgeTitleLabel
@onready var bridge_status_label: Label = $SafeAreaContainer/RootVBox/ContentRow/BridgePanel/BridgeVBox/BridgeStatusLabel
@onready var bridge_details_label: RichTextLabel = $SafeAreaContainer/RootVBox/ContentRow/BridgePanel/BridgeVBox/BridgeDetailsLabel
@onready var footer_label: Label = $SafeAreaContainer/RootVBox/FooterLabel

var _bridge: Object = null
var _variant_index: int = 0
var _deal_seed: int = 42


func _ready() -> void:
	_init_bridge()
	_apply_touch_target_minimums()
	_apply_safe_area()

	lang_tr_button.pressed.connect(func() -> void: I18nManager.set_locale("tr"))
	lang_en_button.pressed.connect(func() -> void: I18nManager.set_locale("en"))
	colorblind_toggle.toggled.connect(func(pressed: bool) -> void: ThemeManager.set_colorblind_mode(pressed))
	switch_variant_button.pressed.connect(_on_switch_variant_pressed)
	refresh_deal_button.pressed.connect(_on_refresh_deal_pressed)

	I18nManager.locale_changed.connect(_on_locale_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)

	colorblind_toggle.set_pressed_no_signal(ThemeManager.is_colorblind_mode())
	_refresh_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_safe_area()


func _init_bridge() -> void:
	if ClassDB.class_exists(&"LibreOkeyBridge"):
		_bridge = ClassDB.instantiate(&"LibreOkeyBridge")


func _apply_safe_area() -> void:
	ThemeManager.apply_safe_area_margins(safe_area_container, 16)


func _apply_touch_target_minimums() -> void:
	var min_px := float(ThemeManager.min_touch_target_px())
	for button: Control in [lang_tr_button, lang_en_button, colorblind_toggle, switch_variant_button, refresh_deal_button]:
		button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, min_px)


func _on_locale_changed(_locale: String) -> void:
	_refresh_all()


func _on_theme_changed(enabled: bool) -> void:
	colorblind_toggle.set_pressed_no_signal(enabled)
	_refresh_palette_and_tiles()


func _on_switch_variant_pressed() -> void:
	_variant_index = (_variant_index + 1) % VARIANT_CYCLE.size()
	_refresh_bridge_readout()


func _on_refresh_deal_pressed() -> void:
	_deal_seed += 1
	_refresh_bridge_readout()


func _refresh_all() -> void:
	_refresh_translations()
	_refresh_palette_and_tiles()
	_refresh_bridge_readout()


func _refresh_translations() -> void:
	app_title_label.text = tr("app.title")
	app_subtitle_label.text = tr("app.subtitle")
	lang_tr_button.text = tr("ui.lang_tr")
	lang_en_button.text = tr("ui.lang_en")
	lang_tr_button.set_pressed_no_signal(I18nManager.get_locale() == "tr")
	lang_en_button.set_pressed_no_signal(I18nManager.get_locale() == "en")

	colorblind_toggle.text = tr("ui.colorblind_mode")
	tile_preview_title_label.text = tr("ui.tile_preview_title")
	tile_preview_hint_label.text = tr("ui.tile_preview_hint")
	switch_variant_button.text = tr("ui.switch_variant_button")
	refresh_deal_button.text = tr("ui.preview_deal_button")
	bridge_title_label.text = tr("ui.bridge_title")
	footer_label.text = tr("ui.touch_budget_note")


func _refresh_palette_and_tiles() -> void:
	palette_mode_label.text = tr("ui.colorblind_on") if ThemeManager.is_colorblind_mode() else tr("ui.colorblind_off")

	for child in tile_preview_row.get_children():
		child.queue_free()

	for spec: Dictionary in PREVIEW_TILES:
		tile_preview_row.add_child(_build_tile_card(spec))


func _build_tile_card(spec: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(96, 132)
	card.add_theme_stylebox_override("panel", ThemeManager.make_tile_stylebox())

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var kind := str(spec.get("kind", "numbered"))
	var color_key := str(spec.get("color", "black"))
	var ink_color := ThemeManager.get_tile_color(color_key)
	var symbol := ThemeManager.get_tile_symbol(color_key)

	var marker_label := Label.new()
	marker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker_label.add_theme_font_size_override("font_size", 16)
	marker_label.add_theme_color_override("font_color", ink_color)
	marker_label.text = symbol if not symbol.is_empty() else " "
	vbox.add_child(marker_label)

	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 32 if kind == "numbered" else 16)
	value_label.add_theme_color_override("font_color", ink_color)
	value_label.text = str(spec.get("number", 0)) if kind == "numbered" else tr("tile.okey_badge")
	vbox.add_child(value_label)

	var caption_label := Label.new()
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.add_theme_font_size_override("font_size", 12)
	caption_label.add_theme_color_override("font_color", ThemeManager.UI_SURFACE_ELEVATED)
	caption_label.text = tr("tile.color." + color_key) if kind == "numbered" else tr("tile.false_okey")
	vbox.add_child(caption_label)

	return card


func _refresh_bridge_readout() -> void:
	if _bridge == null:
		bridge_status_label.text = tr("ui.bridge_unavailable")
		bridge_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_WARN)
		indicator_demo_label.text = "%s: %s 13 -> %s 1" % [
			tr("ui.indicator_demo_label"),
			tr("tile.color.yellow"),
			tr("tile.color.yellow"),
		]
		bridge_details_label.text = (
			"%s: %s\n%s: arm64-v8a, armeabi-v7a"
			% [
				tr("ui.bridge_deck_label"),
				"106 " + tr("ui.bridge_tiles_unit"),
				tr("ui.bridge_abis_label"),
			]
		)
		return

	bridge_status_label.text = tr("ui.bridge_connected")
	bridge_status_label.add_theme_color_override("font_color", ThemeManager.ACCENT_OK)

	var version := str(_bridge.call("core_version"))
	var deck_size := int(_bridge.call("standard_deck_size"))
	var abis: PackedStringArray = _bridge.call("target_android_abis")
	var variants_raw := str(_bridge.call("default_variant_descriptors_json"))
	var indicator_raw := str(_bridge.call("resolve_indicator_json", "yellow", 13))
	var current_variant: String = VARIANT_CYCLE[_variant_index]
	var deal_raw := str(_bridge.call("preview_deal_json", current_variant, _deal_seed))

	var indicator_data: Variant = JSON.parse_string(indicator_raw)
	if indicator_data is Dictionary and bool(indicator_data.get("ok", false)):
		var ind: Dictionary = indicator_data["indicator"]
		var okey: Dictionary = indicator_data["okey_face"]
		indicator_demo_label.text = "%s: %s %d -> %s %d" % [
			tr("ui.indicator_demo_label"),
			_format_color_name(str(ind.get("color", ""))),
			int(ind.get("number", 0)),
			_format_color_name(str(okey.get("color", ""))),
			int(okey.get("number", 0)),
		]

	var lines: PackedStringArray = []
	lines.append("%s: v%s" % [tr("ui.bridge_version_label"), version])
	lines.append("%s: %d %s" % [tr("ui.bridge_deck_label"), deck_size, tr("ui.bridge_tiles_unit")])
	lines.append("%s: %s" % [tr("ui.bridge_abis_label"), ", ".join(abis)])

	var variants_data: Variant = JSON.parse_string(variants_raw)
	if variants_data is Array:
		var variant_names: PackedStringArray = []
		for entry: Variant in variants_data:
			if entry is Dictionary:
				var name_key := str(entry.get("name_key", entry.get("id", "")))
				variant_names.append(tr(name_key))
		lines.append("%s (%d): %s" % [tr("ui.bridge_variants_label"), variants_data.size(), ", ".join(variant_names)])

	var deal_data: Variant = JSON.parse_string(deal_raw)
	if deal_data is Dictionary and bool(deal_data.get("ok", false)):
		var ind: Dictionary = deal_data["indicator"]
		var okey: Dictionary = deal_data["okey_face"]
		var remaining := int(deal_data.get("remaining_deck", 0))
		var counts: Array = deal_data.get("hand_counts", [])
		lines.append("")
		lines.append("%s [%s | seed=%d]" % [
			tr("ui.bridge_deal_label"),
			tr("variant." + current_variant + ".name"),
			_deal_seed,
		])
		lines.append("  • %s: %s %d -> %s %d" % [
			tr("ui.indicator_demo_label"),
			_format_color_name(str(ind.get("color", ""))),
			int(ind.get("number", 0)),
			_format_color_name(str(okey.get("color", ""))),
			int(okey.get("number", 0)),
		])
		lines.append("  • %s: %d %s | %s" % [
			tr("ui.bridge_remaining_label"),
			remaining,
			tr("ui.bridge_tiles_unit"),
			str(counts),
		])

	bridge_details_label.text = "\n".join(lines)


func _format_color_name(color_key: String) -> String:
	var localized := tr("tile.color." + color_key)
	var sym := ThemeManager.get_tile_symbol(color_key)
	return "%s %s" % [sym, localized] if not sym.is_empty() else localized
