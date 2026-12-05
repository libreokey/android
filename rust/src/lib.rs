//! Godot 4 GDExtension entry point exposing `libreokey-core` to the LibreOkey Android client.

pub mod bridge;

use godot::prelude::*;

struct LibreOkeyAndroidExtension;

#[gdextension]
unsafe impl ExtensionLibrary for LibreOkeyAndroidExtension {}

/// Godot-accessible bridge wrapping pure-Rust `libreokey-core` domain operations.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct LibreOkeyBridge {
    base: Base<RefCounted>,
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
}
