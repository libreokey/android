//! Godot 4 GDExtension entry point exposing `libreokey-core`, `libreokey-classic`,
//! `libreokey-101`, `libreokey-view`, `libreokey-ai`, `libreokey-tutorial`,
//! `libreokey-protocol`, and `libreokey-achievements` to the LibreOkey Android client.

pub mod bridge;
pub mod online;
pub mod session;
pub mod tutorial;

use godot::prelude::*;

struct LibreOkeyAndroidExtension;

#[gdextension]
unsafe impl ExtensionLibrary for LibreOkeyAndroidExtension {}

/// Godot-accessible bridge wrapping pure-Rust `libreokey-core`, `libreokey-classic`,
/// `libreokey-101`, `libreokey-view`, `libreokey-ai`, `libreokey-tutorial`,
/// `libreokey-protocol`, and `libreokey-achievements` domain operations,
/// live local/Single-Player/Hotseat table sessions, interactive touch tutorials,
/// and online multiplayer protocol/PoW/quick-chat/achievement helpers.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct LibreOkeyBridge {
    base: Base<RefCounted>,
    session: session::TableSession,
    tutorial: tutorial::TutorialController,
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

    /// Starts an offline Single-Player session (South = Human, East/North/West = `libreokey-ai`
    /// opponents at `"easy"`, `"medium"`, or `"hard"` difficulty).
    #[func]
    pub fn start_single_player_session_json(
        &mut self,
        variant_id: GString,
        play_mode: GString,
        folding_mode: GString,
        ai_difficulty: GString,
        seed: i64,
    ) -> GString {
        let variant = variant_id.to_string();
        let mode = play_mode.to_string();
        let folding = folding_mode.to_string();
        let difficulty = ai_difficulty.to_string();
        let json = self.session.start_single_player_session_json(
            &variant,
            &mode,
            &folding,
            &difficulty,
            seed as u64,
        );
        GString::from(json.as_str())
    }

    /// Starts a mobile Pass-the-Device Hotseat session with 1..=4 Human seats (display name +
    /// optional 4–6 digit PIN stored hashed) and AI-filled remaining seats.
    #[func]
    pub fn start_hotseat_session_json(&mut self, config_json: GString) -> GString {
        let cfg = config_json.to_string();
        let json = self.session.start_hotseat_session_json(&cfg);
        GString::from(json.as_str())
    }

    /// Verifies a Hotseat seat's optional PIN (or readiness confirmation) and unlocks its rack.
    #[func]
    pub fn verify_hotseat_pin_json(&mut self, seat: GString, pin: GString) -> GString {
        let seat_str = seat.to_string();
        let pin_str = pin.to_string();
        let json = self.session.verify_hotseat_pin_json(&seat_str, &pin_str);
        GString::from(json.as_str())
    }

    /// Returns a strictly zero-information-leakage `PlayerView` for `seat`.
    #[func]
    pub fn get_seat_view_json(&self, seat: GString) -> GString {
        let seat_str = seat.to_string();
        let json = self.session.get_seat_view_json(&seat_str);
        GString::from(json.as_str())
    }

    /// Computes a live `'İpucu Al'` tactical hint strictly via zero-leakage `PlayerView`.
    #[func]
    pub fn get_hint_json(&mut self) -> GString {
        let json = self.session.get_hint_json();
        GString::from(json.as_str())
    }

    /// Executes one legal action for the active AI-controlled seat via `libreokey-ai`.
    #[func]
    pub fn step_ai_turn_json(&mut self) -> GString {
        let json = self.session.step_ai_turn_json();
        GString::from(json.as_str())
    }

    /// Returns the active table snapshot serialized as JSON.
    #[func]
    pub fn get_table_snapshot_json(&self) -> GString {
        let json = self.session.get_table_snapshot_json();
        GString::from(json.as_str())
    }

    /// Moves or swaps a tile on the active unlocked seat's 2-row rack.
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

    /// Sorts the active unlocked seat's rack (`"runs"` for Seri Diz or `"sets"` for Per Diz).
    #[func]
    pub fn sort_rack_json(&mut self, mode: GString) -> GString {
        let mode_str = mode.to_string();
        let json = self.session.sort_rack_json(&mode_str);
        GString::from(json.as_str())
    }

    /// Draws the top tile from the center stock pile for the active unlocked human seat.
    #[func]
    pub fn draw_from_stock_json(&mut self) -> GString {
        let json = self.session.draw_from_stock_json();
        GString::from(json.as_str())
    }

    /// Draws the top tile from the previous seat's discard pile for the active unlocked human seat.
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

    /// Lists all risky discard candidates currently on the active unlocked seat's rack.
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

    /// Lists all 7 built-in tutorials (3 Basic + 4 Advanced) from `libreokey-tutorial`.
    #[func]
    pub fn list_tutorials_json(&self) -> GString {
        let json = self.tutorial.list_tutorials_json();
        GString::from(json.as_str())
    }

    /// Starts a deterministic interactive tutorial session by `tutorial_id` slug.
    #[func]
    pub fn start_tutorial_json(&mut self, tutorial_id: GString) -> GString {
        let id = tutorial_id.to_string();
        let json = self.tutorial.start_tutorial_json(&id);
        GString::from(json.as_str())
    }

    /// Submits a learner `TutorialAction` JSON payload to the active tutorial session.
    #[func]
    pub fn submit_tutorial_action_json(&mut self, action_json: GString) -> GString {
        let action = action_json.to_string();
        let json = self.tutorial.submit_tutorial_action_json(&action);
        GString::from(json.as_str())
    }

    /// Requests a curated step hint + live zero-leakage AI hint for the active tutorial step.
    #[func]
    pub fn request_tutorial_hint_json(&mut self) -> GString {
        let json = self.tutorial.request_tutorial_hint_json();
        GString::from(json.as_str())
    }

    /// Deterministically resets the currently active tutorial session back to Step 0.
    #[func]
    pub fn reset_tutorial_json(&mut self) -> GString {
        let json = self.tutorial.reset_tutorial_json();
        GString::from(json.as_str())
    }

    /// Solves the server's deterministic SHA-256 registration Proof-of-Work challenge for
    /// `(username, difficulty)` matching `libreokey:register_pow:v1:{username_normalized}:{nonce}`.
    #[func]
    pub fn solve_registration_pow(&self, username: GString, difficulty: i32) -> GString {
        let user = username.to_string();
        let json = online::solve_registration_pow_json(&user, difficulty);
        GString::from(json.as_str())
    }

    /// Validates and wraps a `ClientMessage` JSON payload in a versioned `ClientEnvelope`.
    #[func]
    pub fn encode_client_envelope_json(&self, request_id: i64, message_json: GString) -> GString {
        let payload = message_json.to_string();
        let json = online::encode_client_envelope_json(request_id, &payload);
        GString::from(json.as_str())
    }

    /// Decodes and protocol-version-validates a raw incoming `ServerEnvelope` JSON frame.
    #[func]
    pub fn decode_server_envelope_json(&self, raw_json: GString) -> GString {
        let raw = raw_json.to_string();
        let json = online::decode_server_envelope_json(&raw);
        GString::from(json.as_str())
    }

    /// Returns all 12 curated non-toxic Quick Chat (`Kalıp Sohbet`) phrases and cooldown metadata.
    #[func]
    pub fn list_quick_chat_phrases_json(&self) -> GString {
        let json = online::list_quick_chat_phrases_json();
        GString::from(json.as_str())
    }

    /// Returns all 27 built-in achievement definitions from `libreokey-achievements`.
    #[func]
    pub fn list_achievements_catalog_json(&self) -> GString {
        let json = online::list_achievements_catalog_json();
        GString::from(json.as_str())
    }

    /// Validates and normalizes an `OKY-XXXX` friend-table room code, rejecting ambiguous chars.
    #[func]
    pub fn validate_room_code(&self, code: GString) -> GString {
        let raw = code.to_string();
        let json = online::validate_room_code_json(&raw);
        GString::from(json.as_str())
    }

    /// Projects a zero-leakage online `PlayerView` + optional `TableSnapshot` JSON into the
    /// unified table snapshot schema consumed by `game_table.gd`.
    #[func]
    pub fn project_online_view_json(&self, view_json: GString, table_json: GString) -> GString {
        let view = view_json.to_string();
        let table = table_json.to_string();
        let json = online::project_online_view_json(&view, &table);
        GString::from(json.as_str())
    }
}
