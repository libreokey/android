//! Pure-Rust online protocol, Proof-of-Work, room-code validation, quick-chat catalog,
//! achievement catalog, and zero-leakage `PlayerView` snapshot projection helpers for the
//! LibreOkey Android GDExtension bridge.
//!
//! Kept strictly independent of Godot FFI runtime types so every online helper is directly
//! unit-tested on host targets via `cargo test`.

use libreokey_101::{DiscardRiskReport, FoldingMode, OpenKind, TurnPhase as Okey101Phase};
use libreokey_achievements::{
    AchievementCategory, AchievementScope, AchievementTier, RarestBadgeSelection, all_achievements,
};
use libreokey_classic::{TurnPhase as ClassicPhase, validate_winning_hand};
use libreokey_core::{PlayMode, Seat, Team, TileFace, VariantId};
use libreokey_protocol::{
    ClientEnvelope, ClientMessage, DEFAULT_QUICK_CHAT_COOLDOWN_MS, PROTOCOL_VERSION,
    QuickChatPhrase, RequestId, RoomCode, SeatOccupant, ServerEnvelope, TableSnapshot,
};
use libreokey_view::{ClassicPlayerView, Okey101PlayerView, PlayerView};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::session::{MeldSlotDto, PairMeldDto, RackSnapshotDto, TableMeldDto, TileDto};

/// Domain separator prefix matching `libreokey/server`'s `auth::pow::POW_DOMAIN_PREFIX`
/// byte-for-byte (`"libreokey:register_pow:v1:"`).
pub const POW_DOMAIN_PREFIX: &str = "libreokey:register_pow:v1:";

/// Safety upper bound on client-side registration PoW difficulty to protect mobile CPUs from
/// malicious or misconfigured custom servers.
pub const MAX_CLIENT_POW_DIFFICULTY: u8 = 32;

#[derive(Debug, Serialize)]
struct ErrorPayload {
    ok: bool,
    error: String,
}

#[derive(Debug, Serialize)]
struct PowSolveResponse {
    ok: bool,
    username_normalized: String,
    difficulty: u8,
    pow_nonce: u64,
    leading_zero_bits: u32,
}

#[derive(Debug, Serialize)]
struct EncodedEnvelopeResponse {
    ok: bool,
    protocol_version: u16,
    #[serde(skip_serializing_if = "Option::is_none")]
    request_id: Option<u64>,
    wire_json: String,
}

#[derive(Debug, Serialize)]
struct DecodedEnvelopeResponse {
    ok: bool,
    protocol_version: u16,
    #[serde(skip_serializing_if = "Option::is_none")]
    request_id: Option<u64>,
    envelope: ServerEnvelope,
}

#[derive(Debug, Serialize)]
struct QuickChatPhraseDto {
    id: &'static str,
    i18n_key: &'static str,
    tr: &'static str,
    en: &'static str,
}

#[derive(Debug, Serialize)]
struct QuickChatCatalogResponse {
    ok: bool,
    cooldown_ms: u64,
    phrases: Vec<QuickChatPhraseDto>,
}

#[derive(Debug, Serialize)]
struct AchievementCatalogEntryDto {
    id: String,
    title_key: String,
    description_key: String,
    scope: AchievementScope,
    online_eligible: bool,
    local_eligible: bool,
    category: AchievementCategory,
    tier: AchievementTier,
    badge_icon: String,
    hidden: bool,
    target_progress: u32,
}

#[derive(Debug, Serialize)]
struct AchievementCatalogResponse {
    ok: bool,
    count: usize,
    achievements: Vec<AchievementCatalogEntryDto>,
}

#[derive(Debug, Serialize)]
struct RoomCodeValidationResponse {
    ok: bool,
    valid: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    normalized: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    suffix: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Debug, Serialize)]
struct OnlineSeatSummaryDto {
    seat: Seat,
    team: Team,
    kind: &'static str,
    display_name: String,
    has_pin: bool,
    ai_difficulty: Option<String>,
    connected: bool,
    account_id: Option<String>,
    rarest_badge: Option<RarestBadgeSelection>,
    tile_count: usize,
    discard_count: usize,
    top_discard: Option<TileDto>,
    has_opened: bool,
    open_kind: Option<OpenKind>,
    penalty_points: i32,
    has_discarded: bool,
}

#[derive(Debug, Serialize)]
struct OnlineTableSnapshotDto {
    variant_id: &'static str,
    play_mode: PlayMode,
    folding_mode: Option<FoldingMode>,
    session_mode: &'static str,
    is_hotseat: bool,
    ai_difficulty: String,
    seed: u64,
    current_turn: Seat,
    current_team: Team,
    current_seat_kind: &'static str,
    current_seat_name: String,
    current_seat_has_pin: bool,
    requires_curtain: bool,
    unlocked_seat: Option<Seat>,
    viewer_seat: Option<Seat>,
    is_my_turn: bool,
    phase: &'static str,
    turn_number: u32,
    stock_remaining: usize,
    indicator: TileFace,
    okey_face: TileFace,
    can_draw_stock: bool,
    can_draw_discard: bool,
    prev_discard_tile: Option<TileDto>,
    rack: RackSnapshotDto,
    seat_summaries: Vec<OnlineSeatSummaryDto>,
    can_declare_indicator: bool,
    indicator_declared_by: Option<Seat>,
    legal_finish_tile_ids: Vec<u8>,
    required_series_open_points: Option<u16>,
    required_pairs_open_count: Option<usize>,
    highest_series_open: Option<u16>,
    highest_pairs_open: Option<usize>,
    has_current_seat_opened: bool,
    has_partner_opened: bool,
    turn_drawn_from_discard: Option<u8>,
    turn_used_discard_tile: bool,
    table_melds: Vec<TableMeldDto>,
    table_pairs: Vec<PairMeldDto>,
    risky_discards: Vec<DiscardRiskReport>,
    is_finished: bool,
    round_summary: Option<serde_json::Value>,
}

#[derive(Debug, Serialize)]
struct ProjectedOnlineViewResponse {
    ok: bool,
    snapshot: OnlineTableSnapshotDto,
}

/// Computes the deterministic SHA-256 Proof-of-Work digest matching `libreokey/server`:
/// `SHA-256("libreokey:register_pow:v1:" || username_normalized || ":" || decimal(pow_nonce))`.
pub fn pow_digest(username_normalized: &str, pow_nonce: u64) -> [u8; 32] {
    let mut hasher = Sha256::new();
    hasher.update(POW_DOMAIN_PREFIX.as_bytes());
    hasher.update(username_normalized.as_bytes());
    hasher.update(b":");
    hasher.update(pow_nonce.to_string().as_bytes());
    hasher.finalize().into()
}

/// Counts the number of leading zero bits in a 256-bit SHA-256 digest.
pub fn leading_zero_bits(digest: &[u8; 32]) -> u32 {
    let mut total = 0_u32;
    for &byte in digest {
        if byte == 0 {
            total += 8;
        } else {
            total += byte.leading_zeros();
            break;
        }
    }
    total
}

/// Verifies whether `pow_nonce` satisfies `difficulty` leading zero bits for `username`.
pub fn verify_registration_pow(username: &str, pow_nonce: u64, difficulty: u8) -> bool {
    if difficulty == 0 {
        return true;
    }
    let normalized = username.trim().to_ascii_lowercase();
    let digest = pow_digest(&normalized, pow_nonce);
    leading_zero_bits(&digest) >= u32::from(difficulty)
}

/// Solves the server's deterministic registration Proof-of-Work challenge for `(username, difficulty)`
/// and returns JSON:
/// `{"ok":true,"username_normalized":...,"difficulty":...,"pow_nonce":...,"leading_zero_bits":...}`.
pub fn solve_registration_pow_json(username: &str, difficulty: i32) -> String {
    let normalized = username.trim().to_ascii_lowercase();
    if normalized.is_empty() {
        return serialize_error("username cannot be empty for Proof-of-Work".to_owned());
    }
    if difficulty < 0 || difficulty > i32::from(MAX_CLIENT_POW_DIFFICULTY) {
        return serialize_error(format!(
            "unsupported PoW difficulty {difficulty}: expected 0..={MAX_CLIENT_POW_DIFFICULTY}"
        ));
    }
    let diff = difficulty as u8;
    if diff == 0 {
        let digest = pow_digest(&normalized, 0);
        return serde_json::to_string(&PowSolveResponse {
            ok: true,
            username_normalized: normalized,
            difficulty: 0,
            pow_nonce: 0,
            leading_zero_bits: leading_zero_bits(&digest),
        })
        .expect("PoW solve response is always JSON-serializable");
    }

    for nonce in 0..=u64::MAX {
        let digest = pow_digest(&normalized, nonce);
        let zeros = leading_zero_bits(&digest);
        if zeros >= u32::from(diff) {
            return serde_json::to_string(&PowSolveResponse {
                ok: true,
                username_normalized: normalized,
                difficulty: diff,
                pow_nonce: nonce,
                leading_zero_bits: zeros,
            })
            .expect("PoW solve response is always JSON-serializable");
        }
    }
    unreachable!("256-bit SHA-256 search space always finds a nonce for difficulty <= 32")
}

/// Validates a `ClientMessage` JSON payload and wraps it into a versioned [`ClientEnvelope`]
/// stamped with [`PROTOCOL_VERSION`] and optional `request_id` (`request_id > 0`).
pub fn encode_client_envelope_json(request_id: i64, message_json: &str) -> String {
    let message: ClientMessage = match serde_json::from_str(message_json) {
        Ok(msg) => msg,
        Err(err) => {
            return serialize_error(format!("invalid client message json: {err}"));
        }
    };

    let envelope = if request_id > 0 {
        ClientEnvelope::with_request_id(RequestId(request_id as u64), message)
    } else {
        ClientEnvelope::new(message)
    };

    let wire_json = match envelope.to_json() {
        Ok(encoded) => encoded,
        Err(err) => return serialize_error(err.to_string()),
    };

    serde_json::to_string(&EncodedEnvelopeResponse {
        ok: true,
        protocol_version: PROTOCOL_VERSION,
        request_id: envelope.request_id.map(RequestId::value),
        wire_json,
    })
    .expect("encoded envelope response is always JSON-serializable")
}

/// Decodes and version-validates an incoming [`ServerEnvelope`] wire JSON string.
pub fn decode_server_envelope_json(raw_json: &str) -> String {
    let envelope = match ServerEnvelope::from_json(raw_json) {
        Ok(env) => env,
        Err(err) => return serialize_error(err.to_string()),
    };

    serde_json::to_string(&DecodedEnvelopeResponse {
        ok: true,
        protocol_version: envelope.protocol_version,
        request_id: envelope.request_id.map(RequestId::value),
        envelope,
    })
    .expect("decoded envelope response is always JSON-serializable")
}

/// Lists all 12 curated non-toxic [`QuickChatPhrase`] presets alongside the protocol cooldown.
pub fn list_quick_chat_phrases_json() -> String {
    let phrases = QuickChatPhrase::ALL
        .into_iter()
        .map(|phrase| QuickChatPhraseDto {
            id: phrase.as_str(),
            i18n_key: phrase.i18n_key(),
            tr: phrase.tr(),
            en: phrase.en(),
        })
        .collect();

    serde_json::to_string(&QuickChatCatalogResponse {
        ok: true,
        cooldown_ms: DEFAULT_QUICK_CHAT_COOLDOWN_MS,
        phrases,
    })
    .expect("quick chat catalog response is always JSON-serializable")
}

/// Lists all 27 built-in LibreOkey achievement definitions from `libreokey-achievements`.
pub fn list_achievements_catalog_json() -> String {
    let definitions = all_achievements();
    let achievements: Vec<AchievementCatalogEntryDto> = definitions
        .iter()
        .map(|def| AchievementCatalogEntryDto {
            id: def.id.as_str().to_owned(),
            title_key: def.title_key.to_string(),
            description_key: def.description_key.to_string(),
            scope: def.scope,
            online_eligible: def.scope.is_online_eligible(),
            local_eligible: def.scope.is_local_eligible(),
            category: def.category,
            tier: def.tier,
            badge_icon: def.badge_icon.to_string(),
            hidden: def.hidden,
            target_progress: def.target_progress,
        })
        .collect();

    let count = achievements.len();
    serde_json::to_string(&AchievementCatalogResponse {
        ok: true,
        count,
        achievements,
    })
    .expect("achievement catalog response is always JSON-serializable")
}

/// Validates and normalizes a friend-table [`RoomCode`] (`OKY-XXXX`), rejecting ambiguous
/// characters (`0`, `O`, `1`, `I`, `L`) and malformed prefixes.
pub fn validate_room_code_json(code: &str) -> String {
    let payload = match RoomCode::parse(code) {
        Ok(parsed) => RoomCodeValidationResponse {
            ok: true,
            valid: true,
            normalized: Some(parsed.as_str().to_owned()),
            suffix: Some(parsed.suffix().to_owned()),
            error: None,
        },
        Err(err) => RoomCodeValidationResponse {
            ok: false,
            valid: false,
            normalized: None,
            suffix: None,
            error: Some(err.to_string()),
        },
    };

    serde_json::to_string(&payload).expect("room code validation response is always serializable")
}

/// Projects a server-authoritative zero-leakage [`PlayerView`] JSON (and optional
/// [`TableSnapshot`] JSON) into the unified table snapshot schema consumed by `game_table.gd`.
pub fn project_online_view_json(view_json: &str, table_json: &str) -> String {
    let view: PlayerView = match serde_json::from_str(view_json) {
        Ok(parsed) => parsed,
        Err(err) => return serialize_error(format!("invalid online PlayerView json: {err}")),
    };

    let table_snapshot: Option<TableSnapshot> = if table_json.trim().is_empty() {
        None
    } else {
        serde_json::from_str(table_json).ok()
    };

    let snapshot = match view {
        PlayerView::Classic(classic) => project_classic_online(&classic, table_snapshot.as_ref()),
        PlayerView::Okey101(okey101) => project_okey101_online(&okey101, table_snapshot.as_ref()),
    };

    serde_json::to_string(&ProjectedOnlineViewResponse { ok: true, snapshot })
        .expect("projected online view is always JSON-serializable")
}

fn occupant_metadata(
    table: Option<&TableSnapshot>,
    seat: Seat,
) -> (
    &'static str,
    String,
    Option<String>,
    bool,
    Option<String>,
    Option<RarestBadgeSelection>,
) {
    if let Some(snapshot) = table
        && let Some(entry) = snapshot.seats.iter().find(|entry| entry.seat == seat)
    {
        match &entry.occupant {
            SeatOccupant::Human {
                account_id,
                username,
                connected,
                rarest_badge,
            } => {
                return (
                    "human",
                    username.clone(),
                    None,
                    *connected,
                    Some(account_id.as_str().to_owned()),
                    rarest_badge.clone(),
                );
            }
            SeatOccupant::AiBot { difficulty, .. } => {
                return (
                    "ai",
                    format!("AI {}", default_seat_name(seat)),
                    Some(difficulty.clone()),
                    true,
                    None,
                    None,
                );
            }
            SeatOccupant::Empty => {
                return (
                    "empty",
                    default_seat_name(seat).to_owned(),
                    None,
                    false,
                    None,
                    None,
                );
            }
        }
    }

    (
        "human",
        default_seat_name(seat).to_owned(),
        None,
        true,
        None,
        None,
    )
}

fn project_classic_online(
    view: &ClassicPlayerView,
    table: Option<&TableSnapshot>,
) -> OnlineTableSnapshotDto {
    let indicator = view.indicator;
    let is_finished = view.is_finished();
    let is_my_turn = view.is_my_turn();
    let phase = match view.turn_phase {
        ClassicPhase::MustDraw => "must_draw",
        ClassicPhase::MustDiscard => "must_discard",
        ClassicPhase::Finished => "finished",
    };

    let prev_discard = view.drawable_discard();
    let legal_finish_tile_ids = if is_my_turn && view.turn_phase == ClassicPhase::MustDiscard {
        compute_classic_legal_finish_ids(view)
    } else {
        Vec::new()
    };

    let seat_summaries: Vec<OnlineSeatSummaryDto> = Seat::ALL
        .into_iter()
        .map(|seat| {
            let (kind, display_name, ai_difficulty, connected, account_id, rarest_badge) =
                occupant_metadata(table, seat);
            let idx = seat.index();
            OnlineSeatSummaryDto {
                seat,
                team: seat.team(),
                kind,
                display_name,
                has_pin: false,
                ai_difficulty,
                connected,
                account_id,
                rarest_badge,
                tile_count: view.seat_tile_counts[idx],
                discard_count: view.discard_piles[idx].len(),
                top_discard: view.discard_piles[idx]
                    .last()
                    .map(|t| TileDto::from_tile(t, &indicator)),
                has_opened: false,
                open_kind: None,
                penalty_points: 0,
                has_discarded: view.has_discarded[idx],
            }
        })
        .collect();

    let (current_seat_kind, current_seat_name, _, _, _, _) =
        occupant_metadata(table, view.current_turn);
    let ai_difficulty = table
        .and_then(|t| t.rules.ai_difficulty.clone())
        .unwrap_or_else(|| "medium".to_owned());

    OnlineTableSnapshotDto {
        variant_id: VariantId::CLASSIC,
        play_mode: view.config.play_mode,
        folding_mode: None,
        session_mode: "online",
        is_hotseat: false,
        ai_difficulty,
        seed: 0,
        current_turn: view.current_turn,
        current_team: view.current_turn.team(),
        current_seat_kind,
        current_seat_name,
        current_seat_has_pin: false,
        requires_curtain: false,
        unlocked_seat: Some(view.viewer),
        viewer_seat: Some(view.viewer),
        is_my_turn,
        phase,
        turn_number: view.turn_number,
        stock_remaining: view.stock_remaining,
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: is_my_turn
            && view.turn_phase == ClassicPhase::MustDraw
            && view.stock_remaining > 0,
        can_draw_discard: is_my_turn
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
        turn_used_discard_tile: true,
        table_melds: Vec::new(),
        table_pairs: Vec::new(),
        risky_discards: Vec::new(),
        is_finished,
        round_summary: view
            .summary
            .as_ref()
            .map(|s| serde_json::to_value(s).expect("classic round summary is serializable")),
    }
}

fn compute_classic_legal_finish_ids(view: &ClassicPlayerView) -> Vec<u8> {
    let tiles: Vec<_> = view.my_rack.tiles().collect();
    if tiles.len() != 15 {
        return Vec::new();
    }
    let mut legal = Vec::new();
    for discard_idx in 0..tiles.len() {
        let mut remaining = Vec::with_capacity(14);
        for (idx, tile) in tiles.iter().enumerate() {
            if idx != discard_idx {
                remaining.push(*tile);
            }
        }
        if validate_winning_hand(&remaining, &view.indicator).is_some() {
            legal.push(tiles[discard_idx].id().value());
        }
    }
    legal
}

fn project_okey101_online(
    view: &Okey101PlayerView,
    table: Option<&TableSnapshot>,
) -> OnlineTableSnapshotDto {
    let indicator = view.indicator;
    let is_finished = view.is_finished();
    let is_my_turn = view.is_my_turn();
    let phase = match view.turn_phase {
        Okey101Phase::MustDraw => "must_draw",
        Okey101Phase::MustDiscard => "must_discard",
        Okey101Phase::Finished => "finished",
    };

    let prev_discard = view.drawable_discard();

    let seat_summaries: Vec<OnlineSeatSummaryDto> = Seat::ALL
        .into_iter()
        .map(|seat| {
            let (kind, display_name, ai_difficulty, connected, account_id, rarest_badge) =
                occupant_metadata(table, seat);
            let idx = seat.index();
            OnlineSeatSummaryDto {
                seat,
                team: seat.team(),
                kind,
                display_name,
                has_pin: false,
                ai_difficulty,
                connected,
                account_id,
                rarest_badge,
                tile_count: view.seat_tile_counts[idx],
                discard_count: view.discard_piles[idx].len(),
                top_discard: view.discard_piles[idx]
                    .last()
                    .map(|t| TileDto::from_tile(t, &indicator)),
                has_opened: view.has_seat_opened(seat),
                open_kind: view.opening(seat).map(|o| o.kind),
                penalty_points: view.total_penalty_points(seat),
                has_discarded: !view.discard_piles[idx].is_empty(),
            }
        })
        .collect();

    let table_melds: Vec<TableMeldDto> = view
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

    let table_pairs: Vec<PairMeldDto> = view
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

    let risky_discards = if is_finished {
        Vec::new()
    } else {
        view.discard_risks()
    };

    let (current_seat_kind, current_seat_name, _, _, _, _) =
        occupant_metadata(table, view.current_turn);
    let ai_difficulty = table
        .and_then(|t| t.rules.ai_difficulty.clone())
        .unwrap_or_else(|| "medium".to_owned());

    OnlineTableSnapshotDto {
        variant_id: VariantId::OKEY_101,
        play_mode: view.config.play_mode,
        folding_mode: Some(view.config.folding),
        session_mode: "online",
        is_hotseat: false,
        ai_difficulty,
        seed: 0,
        current_turn: view.current_turn,
        current_team: view.current_turn.team(),
        current_seat_kind,
        current_seat_name,
        current_seat_has_pin: false,
        requires_curtain: false,
        unlocked_seat: Some(view.viewer),
        viewer_seat: Some(view.viewer),
        is_my_turn,
        phase,
        turn_number: view.turn_number,
        stock_remaining: view.stock_remaining,
        indicator: indicator.face(),
        okey_face: indicator.okey_face(),
        can_draw_stock: is_my_turn
            && view.turn_phase == Okey101Phase::MustDraw
            && view.stock_remaining > 0,
        can_draw_discard: is_my_turn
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
        turn_drawn_from_discard: view.must_use_discard_tile.map(|t| t.value()),
        turn_used_discard_tile: view.must_use_discard_tile.is_none(),
        table_melds,
        table_pairs,
        risky_discards,
        is_finished,
        round_summary: view
            .summary
            .as_ref()
            .map(|s| serde_json::to_value(s).expect("okey101 round summary is serializable")),
    }
}

fn default_seat_name(seat: Seat) -> &'static str {
    match seat {
        Seat::South => "Güney",
        Seat::East => "Doğu",
        Seat::North => "Kuzey",
        Seat::West => "Batı",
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
    use libreokey_101::{Okey101, Okey101Config};
    use libreokey_achievements::{AchievementId, RarityTier, UnlockRate};
    use libreokey_classic::{ClassicConfig, ClassicOkey};
    use libreokey_core::{OkeyVariant, SeededRng};
    use libreokey_protocol::{
        AccountId, ClientPlatform, Hello, SeatOccupancy, ServerHello, ServerMessage, TableId,
        TableKind, TableRuleConfig,
    };
    use libreokey_view::{project_classic_view, project_okey101_view};
    use serde_json::Value;

    use super::*;

    #[test]
    fn pow_solver_matches_server_sha256_format_and_normalizes_username() {
        let difficulty = 12;
        let raw = solve_registration_pow_json("  OkeyMaster  ", difficulty);
        let parsed: Value = serde_json::from_str(&raw).expect("valid pow json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["username_normalized"], "okeymaster");
        assert_eq!(parsed["difficulty"], difficulty);

        let nonce = parsed["pow_nonce"].as_u64().expect("pow_nonce u64");
        assert!(verify_registration_pow(
            "okeymaster",
            nonce,
            difficulty as u8
        ));

        // Verify directly against raw server digest formula:
        // SHA-256("libreokey:register_pow:v1:{username_normalized}:{nonce}")
        let mut hasher = Sha256::new();
        hasher.update(format!("libreokey:register_pow:v1:okeymaster:{nonce}").as_bytes());
        let digest: [u8; 32] = hasher.finalize().into();
        let zeros = leading_zero_bits(&digest);
        assert!(zeros >= difficulty as u32);
        assert_eq!(
            parsed["leading_zero_bits"].as_u64().unwrap(),
            u64::from(zeros)
        );
    }

    #[test]
    fn pow_solver_handles_zero_difficulty_and_rejects_invalid_inputs() {
        let zero = solve_registration_pow_json("Alice", 0);
        let parsed: Value = serde_json::from_str(&zero).expect("valid json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["pow_nonce"], 0);

        let empty_user = solve_registration_pow_json("   ", 8);
        let parsed_empty: Value = serde_json::from_str(&empty_user).expect("valid json");
        assert_eq!(parsed_empty["ok"], false);

        let negative = solve_registration_pow_json("alice", -1);
        let parsed_neg: Value = serde_json::from_str(&negative).expect("valid json");
        assert_eq!(parsed_neg["ok"], false);

        let too_high = solve_registration_pow_json("alice", 33);
        let parsed_high: Value = serde_json::from_str(&too_high).expect("valid json");
        assert_eq!(parsed_high["ok"], false);
    }

    #[test]
    fn client_and_server_envelope_roundtrip_and_version_guard() {
        let hello = ClientMessage::Hello(Hello {
            client_platform: ClientPlatform::Android,
            client_version: "0.1.0".to_owned(),
            locale: "tr-TR".to_owned(),
            device_fingerprint: "fp-android-1234".to_owned(),
        });
        let msg_json = serde_json::to_string(&hello).expect("serialize hello");
        let encoded_raw = encode_client_envelope_json(7, &msg_json);
        let encoded: Value = serde_json::from_str(&encoded_raw).expect("valid encoded json");
        assert_eq!(encoded["ok"], true);
        assert_eq!(encoded["protocol_version"], PROTOCOL_VERSION);
        assert_eq!(encoded["request_id"], 7);

        let wire_json = encoded["wire_json"].as_str().expect("wire_json string");
        let decoded_client = ClientEnvelope::from_json(wire_json).expect("valid client envelope");
        assert_eq!(decoded_client.protocol_version, PROTOCOL_VERSION);
        assert_eq!(decoded_client.request_id, Some(RequestId(7)));
        assert_eq!(decoded_client.message, hello);

        let server_env = ServerEnvelope::reply(
            Some(RequestId(7)),
            ServerMessage::ServerHello(ServerHello {
                server_name: "LibreOkey Official".to_owned(),
                server_version: "0.1.0".to_owned(),
                is_official: true,
                supported_variants: vec![
                    VariantId::new(VariantId::CLASSIC).unwrap(),
                    VariantId::new(VariantId::OKEY_101).unwrap(),
                ],
                pow_difficulty: 16,
                inactive_account_ttl_days: 90,
            }),
        );
        let server_wire = server_env.to_json().expect("encode server envelope");
        let decoded_raw = decode_server_envelope_json(&server_wire);
        let decoded: Value = serde_json::from_str(&decoded_raw).expect("valid decoded json");
        assert_eq!(decoded["ok"], true);
        assert_eq!(decoded["protocol_version"], PROTOCOL_VERSION);
        assert_eq!(decoded["request_id"], 7);
        assert_eq!(decoded["envelope"]["message"]["type"], "server_hello");
        assert_eq!(
            decoded["envelope"]["message"]["payload"]["pow_difficulty"],
            16
        );

        let wrong_version = r#"{"protocol_version":99,"message":{"type":"heartbeat_pong","payload":{"client_time_ms":1,"server_time_ms":2}}}"#;
        let bad: Value =
            serde_json::from_str(&decode_server_envelope_json(wrong_version)).expect("valid json");
        assert_eq!(bad["ok"], false);
        assert!(
            bad["error"]
                .as_str()
                .unwrap()
                .contains("unsupported protocol version")
        );
    }

    #[test]
    fn room_code_validation_normalizes_valid_and_rejects_ambiguous_chars() {
        let valid: Value =
            serde_json::from_str(&validate_room_code_json("  oky-23ab  ")).expect("valid json");
        assert_eq!(valid["ok"], true);
        assert_eq!(valid["valid"], true);
        assert_eq!(valid["normalized"], "OKY-23AB");
        assert_eq!(valid["suffix"], "23AB");

        for bad_code in [
            "OKY-0000", "OKY-OKEY", "OKY-1234", "OKY-IL23", "BAD-2345", "OKY-23",
        ] {
            let res: Value =
                serde_json::from_str(&validate_room_code_json(bad_code)).expect("valid json");
            assert_eq!(res["ok"], false, "expected {bad_code} to fail");
            assert_eq!(res["valid"], false, "expected {bad_code} to be invalid");
        }
    }

    #[test]
    fn quick_chat_catalog_exposes_all_12_phrases() {
        let raw = list_quick_chat_phrases_json();
        let parsed: Value = serde_json::from_str(&raw).expect("valid json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["cooldown_ms"], DEFAULT_QUICK_CHAT_COOLDOWN_MS);
        let phrases = parsed["phrases"].as_array().expect("phrases array");
        assert_eq!(phrases.len(), 12);
        assert_eq!(phrases[0]["id"], "good_luck");
        assert_eq!(phrases[0]["i18n_key"], "quick_chat.good_luck");
        assert_eq!(phrases[0]["tr"], "Bol şans!");
        assert_eq!(phrases[0]["en"], "Good luck!");
    }

    #[test]
    fn achievements_catalog_exposes_all_27_entries() {
        let raw = list_achievements_catalog_json();
        let parsed: Value = serde_json::from_str(&raw).expect("valid json");
        assert_eq!(parsed["ok"], true);
        assert_eq!(parsed["count"], 27);
        let list = parsed["achievements"]
            .as_array()
            .expect("achievements array");
        assert_eq!(list.len(), 27);
        assert_eq!(list[0]["id"], "first_classic_win");
        assert_eq!(list[0]["online_eligible"], true);

        let local_only: Vec<&Value> = list
            .iter()
            .filter(|a| a["scope"] == "local_single_player")
            .collect();
        assert_eq!(local_only.len(), 2);
        for item in local_only {
            assert_eq!(item["online_eligible"], false);
            assert_eq!(item["local_eligible"], true);
        }
    }

    #[test]
    fn project_online_view_converts_classic_and_okey101_views() {
        let mut rng = SeededRng::from_u64(42);
        let classic_state = ClassicOkey
            .start_round(&ClassicConfig::default(), Seat::South, &mut rng)
            .expect("classic round")
            .state;
        let classic_view = PlayerView::from(project_classic_view(&classic_state, Seat::South));

        let badge = RarestBadgeSelection {
            achievement_id: AchievementId::OnlineFirstVictory,
            badge_icon: "badge_online_first_victory".into(),
            tier: AchievementTier::Bronze,
            rarity: RarityTier::Rare,
            unlock_rate: UnlockRate::from_counts(12, 100),
        };
        let table = TableSnapshot {
            table_id: TableId::new("tbl-1").unwrap(),
            room_code: Some(RoomCode::parse("OKY-23AB").unwrap()),
            name: "Arkadaş Masası".to_owned(),
            kind: TableKind::FriendTable,
            rules: TableRuleConfig::classic(ClassicConfig::default()),
            has_password: false,
            in_progress: true,
            host_account_id: AccountId::new("acc-1").unwrap(),
            seats: [
                SeatOccupancy {
                    seat: Seat::South,
                    occupant: SeatOccupant::Human {
                        account_id: AccountId::new("acc-1").unwrap(),
                        username: "okeyci".to_owned(),
                        connected: true,
                        rarest_badge: Some(badge),
                    },
                },
                SeatOccupancy {
                    seat: Seat::East,
                    occupant: SeatOccupant::AiBot {
                        difficulty: "medium".to_owned(),
                        replacing_account_id: None,
                    },
                },
                SeatOccupancy {
                    seat: Seat::North,
                    occupant: SeatOccupant::AiBot {
                        difficulty: "medium".to_owned(),
                        replacing_account_id: None,
                    },
                },
                SeatOccupancy {
                    seat: Seat::West,
                    occupant: SeatOccupant::AiBot {
                        difficulty: "medium".to_owned(),
                        replacing_account_id: None,
                    },
                },
            ],
        };

        let view_json = serde_json::to_string(&classic_view).unwrap();
        let table_json = serde_json::to_string(&table).unwrap();
        let projected: Value =
            serde_json::from_str(&project_online_view_json(&view_json, &table_json)).unwrap();
        assert_eq!(projected["ok"], true);
        assert_eq!(projected["snapshot"]["session_mode"], "online");
        assert_eq!(projected["snapshot"]["variant_id"], "classic");
        assert_eq!(projected["snapshot"]["is_my_turn"], true);
        assert_eq!(
            projected["snapshot"]["seat_summaries"][0]["display_name"],
            "okeyci"
        );
        assert_eq!(
            projected["snapshot"]["seat_summaries"][0]["rarest_badge"]["achievement_id"],
            "online_first_victory"
        );

        let mut rng_101 = SeededRng::from_u64(101);
        let state_101 = Okey101::new()
            .start_round(&Okey101Config::default(), Seat::South, &mut rng_101)
            .expect("101 round")
            .state;
        let view_101 = PlayerView::from(project_okey101_view(&state_101, Seat::South));
        let view_101_json = serde_json::to_string(&view_101).unwrap();
        let projected_101: Value =
            serde_json::from_str(&project_online_view_json(&view_101_json, "")).unwrap();
        assert_eq!(projected_101["ok"], true);
        assert_eq!(projected_101["snapshot"]["variant_id"], "okey101");
        assert_eq!(
            projected_101["snapshot"]["required_series_open_points"],
            101
        );
    }
}
