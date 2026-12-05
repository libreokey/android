//! Pure-Rust live game session controller driving Klasik (Düz) Okey and 101 Okey
//! rounds for the Android GDExtension bridge.
//!
//! Kept strictly free of Godot FFI runtime types so all gameplay, rack management,
//! 2v2 Ortili partnership, and 101 move-guard flows are directly unit-tested on host
//! targets via `cargo test`.

use std::collections::HashSet;

use libreokey_101::{
    DiscardRiskReport, FoldingMode, LayOffPlacement, MeldId, MeldKind as Okey101MeldKind, Okey101,
    Okey101Action, Okey101Config, Okey101State, OpenKind, TurnPhase as Okey101Phase,
    check_discard_risk, list_risky_discards,
};
use libreokey_classic::{
    ClassicAction, ClassicConfig, ClassicOkey, ClassicState, TurnPhase as ClassicPhase,
};
use libreokey_core::{
    EffectiveTile, Indicator, OkeyVariant, PlayMode, Rack, RackSlot, Seat, SeededRng, Team, Tile,
    TileColor, TileFace, TileId, TileKind, VariantId,
};
use serde::Serialize;

#[derive(Debug, Serialize)]
struct ErrorPayload {
    ok: bool,
    error: String,
}

#[derive(Debug, Serialize)]
struct GuardBlockedPayload {
    ok: bool,
    blocked_by_guard: bool,
    error: String,
    guard_report: DiscardRiskReport,
    snapshot: TableSnapshotDto,
}

#[derive(Debug, Serialize)]
struct ActionResponsePayload {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    blocked_by_guard: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    guard_report: Option<DiscardRiskReport>,
    #[serde(skip_serializing_if = "Option::is_none")]
    events: Option<Vec<serde_json::Value>>,
    snapshot: TableSnapshotDto,
}

#[derive(Debug, Serialize)]
struct GuardCheckResponsePayload {
    ok: bool,
    variant_id: &'static str,
    report: DiscardRiskReport,
}

#[derive(Debug, Serialize)]
struct RiskyDiscardsResponsePayload {
    ok: bool,
    variant_id: &'static str,
    risky_discards: Vec<DiscardRiskReport>,
}

/// JSON-serializable tile representation matching `bridge::TilePreviewDto`.
#[derive(Debug, Clone, Serialize)]
pub struct TileDto {
    pub id: u8,
    pub kind: &'static str,
    pub color: Option<TileColor>,
    pub number: Option<u8>,
    pub is_real_okey: bool,
    pub is_false_okey: bool,
    pub effective: EffectiveTile,
}

impl TileDto {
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

/// JSON-serializable 2-row rack layout for the active seat.
#[derive(Debug, Clone, Serialize)]
pub struct RackSnapshotDto {
    pub rows: u8,
    pub cols: u8,
    pub tile_count: usize,
    pub slots: Vec<Option<TileDto>>,
}

impl RackSnapshotDto {
    fn from_rack(rack: &Rack, indicator: &Indicator) -> Self {
        let dims = rack.dimensions();
        let mut slots = Vec::with_capacity(dims.capacity());
        for r in 0..dims.rows {
            let row = rack.row(r).expect("row within rack dimensions");
            for slot in row {
                slots.push(slot.as_ref().map(|t| TileDto::from_tile(t, indicator)));
            }
        }
        Self {
            rows: dims.rows,
            cols: dims.cols,
            tile_count: rack.tile_count(),
            slots,
        }
    }
}

/// Compact per-seat state summary rendered around the mobile felt table.
#[derive(Debug, Clone, Serialize)]
pub struct SeatSummaryDto {
    pub seat: Seat,
    pub team: Team,
    pub tile_count: usize,
    pub discard_count: usize,
    pub top_discard: Option<TileDto>,
    pub has_opened: bool,
    pub open_kind: Option<OpenKind>,
    pub penalty_points: i32,
    pub has_discarded: bool,
}

/// Serialized slot within an opened 101 table meld.
#[derive(Debug, Clone, Serialize)]
pub struct MeldSlotDto {
    pub tile: TileDto,
    pub represented_face: TileFace,
    pub is_wildcard: bool,
}

/// Serialized opened 101 run or set on the table.
#[derive(Debug, Clone, Serialize)]
pub struct TableMeldDto {
    pub id: u16,
    pub owner: Seat,
    pub kind: Okey101MeldKind,
    pub points: u16,
    pub slots: Vec<MeldSlotDto>,
}

/// Serialized opened 101 pair on the table.
#[derive(Debug, Clone, Serialize)]
pub struct PairMeldDto {
    pub owner: Seat,
    pub tiles: [TileDto; 2],
    pub represented_face: Option<TileFace>,
}

/// Authoritative snapshot of the active local Klasik or 101 Okey table.
#[derive(Debug, Clone, Serialize)]
pub struct TableSnapshotDto {
    pub variant_id: &'static str,
    pub play_mode: PlayMode,
    pub folding_mode: Option<FoldingMode>,
    pub seed: u64,
    pub current_turn: Seat,
    pub current_team: Team,
    pub phase: &'static str,
    pub turn_number: u32,
    pub stock_remaining: usize,
    pub indicator: TileFace,
    pub okey_face: TileFace,
    pub can_draw_stock: bool,
    pub can_draw_discard: bool,
    pub prev_discard_tile: Option<TileDto>,
    pub rack: RackSnapshotDto,
    pub seat_summaries: Vec<SeatSummaryDto>,
    pub can_declare_indicator: bool,
    pub indicator_declared_by: Option<Seat>,
    pub legal_finish_tile_ids: Vec<u8>,
    pub required_series_open_points: Option<u16>,
    pub required_pairs_open_count: Option<usize>,
    pub highest_series_open: Option<u16>,
    pub highest_pairs_open: Option<usize>,
    pub has_current_seat_opened: bool,
    pub has_partner_opened: bool,
    pub turn_drawn_from_discard: Option<u8>,
    pub turn_used_discard_tile: bool,
    pub table_melds: Vec<TableMeldDto>,
    pub table_pairs: Vec<PairMeldDto>,
    pub risky_discards: Vec<DiscardRiskReport>,
    pub is_finished: bool,
    pub round_summary: Option<serde_json::Value>,
}

#[derive(Debug)]
enum ActiveSession {
    Classic {
        state: Box<ClassicState>,
        seed: u64,
    },
    Okey101 {
        state: Box<Okey101State>,
        visual_racks: [Rack; 4],
        seed: u64,
    },
}

/// Stateful controller owning the active local Klasik or 101 Okey session.
#[derive(Debug, Default)]
pub struct TableSession {
    active: Option<ActiveSession>,
}

impl TableSession {
    /// Creates an empty session controller with no active round.
    pub fn new() -> Self {
        Self { active: None }
    }

    /// Initializes a controller from a pre-built [`ClassicState`] (helpful for deterministic tests).
    pub fn from_classic_state(state: ClassicState, seed: u64) -> Self {
        Self {
            active: Some(ActiveSession::Classic {
                state: Box::new(state),
                seed,
            }),
        }
    }

    /// Initializes a controller from a pre-built [`Okey101State`] (helpful for deterministic tests).
    pub fn from_okey101_state(state: Okey101State, seed: u64) -> Self {
        let visual_racks = [
            state.rack(Seat::South).clone(),
            state.rack(Seat::East).clone(),
            state.rack(Seat::North).clone(),
            state.rack(Seat::West).clone(),
        ];
        Self {
            active: Some(ActiveSession::Okey101 {
                state: Box::new(state),
                visual_racks,
                seed,
            }),
        }
    }

    /// Starts a fresh local Klasik or 101 Okey session and returns its JSON snapshot.
    pub fn start_session_json(
        &mut self,
        variant_id: &str,
        play_mode: &str,
        folding_mode: &str,
        seed: u64,
    ) -> String {
        let parsed_mode = match parse_play_mode(play_mode) {
            Ok(mode) => mode,
            Err(err) => return serialize_error(err),
        };
        let parsed_folding = match parse_folding_mode(folding_mode) {
            Ok(folding) => folding,
            Err(err) => return serialize_error(err),
        };

        let mut rng = SeededRng::from_u64(seed);
        match normalize_variant_id(variant_id) {
            Some(VariantId::CLASSIC) => {
                let config = match parsed_mode {
                    PlayMode::Solo => ClassicConfig::solo(),
                    PlayMode::Partnership => ClassicConfig::partnership(),
                };
                match ClassicOkey.start_round(&config, Seat::South, &mut rng) {
                    Ok(round) => {
                        let events = serialize_events(&round.events);
                        self.active = Some(ActiveSession::Classic {
                            state: Box::new(round.state),
                            seed,
                        });
                        let snapshot = self.build_snapshot().expect("session was just started");
                        serialize_action_ok(None, None, Some(events), snapshot)
                    }
                    Err(err) => serialize_error(err.to_string()),
                }
            }
            Some(VariantId::OKEY_101) => {
                let config = match parsed_mode {
                    PlayMode::Solo => Okey101Config::solo(parsed_folding),
                    PlayMode::Partnership => Okey101Config::partnership(parsed_folding),
                };
                match Okey101::new().start_round(&config, Seat::South, &mut rng) {
                    Ok(round) => {
                        let events = serialize_events(&round.events);
                        let visual_racks = [
                            round.state.rack(Seat::South).clone(),
                            round.state.rack(Seat::East).clone(),
                            round.state.rack(Seat::North).clone(),
                            round.state.rack(Seat::West).clone(),
                        ];
                        self.active = Some(ActiveSession::Okey101 {
                            state: Box::new(round.state),
                            visual_racks,
                            seed,
                        });
                        let snapshot = self.build_snapshot().expect("session was just started");
                        serialize_action_ok(None, None, Some(events), snapshot)
                    }
                    Err(err) => serialize_error(err.to_string()),
                }
            }
            _ => serialize_error(format!(
                "unknown variant id '{variant_id}': expected 'classic' or 'okey101'"
            )),
        }
    }

    /// Returns the current table snapshot as JSON, or an error payload if no session is active.
    pub fn get_table_snapshot_json(&self) -> String {
        match self.build_snapshot() {
            Some(snapshot) => serialize_action_ok(None, None, None, snapshot),
            None => serialize_error("no active game session".to_owned()),
        }
    }

    /// Moves or swaps a tile on the active seat's 2-row rack.
    pub fn move_rack_tile_json(
        &mut self,
        from_row: i32,
        from_col: i32,
        to_row: i32,
        to_col: i32,
    ) -> String {
        let from = match parse_slot(from_row, from_col) {
            Ok(slot) => slot,
            Err(err) => return serialize_error(err),
        };
        let to = match parse_slot(to_row, to_col) {
            Ok(slot) => slot,
            Err(err) => return serialize_error(err),
        };

        let result = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                state.rack_mut(seat).move_or_swap(from, to)
            }
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                sync_101_visual_racks(state, visual_racks);
                let seat = state.current_turn();
                visual_racks[seat.index()].move_or_swap(from, to)
            }
        };

        match result {
            Ok(()) => {
                let snapshot = self.build_snapshot().expect("session is active");
                serialize_action_ok(None, None, None, snapshot)
            }
            Err(err) => serialize_error(err.to_string()),
        }
    }

    /// Sorts the active seat's rack in `"runs"` (Seri Diz) or `"sets"` (Per Diz) order.
    pub fn sort_rack_json(&mut self, mode: &str) -> String {
        let sort_runs = match mode.trim().to_ascii_lowercase().as_str() {
            "runs" | "seri" => true,
            "sets" | "per" => false,
            _ => {
                return serialize_error(format!(
                    "invalid sort mode '{mode}': expected 'runs' or 'sets'"
                ));
            }
        };

        match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let indicator = state.indicator();
                let seat = state.current_turn();
                if sort_runs {
                    state.rack_mut(seat).sort_for_runs(Some(&indicator));
                } else {
                    state.rack_mut(seat).sort_for_sets(Some(&indicator));
                }
            }
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                sync_101_visual_racks(state, visual_racks);
                let indicator = state.indicator();
                let seat = state.current_turn();
                if sort_runs {
                    visual_racks[seat.index()].sort_for_runs(Some(&indicator));
                } else {
                    visual_racks[seat.index()].sort_for_sets(Some(&indicator));
                }
            }
        }

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, None, snapshot)
    }

    /// Draws the top tile from the center stock pile for the active seat.
    pub fn draw_from_stock_json(&mut self) -> String {
        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                match ClassicOkey.apply_action(state, seat, ClassicAction::DrawFromStock) {
                    Ok(ev) => serialize_events(&ev),
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                match Okey101::new().apply_action(state, seat, Okey101Action::DrawFromStock) {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        serialize_events(&ev)
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Draws the top tile from the previous seat's discard pile for the active seat.
    pub fn draw_from_discard_json(&mut self) -> String {
        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                match ClassicOkey.apply_action(state, seat, ClassicAction::DrawFromDiscard) {
                    Ok(ev) => serialize_events(&ev),
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                match Okey101::new().apply_action(state, seat, Okey101Action::DrawFromDiscard) {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        serialize_events(&ev)
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Evaluates discard risk for `tile_id` on the active seat's rack using
    /// `libreokey_101::check_discard_risk` in 101 mode (or returning a safe report in Classic).
    pub fn check_discard_guard_json(&self, tile_id: i32) -> String {
        let parsed_id = match parse_tile_id(tile_id) {
            Ok(id) => id,
            Err(err) => return serialize_error(err),
        };

        match self.active.as_ref() {
            None => serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Okey101 { state, .. }) => {
                let seat = state.current_turn();
                match check_discard_risk(state, seat, parsed_id) {
                    Ok(report) => serde_json::to_string(&GuardCheckResponsePayload {
                        ok: true,
                        variant_id: VariantId::OKEY_101,
                        report,
                    })
                    .expect("guard check payload is always JSON-serializable"),
                    Err(err) => serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                let rack = state.rack(seat);
                let Some(slot) = rack.slot_of(parsed_id) else {
                    return serialize_error(format!(
                        "tile {} is not on {}'s rack",
                        parsed_id.value(),
                        seat_label(seat)
                    ));
                };
                let tile = rack.get(slot).expect("valid slot").expect("occupied slot");
                let legal_finish = state.legal_finish_tiles(seat).contains(&parsed_id);
                let report = DiscardRiskReport {
                    tile_id: parsed_id,
                    is_safe: true,
                    expected_penalty: 0,
                    is_playable_on_table: false,
                    playable_targets: Vec::new(),
                    is_real_okey_discard: state.indicator().is_real_okey(&tile),
                    would_finish_round: legal_finish,
                    reasons: Vec::new(),
                };
                serde_json::to_string(&GuardCheckResponsePayload {
                    ok: true,
                    variant_id: VariantId::CLASSIC,
                    report,
                })
                .expect("guard check payload is always JSON-serializable")
            }
        }
    }

    /// Lists all risky discard candidates on the active seat's rack using
    /// `libreokey_101::list_risky_discards` in 101 mode (empty in Classic).
    pub fn list_risky_discards_json(&self) -> String {
        match self.active.as_ref() {
            None => serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Okey101 { state, .. }) => {
                let seat = state.current_turn();
                let risky_discards = list_risky_discards(state, seat);
                serde_json::to_string(&RiskyDiscardsResponsePayload {
                    ok: true,
                    variant_id: VariantId::OKEY_101,
                    risky_discards,
                })
                .expect("risky discards payload is always JSON-serializable")
            }
            Some(ActiveSession::Classic { .. }) => {
                serde_json::to_string(&RiskyDiscardsResponsePayload {
                    ok: true,
                    variant_id: VariantId::CLASSIC,
                    risky_discards: Vec::new(),
                })
                .expect("risky discards payload is always JSON-serializable")
            }
        }
    }

    /// Guard-aware tile discard.
    ///
    /// In 101 Okey, when `force == false`, discarding a tile flagged as risky (`!report.is_safe`)
    /// is intercepted without mutating game state and returns `blocked_by_guard: true` along with
    /// the structured [`DiscardRiskReport`]. Winning Okey discards (`would_finish_round == true`)
    /// are reported as safe by `libreokey-101` and pass without requiring `force`.
    pub fn discard_tile_json(&mut self, tile_id: i32, force: bool) -> String {
        let parsed_id = match parse_tile_id(tile_id) {
            Ok(id) => id,
            Err(err) => return serialize_error(err),
        };

        let (guard_report, events) = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                match ClassicOkey.apply_action(state, seat, ClassicAction::Discard(parsed_id)) {
                    Ok(ev) => (None, serialize_events(&ev)),
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                let report = match check_discard_risk(state, seat, parsed_id) {
                    Ok(r) => r,
                    Err(err) => return serialize_error(err.to_string()),
                };

                if !force && !report.is_safe {
                    // Validate action preconditions first so phase/obligation errors aren't masked
                    // as guard warnings when discard itself isn't even legal right now.
                    if let Err(err) = Okey101::new().validate_action(
                        state,
                        seat,
                        &Okey101Action::Discard(parsed_id),
                    ) {
                        return serialize_error(err.to_string());
                    }
                    let snapshot = self.build_snapshot().expect("session is active");
                    return serde_json::to_string(&GuardBlockedPayload {
                        ok: false,
                        blocked_by_guard: true,
                        error: "discard blocked by 101 move guard".to_owned(),
                        guard_report: report,
                        snapshot,
                    })
                    .expect("guard blocked payload is always JSON-serializable");
                }

                match Okey101::new().apply_action(state, seat, Okey101Action::Discard(parsed_id)) {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        (Some(report), serialize_events(&ev))
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(Some(false), guard_report, Some(events), snapshot)
    }

    /// Finishes a Klasik Okey round by discarding `tile_id` and revealing a valid 14-tile hand.
    pub fn finish_classic_round_json(&mut self, tile_id: i32) -> String {
        let parsed_id = match parse_tile_id(tile_id) {
            Ok(id) => id,
            Err(err) => return serialize_error(err),
        };

        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                match ClassicOkey.apply_action(
                    state,
                    seat,
                    ClassicAction::FinishRound {
                        discard_tile: parsed_id,
                    },
                ) {
                    Ok(ev) => serialize_events(&ev),
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Okey101 { .. }) => {
                return serialize_error(
                    "finish_classic_round is only valid in Klasik Okey sessions".to_owned(),
                );
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Declares gösterge (matching indicator copy) in a Klasik Okey session.
    pub fn declare_indicator_json(&mut self) -> String {
        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Classic { state, .. }) => {
                let seat = state.current_turn();
                match ClassicOkey.apply_action(state, seat, ClassicAction::DeclareIndicator) {
                    Ok(ev) => serialize_events(&ev),
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Okey101 { .. }) => {
                return serialize_error(
                    "declare_indicator is only valid in Klasik Okey sessions".to_owned(),
                );
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Opens one or more validated 101 runs/sets from a JSON array of tile-ID arrays.
    pub fn open_101_series_json(&mut self, melds_json: &str) -> String {
        let raw_melds: Vec<Vec<u8>> = match serde_json::from_str(melds_json) {
            Ok(parsed) => parsed,
            Err(err) => {
                return serialize_error(format!(
                    "invalid melds_json (expected array of tile-id arrays): {err}"
                ));
            }
        };
        let melds: Vec<Vec<TileId>> = raw_melds
            .into_iter()
            .map(|group| group.into_iter().map(TileId).collect())
            .collect();

        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                match Okey101::new().apply_action(state, seat, Okey101Action::OpenSeries { melds })
                {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        serialize_events(&ev)
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Classic { .. }) => {
                return serialize_error(
                    "open_101_series is only valid in 101 Okey sessions".to_owned(),
                );
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Opens one or more validated 101 pairs from a JSON array of 2-element tile-ID arrays.
    pub fn open_101_pairs_json(&mut self, pairs_json: &str) -> String {
        let raw_pairs: Vec<[u8; 2]> = match serde_json::from_str(pairs_json) {
            Ok(parsed) => parsed,
            Err(err) => {
                return serialize_error(format!(
                    "invalid pairs_json (expected array of [id0, id1] pairs): {err}"
                ));
            }
        };
        let pairs: Vec<[TileId; 2]> = raw_pairs
            .into_iter()
            .map(|[a, b]| [TileId(a), TileId(b)])
            .collect();

        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                match Okey101::new().apply_action(state, seat, Okey101Action::OpenPairs { pairs }) {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        serialize_events(&ev)
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Classic { .. }) => {
                return serialize_error(
                    "open_101_pairs is only valid in 101 Okey sessions".to_owned(),
                );
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    /// Lays off (`işleme`) a tile from the active seat's rack onto an opened 101 table meld.
    ///
    /// Accepts explicit placements (`"extend_run_low"`, `"extend_run_high"`, `"extend_set"`,
    /// `"swap_wildcard"`) or `"auto"` to choose the first legal placement on `meld_id`.
    pub fn lay_off_101_json(&mut self, tile_id: i32, meld_id: i32, placement: &str) -> String {
        let parsed_tile = match parse_tile_id(tile_id) {
            Ok(id) => id,
            Err(err) => return serialize_error(err),
        };
        let parsed_meld = match parse_meld_id(meld_id) {
            Ok(id) => id,
            Err(err) => return serialize_error(err),
        };

        let events = match self.active.as_mut() {
            None => return serialize_error("no active game session".to_owned()),
            Some(ActiveSession::Okey101 {
                state,
                visual_racks,
                ..
            }) => {
                let seat = state.current_turn();
                let resolved_placement = match parse_lay_off_placement(placement) {
                    Ok(Some(explicit)) => explicit,
                    Ok(None) => {
                        // Resolve "auto" placement against the target meld.
                        let Some(slot) = state.rack(seat).slot_of(parsed_tile) else {
                            return serialize_error(format!(
                                "tile {} is not on {}'s rack",
                                parsed_tile.value(),
                                seat_label(seat)
                            ));
                        };
                        let tile = state
                            .rack(seat)
                            .get(slot)
                            .expect("valid slot")
                            .expect("occupied slot");
                        let Some(meld) = state.table_meld(parsed_meld) else {
                            return serialize_error(format!("table meld {parsed_meld} not found"));
                        };
                        let indicator = state.indicator();
                        let Some(first) =
                            meld.possible_lay_offs(tile, &indicator).into_iter().next()
                        else {
                            return serialize_error(format!(
                                "tile {} cannot be laid off onto meld {}",
                                parsed_tile.value(),
                                parsed_meld
                            ));
                        };
                        first
                    }
                    Err(err) => return serialize_error(err),
                };

                match Okey101::new().apply_action(
                    state,
                    seat,
                    Okey101Action::LayOff {
                        tile_id: parsed_tile,
                        target_meld_id: parsed_meld,
                        placement: resolved_placement,
                    },
                ) {
                    Ok(ev) => {
                        sync_101_visual_racks(state, visual_racks);
                        serialize_events(&ev)
                    }
                    Err(err) => return serialize_error(err.to_string()),
                }
            }
            Some(ActiveSession::Classic { .. }) => {
                return serialize_error(
                    "lay_off_101 is only valid in 101 Okey sessions".to_owned(),
                );
            }
        };

        let snapshot = self.build_snapshot().expect("session is active");
        serialize_action_ok(None, None, Some(events), snapshot)
    }

    fn build_snapshot(&self) -> Option<TableSnapshotDto> {
        match self.active.as_ref()? {
            ActiveSession::Classic { state, seed } => Some(build_classic_snapshot(state, *seed)),
            ActiveSession::Okey101 {
                state,
                visual_racks,
                seed,
            } => Some(build_okey101_snapshot(state, visual_racks, *seed)),
        }
    }
}

fn build_classic_snapshot(state: &ClassicState, seed: u64) -> TableSnapshotDto {
    let seat = state.current_turn();
    let indicator = state.indicator();
    let phase = match state.phase() {
        ClassicPhase::MustDraw => "must_draw",
        ClassicPhase::MustDiscard => "must_discard",
        ClassicPhase::Finished => "finished",
    };
    let prev_discard = state.top_discard(seat.prev());
    let seat_summaries = Seat::ALL
        .into_iter()
        .map(|s| SeatSummaryDto {
            seat: s,
            team: s.team(),
            tile_count: state.rack(s).tile_count(),
            discard_count: state.discard_pile(s).len(),
            top_discard: state
                .top_discard(s)
                .map(|t| TileDto::from_tile(&t, &indicator)),
            has_opened: false,
            open_kind: None,
            penalty_points: 0,
            has_discarded: state.has_discarded(s),
        })
        .collect();

    TableSnapshotDto {
        variant_id: VariantId::CLASSIC,
        play_mode: state.config().play_mode,
        folding_mode: None,
        seed,
        current_turn: seat,
        current_team: seat.team(),
        phase,
        turn_number: state.turn_number(),
        stock_remaining: state.stock_remaining(),
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: state.phase() == ClassicPhase::MustDraw && state.stock_remaining() > 0,
        can_draw_discard: state.phase() == ClassicPhase::MustDraw && prev_discard.is_some(),
        prev_discard_tile: prev_discard.map(|t| TileDto::from_tile(&t, &indicator)),
        rack: RackSnapshotDto::from_rack(state.rack(seat), &indicator),
        seat_summaries,
        can_declare_indicator: state.can_declare_indicator(seat),
        indicator_declared_by: state.indicator_declared_by(),
        legal_finish_tile_ids: state
            .legal_finish_tiles(seat)
            .into_iter()
            .map(TileId::value)
            .collect(),
        required_series_open_points: None,
        required_pairs_open_count: None,
        highest_series_open: None,
        highest_pairs_open: None,
        has_current_seat_opened: false,
        has_partner_opened: false,
        turn_drawn_from_discard: None,
        turn_used_discard_tile: false,
        table_melds: Vec::new(),
        table_pairs: Vec::new(),
        risky_discards: Vec::new(),
        is_finished: state.phase() == ClassicPhase::Finished,
        round_summary: state
            .summary()
            .map(|s| serde_json::to_value(s).expect("classic summary serializable")),
    }
}

fn build_okey101_snapshot(
    state: &Okey101State,
    visual_racks: &[Rack; 4],
    seed: u64,
) -> TableSnapshotDto {
    let seat = state.current_turn();
    let indicator = state.indicator();
    let phase = match state.phase() {
        Okey101Phase::MustDraw => "must_draw",
        Okey101Phase::MustDiscard => "must_discard",
        Okey101Phase::Finished => "finished",
    };
    let prev_discard = state.top_discard_for(seat);
    let seat_summaries = Seat::ALL
        .into_iter()
        .map(|s| SeatSummaryDto {
            seat: s,
            team: s.team(),
            tile_count: state.rack(s).tile_count(),
            discard_count: state.discard_pile(s).len(),
            top_discard: state
                .discard_pile(s)
                .last()
                .map(|t| TileDto::from_tile(t, &indicator)),
            has_opened: state.has_seat_opened(s),
            open_kind: state.opening(s).map(|o| o.kind),
            penalty_points: state.total_penalty_points(s),
            has_discarded: !state.discard_pile(s).is_empty(),
        })
        .collect();

    let table_melds = state
        .table_melds()
        .iter()
        .map(|meld| TableMeldDto {
            id: meld.id.value(),
            owner: meld.owner,
            kind: meld.kind,
            points: meld.point_value(),
            slots: meld
                .slots
                .iter()
                .map(|slot| MeldSlotDto {
                    tile: TileDto::from_tile(&slot.tile, &indicator),
                    represented_face: slot.represented_face,
                    is_wildcard: slot.is_wildcard,
                })
                .collect(),
        })
        .collect();

    let table_pairs = state
        .table_pairs()
        .iter()
        .map(|pair| PairMeldDto {
            owner: pair.owner,
            tiles: [
                TileDto::from_tile(&pair.tiles[0], &indicator),
                TileDto::from_tile(&pair.tiles[1], &indicator),
            ],
            represented_face: pair.represented_face,
        })
        .collect();

    let risky_discards = if state.is_finished() {
        Vec::new()
    } else {
        list_risky_discards(state, seat)
    };

    TableSnapshotDto {
        variant_id: VariantId::OKEY_101,
        play_mode: state.config().play_mode,
        folding_mode: Some(state.config().folding),
        seed,
        current_turn: seat,
        current_team: seat.team(),
        phase,
        turn_number: state.turn_number(),
        stock_remaining: state.stock_remaining(),
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: state.phase() == Okey101Phase::MustDraw && state.stock_remaining() > 0,
        can_draw_discard: state.phase() == Okey101Phase::MustDraw && prev_discard.is_some(),
        prev_discard_tile: prev_discard.map(|t| TileDto::from_tile(&t, &indicator)),
        rack: RackSnapshotDto::from_rack(&visual_racks[seat.index()], &indicator),
        seat_summaries,
        can_declare_indicator: false,
        indicator_declared_by: None,
        legal_finish_tile_ids: Vec::new(),
        required_series_open_points: Some(state.required_series_open_points()),
        required_pairs_open_count: Some(state.required_pairs_open_count()),
        highest_series_open: state.highest_series_open(),
        highest_pairs_open: state.highest_pairs_open(),
        has_current_seat_opened: state.has_seat_opened(seat),
        has_partner_opened: state.has_partner_opened(seat),
        turn_drawn_from_discard: state.turn_drawn_from_discard().map(TileId::value),
        turn_used_discard_tile: state.turn_used_discard_tile(),
        table_melds,
        table_pairs,
        risky_discards,
        is_finished: state.is_finished(),
        round_summary: state
            .summary()
            .map(|s| serde_json::to_value(s).expect("101 summary serializable")),
    }
}

fn sync_101_visual_racks(state: &Okey101State, visual_racks: &mut [Rack; 4]) {
    for seat in Seat::ALL {
        let auth_tiles: Vec<Tile> = state.rack(seat).tiles().collect();
        let auth_ids: HashSet<TileId> = auth_tiles.iter().map(Tile::id).collect();
        let visual = &mut visual_racks[seat.index()];

        let to_remove: Vec<TileId> = visual
            .tiles()
            .map(|t| t.id())
            .filter(|id| !auth_ids.contains(id))
            .collect();
        for id in to_remove {
            let _ = visual.remove_tile(id);
        }

        for tile in auth_tiles {
            if !visual.contains(tile.id()) {
                let _ = visual.push_first_empty(tile);
            }
        }
    }
}

fn normalize_variant_id(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "classic" | "klasik" | "duz" => Some(VariantId::CLASSIC),
        "okey101" | "101" | "okey_101" | "okey-101" => Some(VariantId::OKEY_101),
        _ => None,
    }
}

fn parse_play_mode(raw: &str) -> Result<PlayMode, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "" | "solo" | "tekli" | "4p" => Ok(PlayMode::Solo),
        "partnership" | "ortili" | "2v2" => Ok(PlayMode::Partnership),
        other => Err(format!(
            "invalid play_mode '{other}': expected 'solo' or 'partnership'"
        )),
    }
}

fn parse_folding_mode(raw: &str) -> Result<FoldingMode, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "" | "non_folding" | "nonfolding" | "katlamasiz" => Ok(FoldingMode::NonFolding),
        "folding" | "katlamali" => Ok(FoldingMode::Folding),
        other => Err(format!(
            "invalid folding_mode '{other}': expected 'non_folding' or 'folding'"
        )),
    }
}

fn parse_tile_id(raw: i32) -> Result<TileId, String> {
    u8::try_from(raw)
        .map(TileId)
        .map_err(|_| format!("invalid tile_id {raw}: expected 0..=255"))
}

fn parse_meld_id(raw: i32) -> Result<MeldId, String> {
    u16::try_from(raw)
        .map(MeldId)
        .map_err(|_| format!("invalid meld_id {raw}: expected 0..=65535"))
}

fn parse_slot(row: i32, col: i32) -> Result<RackSlot, String> {
    let r = u8::try_from(row).map_err(|_| format!("invalid rack row {row}"))?;
    let c = u8::try_from(col).map_err(|_| format!("invalid rack col {col}"))?;
    Ok(RackSlot::new(r, c))
}

fn parse_lay_off_placement(raw: &str) -> Result<Option<LayOffPlacement>, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "" | "auto" => Ok(None),
        "extend_run_low" => Ok(Some(LayOffPlacement::ExtendRunLow)),
        "extend_run_high" => Ok(Some(LayOffPlacement::ExtendRunHigh)),
        "extend_set" => Ok(Some(LayOffPlacement::ExtendSet)),
        "swap_wildcard" => Ok(Some(LayOffPlacement::SwapWildcard)),
        other => Err(format!(
            "invalid lay-off placement '{other}': expected 'auto', 'extend_run_low', 'extend_run_high', 'extend_set', or 'swap_wildcard'"
        )),
    }
}

fn seat_label(seat: Seat) -> &'static str {
    match seat {
        Seat::South => "south",
        Seat::East => "east",
        Seat::North => "north",
        Seat::West => "west",
    }
}

fn serialize_events<E: Serialize>(events: &[E]) -> Vec<serde_json::Value> {
    events
        .iter()
        .map(|ev| serde_json::to_value(ev).expect("domain event is always JSON-serializable"))
        .collect()
}

fn serialize_action_ok(
    blocked_by_guard: Option<bool>,
    guard_report: Option<DiscardRiskReport>,
    events: Option<Vec<serde_json::Value>>,
    snapshot: TableSnapshotDto,
) -> String {
    serde_json::to_string(&ActionResponsePayload {
        ok: true,
        blocked_by_guard,
        guard_report,
        events,
        snapshot,
    })
    .expect("action response payload is always JSON-serializable")
}

fn serialize_error(error: String) -> String {
    serde_json::to_string(&ErrorPayload { ok: false, error })
        .expect("error payload is always JSON-serializable")
}

#[cfg(test)]
mod tests {
    use libreokey_core::{Deck, InitialDeal, TileNumber};
    use serde_json::Value;

    use super::*;

    fn numbered(id: u8, color: TileColor, num: u8) -> Tile {
        Tile::numbered(TileId(id), color, TileNumber::new(num).expect("valid num"))
    }

    fn parse(raw: &str) -> Value {
        serde_json::from_str(raw).expect("valid JSON response")
    }

    /// Builds a deterministic 101 Okey state where South holds high-value runs/sets (>= 101 pts),
    /// an extra playable tile (`işler taş`), a real Okey wildcard, and a safe discard tile.
    fn build_scripted_101_session(play_mode: PlayMode, folding: FoldingMode) -> TableSession {
        // Indicator = Yellow 13 -> Real Okey = Yellow 1
        let indicator = Indicator::new(numbered(0, TileColor::Yellow, 13)).unwrap();

        // South's 22 tiles:
        // Run A: Red 10, 11, 12 (33 pts) -> IDs 1, 2, 3
        // Run B: Blue 10, 11, 12 (33 pts) -> IDs 4, 5, 6
        // Set C: Black 12, Yellow 12, Red 12 (36 pts) -> IDs 7, 8, 9
        // Total opening = 33 + 33 + 36 = 102 pts (>= 101!)
        // Extra Red 13 (ID 10): playable onto Run A (ExtendRunHigh) once opened -> işler taş!
        // Real Okey: Yellow 1 (ID 11) -> risky if discarded without winning!
        // Safe discard: Black 2 (ID 12)
        // Filler tiles: IDs 13..=22 (10 tiles)
        let south_hand = vec![
            numbered(1, TileColor::Red, 10),
            numbered(2, TileColor::Red, 11),
            numbered(3, TileColor::Red, 12),
            numbered(4, TileColor::Blue, 10),
            numbered(5, TileColor::Blue, 11),
            numbered(6, TileColor::Blue, 12),
            numbered(7, TileColor::Black, 12),
            numbered(8, TileColor::Yellow, 12),
            numbered(9, TileColor::Red, 12),
            numbered(10, TileColor::Red, 13),
            numbered(11, TileColor::Yellow, 1), // Real Okey!
            numbered(12, TileColor::Black, 2),  // Safe discard
            numbered(13, TileColor::Black, 3),
            numbered(14, TileColor::Black, 4),
            numbered(15, TileColor::Blue, 2),
            numbered(16, TileColor::Blue, 3),
            numbered(17, TileColor::Yellow, 2),
            numbered(18, TileColor::Yellow, 3),
            numbered(19, TileColor::Red, 2),
            numbered(20, TileColor::Red, 3),
            numbered(21, TileColor::Black, 5),
            numbered(22, TileColor::Blue, 5),
        ];
        assert_eq!(south_hand.len(), 22);

        let mut next_id = 30u8;
        let mut make_hand = |count: usize, color: TileColor| -> Vec<Tile> {
            (0..count)
                .map(|i| {
                    let id = next_id;
                    next_id += 1;
                    numbered(id, color, ((i % 12) + 2) as u8)
                })
                .collect()
        };

        let east_hand = make_hand(21, TileColor::Blue);
        let north_hand = make_hand(21, TileColor::Black);
        let west_hand = make_hand(21, TileColor::Red);

        let stock_tiles = vec![
            numbered(100, TileColor::Black, 6),
            numbered(101, TileColor::Blue, 6),
            numbered(102, TileColor::Red, 6),
            numbered(103, TileColor::Yellow, 6),
        ];

        let deal = InitialDeal {
            indicator,
            starting_seat: Seat::South,
            hands: [south_hand, east_hand, north_hand, west_hand],
        };
        let config = Okey101Config {
            play_mode,
            folding,
            ..Okey101Config::default()
        };
        let round = Okey101::new()
            .start_round_from_deal(&config, deal, Deck::from_tiles(stock_tiles).unwrap())
            .expect("valid scripted 101 deal");
        TableSession::from_okey101_state(round.state, 101)
    }

    #[test]
    fn classic_solo_and_partnership_sessions_support_turns_and_rack_ops() {
        let mut session = TableSession::new();
        assert_eq!(parse(&session.get_table_snapshot_json())["ok"], false);

        // Start Classic 2v2 Partnership (Ortili)
        let started = parse(&session.start_session_json("classic", "partnership", "", 77));
        assert_eq!(started["ok"], true);
        let snap = &started["snapshot"];
        assert_eq!(snap["variant_id"], "classic");
        assert_eq!(snap["play_mode"], "partnership");
        assert_eq!(snap["current_turn"], "south");
        assert_eq!(snap["current_team"], "team_a");
        assert_eq!(snap["phase"], "must_discard");
        assert_eq!(snap["rack"]["rows"], 2);
        assert_eq!(snap["rack"]["cols"], 14);
        assert_eq!(snap["rack"]["tile_count"], 15);
        assert_eq!(snap["stock_remaining"], 48);

        // Move tile from (0, 0) to empty slot (1, 13)
        let orig_first_id = snap["rack"]["slots"][0]["id"].as_u64().unwrap();
        let moved = parse(&session.move_rack_tile_json(0, 0, 1, 13));
        assert_eq!(moved["ok"], true);
        assert!(moved["snapshot"]["rack"]["slots"][0].is_null());
        assert_eq!(
            moved["snapshot"]["rack"]["slots"][27]["id"]
                .as_u64()
                .unwrap(),
            orig_first_id
        );

        // Sort runs and sets
        let sorted_runs = parse(&session.sort_rack_json("runs"));
        assert_eq!(sorted_runs["ok"], true);
        assert_eq!(sorted_runs["snapshot"]["rack"]["tile_count"], 15);
        let sorted_sets = parse(&session.sort_rack_json("sets"));
        assert_eq!(sorted_sets["ok"], true);

        // Discard a tile to pass turn from South -> East
        let tile_to_discard = sorted_sets["snapshot"]["rack"]["slots"][0]["id"]
            .as_i64()
            .unwrap() as i32;
        let guard = parse(&session.check_discard_guard_json(tile_to_discard));
        assert_eq!(guard["ok"], true);
        assert_eq!(guard["report"]["is_safe"], true);

        let discarded = parse(&session.discard_tile_json(tile_to_discard, false));
        assert_eq!(discarded["ok"], true);
        assert_eq!(discarded["snapshot"]["current_turn"], "east");
        assert_eq!(discarded["snapshot"]["current_team"], "team_b");
        assert_eq!(discarded["snapshot"]["phase"], "must_draw");
        assert_eq!(discarded["snapshot"]["can_draw_stock"], true);
        assert_eq!(discarded["snapshot"]["can_draw_discard"], true);

        // East draws from previous discard (South's discard)
        let drawn = parse(&session.draw_from_discard_json());
        assert_eq!(drawn["ok"], true);
        assert_eq!(drawn["snapshot"]["phase"], "must_discard");
        assert_eq!(drawn["snapshot"]["rack"]["tile_count"], 15);
    }

    #[test]
    fn classic_indicator_declaration_and_winning_finish_work() {
        // Indicator = Blue 5 -> Real Okey = Blue 6
        let indicator = Indicator::new(numbered(0, TileColor::Blue, 5)).unwrap();
        // South has a valid 14-tile winning hand + 1 discard tile + matching indicator (Blue 5)
        let south_hand = vec![
            numbered(1, TileColor::Blue, 5), // matches indicator!
            numbered(2, TileColor::Blue, 4),
            numbered(3, TileColor::Blue, 3),
            numbered(4, TileColor::Red, 1),
            numbered(5, TileColor::Red, 2),
            numbered(6, TileColor::Red, 3),
            numbered(7, TileColor::Red, 4),
            numbered(8, TileColor::Yellow, 7),
            numbered(9, TileColor::Blue, 7),
            numbered(10, TileColor::Black, 7),
            numbered(11, TileColor::Black, 10),
            numbered(12, TileColor::Black, 11),
            numbered(13, TileColor::Black, 12),
            numbered(14, TileColor::Black, 13),
            numbered(15, TileColor::Yellow, 13), // 15th discard tile
        ];
        let mut next_id = 30u8;
        let mut make_hand = |color: TileColor| -> Vec<Tile> {
            (0..14)
                .map(|i| {
                    let id = next_id;
                    next_id += 1;
                    numbered(id, color, ((i % 13) + 1) as u8)
                })
                .collect()
        };
        let deal = InitialDeal {
            indicator,
            starting_seat: Seat::South,
            hands: [
                south_hand,
                make_hand(TileColor::Red),
                make_hand(TileColor::Yellow),
                make_hand(TileColor::Black),
            ],
        };
        let state = ClassicState::from_deal(
            ClassicConfig::partnership(),
            deal,
            Deck::from_tiles(vec![numbered(100, TileColor::Red, 9)]).unwrap(),
        )
        .unwrap();
        let mut session = TableSession::from_classic_state(state, 99);

        let snap = parse(&session.get_table_snapshot_json());
        assert_eq!(snap["snapshot"]["can_declare_indicator"], true);
        assert!(
            snap["snapshot"]["legal_finish_tile_ids"]
                .as_array()
                .unwrap()
                .contains(&serde_json::json!(15))
        );

        let declared = parse(&session.declare_indicator_json());
        assert_eq!(declared["ok"], true);
        assert_eq!(declared["snapshot"]["indicator_declared_by"], "south");

        let finished = parse(&session.finish_classic_round_json(15));
        assert_eq!(finished["ok"], true);
        assert_eq!(finished["snapshot"]["is_finished"], true);
        assert_eq!(
            finished["snapshot"]["round_summary"]["score_deltas"]["team_b"],
            -3 // -1 indicator + -2 standard win
        );
    }

    #[test]
    fn okey101_guard_blocks_risky_discards_until_forced_and_allows_layoff() {
        let mut session = build_scripted_101_session(PlayMode::Partnership, FoldingMode::Folding);

        // Before opening: Real Okey (ID 11) is already risky, Red 13 (ID 10) is safe (no melds yet).
        let pre_risky = parse(&session.list_risky_discards_json());
        assert_eq!(pre_risky["ok"], true);
        let pre_ids: Vec<u64> = pre_risky["risky_discards"]
            .as_array()
            .unwrap()
            .iter()
            .map(|r| r["tile_id"].as_u64().unwrap())
            .collect();
        assert_eq!(pre_ids, vec![11]);

        // Open 102 points of series onto table: Meld 1 = [1,2,3], Meld 2 = [4,5,6], Meld 3 = [7,8,9]
        let opened = parse(&session.open_101_series_json("[[1,2,3],[4,5,6],[7,8,9]]"));
        assert_eq!(opened["ok"], true);
        assert_eq!(opened["snapshot"]["has_current_seat_opened"], true);
        assert_eq!(
            opened["snapshot"]["table_melds"].as_array().unwrap().len(),
            3
        );
        // In Katlamalı mode, next required series opening becomes 103
        assert_eq!(opened["snapshot"]["required_series_open_points"], 103);

        // Now BOTH Red 13 (ID 10, işler taş on Meld 1) and Real Okey (ID 11) are risky!
        let guard_red13 = parse(&session.check_discard_guard_json(10));
        assert_eq!(guard_red13["ok"], true);
        assert_eq!(guard_red13["report"]["is_safe"], false);
        assert_eq!(guard_red13["report"]["expected_penalty"], 101);
        assert_eq!(guard_red13["report"]["is_playable_on_table"], true);
        assert_eq!(guard_red13["report"]["playable_targets"][0]["meld_id"], 1);
        assert_eq!(
            guard_red13["report"]["playable_targets"][0]["placement"],
            "extend_run_high"
        );

        // Guarded discard (force=false) MUST block without mutating turn or adding penalty
        let blocked = parse(&session.discard_tile_json(10, false));
        assert_eq!(blocked["ok"], false);
        assert_eq!(blocked["blocked_by_guard"], true);
        assert_eq!(blocked["guard_report"]["expected_penalty"], 101);
        assert_eq!(blocked["snapshot"]["current_turn"], "south");
        assert_eq!(
            blocked["snapshot"]["seat_summaries"][0]["penalty_points"],
            0
        );

        // Lay off Red 13 onto Meld 1 using "auto" placement instead of discarding it!
        let laid_off = parse(&session.lay_off_101_json(10, 1, "auto"));
        assert_eq!(laid_off["ok"], true);
        assert_eq!(
            laid_off["snapshot"]["table_melds"][0]["slots"]
                .as_array()
                .unwrap()
                .len(),
            4
        );

        // Forced discard of Real Okey (ID 11) with force=true succeeds and records +101 penalty
        let forced = parse(&session.discard_tile_json(11, true));
        assert_eq!(forced["ok"], true);
        assert_eq!(forced["blocked_by_guard"], false);
        assert_eq!(
            forced["snapshot"]["seat_summaries"][0]["penalty_points"],
            101
        );
        assert_eq!(forced["snapshot"]["current_turn"], "east");
    }

    #[test]
    fn okey101_winning_okey_discard_passes_guard_safely_without_force() {
        let indicator = Indicator::new(numbered(0, TileColor::Yellow, 13)).unwrap();
        // South has 22 tiles: 21 tiles forming 7 runs/sets totaling >= 101 + 1 Real Okey (ID 22)
        // We open all 21 tiles at once, leaving ONLY the Real Okey (ID 22) on rack!
        let south_hand = vec![
            // Run 1: Red 10,11,12 (33)
            numbered(1, TileColor::Red, 10),
            numbered(2, TileColor::Red, 11),
            numbered(3, TileColor::Red, 12),
            // Run 2: Blue 10,11,12 (33)
            numbered(4, TileColor::Blue, 10),
            numbered(5, TileColor::Blue, 11),
            numbered(6, TileColor::Blue, 12),
            // Run 3: Black 10,11,12 (33)
            numbered(7, TileColor::Black, 10),
            numbered(8, TileColor::Black, 11),
            numbered(9, TileColor::Black, 12),
            // Run 4: Yellow 10,11,12 (33)
            numbered(10, TileColor::Yellow, 10),
            numbered(11, TileColor::Yellow, 11),
            numbered(12, TileColor::Yellow, 12),
            // Run 5: Red 1,2,3 (6)
            numbered(13, TileColor::Red, 1),
            numbered(14, TileColor::Red, 2),
            numbered(15, TileColor::Red, 3),
            // Run 6: Blue 1,2,3 (6)
            numbered(16, TileColor::Blue, 1),
            numbered(17, TileColor::Blue, 2),
            numbered(18, TileColor::Blue, 3),
            // Run 7: Black 1,2,3 (6)
            numbered(19, TileColor::Black, 1),
            numbered(20, TileColor::Black, 2),
            numbered(21, TileColor::Black, 3),
            // Final 22nd tile: Real Okey (Yellow 1)!
            numbered(22, TileColor::Yellow, 1),
        ];

        let mut next_id = 30u8;
        let mut make_hand = |color: TileColor| -> Vec<Tile> {
            (0..21)
                .map(|i| {
                    let id = next_id;
                    next_id += 1;
                    numbered(id, color, ((i % 12) + 2) as u8)
                })
                .collect()
        };
        let deal = InitialDeal {
            indicator,
            starting_seat: Seat::South,
            hands: [
                south_hand,
                make_hand(TileColor::Red),
                make_hand(TileColor::Blue),
                make_hand(TileColor::Black),
            ],
        };
        let round = Okey101::new()
            .start_round_from_deal(
                &Okey101Config::solo(FoldingMode::NonFolding),
                deal,
                Deck::from_tiles(vec![numbered(100, TileColor::Red, 9)]).unwrap(),
            )
            .unwrap();
        let mut session = TableSession::from_okey101_state(round.state, 404);

        let open_res = parse(&session.open_101_series_json(
            "[[1,2,3],[4,5,6],[7,8,9],[10,11,12],[13,14,15],[16,17,18],[19,20,21]]",
        ));
        assert_eq!(open_res["ok"], true);
        assert_eq!(open_res["snapshot"]["rack"]["tile_count"], 1);

        // Guard reports winning Okey discard as SAFE (`is_safe: true`, `would_finish_round: true`)
        let check = parse(&session.check_discard_guard_json(22));
        assert_eq!(check["ok"], true);
        assert_eq!(check["report"]["is_safe"], true);
        assert_eq!(check["report"]["is_real_okey_discard"], true);
        assert_eq!(check["report"]["would_finish_round"], true);
        assert_eq!(check["report"]["expected_penalty"], 0);

        // Discarding with force=false passes cleanly and wins the round with elden_okey_discard (-404)
        let win = parse(&session.discard_tile_json(22, false));
        assert_eq!(win["ok"], true);
        assert_eq!(win["snapshot"]["is_finished"], true);
        assert_eq!(
            win["snapshot"]["round_summary"]["outcome"]["finish_kind"],
            "elden_okey_discard"
        );
    }

    #[test]
    fn okey101_pairs_opening_and_visual_rack_rearrangement_preserve_slots() {
        let indicator = Indicator::new(numbered(0, TileColor::Yellow, 13)).unwrap();
        let south_hand = vec![
            numbered(1, TileColor::Red, 4),
            numbered(2, TileColor::Red, 4),
            numbered(3, TileColor::Blue, 5),
            numbered(4, TileColor::Blue, 5),
            numbered(5, TileColor::Black, 6),
            numbered(6, TileColor::Black, 6),
            numbered(7, TileColor::Yellow, 7),
            numbered(8, TileColor::Yellow, 7),
            numbered(9, TileColor::Red, 8),
            numbered(10, TileColor::Red, 8),
            numbered(11, TileColor::Black, 2),
            numbered(12, TileColor::Black, 3),
            numbered(13, TileColor::Blue, 2),
            numbered(14, TileColor::Blue, 3),
            numbered(15, TileColor::Yellow, 2),
            numbered(16, TileColor::Yellow, 3),
            numbered(17, TileColor::Red, 2),
            numbered(18, TileColor::Red, 3),
            numbered(19, TileColor::Black, 9),
            numbered(20, TileColor::Blue, 9),
            numbered(21, TileColor::Yellow, 9),
            numbered(22, TileColor::Red, 9),
        ];
        let mut next_id = 30u8;
        let mut make_hand = |color: TileColor| -> Vec<Tile> {
            (0..21)
                .map(|i| {
                    let id = next_id;
                    next_id += 1;
                    numbered(id, color, ((i % 12) + 2) as u8)
                })
                .collect()
        };
        let deal = InitialDeal {
            indicator,
            starting_seat: Seat::South,
            hands: [
                south_hand,
                make_hand(TileColor::Red),
                make_hand(TileColor::Blue),
                make_hand(TileColor::Black),
            ],
        };
        let round = Okey101::new()
            .start_round_from_deal(
                &Okey101Config::solo(FoldingMode::NonFolding),
                deal,
                Deck::from_tiles(vec![numbered(100, TileColor::Red, 10)]).unwrap(),
            )
            .unwrap();
        let mut session = TableSession::from_okey101_state(round.state, 55);

        // Move tile ID 22 (originally at row 1, col 6) to empty slot (1, 14)
        let moved = parse(&session.move_rack_tile_json(1, 6, 1, 14));
        assert_eq!(moved["ok"], true);
        assert_eq!(moved["snapshot"]["rack"]["slots"][29]["id"], 22);

        // Open 5 pairs; tile ID 22 must remain anchored at slot (1, 14)
        let opened = parse(&session.open_101_pairs_json("[[1,2],[3,4],[5,6],[7,8],[9,10]]"));
        assert_eq!(opened["ok"], true);
        assert_eq!(
            opened["snapshot"]["table_pairs"].as_array().unwrap().len(),
            5
        );
        assert_eq!(opened["snapshot"]["rack"]["tile_count"], 12);
        assert_eq!(opened["snapshot"]["rack"]["slots"][29]["id"], 22);
    }

    #[test]
    fn okey101_katlamasiz_solo_start_sort_draw_and_safe_discard() {
        let mut session = TableSession::new();
        let started = parse(&session.start_session_json("okey101", "solo", "non_folding", 101));
        assert_eq!(started["ok"], true);
        let snap = &started["snapshot"];
        assert_eq!(snap["variant_id"], "okey101");
        assert_eq!(snap["play_mode"], "solo");
        assert_eq!(snap["folding_mode"], "non_folding");
        assert_eq!(snap["rack"]["rows"], 2);
        assert_eq!(snap["rack"]["cols"], 15);
        assert_eq!(snap["rack"]["tile_count"], 22);
        assert_eq!(snap["required_series_open_points"], 101);
        assert_eq!(snap["required_pairs_open_count"], 5);

        let sorted = parse(&session.sort_rack_json("runs"));
        assert_eq!(sorted["ok"], true);
        let sorted_sets = parse(&session.sort_rack_json("sets"));
        assert_eq!(sorted_sets["ok"], true);

        // Pick a non-okey tile (safe discard since no melds are opened yet)
        let safe_tile_id = sorted_sets["snapshot"]["rack"]["slots"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|s| s.as_object())
            .find(|t| t["is_real_okey"] == false)
            .expect("at least one non-okey tile")["id"]
            .as_i64()
            .unwrap() as i32;

        let discarded = parse(&session.discard_tile_json(safe_tile_id, false));
        assert_eq!(discarded["ok"], true);
        assert_eq!(discarded["snapshot"]["current_turn"], "east");
        assert_eq!(discarded["snapshot"]["phase"], "must_draw");

        let drawn = parse(&session.draw_from_stock_json());
        assert_eq!(drawn["ok"], true);
        assert_eq!(drawn["snapshot"]["phase"], "must_discard");
        assert_eq!(drawn["snapshot"]["rack"]["tile_count"], 22);
    }

    #[test]
    fn cross_variant_and_invalid_inputs_return_clean_errors() {
        let mut session = TableSession::new();
        assert_eq!(
            parse(&session.start_session_json("unknown", "solo", "", 1))["ok"],
            false
        );
        assert_eq!(
            parse(&session.start_session_json("classic", "invalid_mode", "", 1))["ok"],
            false
        );
        assert_eq!(
            parse(&session.start_session_json("okey101", "solo", "bogus", 1))["ok"],
            false
        );

        assert_eq!(
            parse(&session.start_session_json("classic", "solo", "", 5))["ok"],
            true
        );
        assert_eq!(
            parse(&session.open_101_series_json("[[1,2,3]]"))["ok"],
            false
        );
        assert_eq!(parse(&session.open_101_pairs_json("[[1,2]]"))["ok"], false);
        assert_eq!(parse(&session.lay_off_101_json(1, 1, "auto"))["ok"], false);
        assert_eq!(parse(&session.sort_rack_json("invalid"))["ok"], false);
        assert_eq!(
            parse(&session.move_rack_tile_json(-1, 0, 0, 0))["ok"],
            false
        );

        assert_eq!(
            parse(&session.start_session_json("okey101", "partnership", "folding", 9))["ok"],
            true
        );
        assert_eq!(parse(&session.declare_indicator_json())["ok"], false);
        assert_eq!(parse(&session.finish_classic_round_json(1))["ok"], false);
        assert_eq!(parse(&session.check_discard_guard_json(-5))["ok"], false);
    }
}
