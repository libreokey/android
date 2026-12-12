//! Strictly online-only mobile touch and move-timing telemetry bridge built on `libreokey-telemetry`.
//!
//! Privacy & zero-offline-telemetry guarantees:
//! - Starts strictly in [`TelemetryMode::Offline`] with `context = None`.
//! - Offline single-player, hotseat, and tutorial sessions MUST stay in [`TelemetryMode::Offline`],
//!   drop every incoming sample immediately, NEVER construct an [`OnlineTelemetryContext`], and
//!   NEVER emit any [`libreokey_telemetry::OnlineMatchTelemetryBatch`].
//! - Private friend rooms (`table_kind == "friend_table"`) are also excluded and remain inactive
//!   so friends/family matches never transmit telemetry.
//! - During eligible online matches (`public_casual` / `ranked`), only normalized `[0.0, 1.0]`
//!   viewport touch coordinates and compact statistical move-timing digests are aggregated locally
//!   via [`MobileTouchAccumulator`] and [`MoveTimingAccumulator`]; zero raw pixels, screen sizes,
//!   or raw input streams ever leave the device.

use libreokey_core::Seat;
use libreokey_protocol::TableId;
use libreokey_telemetry::{
    ClientInputSummary, MobileTouchAccumulator, MoveTimingAccumulator, MoveTimingSample,
    OnlineTelemetryContext, TelemetryMode, TouchEventSample,
};
use serde::Serialize;

#[derive(Debug, Serialize)]
struct TelemetrySessionResponse {
    ok: bool,
    active: bool,
    mode: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    reason: Option<&'static str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Debug, Serialize)]
struct TelemetrySampleResponse {
    ok: bool,
    recorded: bool,
    mode: &'static str,
    move_samples: usize,
    tap_samples: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Debug, Serialize)]
struct TelemetryFlushResponse {
    ok: bool,
    has_batch: bool,
    mode: &'static str,
    move_samples: usize,
    tap_samples: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    reason: Option<&'static str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    batch_json: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Debug, Serialize)]
struct TelemetryStatusResponse {
    ok: bool,
    active: bool,
    mode: &'static str,
    move_samples: usize,
    tap_samples: u32,
}

/// Stateful, pure-Rust mobile telemetry aggregator enforcing LibreOkey's zero-offline-telemetry
/// invariant across every Android session lifecycle boundary.
#[derive(Debug)]
pub struct MobileTelemetryController {
    mode: TelemetryMode,
    context: Option<OnlineTelemetryContext>,
    timing: MoveTimingAccumulator,
    touch: MobileTouchAccumulator,
    window_start_turn: Option<u64>,
    window_end_turn: u64,
}

impl Default for MobileTelemetryController {
    fn default() -> Self {
        Self::new()
    }
}

impl MobileTelemetryController {
    /// Creates a new controller initialized strictly in [`TelemetryMode::Offline`].
    pub fn new() -> Self {
        Self {
            mode: TelemetryMode::Offline,
            context: None,
            timing: MoveTimingAccumulator::new(),
            touch: MobileTouchAccumulator::new(),
            window_start_turn: None,
            window_end_turn: 0,
        }
    }

    /// Returns the active [`TelemetryMode`].
    pub const fn mode(&self) -> TelemetryMode {
        self.mode
    }

    /// Returns `true` only when online telemetry is actively capturing for a non-friend online match.
    pub fn is_active(&self) -> bool {
        self.mode.is_online() && self.context.is_some()
    }

    /// Configures a telemetry session.
    ///
    /// - `"offline"` (or any non-`"online"` mode) strictly enforces [`TelemetryMode::Offline`] via
    ///   [`OnlineTelemetryContext::try_new`], drops all buffered samples, and returns `active = false`.
    /// - `table_kind == "friend_table"` explicitly stays offline/inactive to match server policy.
    /// - `"online"` with a valid `table_id`, `match_id`, `seat`, and non-friend `table_kind`
    ///   constructs an [`OnlineTelemetryContext`] and starts aggregating summaries.
    pub fn start_session_json(
        &mut self,
        mode_raw: &str,
        table_id_raw: &str,
        match_id_raw: &str,
        seat_raw: &str,
        table_kind_raw: &str,
    ) -> String {
        self.reset_to_offline();

        let normalized_mode = mode_raw.trim().to_ascii_lowercase();
        let parsed_mode = match normalized_mode.as_str() {
            "online" => TelemetryMode::Online,
            "offline" => TelemetryMode::Offline,
            other => {
                return serialize_session(TelemetrySessionResponse {
                    ok: false,
                    active: false,
                    mode: "offline",
                    reason: Some("invalid_telemetry_mode"),
                    error: Some(format!(
                        "unsupported telemetry mode '{other}': expected 'offline' or 'online'"
                    )),
                });
            }
        };

        let normalized_kind = table_kind_raw.trim().to_ascii_lowercase();
        if normalized_kind == "friend_table" {
            return serialize_session(TelemetrySessionResponse {
                ok: true,
                active: false,
                mode: "offline",
                reason: Some("friend_table_excluded"),
                error: None,
            });
        }

        let Some(seat) = parse_seat(seat_raw) else {
            return serialize_session(TelemetrySessionResponse {
                ok: false,
                active: false,
                mode: "offline",
                reason: Some("invalid_seat"),
                error: Some(format!(
                    "invalid seat '{seat_raw}': expected south, east, north, or west"
                )),
            });
        };

        let table_id = match TableId::new(table_id_raw.trim()) {
            Ok(id) => id,
            Err(err) => {
                return serialize_session(TelemetrySessionResponse {
                    ok: false,
                    active: false,
                    mode: "offline",
                    reason: Some("invalid_table_id"),
                    error: Some(err.to_string()),
                });
            }
        };

        let effective_match_id = {
            let trimmed = match_id_raw.trim();
            if trimmed.is_empty() {
                table_id.as_str().to_owned()
            } else {
                trimmed.to_owned()
            }
        };

        match OnlineTelemetryContext::try_new(parsed_mode, table_id, effective_match_id, seat) {
            Ok(ctx) => {
                self.mode = TelemetryMode::Online;
                self.context = Some(ctx);
                serialize_session(TelemetrySessionResponse {
                    ok: true,
                    active: true,
                    mode: "online",
                    reason: None,
                    error: None,
                })
            }
            Err(err) => {
                self.reset_to_offline();
                serialize_session(TelemetrySessionResponse {
                    ok: false,
                    active: false,
                    mode: "offline",
                    reason: Some("offline_telemetry_forbidden"),
                    error: Some(err.to_string()),
                })
            }
        }
    }

    /// Stops telemetry collection, switches back to [`TelemetryMode::Offline`], and discards any
    /// remaining in-memory context and samples.
    pub fn stop_session_json(&mut self) -> String {
        self.reset_to_offline();
        serialize_session(TelemetrySessionResponse {
            ok: true,
            active: false,
            mode: "offline",
            reason: Some("stopped"),
            error: None,
        })
    }

    /// Records a single online move think-time observation.
    ///
    /// Strictly drops the sample when in [`TelemetryMode::Offline`] or when no online context is
    /// active.
    pub fn record_move_json(
        &mut self,
        turn_seq: i64,
        think_time_ms: i64,
        action_kind: &str,
    ) -> String {
        if !self.is_active() {
            return serialize_sample(TelemetrySampleResponse {
                ok: true,
                recorded: false,
                mode: "offline",
                move_samples: 0,
                tap_samples: 0,
                error: None,
            });
        }

        let seq = u64::try_from(turn_seq).unwrap_or(0);
        let ms = if think_time_ms < 0 {
            0
        } else {
            u32::try_from(think_time_ms).unwrap_or(u32::MAX)
        };
        let kind = if action_kind.trim().is_empty() {
            "action"
        } else {
            action_kind.trim()
        };

        let sample = MoveTimingSample::new(seq, ms, kind);
        self.timing.record_sample(&sample);
        match self.window_start_turn {
            Some(start) => {
                if seq < start {
                    self.window_start_turn = Some(seq);
                }
                self.window_end_turn = self.window_end_turn.max(seq);
            }
            None => {
                self.window_start_turn = Some(seq);
                self.window_end_turn = seq;
            }
        }

        serialize_sample(TelemetrySampleResponse {
            ok: true,
            recorded: true,
            mode: "online",
            move_samples: self.timing.len(),
            tap_samples: self.touch.tap_count(),
            error: None,
        })
    }

    /// Records a single normalized `[0.0, 1.0]` viewport mobile touch sample.
    ///
    /// Strictly drops the sample when in [`TelemetryMode::Offline`] or when no online context is
    /// active. Non-finite or out-of-range coordinates are rejected so raw pixel metrics never
    /// enter the accumulator.
    pub fn record_touch_json(
        &mut self,
        x_norm: f64,
        y_norm: f64,
        t_ms: i64,
        contact_duration_ms: i32,
        pressure: f64,
    ) -> String {
        if !self.is_active() {
            return serialize_sample(TelemetrySampleResponse {
                ok: true,
                recorded: false,
                mode: "offline",
                move_samples: 0,
                tap_samples: 0,
                error: None,
            });
        }

        if !x_norm.is_finite() || !y_norm.is_finite() {
            return serialize_sample(TelemetrySampleResponse {
                ok: false,
                recorded: false,
                mode: "online",
                move_samples: self.timing.len(),
                tap_samples: self.touch.tap_count(),
                error: Some("touch coordinates must be finite normalized [0.0, 1.0]".to_owned()),
            });
        }

        let ts = u64::try_from(t_ms).unwrap_or(0);
        let duration = if contact_duration_ms < 0 {
            0
        } else {
            u16::try_from(contact_duration_ms).unwrap_or(u16::MAX)
        };
        let opt_pressure = if pressure.is_finite() && pressure >= 0.0 {
            Some(pressure as f32)
        } else {
            None
        };

        let sample =
            TouchEventSample::new(x_norm as f32, y_norm as f32, ts, duration, opt_pressure);
        match self.touch.try_record_tap(sample) {
            Ok(()) => serialize_sample(TelemetrySampleResponse {
                ok: true,
                recorded: true,
                mode: "online",
                move_samples: self.timing.len(),
                tap_samples: self.touch.tap_count(),
                error: None,
            }),
            Err(err) => serialize_sample(TelemetrySampleResponse {
                ok: false,
                recorded: false,
                mode: "online",
                move_samples: self.timing.len(),
                tap_samples: self.touch.tap_count(),
                error: Some(err.to_string()),
            }),
        }
    }

    /// Attempts to fold locally accumulated timing and mobile touch statistics into a validated
    /// `OnlineMatchTelemetryBatch` JSON string ready for `POST /api/v1/telemetry/match`.
    ///
    /// Guarantees:
    /// - Never emits a batch in [`TelemetryMode::Offline`] (`has_batch = false`).
    /// - Emits a batch only when both move timing (`>= 1`) and mobile touch (`>= 1`) digests exist.
    pub fn flush_batch_json(&mut self, clear_after_flush: bool) -> String {
        let Some(ctx) = self.context.as_ref() else {
            return serialize_flush(TelemetryFlushResponse {
                ok: true,
                has_batch: false,
                mode: "offline",
                move_samples: 0,
                tap_samples: 0,
                reason: Some("offline_telemetry_disabled"),
                batch_json: None,
                error: None,
            });
        };

        if self.mode.is_offline() {
            return serialize_flush(TelemetryFlushResponse {
                ok: true,
                has_batch: false,
                mode: "offline",
                move_samples: 0,
                tap_samples: 0,
                reason: Some("offline_telemetry_disabled"),
                batch_json: None,
                error: None,
            });
        }

        let move_samples = self.timing.len();
        let tap_samples = self.touch.tap_count();
        let (Some(timing_summary), Some(touch_summary)) =
            (self.timing.summarize(), self.touch.summarize())
        else {
            return serialize_flush(TelemetryFlushResponse {
                ok: true,
                has_batch: false,
                mode: "online",
                move_samples,
                tap_samples,
                reason: Some("insufficient_samples"),
                batch_json: None,
                error: None,
            });
        };

        let start_turn = self.window_start_turn.unwrap_or(0);
        let end_turn = self.window_end_turn.max(start_turn);

        let batch = match ctx.build_batch(
            start_turn,
            end_turn,
            timing_summary,
            ClientInputSummary::Mobile(touch_summary),
        ) {
            Ok(batch) => batch,
            Err(err) => {
                return serialize_flush(TelemetryFlushResponse {
                    ok: false,
                    has_batch: false,
                    mode: "online",
                    move_samples,
                    tap_samples,
                    reason: Some("validation_failed"),
                    batch_json: None,
                    error: Some(err.to_string()),
                });
            }
        };

        let batch_json = match batch.to_json() {
            Ok(encoded) => encoded,
            Err(err) => {
                return serialize_flush(TelemetryFlushResponse {
                    ok: false,
                    has_batch: false,
                    mode: "online",
                    move_samples,
                    tap_samples,
                    reason: Some("serialization_failed"),
                    batch_json: None,
                    error: Some(err.to_string()),
                });
            }
        };

        if clear_after_flush {
            self.timing.clear();
            self.touch.clear();
            self.window_start_turn = None;
        }

        serialize_flush(TelemetryFlushResponse {
            ok: true,
            has_batch: true,
            mode: "online",
            move_samples,
            tap_samples,
            reason: None,
            batch_json: Some(batch_json),
            error: None,
        })
    }

    /// Returns a JSON snapshot of the current telemetry mode and buffered sample counts.
    pub fn status_json(&self) -> String {
        let active = self.is_active();
        serde_json::to_string(&TelemetryStatusResponse {
            ok: true,
            active,
            mode: if active { "online" } else { "offline" },
            move_samples: self.timing.len(),
            tap_samples: self.touch.tap_count(),
        })
        .expect("telemetry status response is always JSON-serializable")
    }

    fn reset_to_offline(&mut self) {
        self.mode = TelemetryMode::Offline;
        self.context = None;
        self.timing.clear();
        self.touch.clear();
        self.window_start_turn = None;
        self.window_end_turn = 0;
    }
}

fn parse_seat(raw: &str) -> Option<Seat> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "south" => Some(Seat::South),
        "east" => Some(Seat::East),
        "north" => Some(Seat::North),
        "west" => Some(Seat::West),
        _ => None,
    }
}

fn serialize_session(payload: TelemetrySessionResponse) -> String {
    serde_json::to_string(&payload).expect("telemetry session response is always JSON-serializable")
}

fn serialize_sample(payload: TelemetrySampleResponse) -> String {
    serde_json::to_string(&payload).expect("telemetry sample response is always JSON-serializable")
}

fn serialize_flush(payload: TelemetryFlushResponse) -> String {
    serde_json::to_string(&payload).expect("telemetry flush response is always JSON-serializable")
}

#[cfg(test)]
mod tests {
    use libreokey_telemetry::OnlineMatchTelemetryBatch;
    use serde_json::Value;

    use super::*;

    #[test]
    fn offline_mode_forbids_context_drops_samples_and_emits_zero_batches() {
        let mut ctrl = MobileTelemetryController::new();
        assert_eq!(ctrl.mode(), TelemetryMode::Offline);
        assert!(!ctrl.is_active());

        // Attempting to start in offline mode MUST fail and stay strictly offline.
        let start_raw = ctrl.start_session_json(
            "offline",
            "table-offline-1",
            "match-offline-1",
            "south",
            "ranked",
        );
        let start_val: Value = serde_json::from_str(&start_raw).expect("valid json");
        assert_eq!(start_val["ok"], false);
        assert_eq!(start_val["active"], false);
        assert_eq!(start_val["mode"], "offline");
        assert_eq!(start_val["reason"], "offline_telemetry_forbidden");
        assert!(!ctrl.is_active());

        // Feeding move timings and touch taps in offline mode MUST drop every sample.
        let move_raw = ctrl.record_move_json(1, 850, "draw_stock");
        let move_val: Value = serde_json::from_str(&move_raw).expect("valid json");
        assert_eq!(move_val["recorded"], false);
        assert_eq!(move_val["mode"], "offline");
        assert_eq!(move_val["move_samples"], 0);

        let touch_raw = ctrl.record_touch_json(0.42, 0.78, 1_000, 95, 0.5);
        let touch_val: Value = serde_json::from_str(&touch_raw).expect("valid json");
        assert_eq!(touch_val["recorded"], false);
        assert_eq!(touch_val["mode"], "offline");
        assert_eq!(touch_val["tap_samples"], 0);

        // Flushing in offline mode MUST emit zero batches.
        let flush_raw = ctrl.flush_batch_json(true);
        let flush_val: Value = serde_json::from_str(&flush_raw).expect("valid json");
        assert_eq!(flush_val["ok"], true);
        assert_eq!(flush_val["has_batch"], false);
        assert_eq!(flush_val["mode"], "offline");
        assert!(flush_val.get("batch_json").is_none());
    }

    #[test]
    fn friend_table_stays_excluded_from_telemetry() {
        let mut ctrl = MobileTelemetryController::new();
        let start_raw = ctrl.start_session_json(
            "online",
            "tbl-friend-1",
            "match-friend-1",
            "east",
            "friend_table",
        );
        let start_val: Value = serde_json::from_str(&start_raw).expect("valid json");
        assert_eq!(start_val["ok"], true);
        assert_eq!(start_val["active"], false);
        assert_eq!(start_val["reason"], "friend_table_excluded");
        assert!(!ctrl.is_active());

        let _ = ctrl.record_move_json(1, 600, "discard");
        let _ = ctrl.record_touch_json(0.5, 0.5, 2_000, 80, -1.0);
        let flush_val: Value =
            serde_json::from_str(&ctrl.flush_batch_json(true)).expect("valid json");
        assert_eq!(flush_val["has_batch"], false);
        assert_eq!(flush_val["mode"], "offline");
    }

    #[test]
    fn online_mode_aggregates_timing_and_normalized_touches_into_valid_batch() {
        let mut ctrl = MobileTelemetryController::new();
        let start_raw = ctrl.start_session_json(
            "online",
            "tbl-ranked-42",
            "match-ranked-42",
            "south",
            "ranked",
        );
        let start_val: Value = serde_json::from_str(&start_raw).expect("valid json");
        assert_eq!(start_val["ok"], true);
        assert_eq!(start_val["active"], true);
        assert_eq!(start_val["mode"], "online");

        // Record natural varied move timings across turns 3..=6.
        for (seq, ms, kind) in [
            (3_i64, 920_i64, "draw_stock"),
            (4, 1_450, "discard"),
            (5, 780, "draw_discard"),
            (6, 2_110, "open_series"),
        ] {
            let res: Value =
                serde_json::from_str(&ctrl.record_move_json(seq, ms, kind)).expect("valid json");
            assert_eq!(res["ok"], true);
            assert_eq!(res["recorded"], true);
        }

        // Record normalized [0.0, 1.0] mobile touches (zero raw pixel metrics).
        for (x, y, t, dur) in [
            (0.18_f64, 0.84_f64, 10_000_i64, 95_i32),
            (0.51, 0.42, 10_820, 112),
            (0.76, 0.88, 12_150, 84),
            (0.34, 0.79, 13_410, 103),
        ] {
            let res: Value = serde_json::from_str(&ctrl.record_touch_json(x, y, t, dur, -1.0))
                .expect("valid json");
            assert_eq!(res["ok"], true);
            assert_eq!(res["recorded"], true);
        }

        // Out-of-range raw pixel coordinate is strictly rejected.
        let bad_touch: Value =
            serde_json::from_str(&ctrl.record_touch_json(640.0, 360.0, 14_000, 90, -1.0))
                .expect("valid json");
        assert_eq!(bad_touch["ok"], false);
        assert_eq!(bad_touch["recorded"], false);

        // Flush produces a strictly valid OnlineMatchTelemetryBatch JSON!
        let flush_val: Value =
            serde_json::from_str(&ctrl.flush_batch_json(true)).expect("valid json");
        assert_eq!(flush_val["ok"], true);
        assert_eq!(flush_val["has_batch"], true);
        assert_eq!(flush_val["move_samples"], 4);
        assert_eq!(flush_val["tap_samples"], 4);

        let batch_json = flush_val["batch_json"].as_str().expect("batch_json string");
        let parsed = OnlineMatchTelemetryBatch::from_json(batch_json)
            .expect("emitted batch passes OnlineMatchTelemetryBatch::from_json validation");
        assert_eq!(parsed.table_id.as_str(), "tbl-ranked-42");
        assert_eq!(parsed.match_id, "match-ranked-42");
        assert_eq!(parsed.seat, Seat::South);
        assert_eq!(parsed.window_start_turn, 3);
        assert_eq!(parsed.window_end_turn, 6);
        assert_eq!(parsed.timing.sample_count, 4);
        match parsed.input {
            ClientInputSummary::Mobile(mobile) => {
                assert_eq!(mobile.tap_count, 4);
                assert!(mobile.spatial_entropy_bits > 0.0);
                assert!(mobile.contact_duration_mean_ms > 0.0);
            }
            ClientInputSummary::Desktop(_) => panic!("expected mobile touch summary"),
        }

        // Subsequent flush after clear_after_flush=true has no leftover samples.
        let empty_flush: Value =
            serde_json::from_str(&ctrl.flush_batch_json(true)).expect("valid json");
        assert_eq!(empty_flush["has_batch"], false);
        assert_eq!(empty_flush["reason"], "insufficient_samples");

        // Stopping reverts cleanly to offline mode.
        let stop_val: Value = serde_json::from_str(&ctrl.stop_session_json()).expect("valid json");
        assert_eq!(stop_val["active"], false);
        assert_eq!(stop_val["mode"], "offline");
        assert!(!ctrl.is_active());
    }
}
