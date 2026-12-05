//! Pure-Rust touch tutorial bridge wrapping `libreokey-tutorial` for Godot 4 Android clients.
//!
//! Strictly zero-information-leakage: all table snapshots and placement helpers are constructed
//! exclusively from [`TutorialSession::player_view`] (`Seat::South`). Kept free of Godot FFI
//! runtime types so full deterministic walkthroughs of all 7 tutorials (3 Basic + 4 Advanced) run
//! directly under host `cargo test`.

use std::str::FromStr;

use libreokey_101::{
    DiscardRiskReport, FoldingMode, LayOffPlacement, MeldId, Okey101Action, OpenKind,
    TurnPhase as Okey101Phase,
};
use libreokey_classic::{TurnPhase as ClassicPhase, WINNING_HAND_SIZE, validate_winning_hand};
use libreokey_core::{PlayMode, Seat, Team, Tile, TileFace, TileId, VariantId};
use libreokey_tutorial::{
    StepOutcome, TutorialAction, TutorialCatalog, TutorialDescriptor, TutorialHint, TutorialId,
    TutorialProgress, TutorialSession, TutorialStepSpec,
};
use libreokey_view::{ClassicPlayerView, Okey101PlayerView, PlayerEvent, PlayerView};
use serde::Serialize;

use crate::session::{MeldSlotDto, PairMeldDto, RackSnapshotDto, TableMeldDto, TileDto};

#[derive(Debug, Serialize)]
struct ErrorPayload {
    ok: bool,
    error: String,
}

#[derive(Debug, Serialize)]
struct TutorialListPayload {
    ok: bool,
    tutorials: &'static [TutorialDescriptor],
}

/// Compact per-seat public summary built strictly from a zero-leakage [`PlayerView`].
#[derive(Debug, Clone, Serialize)]
pub struct TutorialSeatSummaryDto {
    pub seat: Seat,
    pub team: Team,
    pub tile_count: usize,
    pub discard_count: usize,
    pub top_discard: Option<TileDto>,
    pub discard_tiles: Vec<TileDto>,
    pub has_opened: bool,
    pub open_kind: Option<OpenKind>,
    pub penalty_points: i32,
    pub has_discarded: bool,
}

/// Viewer-scoped table snapshot built exclusively from [`TutorialSession::player_view`].
///
/// Mirrors the mobile game table's JSON fields so `RackView`, `TileWidget`, and table melds
/// render identically without ever touching hidden opponent racks or closed stock ordering.
#[derive(Debug, Clone, Serialize)]
pub struct TutorialTableSnapshotDto {
    pub variant_id: &'static str,
    pub play_mode: PlayMode,
    pub folding_mode: Option<FoldingMode>,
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
    pub seat_summaries: Vec<TutorialSeatSummaryDto>,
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
    pub table_melds: Vec<TableMeldDto>,
    pub table_pairs: Vec<PairMeldDto>,
    pub risky_discards: Vec<DiscardRiskReport>,
    pub is_finished: bool,
}

#[derive(Debug, Serialize)]
struct TutorialStatePayload {
    ok: bool,
    descriptor: &'static TutorialDescriptor,
    progress: TutorialProgress,
    current_step: Option<TutorialStepSpec>,
    view: PlayerView,
    table_snapshot: TutorialTableSnapshotDto,
    #[serde(skip_serializing_if = "Option::is_none")]
    initial_events: Option<Vec<PlayerEvent>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    outcome: Option<StepOutcome>,
}

#[derive(Debug, Serialize)]
struct TutorialHintPayload {
    ok: bool,
    hint: TutorialHint,
    progress: TutorialProgress,
}

/// Stateful controller owning the active interactive [`TutorialSession`].
#[derive(Debug, Default)]
pub struct TutorialController {
    active: Option<TutorialSession>,
}

impl TutorialController {
    /// Creates an empty tutorial controller with no active lesson.
    pub fn new() -> Self {
        Self { active: None }
    }

    /// Lists all 7 built-in tutorials (3 Basic + 4 Advanced) from [`TutorialCatalog`].
    pub fn list_tutorials_json(&self) -> String {
        serde_json::to_string(&TutorialListPayload {
            ok: true,
            tutorials: TutorialCatalog::all(),
        })
        .expect("tutorial list payload is always JSON-serializable")
    }

    /// Starts a fresh deterministic tutorial session by `tutorial_id` slug.
    pub fn start_tutorial_json(&mut self, tutorial_id: &str) -> String {
        let trimmed = tutorial_id.trim();
        let id = match TutorialId::from_str(trimmed) {
            Ok(parsed) => parsed,
            Err(err) => return serialize_error(err.to_string()),
        };

        match TutorialSession::start(id) {
            Ok(session) => {
                let initial_events = session.initial_events().to_vec();
                let payload = build_state_payload(&session, Some(initial_events), None);
                self.active = Some(session);
                serde_json::to_string(&payload)
                    .expect("tutorial state payload is always JSON-serializable")
            }
            Err(err) => serialize_error(err.to_string()),
        }
    }

    /// Submits a learner [`TutorialAction`] serialized as JSON.
    ///
    /// Accepts either canonical `TutorialAction` serde JSON OR a 101 `lay_off` action with
    /// `"placement": "auto"` (resolved strictly against the viewer's [`PlayerView`]).
    pub fn submit_tutorial_action_json(&mut self, action_json: &str) -> String {
        let Some(session) = self.active.as_mut() else {
            return serialize_error("no active tutorial session".to_owned());
        };

        let action = match parse_tutorial_action(session, action_json) {
            Ok(parsed) => parsed,
            Err(err) => return serialize_error(err),
        };

        match session.submit_action(action) {
            Ok(outcome) => {
                let payload = build_state_payload(session, None, Some(outcome));
                serde_json::to_string(&payload)
                    .expect("tutorial action response payload is always JSON-serializable")
            }
            Err(err) => serialize_error(err.to_string()),
        }
    }

    /// Requests a curated step hint + live zero-leakage AI hint for the active tutorial step.
    pub fn request_tutorial_hint_json(&mut self) -> String {
        let Some(session) = self.active.as_mut() else {
            return serialize_error("no active tutorial session".to_owned());
        };

        let hint = session.request_hint();
        let progress = session.progress();
        serde_json::to_string(&TutorialHintPayload {
            ok: true,
            hint,
            progress,
        })
        .expect("tutorial hint payload is always JSON-serializable")
    }

    /// Resets the currently active tutorial session deterministically back to Step 0.
    pub fn reset_tutorial_json(&mut self) -> String {
        let Some(session) = self.active.as_mut() else {
            return serialize_error("no active tutorial session".to_owned());
        };

        session.reset();
        let initial_events = session.initial_events().to_vec();
        let payload = build_state_payload(session, Some(initial_events), None);
        serde_json::to_string(&payload).expect("tutorial reset payload is always JSON-serializable")
    }
}

fn build_state_payload(
    session: &TutorialSession,
    initial_events: Option<Vec<PlayerEvent>>,
    outcome: Option<StepOutcome>,
) -> TutorialStatePayload {
    let view = session.player_view();
    let table_snapshot = build_table_snapshot(&view);
    TutorialStatePayload {
        ok: true,
        descriptor: session.descriptor(),
        progress: session.progress(),
        current_step: session.current_step().cloned(),
        view,
        table_snapshot,
        initial_events,
        outcome,
    }
}

fn parse_tutorial_action(
    session: &TutorialSession,
    action_json: &str,
) -> Result<TutorialAction, String> {
    if let Ok(action) = serde_json::from_str::<TutorialAction>(action_json) {
        return Ok(action);
    }

    // Support mobile convenience `"placement": "auto"` for 101 `lay_off` by inspecting strictly
    // the zero-leakage `PlayerView` (never hidden state).
    let raw: serde_json::Value = serde_json::from_str(action_json)
        .map_err(|err| format!("invalid tutorial action JSON: {err}"))?;
    let variant = raw.get("variant").and_then(serde_json::Value::as_str);
    let action_obj = raw.get("action").and_then(serde_json::Value::as_object);

    if variant == Some(VariantId::OKEY_101)
        && let Some(obj) = action_obj
        && obj.get("action").and_then(serde_json::Value::as_str) == Some("lay_off")
        && let Some(payload) = obj.get("payload").and_then(serde_json::Value::as_object)
        && payload
            .get("placement")
            .and_then(serde_json::Value::as_str)
            .is_some_and(|p| p.eq_ignore_ascii_case("auto"))
    {
        let tile_id_raw = payload
            .get("tile_id")
            .and_then(serde_json::Value::as_u64)
            .ok_or_else(|| "missing or invalid tile_id in lay_off payload".to_owned())?;
        let meld_id_raw = payload
            .get("target_meld_id")
            .and_then(serde_json::Value::as_u64)
            .ok_or_else(|| "missing or invalid target_meld_id in lay_off payload".to_owned())?;

        let tile_id = TileId(
            u8::try_from(tile_id_raw)
                .map_err(|_| format!("invalid tile_id {tile_id_raw}: expected 0..=255"))?,
        );
        let target_meld_id =
            MeldId(u16::try_from(meld_id_raw).map_err(|_| {
                format!("invalid target_meld_id {meld_id_raw}: expected 0..=65535")
            })?);

        let view = session.player_view();
        let Some(v101) = view.as_okey101() else {
            return Err("lay_off is only valid in 101 Okey tutorials".to_owned());
        };
        let Some(tile) = v101.my_rack.tiles().find(|t| t.id() == tile_id) else {
            return Err(format!("tile {} is not on learner's rack", tile_id.value()));
        };
        let Some(meld) = v101.table_meld(target_meld_id) else {
            return Err(format!("table meld {target_meld_id} not found"));
        };
        let placements = meld.possible_lay_offs(tile, &v101.indicator);
        // Prefer SwapWildcard when swapping a real Okey on the table is legal; otherwise pick the
        // first legal placement.
        let placement = if placements.contains(&LayOffPlacement::SwapWildcard) {
            LayOffPlacement::SwapWildcard
        } else if let Some(&first) = placements.first() {
            first
        } else {
            return Err(format!(
                "tile {} cannot be laid off onto meld {}",
                tile_id.value(),
                target_meld_id
            ));
        };

        return Ok(TutorialAction::Okey101(Okey101Action::LayOff {
            tile_id,
            target_meld_id,
            placement,
        }));
    }

    serde_json::from_value::<TutorialAction>(raw)
        .map_err(|err| format!("invalid TutorialAction payload: {err}"))
}

fn build_table_snapshot(view: &PlayerView) -> TutorialTableSnapshotDto {
    match view {
        PlayerView::Classic(classic) => build_classic_tutorial_snapshot(classic),
        PlayerView::Okey101(okey101) => build_okey101_tutorial_snapshot(okey101),
    }
}

fn build_classic_tutorial_snapshot(view: &ClassicPlayerView) -> TutorialTableSnapshotDto {
    let indicator = view.indicator;
    let phase = match view.turn_phase {
        ClassicPhase::MustDraw => "must_draw",
        ClassicPhase::MustDiscard => "must_discard",
        ClassicPhase::Finished => "finished",
    };
    let prev_discard = view.drawable_discard();
    let seat_summaries = Seat::ALL
        .into_iter()
        .map(|s| {
            let pile = view.discard_pile(s);
            TutorialSeatSummaryDto {
                seat: s,
                team: s.team(),
                tile_count: view.tile_count(s),
                discard_count: pile.len(),
                top_discard: pile.last().map(|t| TileDto::from_tile(t, &indicator)),
                discard_tiles: pile
                    .iter()
                    .map(|t| TileDto::from_tile(t, &indicator))
                    .collect(),
                has_opened: false,
                open_kind: None,
                penalty_points: 0,
                has_discarded: view.has_discarded[s.index()],
            }
        })
        .collect();

    let legal_finish_tile_ids = compute_classic_legal_finishes(view);

    TutorialTableSnapshotDto {
        variant_id: VariantId::CLASSIC,
        play_mode: view.config.play_mode,
        folding_mode: None,
        current_turn: view.current_turn,
        current_team: view.current_turn.team(),
        phase,
        turn_number: view.turn_number,
        stock_remaining: view.stock_remaining,
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: view.is_my_turn()
            && view.turn_phase == ClassicPhase::MustDraw
            && view.stock_remaining > 0,
        can_draw_discard: view.is_my_turn()
            && view.turn_phase == ClassicPhase::MustDraw
            && prev_discard.is_some(),
        prev_discard_tile: prev_discard.map(|t| TileDto::from_tile(&t, &indicator)),
        rack: RackSnapshotDto::from_rack(&view.my_rack, &indicator),
        seat_summaries,
        can_declare_indicator: view.can_declare_indicator(),
        indicator_declared_by: view.indicator_declared_by,
        legal_finish_tile_ids,
        required_series_open_points: None,
        required_pairs_open_count: None,
        highest_series_open: None,
        highest_pairs_open: None,
        has_current_seat_opened: false,
        has_partner_opened: false,
        turn_drawn_from_discard: None,
        table_melds: Vec::new(),
        table_pairs: Vec::new(),
        risky_discards: Vec::new(),
        is_finished: view.is_finished(),
    }
}

fn compute_classic_legal_finishes(view: &ClassicPlayerView) -> Vec<u8> {
    if !view.is_my_turn() || view.turn_phase != ClassicPhase::MustDiscard {
        return Vec::new();
    }
    let tiles: Vec<Tile> = view.my_rack.tiles().collect();
    if tiles.len() != WINNING_HAND_SIZE + 1 {
        return Vec::new();
    }
    let mut legal = Vec::new();
    for (idx, candidate) in tiles.iter().enumerate() {
        let remaining: Vec<Tile> = tiles
            .iter()
            .enumerate()
            .filter_map(|(i, &t)| (i != idx).then_some(t))
            .collect();
        if validate_winning_hand(&remaining, &view.indicator).is_some() {
            legal.push(candidate.id().value());
        }
    }
    legal
}

fn build_okey101_tutorial_snapshot(view: &Okey101PlayerView) -> TutorialTableSnapshotDto {
    let indicator = view.indicator;
    let phase = match view.turn_phase {
        Okey101Phase::MustDraw => "must_draw",
        Okey101Phase::MustDiscard => "must_discard",
        Okey101Phase::Finished => "finished",
    };
    let prev_discard = view.drawable_discard();
    let seat_summaries = Seat::ALL
        .into_iter()
        .map(|s| {
            let pile = view.discard_pile(s);
            TutorialSeatSummaryDto {
                seat: s,
                team: s.team(),
                tile_count: view.tile_count(s),
                discard_count: pile.len(),
                top_discard: pile.last().map(|t| TileDto::from_tile(t, &indicator)),
                discard_tiles: pile
                    .iter()
                    .map(|t| TileDto::from_tile(t, &indicator))
                    .collect(),
                has_opened: view.has_seat_opened(s),
                open_kind: view.opening(s).map(|o| o.kind),
                penalty_points: view.total_penalty_points(s),
                has_discarded: !pile.is_empty(),
            }
        })
        .collect();

    let table_melds = view
        .table_melds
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

    let table_pairs = view
        .table_pairs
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

    let risky_discards = if view.is_finished() {
        Vec::new()
    } else {
        view.discard_risks()
    };

    TutorialTableSnapshotDto {
        variant_id: VariantId::OKEY_101,
        play_mode: view.config.play_mode,
        folding_mode: Some(view.config.folding),
        current_turn: view.current_turn,
        current_team: view.current_turn.team(),
        phase,
        turn_number: view.turn_number,
        stock_remaining: view.stock_remaining,
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: view.is_my_turn()
            && view.turn_phase == Okey101Phase::MustDraw
            && view.stock_remaining > 0,
        can_draw_discard: view.is_my_turn()
            && view.turn_phase == Okey101Phase::MustDraw
            && prev_discard.is_some(),
        prev_discard_tile: prev_discard.map(|t| TileDto::from_tile(&t, &indicator)),
        rack: RackSnapshotDto::from_rack(&view.my_rack, &indicator),
        seat_summaries,
        can_declare_indicator: false,
        indicator_declared_by: None,
        legal_finish_tile_ids: Vec::new(),
        required_series_open_points: Some(view.required_series_open_points()),
        required_pairs_open_count: Some(view.required_pairs_open_count()),
        highest_series_open: view.highest_series_open,
        highest_pairs_open: view.highest_pairs_open,
        has_current_seat_opened: view.has_seat_opened(view.viewer),
        has_partner_opened: view.has_partner_opened(view.viewer),
        turn_drawn_from_discard: view.must_use_discard_tile.map(TileId::value),
        table_melds,
        table_pairs,
        risky_discards,
        is_finished: view.is_finished(),
    }
}

fn serialize_error(error: String) -> String {
    serde_json::to_string(&ErrorPayload { ok: false, error })
        .expect("error payload is always JSON-serializable")
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use super::*;

    fn parse(raw: &str) -> Value {
        serde_json::from_str(raw).expect("valid JSON")
    }

    #[test]
    fn list_tutorials_returns_3_basic_and_4_advanced_lessons() {
        let controller = TutorialController::new();
        let listed = parse(&controller.list_tutorials_json());
        assert_eq!(listed["ok"], true);
        let list = listed["tutorials"].as_array().expect("tutorials array");
        assert_eq!(list.len(), 7);

        let basic_count = list.iter().filter(|t| t["tier"] == "basic").count();
        let advanced_count = list.iter().filter(|t| t["tier"] == "advanced").count();
        assert_eq!(basic_count, 3);
        assert_eq!(advanced_count, 4);
    }

    #[test]
    fn tutorial_walkthrough_hints_wrong_move_and_reset_all_7_scenarios() {
        let mut controller = TutorialController::new();
        assert_eq!(parse(&controller.request_tutorial_hint_json())["ok"], false);
        assert_eq!(parse(&controller.reset_tutorial_json())["ok"], false);
        assert_eq!(
            parse(&controller.start_tutorial_json("nonexistent"))["ok"],
            false
        );

        for tutorial_id in TutorialId::ALL {
            let started = parse(&controller.start_tutorial_json(tutorial_id.as_str()));
            assert_eq!(started["ok"], true, "failed to start {tutorial_id}");
            assert_eq!(started["progress"]["completed"], false);
            assert_eq!(started["progress"]["step_index"], 0);
            assert!(started["current_step"].is_object());
            assert!(started["table_snapshot"]["rack"]["slots"].is_array());

            // Request a hint on step 0 and verify curated + spotlight fields
            let hint_res = parse(&controller.request_tutorial_hint_json());
            assert_eq!(hint_res["ok"], true);
            assert!(!hint_res["hint"]["hint_tr"].as_str().unwrap().is_empty());
            assert!(!hint_res["hint"]["hint_en"].as_str().unwrap().is_empty());
            assert!(hint_res["hint"]["spotlight"].is_object());
            assert_eq!(hint_res["progress"]["hints_used"], 1);

            // Reset clears hints_used back to 0
            let reset_res = parse(&controller.reset_tutorial_json());
            assert_eq!(reset_res["ok"], true);
            assert_eq!(reset_res["progress"]["hints_used"], 0);
            assert_eq!(reset_res["progress"]["step_index"], 0);

            // Walk through every step using the canonical action from `current_step`
            let total_steps = reset_res["progress"]["total_steps"].as_u64().unwrap() as usize;
            let mut step_payload = reset_res;
            for step_idx in 0..total_steps {
                let canonical = step_payload["current_step"]["canonical_action"].clone();
                let action_json = serde_json::to_string(&canonical).unwrap();
                let res = parse(&controller.submit_tutorial_action_json(&action_json));
                assert_eq!(
                    res["ok"], true,
                    "canonical action failed on {tutorial_id} step {step_idx}: {res}"
                );
                if step_idx + 1 == total_steps {
                    assert_eq!(res["outcome"]["outcome"], "completed");
                    assert_eq!(res["progress"]["completed"], true);
                } else {
                    assert_eq!(res["outcome"]["outcome"], "advanced");
                    assert_eq!(res["progress"]["step_index"], step_idx + 1);
                }
                step_payload = res;
            }
        }
    }

    #[test]
    fn tutorial_wrong_move_and_auto_layoff_work_cleanly() {
        let mut controller = TutorialController::new();
        let started = parse(&controller.start_tutorial_json("classic_basics"));
        assert_eq!(started["ok"], true);

        // Step 0 expects DeclareIndicator; submitting DrawFromStock returns WrongMove cleanly
        let wrong = parse(&controller.submit_tutorial_action_json(
            r#"{"variant":"classic","action":{"action":"draw_from_stock"}}"#,
        ));
        assert_eq!(wrong["ok"], true);
        assert_eq!(wrong["outcome"]["outcome"], "wrong_move");
        assert_eq!(wrong["progress"]["step_index"], 0);
        assert_eq!(wrong["progress"]["mistakes_made"], 1);

        // Verify `"placement": "auto"` works on Okey101Basics step 2 (LayOff onto Meld 1)
        let mut s101 = parse(&controller.start_tutorial_json("okey101_basics"));
        for _ in 0..2 {
            let canonical =
                serde_json::to_string(&s101["current_step"]["canonical_action"]).unwrap();
            s101 = parse(&controller.submit_tutorial_action_json(&canonical));
            assert_eq!(s101["outcome"]["outcome"], "advanced");
        }
        let tile_id = s101["current_step"]["canonical_action"]["action"]["payload"]["tile_id"]
            .as_u64()
            .unwrap();
        let meld_id =
            s101["current_step"]["canonical_action"]["action"]["payload"]["target_meld_id"]
                .as_u64()
                .unwrap();
        let auto_action = format!(
            r#"{{"variant":"okey101","action":{{"action":"lay_off","payload":{{"tile_id":{tile_id},"target_meld_id":{meld_id},"placement":"auto"}}}}}}"#
        );
        let auto_res = parse(&controller.submit_tutorial_action_json(&auto_action));
        assert_eq!(auto_res["ok"], true);
        assert_eq!(auto_res["outcome"]["outcome"], "advanced");
    }
}
