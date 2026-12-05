//! Pure-Rust bridge logic connecting `libreokey-core` domain primitives to JSON/primitive
//! payloads suitable for Godot 4 GDScript consumers.
//!
//! Keeping this module independent of Godot FFI runtime types allows full unit testing on host
//! targets via `cargo test` without launching a Godot engine instance.

use libreokey_core::{
    Deck, DeckSpec, EffectiveTile, HandSpec, Indicator, PlayMode, STANDARD_DECK_SIZE, Seat,
    SeededRng, Tile, TileColor, TileFace, TileId, TileKind, TileNumber, VariantDescriptor,
    VariantId, VariantRegistry,
};
use serde::Serialize;

/// Android ABIs targeted by LibreOkey's mobile GDExtension builds.
pub const TARGET_ANDROID_ABIS: [&str; 2] = ["arm64-v8a", "armeabi-v7a"];

/// Version string reported by the Android core bridge.
pub const BRIDGE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Returns the version string of the `libreokey-core` GDExtension bridge.
pub fn core_version() -> &'static str {
    BRIDGE_VERSION
}

/// Returns the canonical Turkish Okey deck size (`106`) from `libreokey-core`.
pub fn standard_deck_size() -> i32 {
    i32::try_from(STANDARD_DECK_SIZE).expect("standard deck size fits in i32")
}

/// Returns the supported Android ABI identifiers (`arm64-v8a`, `armeabi-v7a`).
pub fn target_android_abis() -> &'static [&'static str] {
    &TARGET_ANDROID_ABIS
}

/// Builds the default [`VariantRegistry`] containing Klasik (Düz) Okey and 101 Okey descriptors.
pub fn default_variant_registry() -> VariantRegistry {
    let mut registry = VariantRegistry::new();

    registry
        .register(VariantDescriptor {
            id: VariantId::new(VariantId::CLASSIC).expect("valid classic variant id"),
            name_key: "variant.classic.name".to_string(),
            description_key: "variant.classic.description".to_string(),
            supported_modes: vec![PlayMode::Solo, PlayMode::Partnership],
            deck_spec: DeckSpec::standard_106(),
            hand_spec: HandSpec::classic(),
        })
        .expect("classic variant descriptor is valid");

    registry
        .register(VariantDescriptor {
            id: VariantId::new(VariantId::OKEY_101).expect("valid okey101 variant id"),
            name_key: "variant.okey101.name".to_string(),
            description_key: "variant.okey101.description".to_string(),
            supported_modes: vec![PlayMode::Solo, PlayMode::Partnership],
            deck_spec: DeckSpec::standard_106(),
            hand_spec: HandSpec::okey_101(),
        })
        .expect("okey101 variant descriptor is valid");

    registry
}

/// Serializes the registered default [`VariantDescriptor`]s to JSON.
pub fn default_variant_descriptors_json() -> String {
    let registry = default_variant_registry();
    let descriptors: Vec<&VariantDescriptor> = registry.list().collect();
    serde_json::to_string(&descriptors).expect("variant descriptors are always JSON-serializable")
}

#[derive(Debug, Serialize)]
struct ErrorPayload {
    ok: bool,
    error: String,
}

#[derive(Debug, Serialize)]
struct TilePreviewDto {
    id: u8,
    kind: &'static str,
    color: Option<TileColor>,
    number: Option<u8>,
    is_real_okey: bool,
    is_false_okey: bool,
    effective: EffectiveTile,
}

impl TilePreviewDto {
    fn from_tile(tile: &Tile, indicator: &Indicator) -> Self {
        let (kind, color, number) = match tile.kind() {
            TileKind::Numbered(face) => ("numbered", Some(face.color), Some(face.number.value())),
            TileKind::FalseOkey => ("false_okey", None, None),
        };
        Self {
            id: tile.id().value(),
            kind,
            color,
            number,
            is_real_okey: indicator.is_real_okey(tile),
            is_false_okey: indicator.is_false_okey(tile),
            effective: indicator.effective_tile(tile),
        }
    }
}

#[derive(Debug, Serialize)]
struct DealPreviewResponse {
    ok: bool,
    variant_id: String,
    seed: u64,
    starting_seat: Seat,
    indicator: TileFace,
    okey_face: TileFace,
    remaining_deck: usize,
    hand_counts: [usize; 4],
    south_hand: Vec<TilePreviewDto>,
}

/// Runs a deterministic initial deal preview for `variant_id` using `seed` and returns JSON.
///
/// If `variant_id` is not registered, returns `{"ok":false,"error":"..."}`.
pub fn preview_deal_json(variant_id: &str, seed: u64) -> String {
    let registry = default_variant_registry();
    let Some(descriptor) = registry.get(variant_id) else {
        return serialize_error(format!("unknown variant id '{variant_id}'"));
    };

    let mut deck = match Deck::from_spec(descriptor.deck_spec) {
        Ok(deck) => deck,
        Err(err) => return serialize_error(err.to_string()),
    };

    let mut rng = SeededRng::from_u64(seed);
    deck.shuffle(&mut rng);

    let deal = match deck.deal_initial(descriptor.hand_spec, Seat::South, &mut rng) {
        Ok(deal) => deal,
        Err(err) => return serialize_error(err.to_string()),
    };

    let hand_counts = [
        deal.hand(Seat::South).len(),
        deal.hand(Seat::East).len(),
        deal.hand(Seat::North).len(),
        deal.hand(Seat::West).len(),
    ];

    let south_hand = deal
        .hand(Seat::South)
        .iter()
        .map(|tile| TilePreviewDto::from_tile(tile, &deal.indicator))
        .collect();

    let payload = DealPreviewResponse {
        ok: true,
        variant_id: descriptor.id.as_str().to_string(),
        seed,
        starting_seat: deal.starting_seat,
        indicator: deal.indicator.face(),
        okey_face: deal.indicator.okey_face(),
        remaining_deck: deck.remaining(),
        hand_counts,
        south_hand,
    };

    serde_json::to_string(&payload).expect("deal preview payload is always JSON-serializable")
}

#[derive(Debug, Serialize)]
struct IndicatorResolutionResponse {
    ok: bool,
    indicator: TileFace,
    okey_face: TileFace,
    false_okey_effective: EffectiveTile,
}

/// Parses an indicator `(color, number)` pair and returns the derived Okey wildcard and
/// false-okey resolution as JSON.
///
/// Accepts case-insensitive color strings (`"red"`, `"yellow"`, `"blue"`, `"black"`) and
/// numbers in `1..=13`.
pub fn resolve_indicator_json(color: &str, number: i32) -> String {
    let Some(tile_color) = parse_tile_color(color) else {
        return serialize_error(format!(
            "invalid tile color '{color}': expected red, yellow, blue, or black"
        ));
    };

    let Ok(raw_number) = u8::try_from(number) else {
        return serialize_error(format!("invalid tile number {number}: expected 1..=13"));
    };

    let tile_number = match TileNumber::new(raw_number) {
        Ok(valid) => valid,
        Err(err) => return serialize_error(err.to_string()),
    };

    let indicator_tile = Tile::numbered(TileId(0), tile_color, tile_number);
    let indicator = Indicator::new(indicator_tile).expect("numbered tile is a valid indicator");
    let false_okey_tile = Tile::false_okey(TileId(104));

    let payload = IndicatorResolutionResponse {
        ok: true,
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        false_okey_effective: indicator.effective_tile(&false_okey_tile),
    };

    serde_json::to_string(&payload).expect("indicator resolution is always JSON-serializable")
}

fn parse_tile_color(raw: &str) -> Option<TileColor> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "red" => Some(TileColor::Red),
        "yellow" => Some(TileColor::Yellow),
        "blue" => Some(TileColor::Blue),
        "black" => Some(TileColor::Black),
        _ => None,
    }
}

fn serialize_error(message: String) -> String {
    serde_json::to_string(&ErrorPayload {
        ok: false,
        error: message,
    })
    .expect("error payload is always JSON-serializable")
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use super::*;

    #[test]
    fn core_version_and_deck_size_match_constants() {
        assert_eq!(core_version(), env!("CARGO_PKG_VERSION"));
        assert!(!core_version().is_empty());
        assert_eq!(standard_deck_size(), 106);
        assert_eq!(target_android_abis(), &["arm64-v8a", "armeabi-v7a"]);
    }

    #[test]
    fn default_variant_descriptors_include_classic_and_okey101() {
        let json = default_variant_descriptors_json();
        let parsed: Value = serde_json::from_str(&json).expect("valid json");
        let list = parsed.as_array().expect("descriptor array");
        assert_eq!(list.len(), 2);

        let ids: Vec<&str> = list
            .iter()
            .filter_map(|item| item.get("id").and_then(Value::as_str))
            .collect();
        assert_eq!(ids, vec!["classic", "okey101"]);

        assert_eq!(list[0]["hand_spec"]["starting_seat_tiles"], 15);
        assert_eq!(list[0]["hand_spec"]["other_seat_tiles"], 14);
        assert_eq!(list[1]["hand_spec"]["starting_seat_tiles"], 22);
        assert_eq!(list[1]["hand_spec"]["other_seat_tiles"], 21);
    }

    #[test]
    fn preview_deal_is_deterministic_and_conserves_106_tiles() {
        let classic_a = preview_deal_json("classic", 42);
        let classic_b = preview_deal_json("classic", 42);
        assert_eq!(
            classic_a, classic_b,
            "identical seeds must produce identical deals"
        );

        let parsed: Value = serde_json::from_str(&classic_a).expect("valid json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["variant_id"], "classic");
        assert_eq!(parsed["starting_seat"], "south");
        assert_eq!(parsed["hand_counts"], serde_json::json!([15, 14, 14, 14]));
        assert_eq!(parsed["south_hand"].as_array().unwrap().len(), 15);
        // 106 - 1 indicator - (15 + 14*3) = 48
        assert_eq!(parsed["remaining_deck"], 48);

        let okey101 = preview_deal_json("okey101", 101);
        let parsed_101: Value = serde_json::from_str(&okey101).expect("valid json");
        assert_eq!(parsed_101["ok"], true);
        assert_eq!(
            parsed_101["hand_counts"],
            serde_json::json!([22, 21, 21, 21])
        );
        // 106 - 1 indicator - (22 + 21*3) = 20
        assert_eq!(parsed_101["remaining_deck"], 20);
    }

    #[test]
    fn preview_deal_rejects_unknown_variant() {
        let json = preview_deal_json("nonexistent", 1);
        let parsed: Value = serde_json::from_str(&json).expect("valid json");
        assert_eq!(parsed["ok"], false);
        assert!(
            parsed["error"]
                .as_str()
                .expect("error message")
                .contains("nonexistent")
        );
    }

    #[test]
    fn resolve_indicator_handles_cyclic_wrap_and_validation() {
        let wrapped = resolve_indicator_json("Yellow", 13);
        let parsed: Value = serde_json::from_str(&wrapped).expect("valid json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["indicator"]["color"], "yellow");
        assert_eq!(parsed["indicator"]["number"], 13);
        assert_eq!(parsed["okey_face"]["color"], "yellow");
        assert_eq!(parsed["okey_face"]["number"], 1);
        assert_eq!(parsed["false_okey_effective"]["effective"], "fixed");
        assert_eq!(parsed["false_okey_effective"]["color"], "yellow");
        assert_eq!(parsed["false_okey_effective"]["number"], 1);

        let bad_color = resolve_indicator_json("purple", 5);
        let parsed_bad_color: Value = serde_json::from_str(&bad_color).expect("valid json");
        assert_eq!(parsed_bad_color["ok"], false);

        let bad_number = resolve_indicator_json("red", 14);
        let parsed_bad_number: Value = serde_json::from_str(&bad_number).expect("valid json");
        assert_eq!(parsed_bad_number["ok"], false);

        let negative = resolve_indicator_json("blue", -1);
        let parsed_negative: Value = serde_json::from_str(&negative).expect("valid json");
        assert_eq!(parsed_negative["ok"], false);
    }
}
