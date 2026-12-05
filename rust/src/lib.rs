//! Godot 4 GDExtension entry point exposing `libreokey-core`, `libreokey-classic`, and
//! `libreokey-101` to the LibreOkey Android client.

pub mod bridge;
pub mod session;

use godot::prelude::*;

struct LibreOkeyAndroidExtension;

#[gdextension]
unsafe impl ExtensionLibrary for LibreOkeyAndroidExtension {}

/// Godot-accessible bridge wrapping pure-Rust `libreokey-core`, `libreokey-classic`, and
/// `libreokey-101` domain operations and live local table sessions.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct LibreOkeyBridge {
    base: Base<RefCounted>,
    session: session::TableSession,
}

#[godot_api]
impl LibreOkeyBridge {
    /// Returns the version string of the `libreokey-core` Android bridge.
    #[func]
    pub fn core_version(&self) -> GString {
        GString::from(bridge::core_version())
    }

    /// Returns the canonical Turkish Okey deck size (`106`).
    #[func]
    pub fn standard_deck_size(&self) -> i32 {
        bridge::standard_deck_size()
    }

    /// Returns the registered default Okey variant descriptors serialized as a JSON array.
    #[func]
    pub fn default_variant_descriptors_json(&self) -> GString {
        let json = bridge::default_variant_descriptors_json();
        GString::from(json.as_str())
    }

    /// Runs a deterministic initial deal preview for `variant_id` and `seed`, returning JSON.
    #[func]
    pub fn preview_deal_json(&self, variant_id: GString, seed: i64) -> GString {
        let variant = variant_id.to_string();
        let json = bridge::preview_deal_json(&variant, seed as u64);
        GString::from(json.as_str())
    }

    /// Resolves the round Okey wildcard and false-okey face from an indicator `(color, number)`.
    #[func]
    pub fn resolve_indicator_json(&self, color: GString, number: i32) -> GString {
        let color_str = color.to_string();
        let json = bridge::resolve_indicator_json(&color_str, number);
        GString::from(json.as_str())
    }

    /// Returns the Android ABIs targeted by this GDExtension (`["arm64-v8a", "armeabi-v7a"]`).
    #[func]
    pub fn target_android_abis(&self) -> PackedStringArray {
        let mut abis = PackedStringArray::new();
        for abi in bridge::target_android_abis() {
            abis.push(*abi);
        }
        abis
    }

    /// Starts a live local Klasik or 101 Okey session (Solo or 2v2 Ortili, Katlamasız or Katlamalı).
    #[func]
    pub fn start_session_json(
        &mut self,
        variant_id: GString,
        play_mode: GString,
        folding_mode: GString,
        seed: i64,
    ) -> GString {
        let variant = variant_id.to_string();
        let mode = play_mode.to_string();
        let folding = folding_mode.to_string();
        let json = self
            .session
            .start_session_json(&variant, &mode, &folding, seed as u64);
        GString::from(json.as_str())
    }

    /// Returns the active table snapshot serialized as JSON.
    #[func]
    pub fn get_table_snapshot_json(&self) -> GString {
        let json = self.session.get_table_snapshot_json();
        GString::from(json.as_str())
    }

    /// Moves or swaps a tile on the active seat's 2-row rack.
    #[func]
    pub fn move_rack_tile_json(
        &mut self,
        from_row: i32,
        from_col: i32,
        to_row: i32,
        to_col: i32,
    ) -> GString {
        let json = self
            .session
            .move_rack_tile_json(from_row, from_col, to_row, to_col);
        GString::from(json.as_str())
    }

    /// Sorts the active seat's rack (`"runs"` for Seri Diz or `"sets"` for Per Diz).
    #[func]
    pub fn sort_rack_json(&mut self, mode: GString) -> GString {
        let mode_str = mode.to_string();
        let json = self.session.sort_rack_json(&mode_str);
        GString::from(json.as_str())
    }

    /// Draws the top tile from the center stock pile for the active seat.
    #[func]
    pub fn draw_from_stock_json(&mut self) -> GString {
        let json = self.session.draw_from_stock_json();
        GString::from(json.as_str())
    }

    /// Draws the top tile from the previous seat's discard pile for the active seat.
    #[func]
    pub fn draw_from_discard_json(&mut self) -> GString {
        let json = self.session.draw_from_discard_json();
        GString::from(json.as_str())
    }

    /// Checks 101 move-guard discard risk (`işler taş` / non-winning real Okey) for `tile_id`.
    #[func]
    pub fn check_discard_guard_json(&self, tile_id: i32) -> GString {
        let json = self.session.check_discard_guard_json(tile_id);
        GString::from(json.as_str())
    }

    /// Lists all risky discard candidates currently on the active seat's rack.
    #[func]
    pub fn list_risky_discards_json(&self) -> GString {
        let json = self.session.list_risky_discards_json();
        GString::from(json.as_str())
    }

    /// Guard-aware tile discard. When `force` is `false` in 101 Okey, risky discards are blocked
    /// without mutating game state and return `blocked_by_guard: true` with the risk report.
    #[func]
    pub fn discard_tile_json(&mut self, tile_id: i32, force: bool) -> GString {
        let json = self.session.discard_tile_json(tile_id, force);
        GString::from(json.as_str())
    }

    /// Finishes a Klasik Okey round by discarding `tile_id` and revealing a valid 14-tile hand.
    #[func]
    pub fn finish_classic_round_json(&mut self, tile_id: i32) -> GString {
        let json = self.session.finish_classic_round_json(tile_id);
        GString::from(json.as_str())
    }

    /// Declares gösterge (matching indicator copy) in Klasik Okey.
    #[func]
    pub fn declare_indicator_json(&mut self) -> GString {
        let json = self.session.declare_indicator_json();
        GString::from(json.as_str())
    }

    /// Opens one or more validated 101 runs/sets from a JSON array of tile-ID arrays.
    #[func]
    pub fn open_101_series_json(&mut self, melds_json: GString) -> GString {
        let melds = melds_json.to_string();
        let json = self.session.open_101_series_json(&melds);
        GString::from(json.as_str())
    }

    /// Opens one or more validated 101 pairs from a JSON array of `[id0, id1]` pairs.
    #[func]
    pub fn open_101_pairs_json(&mut self, pairs_json: GString) -> GString {
        let pairs = pairs_json.to_string();
        let json = self.session.open_101_pairs_json(&pairs);
        GString::from(json.as_str())
    }

    /// Lays off (`işleme`) a tile onto an opened 101 table meld.
    #[func]
    pub fn lay_off_101_json(&mut self, tile_id: i32, meld_id: i32, placement: GString) -> GString {
        let placement_str = placement.to_string();
        let json = self
            .session
            .lay_off_101_json(tile_id, meld_id, &placement_str);
        GString::from(json.as_str())
    }
}
