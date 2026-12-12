//! Pure-Rust Ranked matchmaking, 7/30/365 leaderboard metadata, HTTP base-URL derivation,
//! and human-friendly localized error formatting helpers for LibreOkey Android.
//!
//! Explicitly adheres to LibreOkey's privacy & UX contract:
//! - Never displays, references, or infers Shadow Queue pool status or trust scores.
//! - Translates structured HTTP `RankedApiErrorBody` and WebSocket `ProtocolErrorPayload` errors
//!   into clear, human-friendly Turkish and English guidance with parameter interpolation.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

/// Canonical descriptor for one of LibreOkey's 4 ranked ladders.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub struct RankedLadderDescriptor {
    /// Wire ladder identifier (`classic_solo`, `classic_partnership`, `okey101_solo`, `okey101_partnership`).
    pub id: &'static str,
    /// Underlying game variant (`classic` or `okey101`).
    pub variant_id: &'static str,
    /// Play mode (`solo` or `partnership`).
    pub play_mode: &'static str,
    /// Whether pre-made 2v2 duo queueing is allowed on this ladder.
    pub allows_duo: bool,
    /// Localization key in `translations.csv`.
    pub i18n_key: &'static str,
}

/// Canonical descriptor for one of LibreOkey's 3 rolling leaderboard windows.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub struct LeaderboardWindowDescriptor {
    /// Wire window identifier (`7d`, `30d`, `365d`).
    pub id: &'static str,
    /// Rolling window duration in days (`7`, `30`, `365`).
    pub days: u32,
    /// Minimum ranked matches required in the window (`3`, `10`, `30`).
    pub min_matches_required: u32,
    /// Localization key in `translations.csv`.
    pub i18n_key: &'static str,
}

/// All 4 canonical LibreOkey ranked ladders matching `libreokey/server`.
pub const RANKED_LADDERS: [RankedLadderDescriptor; 4] = [
    RankedLadderDescriptor {
        id: "classic_solo",
        variant_id: "classic",
        play_mode: "solo",
        allows_duo: false,
        i18n_key: "ranked.ladder.classic_solo",
    },
    RankedLadderDescriptor {
        id: "classic_partnership",
        variant_id: "classic",
        play_mode: "partnership",
        allows_duo: true,
        i18n_key: "ranked.ladder.classic_partnership",
    },
    RankedLadderDescriptor {
        id: "okey101_solo",
        variant_id: "okey101",
        play_mode: "solo",
        allows_duo: false,
        i18n_key: "ranked.ladder.okey101_solo",
    },
    RankedLadderDescriptor {
        id: "okey101_partnership",
        variant_id: "okey101",
        play_mode: "partnership",
        allows_duo: true,
        i18n_key: "ranked.ladder.okey101_partnership",
    },
];

/// All 3 canonical rolling leaderboard windows matching `libreokey/server`.
pub const LEADERBOARD_WINDOWS: [LeaderboardWindowDescriptor; 3] = [
    LeaderboardWindowDescriptor {
        id: "7d",
        days: 7,
        min_matches_required: 3,
        i18n_key: "ranked.window.7d",
    },
    LeaderboardWindowDescriptor {
        id: "30d",
        days: 30,
        min_matches_required: 10,
        i18n_key: "ranked.window.30d",
    },
    LeaderboardWindowDescriptor {
        id: "365d",
        days: 365,
        min_matches_required: 30,
        i18n_key: "ranked.window.365d",
    },
];

#[derive(Debug, Serialize)]
struct HttpBaseUrlResponse {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    base_url: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Debug, Serialize)]
struct RankedCatalogResponse {
    ok: bool,
    ladders: &'static [RankedLadderDescriptor],
    windows: &'static [LeaderboardWindowDescriptor],
}

#[derive(Debug, Serialize)]
struct QueueJoinPayload<'a> {
    ladder: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    partner_account_id: Option<String>,
}

#[derive(Debug, Serialize)]
struct QueueJoinBuildResponse {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    body_json: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    i18n_key: Option<String>,
}

#[derive(Debug, Default, Deserialize)]
struct GenericApiErrorBody {
    #[serde(default)]
    error: Option<String>,
    #[serde(default)]
    code: Option<String>,
    #[serde(default)]
    message: Option<String>,
    #[serde(default)]
    i18n_key: Option<String>,
    #[serde(default)]
    fallback_tr: Option<String>,
    #[serde(default)]
    fallback_en: Option<String>,
    #[serde(default)]
    details: BTreeMap<String, String>,
}

#[derive(Debug, Serialize)]
struct FormattedRankedErrorResponse {
    ok: bool,
    error_code: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    i18n_key: Option<String>,
    localized_message: String,
    details: BTreeMap<String, String>,
}

/// Derives the HTTP(S) REST base URL from a configured WebSocket server URL.
///
/// Examples:
/// - `ws://127.0.0.1:8080/ws` -> `http://127.0.0.1:8080`
/// - `wss://play.libreokey.org/ws` -> `https://play.libreokey.org`
/// - `wss://okey.example.org/app/ws?v=1` -> `https://okey.example.org/app`
/// - `https://play.libreokey.org/` -> `https://play.libreokey.org`
pub fn derive_http_base_url(ws_url: &str) -> Result<String, String> {
    let trimmed = ws_url.trim();
    if trimmed.is_empty() {
        return Err("server URL cannot be empty".to_owned());
    }

    // Strip query string and fragment before converting scheme/path.
    let without_fragment = trimmed.split('#').next().unwrap_or(trimmed);
    let without_query = without_fragment
        .split('?')
        .next()
        .unwrap_or(without_fragment);

    let (http_scheme, rest) = if let Some(rest) = without_query.strip_prefix("wss://") {
        ("https://", rest)
    } else if let Some(rest) = without_query.strip_prefix("ws://") {
        ("http://", rest)
    } else if let Some(rest) = without_query.strip_prefix("https://") {
        ("https://", rest)
    } else if let Some(rest) = without_query.strip_prefix("http://") {
        ("http://", rest)
    } else {
        return Err(format!(
            "unsupported server URL scheme in '{trimmed}': expected ws://, wss://, http://, or https://"
        ));
    };

    let (authority, raw_path) = match rest.find('/') {
        Some(idx) => (&rest[..idx], &rest[idx..]),
        None => (rest, ""),
    };

    if authority.trim().is_empty() {
        return Err(format!("missing host in server URL '{trimmed}'"));
    }

    let trimmed_path = raw_path.trim_end_matches('/');
    let base_path = if trimmed_path == "/ws" {
        ""
    } else if let Some(prefix) = trimmed_path.strip_suffix("/ws") {
        prefix.trim_end_matches('/')
    } else {
        trimmed_path
    };

    Ok(format!("{http_scheme}{authority}{base_path}"))
}

/// JSON wrapper around [`derive_http_base_url`] for the GDExtension bridge.
pub fn derive_http_base_url_json(ws_url: &str) -> String {
    let payload = match derive_http_base_url(ws_url) {
        Ok(base_url) => HttpBaseUrlResponse {
            ok: true,
            base_url: Some(base_url),
            error: None,
        },
        Err(err) => HttpBaseUrlResponse {
            ok: false,
            base_url: None,
            error: Some(err),
        },
    };
    serde_json::to_string(&payload).expect("http base URL response is always JSON-serializable")
}

/// Returns all 4 ranked ladders and 3 rolling leaderboard windows as JSON.
pub fn list_ranked_ladders_json() -> String {
    serde_json::to_string(&RankedCatalogResponse {
        ok: true,
        ladders: &RANKED_LADDERS,
        windows: &LEADERBOARD_WINDOWS,
    })
    .expect("ranked catalog response is always JSON-serializable")
}

/// Looks up a [`RankedLadderDescriptor`] by wire identifier.
pub fn find_ladder(ladder: &str) -> Option<&'static RankedLadderDescriptor> {
    let normalized = ladder.trim().to_ascii_lowercase();
    RANKED_LADDERS.iter().find(|entry| entry.id == normalized)
}

/// Looks up a [`LeaderboardWindowDescriptor`] by wire identifier (`7d`, `30d`, `365d`).
pub fn find_window(window: &str) -> Option<&'static LeaderboardWindowDescriptor> {
    let normalized = window.trim().to_ascii_lowercase();
    LEADERBOARD_WINDOWS
        .iter()
        .find(|entry| entry.id == normalized)
}

/// Validates a canonical hyphenated UUID string (`8-4-4-4-12` hexadecimal characters).
pub fn is_valid_uuid(raw: &str) -> bool {
    let bytes = raw.as_bytes();
    if bytes.len() != 36 {
        return false;
    }
    for (idx, &b) in bytes.iter().enumerate() {
        if matches!(idx, 8 | 13 | 18 | 23) {
            if b != b'-' {
                return false;
            }
        } else if !b.is_ascii_hexdigit() {
            return false;
        }
    }
    true
}

/// Validates ranked queue join arguments and returns the serialized JSON body for
/// `POST /api/v1/ranked/queue/join`.
pub fn build_ranked_queue_join_json(ladder_raw: &str, partner_account_id_raw: &str) -> String {
    let Some(ladder) = find_ladder(ladder_raw) else {
        return serde_json::to_string(&QueueJoinBuildResponse {
            ok: false,
            body_json: None,
            error: Some("invalid_ladder".to_owned()),
            i18n_key: Some("error.ranked.invalid_ladder".to_owned()),
        })
        .expect("queue join response is always JSON-serializable");
    };

    let partner_trimmed = partner_account_id_raw.trim();
    let partner_account_id = if partner_trimmed.is_empty() {
        None
    } else {
        if !ladder.allows_duo {
            return serde_json::to_string(&QueueJoinBuildResponse {
                ok: false,
                body_json: None,
                error: Some("duo_not_allowed_on_solo_ladder".to_owned()),
                i18n_key: Some("error.ranked.duo_not_allowed_on_solo_ladder".to_owned()),
            })
            .expect("queue join response is always JSON-serializable");
        }
        if !is_valid_uuid(partner_trimmed) {
            return serde_json::to_string(&QueueJoinBuildResponse {
                ok: false,
                body_json: None,
                error: Some("invalid_duo_partner".to_owned()),
                i18n_key: Some("error.ranked.invalid_duo_partner_uuid".to_owned()),
            })
            .expect("queue join response is always JSON-serializable");
        }
        Some(partner_trimmed.to_ascii_lowercase())
    };

    let body_json = serde_json::to_string(&QueueJoinPayload {
        ladder: ladder.id,
        partner_account_id,
    })
    .expect("queue join payload is always JSON-serializable");

    serde_json::to_string(&QueueJoinBuildResponse {
        ok: true,
        body_json: Some(body_json),
        error: None,
        i18n_key: None,
    })
    .expect("queue join response is always JSON-serializable")
}

/// Parses a structured HTTP `RankedApiErrorBody` or WebSocket `ProtocolErrorPayload` JSON string
/// and resolves it into a localized, human-friendly TR or EN message with parameter interpolation.
///
/// Guarantees that Shadow Queue status and trust score internals are never surfaced.
pub fn format_ranked_error_json(raw_body: &str, http_status: i32, locale: &str) -> String {
    let is_en = locale.trim().to_ascii_lowercase().starts_with("en");
    let parsed: GenericApiErrorBody = serde_json::from_str(raw_body).unwrap_or_default();

    let error_code = parsed
        .error
        .as_deref()
        .or(parsed.code.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
        .unwrap_or_else(|| default_code_for_status(http_status).to_owned());

    let i18n_key = parsed
        .i18n_key
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .or_else(|| canonical_i18n_key(&error_code).map(str::to_owned));

    let localized_message = resolve_localized_message(
        &error_code,
        i18n_key.as_deref(),
        &parsed.details,
        parsed.fallback_tr.as_deref(),
        parsed.fallback_en.as_deref(),
        parsed.message.as_deref(),
        http_status,
        is_en,
    );

    serde_json::to_string(&FormattedRankedErrorResponse {
        ok: true,
        error_code,
        i18n_key,
        localized_message,
        details: parsed.details,
    })
    .expect("formatted ranked error response is always JSON-serializable")
}

fn default_code_for_status(http_status: i32) -> &'static str {
    match http_status {
        401 => "unauthorized",
        403 => "matchmaking_restricted",
        404 => "not_found",
        409 => "conflict",
        429 => "rate_limited",
        500..=599 => "server_error",
        0 => "network_error",
        _ => "ranked_request_failed",
    }
}

fn canonical_i18n_key(error_code: &str) -> Option<&'static str> {
    match error_code {
        "same_network_ranked_restricted" => Some("error.ranked.same_network_restricted"),
        "same_device_ranked_restricted" => Some("error.ranked.same_device_restricted"),
        "training_matches_required" => Some("error.ranked.training_matches_required"),
        "matchmaking_restricted" => Some("error.ranked.matchmaking_restricted"),
        "duo_not_allowed_on_solo_ladder" => Some("error.ranked.duo_not_allowed_on_solo_ladder"),
        "invalid_duo_partner" => Some("error.ranked.invalid_duo_partner"),
        "partner_not_found" => Some("error.ranked.partner_not_found"),
        "already_in_queue" => Some("error.ranked.already_in_queue"),
        "partner_already_in_queue" => Some("error.ranked.partner_already_in_queue"),
        "already_in_table" => Some("error.ranked.already_in_table"),
        "partner_already_in_table" => Some("error.ranked.partner_already_in_table"),
        "invalid_ladder" => Some("error.ranked.invalid_ladder"),
        "invalid_window" => Some("error.ranked.invalid_window"),
        "match_creation_failed" => Some("error.ranked.match_creation_failed"),
        "unauthorized" | "session_expired" => Some("error.ranked.unauthorized"),
        _ => None,
    }
}

#[allow(clippy::too_many_arguments)]
fn resolve_localized_message(
    error_code: &str,
    i18n_key: Option<&str>,
    details: &BTreeMap<String, String>,
    fallback_tr: Option<&str>,
    fallback_en: Option<&str>,
    raw_message: Option<&str>,
    http_status: i32,
    is_en: bool,
) -> String {
    let key_or_code = i18n_key.unwrap_or(error_code);

    if let Some(known) = known_human_friendly_message(key_or_code, error_code, details, is_en) {
        return known;
    }

    if is_en {
        if let Some(en) = fallback_en.map(str::trim).filter(|s| !s.is_empty()) {
            return en.to_owned();
        }
    } else if let Some(tr) = fallback_tr.map(str::trim).filter(|s| !s.is_empty()) {
        return tr.to_owned();
    }

    if let Some(msg) = raw_message.map(str::trim).filter(|s| !s.is_empty()) {
        return msg.to_owned();
    }

    if is_en {
        if http_status == 0 {
            "Could not reach the server. Please check your internet connection.".to_owned()
        } else {
            format!("Ranked matchmaking request failed (HTTP {http_status}).")
        }
    } else if http_status == 0 {
        "Sunucuya ulaşılamadı. Lütfen internet bağlantınızı kontrol edin.".to_owned()
    } else {
        format!("Dereceli eşleştirme isteği başarısız oldu (HTTP {http_status}).")
    }
}

fn known_human_friendly_message(
    key: &str,
    error_code: &str,
    details: &BTreeMap<String, String>,
    is_en: bool,
) -> Option<String> {
    match (key, error_code) {
        ("error.ranked.same_network_restricted", _) | (_, "same_network_ranked_restricted") => {
            Some(if is_en {
                "Players on the same network cannot play together at ranked tables. You can play together in a private Friend Table (OKY-XXXX).".to_owned()
            } else {
                "Aynı ağdaki oyuncular sıralamalı masalarda birlikte oynayamaz. Birlikte oynamak için Arkadaş Masası (OKY-XXXX) kurabilirsiniz.".to_owned()
            })
        }
        ("error.ranked.same_device_restricted", _) | (_, "same_device_ranked_restricted") => {
            Some(if is_en {
                "Accounts on the same device cannot play together at ranked tables. Try a private Friend Table (OKY-XXXX) instead.".to_owned()
            } else {
                "Aynı cihazdaki hesaplar sıralamalı masalarda birlikte oynayamaz. Birlikte oynamak için Arkadaş Masası (OKY-XXXX) kullanabilirsiniz.".to_owned()
            })
        }
        ("error.ranked.training_matches_required", _) | (_, "training_matches_required") => {
            let required = details
                .get("required_matches")
                .map(String::as_str)
                .unwrap_or("10");
            let remaining = details.get("remaining_matches").map(String::as_str);
            let completed = details.get("completed_matches").map(String::as_str);
            let is_partner = details
                .get("affected_player")
                .is_some_and(|v| v.eq_ignore_ascii_case("partner"));

            let msg = match (is_en, is_partner, completed, remaining) {
                (true, true, Some(done), Some(rem)) => format!(
                    "Your duo partner must complete {required} clean training matches before joining ranked tables (completed: {done}/{required}, remaining: {rem})."
                ),
                (true, true, _, Some(rem)) => format!(
                    "Your duo partner must complete {required} clean training matches before joining ranked tables (remaining: {rem})."
                ),
                (true, true, _, None) => format!(
                    "Your duo partner must complete {required} clean training matches before joining ranked tables."
                ),
                (true, false, Some(done), Some(rem)) => format!(
                    "You must complete {required} clean training matches before joining ranked tables (completed: {done}/{required}, remaining: {rem})."
                ),
                (true, false, _, Some(rem)) => format!(
                    "You must complete {required} clean training matches before joining ranked tables (remaining: {rem})."
                ),
                (true, false, _, None) => format!(
                    "You must complete {required} clean training matches before joining ranked tables."
                ),
                (false, true, Some(done), Some(rem)) => format!(
                    "Duo ortağınızın sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlaması gerekiyor (tamamlanan: {done}/{required}, kalan: {rem})."
                ),
                (false, true, _, Some(rem)) => format!(
                    "Duo ortağınızın sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlaması gerekiyor (kalan: {rem})."
                ),
                (false, true, _, None) => format!(
                    "Duo ortağınızın sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlaması gerekiyor."
                ),
                (false, false, Some(done), Some(rem)) => format!(
                    "Sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlamalısınız (tamamlanan: {done}/{required}, kalan: {rem})."
                ),
                (false, false, _, Some(rem)) => format!(
                    "Sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlamalısınız (kalan: {rem})."
                ),
                (false, false, _, None) => format!(
                    "Sıralamalı masalara katılmak için {required} temiz hazırlık maçı tamamlamalısınız."
                ),
            };
            Some(msg)
        }
        ("error.ranked.matchmaking_restricted", _) | (_, "matchmaking_restricted") => {
            Some(if is_en {
                "Your account is currently restricted from ranked matchmaking. Please try casual or friend tables.".to_owned()
            } else {
                "Hesabınız şu anda sıralamalı eşleştirme için kısıtlı. Serbest veya arkadaş masalarında oynamaya devam edebilirsiniz.".to_owned()
            })
        }
        ("error.ranked.duo_not_allowed_on_solo_ladder", _)
        | (_, "duo_not_allowed_on_solo_ladder") => Some(if is_en {
            "Pre-made Duo queueing is only available on 2v2 Partnership ladders.".to_owned()
        } else {
            "Ön hazır Duo kuyruğu yalnızca 2v2 Ortili sıralamalarında kullanılabilir.".to_owned()
        }),
        ("error.ranked.invalid_duo_partner_uuid", _) => Some(if is_en {
            "Please enter a valid partner account UUID (e.g. 550e8400-e29b-41d4-a716-446655440000)."
                .to_owned()
        } else {
            "Lütfen geçerli bir ortak hesap UUID'si girin (ör. 550e8400-e29b-41d4-a716-446655440000)."
                .to_owned()
        }),
        ("error.ranked.invalid_duo_partner", _) | (_, "invalid_duo_partner") => Some(if is_en {
            "Your duo partner must be a different account than your own.".to_owned()
        } else {
            "Duo ortağınız kendi hesabınızdan farklı bir hesap olmalıdır.".to_owned()
        }),
        ("error.ranked.partner_not_found", _) | (_, "partner_not_found") => Some(if is_en {
            "The specified duo partner account could not be found.".to_owned()
        } else {
            "Belirtilen duo ortağı hesabı bulunamadı.".to_owned()
        }),
        ("error.ranked.already_in_queue", _) | (_, "already_in_queue") => Some(if is_en {
            "You are already waiting in a ranked queue.".to_owned()
        } else {
            "Zaten bir dereceli kuyrukta bekliyorsunuz.".to_owned()
        }),
        ("error.ranked.partner_already_in_queue", _) | (_, "partner_already_in_queue") => {
            Some(if is_en {
                "Your duo partner is already waiting in a ranked queue.".to_owned()
            } else {
                "Duo ortağınız zaten bir dereceli kuyrukta bekliyor.".to_owned()
            })
        }
        ("error.ranked.already_in_table", _)
        | ("error.table.already_in_table", _)
        | (_, "already_in_table") => Some(if is_en {
            "You are already seated at an active table. Leave your current table before joining ranked queue.".to_owned()
        } else {
            "Zaten aktif bir masada oturuyorsunuz. Dereceli kuyruğa girmeden önce mevcut masanızdan ayrılın.".to_owned()
        }),
        ("error.ranked.partner_already_in_table", _) | (_, "partner_already_in_table") => {
            Some(if is_en {
                "Your duo partner is already seated in an active match.".to_owned()
            } else {
                "Duo ortağınız şu anda başka bir aktif masada oturuyor.".to_owned()
            })
        }
        ("error.ranked.unauthorized", _) | (_, "unauthorized") | (_, "session_expired") => {
            Some(if is_en {
                "Your session has expired. Please sign in again to access ranked matchmaking."
                    .to_owned()
            } else {
                "Oturumunuz sona erdi. Dereceli eşleştirme için lütfen yeniden giriş yapın."
                    .to_owned()
            })
        }
        ("error.ranked.invalid_ladder", _) | (_, "invalid_ladder") => Some(if is_en {
            "The selected ranked ladder is not valid.".to_owned()
        } else {
            "Seçilen dereceli sıralama geçerli değil.".to_owned()
        }),
        ("error.ranked.invalid_window", _) | (_, "invalid_window") => Some(if is_en {
            "The selected leaderboard time window is not valid.".to_owned()
        } else {
            "Seçilen liderlik tablosu zaman aralığı geçerli değil.".to_owned()
        }),
        ("error.ranked.match_creation_failed", _) | (_, "match_creation_failed") => {
            Some(if is_en {
                "Could not start the matched ranked table. Please try queueing again.".to_owned()
            } else {
                "Eşleşen dereceli masa başlatılamadı. Lütfen yeniden kuyruğa katılın.".to_owned()
            })
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use super::*;

    #[test]
    fn derives_http_base_url_from_ws_wss_and_custom_paths() {
        assert_eq!(
            derive_http_base_url("ws://127.0.0.1:8080/ws").unwrap(),
            "http://127.0.0.1:8080"
        );
        assert_eq!(
            derive_http_base_url("wss://play.libreokey.org/ws").unwrap(),
            "https://play.libreokey.org"
        );
        assert_eq!(
            derive_http_base_url("wss://okey.example.org/custom/path/ws").unwrap(),
            "https://okey.example.org/custom/path"
        );
        assert_eq!(
            derive_http_base_url("wss://okey.example.org/ws?token=abc#frag").unwrap(),
            "https://okey.example.org"
        );
        assert_eq!(
            derive_http_base_url("http://localhost:9000/").unwrap(),
            "http://localhost:9000"
        );
        assert!(derive_http_base_url("").is_err());
        assert!(derive_http_base_url("ftp://example.org/ws").is_err());
    }

    #[test]
    fn ranked_catalog_lists_four_ladders_and_three_windows() {
        let raw = list_ranked_ladders_json();
        let parsed: Value = serde_json::from_str(&raw).expect("valid catalog json");
        assert_eq!(parsed["ok"], true);

        let ladders = parsed["ladders"].as_array().expect("ladders array");
        assert_eq!(ladders.len(), 4);
        assert_eq!(ladders[0]["id"], "classic_solo");
        assert_eq!(ladders[0]["allows_duo"], false);
        assert_eq!(ladders[1]["id"], "classic_partnership");
        assert_eq!(ladders[1]["allows_duo"], true);
        assert_eq!(ladders[2]["id"], "okey101_solo");
        assert_eq!(ladders[2]["allows_duo"], false);
        assert_eq!(ladders[3]["id"], "okey101_partnership");
        assert_eq!(ladders[3]["allows_duo"], true);

        let windows = parsed["windows"].as_array().expect("windows array");
        assert_eq!(windows.len(), 3);
        assert_eq!(windows[0]["id"], "7d");
        assert_eq!(windows[0]["min_matches_required"], 3);
        assert_eq!(windows[1]["id"], "30d");
        assert_eq!(windows[1]["min_matches_required"], 10);
        assert_eq!(windows[2]["id"], "365d");
        assert_eq!(windows[2]["min_matches_required"], 30);

        assert!(find_ladder("classic_partnership").unwrap().allows_duo);
        assert_eq!(find_window("30d").unwrap().min_matches_required, 10);
        assert!(find_ladder("unknown").is_none());
        assert!(find_window("99d").is_none());
    }

    #[test]
    fn queue_join_builder_enforces_solo_vs_duo_and_uuid_validation() {
        let solo: Value = serde_json::from_str(&build_ranked_queue_join_json("classic_solo", ""))
            .expect("valid json");
        assert_eq!(solo["ok"], true);
        assert_eq!(solo["body_json"], r#"{"ladder":"classic_solo"}"#);

        let bad_duo: Value = serde_json::from_str(&build_ranked_queue_join_json(
            "okey101_solo",
            "550e8400-e29b-41d4-a716-446655440000",
        ))
        .expect("valid json");
        assert_eq!(bad_duo["ok"], false);
        assert_eq!(bad_duo["error"], "duo_not_allowed_on_solo_ladder");

        let bad_uuid: Value = serde_json::from_str(&build_ranked_queue_join_json(
            "classic_partnership",
            "not-a-uuid",
        ))
        .expect("valid json");
        assert_eq!(bad_uuid["ok"], false);
        assert_eq!(bad_uuid["error"], "invalid_duo_partner");

        let valid_duo: Value = serde_json::from_str(&build_ranked_queue_join_json(
            "okey101_partnership",
            "550E8400-E29B-41D4-A716-446655440000",
        ))
        .expect("valid json");
        assert_eq!(valid_duo["ok"], true);
        assert_eq!(
            valid_duo["body_json"],
            r#"{"ladder":"okey101_partnership","partner_account_id":"550e8400-e29b-41d4-a716-446655440000"}"#
        );
    }

    #[test]
    fn formats_localized_restriction_errors_with_parameter_interpolation_in_tr_and_en() {
        let training_body = serde_json::json!({
            "error": "training_matches_required",
            "message": "Sıralamalı masalara katılmak için 10 temiz hazırlık maçı tamamlamalısınız (kalan: 4).",
            "i18n_key": "error.ranked.training_matches_required",
            "fallback_tr": "fallback tr",
            "fallback_en": "fallback en",
            "details": {
                "required_matches": "10",
                "completed_matches": "6",
                "remaining_matches": "4",
                "affected_player": "self"
            }
        })
        .to_string();

        let tr_res: Value =
            serde_json::from_str(&format_ranked_error_json(&training_body, 403, "tr"))
                .expect("valid json");
        let tr_msg = tr_res["localized_message"].as_str().unwrap();
        assert!(tr_msg.contains("10"));
        assert!(tr_msg.contains("6/10"));
        assert!(tr_msg.contains("4"));
        assert!(!tr_msg.to_lowercase().contains("shadow"));

        let en_res: Value =
            serde_json::from_str(&format_ranked_error_json(&training_body, 403, "en"))
                .expect("valid json");
        let en_msg = en_res["localized_message"].as_str().unwrap();
        assert!(en_msg.contains("10"));
        assert!(en_msg.contains("6/10"));
        assert!(en_msg.contains("remaining: 4"));
        assert!(!en_msg.to_lowercase().contains("shadow"));

        // Partner-specific training requirement message (Duo queue).
        let partner_body = serde_json::json!({
            "code": "training_matches_required",
            "i18n_key": "error.ranked.training_matches_required",
            "details": {
                "required_matches": "10",
                "completed_matches": "2",
                "remaining_matches": "8",
                "affected_player": "partner"
            }
        })
        .to_string();
        let partner_tr: Value =
            serde_json::from_str(&format_ranked_error_json(&partner_body, 403, "tr")).unwrap();
        let partner_en: Value =
            serde_json::from_str(&format_ranked_error_json(&partner_body, 403, "en")).unwrap();
        assert!(
            partner_tr["localized_message"]
                .as_str()
                .unwrap()
                .contains("Duo ortağınızın")
        );
        assert!(
            partner_en["localized_message"]
                .as_str()
                .unwrap()
                .contains("duo partner")
        );

        // Unknown error code cleanly falls back to server fallback_tr / fallback_en.
        let custom_body = serde_json::json!({
            "code": "custom_server_notice",
            "i18n_key": "error.custom.notice",
            "fallback_tr": "Özel sunucu uyarısı",
            "fallback_en": "Custom server notice"
        })
        .to_string();
        let fb_tr: Value =
            serde_json::from_str(&format_ranked_error_json(&custom_body, 400, "tr")).unwrap();
        let fb_en: Value =
            serde_json::from_str(&format_ranked_error_json(&custom_body, 400, "en")).unwrap();
        assert_eq!(fb_tr["localized_message"], "Özel sunucu uyarısı");
        assert_eq!(fb_en["localized_message"], "Custom server notice");

        // Verify all required restriction codes produce distinct, localized TR & EN strings.
        for code in [
            "same_network_ranked_restricted",
            "same_device_ranked_restricted",
            "matchmaking_restricted",
            "duo_not_allowed_on_solo_ladder",
            "invalid_duo_partner",
            "partner_not_found",
            "already_in_queue",
            "partner_already_in_queue",
            "already_in_table",
            "partner_already_in_table",
        ] {
            let body = serde_json::json!({ "error": code, "message": code }).to_string();
            let tr_out: Value =
                serde_json::from_str(&format_ranked_error_json(&body, 403, "tr")).unwrap();
            let en_out: Value =
                serde_json::from_str(&format_ranked_error_json(&body, 403, "en")).unwrap();
            let tr_text = tr_out["localized_message"].as_str().unwrap();
            let en_text = en_out["localized_message"].as_str().unwrap();
            assert_ne!(
                tr_text, code,
                "TR message must be human-friendly for {code}"
            );
            assert_ne!(
                en_text, code,
                "EN message must be human-friendly for {code}"
            );
            assert!(!tr_text.to_lowercase().contains("shadow"));
            assert!(!en_text.to_lowercase().contains("shadow"));
            assert!(!tr_text.to_lowercase().contains("trust"));
            assert!(!en_text.to_lowercase().contains("trust"));
        }
    }
}
