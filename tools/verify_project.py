#!/usr/bin/env python3
"""Static integrity & packaging verifier for the LibreOkey Android (Godot 4.4) project.

Checks:
1. Portraits & branding SVGs: valid XML, <3 KB per portrait, all 8 portraits present.
2. Audio SFX OGGs: all 8 expected streams exist, valid Ogg header (+ ffprobe decode when installed),
   and total audio payload <150 KB.
3. Asset licensing: assets/CREDITS.md references every portrait and audio asset.
4. Translations (assets/i18n/translations.csv): TR + EN completeness, no duplicates or blanks,
   all static tr("...") calls and dynamic key families covered.
5. res:// path integrity across project.godot, scenes/*.tscn, scripts/*.gd, theme/*.tres.
6. Scene (.tscn) bindings: load_steps validity, script ext_resource resolution, and every
   @onready var ... = %UniqueNodeName in attached GDScripts exists with unique_name_in_owner = true.
7. Mobile >=48dp touch target minimums on interactive controls in scenes/*.tscn & ThemeManager.
8. Rust GDExtension #[func] exports in rust/src/lib.rs cover every _bridge.call("...") in GDScript.
9. Packaging & size budget: export_presets.cfg.template (APK + AAB, arm64-v8a & armeabi-v7a),
   executable packaging scripts, and asset size budget (<1 MB).
"""

from __future__ import annotations

import csv
import os
import pathlib
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent

EXPECTED_PORTRAITS = [f"portrait_{i:02d}.svg" for i in range(1, 9)]
EXPECTED_SFX = [
    "tile_select.ogg",
    "tile_draw.ogg",
    "tile_discard.ogg",
    "tile_sort.ogg",
    "meld_open.ogg",
    "guard_warn.ogg",
    "indicator_declare.ogg",
    "round_win.ogg",
]

MAX_PORTRAIT_BYTES = 3 * 1024  # 3 KB
MAX_AUDIO_TOTAL_BYTES = 150 * 1024  # 150 KB
MAX_ASSETS_TOTAL_BYTES = 1024 * 1024  # 1 MB (leaving massive headroom for <50 MB APK/AAB)
MIN_TOUCH_DP = 48.0

INTERACTIVE_NODE_TYPES = {"Button", "CheckButton", "HSlider", "VSlider", "LineEdit", "OptionButton"}

DYNAMIC_TRANSLATION_KEYS = [
    # Seats & teams
    "seat.south",
    "seat.east",
    "seat.north",
    "seat.west",
    "team.team_a",
    "team.team_b",
    # Tile colors
    "tile.color.red",
    "tile.color.yellow",
    "tile.color.blue",
    "tile.color.black",
    # Variants & AI difficulties
    "variant.classic.name",
    "variant.classic.description",
    "variant.okey101.name",
    "variant.okey101.description",
    "ai.difficulty.easy",
    "ai.difficulty.medium",
    "ai.difficulty.hard",
    # Table phases & guard modes
    "table.phase.must_draw",
    "table.phase.must_discard",
    "table.phase.finished",
    "settings.guard_warn",
    "settings.guard_block",
    "settings.guard_off",
    # Tutorial tiers
    "tutorial.tier.basic",
    "tutorial.tier.advanced",
    # Portraits 01..08
    *[f"portrait.portrait_{i:02d}" for i in range(1, 9)],
    # Win badges
    "win.badge.normal",
    "win.badge.pairs_2x",
    "win.badge.okey_2x",
    "win.badge.pairs_okey_4x",
    "win.badge.elden_2x",
    "win.badge.elden_okey_4x",
    "win.badge.elden_pairs_4x",
    "win.badge.okey_pairs_4x",
    "win.badge.elden_okey_pairs_8x",
    "win.badge.tutorial_done",
]


class Verifier:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.summary: list[str] = []

    def fail(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)

    def ok(self, msg: str) -> None:
        self.summary.append(msg)

    def check_svgs(self) -> None:
        portraits_dir = ROOT / "assets" / "portraits"
        for filename in EXPECTED_PORTRAITS:
            path = portraits_dir / filename
            if not path.is_file():
                self.fail(f"Missing portrait SVG: {path.relative_to(ROOT)}")
                continue
            size = path.stat().st_size
            if size >= MAX_PORTRAIT_BYTES:
                self.fail(
                    f"Portrait SVG exceeds 3 KB budget: {path.relative_to(ROOT)} ({size} bytes >= {MAX_PORTRAIT_BYTES})"
                )

        svg_files = sorted(ROOT.glob("assets/**/*.svg"))
        if not svg_files:
            self.fail("No SVG files found under assets/")
            return
        for svg in svg_files:
            try:
                tree = ET.parse(svg)
                root_tag = tree.getroot().tag
                if not root_tag.lower().endswith("svg"):
                    self.fail(f"SVG root element is not <svg>: {svg.relative_to(ROOT)} (got {root_tag})")
            except ET.ParseError as exc:
                self.fail(f"Invalid XML in SVG {svg.relative_to(ROOT)}: {exc}")

        portrait_bytes = sum((portraits_dir / f).stat().st_size for f in EXPECTED_PORTRAITS if (portraits_dir / f).is_file())
        self.ok(f"SVGs valid ({len(svg_files)} total, 8 portraits = {portrait_bytes} bytes, all <3 KB)")

    def check_audio(self) -> None:
        audio_dir = ROOT / "assets" / "audio"
        ffprobe = shutil.which("ffprobe")
        total_bytes = 0
        verified_count = 0

        for filename in EXPECTED_SFX:
            path = audio_dir / filename
            if not path.is_file():
                self.fail(f"Missing audio SFX file: {path.relative_to(ROOT)}")
                continue
            data = path.read_bytes()
            total_bytes += len(data)
            if len(data) < 64 or not data.startswith(b"OggS"):
                self.fail(f"Invalid Ogg container header in {path.relative_to(ROOT)}")
                continue
            if ffprobe:
                proc = subprocess.run(
                    [
                        ffprobe,
                        "-v",
                        "error",
                        "-select_streams",
                        "a:0",
                        "-show_entries",
                        "stream=codec_name,sample_rate,channels:format=duration",
                        "-of",
                        "default=noprint_wrappers=1",
                        str(path),
                    ],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                if proc.returncode != 0 or "codec_name=" not in proc.stdout:
                    self.fail(f"ffprobe failed on {path.relative_to(ROOT)}: {proc.stderr.strip()}")
                    continue
            verified_count += 1

        if total_bytes >= MAX_AUDIO_TOTAL_BYTES:
            self.fail(
                f"Combined audio payload exceeds 150 KB budget: {total_bytes} bytes >= {MAX_AUDIO_TOTAL_BYTES}"
            )
        probe_note = "ffprobe verified" if ffprobe else "OggS header verified (ffprobe not installed)"
        self.ok(f"Audio SFX valid ({verified_count}/{len(EXPECTED_SFX)} files, {total_bytes} bytes, {probe_note})")

    def check_credits(self) -> None:
        credits_path = ROOT / "assets" / "CREDITS.md"
        if not credits_path.is_file():
            self.fail("Missing assets/CREDITS.md license attribution file")
            return
        text = credits_path.read_text(encoding="utf-8")
        for filename in EXPECTED_PORTRAITS:
            if filename not in text:
                self.fail(f"assets/CREDITS.md does not document {filename}")
        for filename in EXPECTED_SFX:
            if filename not in text:
                self.fail(f"assets/CREDITS.md does not document {filename}")
        if "CC0" not in text and "CC-BY" not in text:
            self.fail("assets/CREDITS.md must state CC0 or CC-BY license terms")
        self.ok("assets/CREDITS.md documents all 8 portraits and 8 SFX assets")

    def check_translations(self) -> None:
        csv_path = ROOT / "assets" / "i18n" / "translations.csv"
        if not csv_path.is_file():
            self.fail("Missing assets/i18n/translations.csv")
            return

        keys: dict[str, tuple[str, str]] = {}
        with csv_path.open(encoding="utf-8", newline="") as fh:
            reader = csv.reader(fh)
            header = next(reader, None)
            if header != ["keys", "tr", "en"]:
                self.fail(f"translations.csv header must be ['keys', 'tr', 'en'], got {header}")
                return
            for line_no, row in enumerate(reader, start=2):
                if not row:
                    continue
                if len(row) != 3:
                    self.fail(f"translations.csv line {line_no}: expected 3 columns, got {len(row)}")
                    continue
                key, tr_val, en_val = row[0].strip(), row[1].strip(), row[2].strip()
                if not key:
                    self.fail(f"translations.csv line {line_no}: empty key")
                    continue
                if key in keys:
                    self.fail(f"translations.csv line {line_no}: duplicate key '{key}'")
                if not tr_val:
                    self.fail(f"translations.csv line {line_no}: empty Turkish ('tr') translation for '{key}'")
                if not en_val:
                    self.fail(f"translations.csv line {line_no}: empty English ('en') translation for '{key}'")
                keys[key] = (tr_val, en_val)

        # Check every static tr("...") call in scripts/*.gd
        tr_pattern = re.compile(r'\btr\(\s*"([^"]+)"\s*\)')
        referenced_static: set[str] = set()
        for gd_file in sorted((ROOT / "scripts").glob("*.gd")):
            content = gd_file.read_text(encoding="utf-8")
            for match in tr_pattern.finditer(content):
                key = match.group(1)
                referenced_static.add(key)
                if key not in keys:
                    self.fail(f"Missing translation key '{key}' referenced in {gd_file.relative_to(ROOT)}")

        for dyn_key in DYNAMIC_TRANSLATION_KEYS:
            if dyn_key not in keys:
                self.fail(f"Missing required dynamic translation key '{dyn_key}' in translations.csv")

        self.ok(
            f"Translations complete ({len(keys)} TR+EN entries, {len(referenced_static)} static tr() calls verified)"
        )

    def check_res_paths(self) -> None:
        res_pattern = re.compile(r'res://([A-Za-z0-9_./\-]+)')
        files_to_scan = [
            ROOT / "project.godot",
            *sorted((ROOT / "scenes").glob("*.tscn")),
            *sorted((ROOT / "scripts").glob("*.gd")),
            *sorted((ROOT / "theme").glob("*.tres")),
        ]
        checked = 0
        for file_path in files_to_scan:
            if not file_path.is_file():
                continue
            text = file_path.read_text(encoding="utf-8")
            for match in res_pattern.finditer(text):
                rel = match.group(1)
                # Ignore format string placeholders like res://assets/portraits/%s.svg
                if "%" in rel:
                    continue
                checked += 1
                target = ROOT / rel
                if not target.exists():
                    self.fail(f"Broken res:// path 'res://{rel}' in {file_path.relative_to(ROOT)}")
        self.ok(f"res:// resource references valid ({checked} paths checked)")

    def check_tscn_bindings_and_touch_targets(self) -> None:
        scene_files = sorted((ROOT / "scenes").glob("*.tscn"))
        if not scene_files:
            self.fail("No .tscn scenes found under scenes/")
            return

        total_bindings = 0
        total_touch_controls = 0

        ext_res_re = re.compile(r'^\[ext_resource\s+type="([^"]+)"\s+path="([^"]+)"\s+id="([^"]+)"\]')
        sub_res_re = re.compile(r'^\[sub_resource\s+')
        header_re = re.compile(r'^\[gd_scene\s+load_steps=(\d+)\s+format=3\]')
        node_re = re.compile(r'^\[node\s+name="([^"]+)"(?:\s+type="([^"]+)")?(?:\s+parent="([^"]*)")?(?:\s+instance=ExtResource\("([^"]+)"\))?\]')
        script_assign_re = re.compile(r'^script\s*=\s*ExtResource\("([^"]+)"\)')
        min_size_re = re.compile(r'^custom_minimum_size\s*=\s*Vector2\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\)')
        onready_unique_re = re.compile(r'^\s*@onready\s+var\s+\w+[^=]*=\s*%([A-Za-z0-9_]+)', re.MULTILINE)

        for scene_path in scene_files:
            lines = scene_path.read_text(encoding="utf-8").splitlines()
            if not lines:
                self.fail(f"Empty scene file: {scene_path.relative_to(ROOT)}")
                continue

            header_m = header_re.match(lines[0])
            if not header_m:
                self.fail(f"Invalid [gd_scene] header in {scene_path.relative_to(ROOT)}: {lines[0]}")
                continue
            declared_steps = int(header_m.group(1))

            ext_resources: dict[str, tuple[str, str]] = {}
            sub_res_count = 0
            unique_nodes: set[str] = set()
            root_script_res_id: str | None = None

            current_node_name: str | None = None
            current_node_type: str | None = None
            current_node_is_root = False
            current_node_min_size: tuple[float, float] | None = None

            def flush_node() -> None:
                nonlocal total_touch_controls
                if current_node_name is None:
                    return
                if current_node_type in INTERACTIVE_NODE_TYPES:
                    total_touch_controls += 1
                    if current_node_min_size is None:
                        self.fail(
                            f"{scene_path.relative_to(ROOT)}: interactive {current_node_type} '{current_node_name}' missing custom_minimum_size (>=48dp)"
                        )
                    else:
                        w, h = current_node_min_size
                        if w < MIN_TOUCH_DP or h < MIN_TOUCH_DP:
                            self.fail(
                                f"{scene_path.relative_to(ROOT)}: interactive {current_node_type} '{current_node_name}' custom_minimum_size=({w}, {h}) violates >=48dp minimum"
                            )

            for line in lines[1:]:
                ext_m = ext_res_re.match(line)
                if ext_m:
                    ext_resources[ext_m.group(3)] = (ext_m.group(1), ext_m.group(2))
                    continue
                if sub_res_re.match(line):
                    sub_res_count += 1
                    continue

                node_m = node_re.match(line)
                if node_m:
                    flush_node()
                    current_node_name = node_m.group(1)
                    current_node_type = node_m.group(2)
                    parent_attr = node_m.group(3)
                    current_node_is_root = parent_attr is None
                    current_node_min_size = None
                    inst_id = node_m.group(4)
                    if inst_id and inst_id not in ext_resources:
                        self.fail(
                            f"{scene_path.relative_to(ROOT)}: node '{current_node_name}' references unknown ExtResource('{inst_id}')"
                        )
                    continue

                if current_node_name is not None:
                    if line.strip() == "unique_name_in_owner = true":
                        unique_nodes.add(current_node_name)
                    if current_node_is_root:
                        scr_m = script_assign_re.match(line.strip())
                        if scr_m:
                            root_script_res_id = scr_m.group(1)
                    ms_m = min_size_re.match(line.strip())
                    if ms_m:
                        current_node_min_size = (float(ms_m.group(1)), float(ms_m.group(2)))

            flush_node()

            expected_min_steps = len(ext_resources) + sub_res_count + 1
            if declared_steps < expected_min_steps:
                self.fail(
                    f"{scene_path.relative_to(ROOT)}: load_steps={declared_steps} < {expected_min_steps}"
                )

            if root_script_res_id:
                if root_script_res_id not in ext_resources:
                    self.fail(
                        f"{scene_path.relative_to(ROOT)}: root script ExtResource('{root_script_res_id}') not declared"
                    )
                else:
                    _, script_res_path = ext_resources[root_script_res_id]
                    script_fs = ROOT / script_res_path.removeprefix("res://")
                    if not script_fs.is_file():
                        self.fail(f"{scene_path.relative_to(ROOT)}: script file missing: {script_res_path}")
                    else:
                        script_text = script_fs.read_text(encoding="utf-8")
                        for m in onready_unique_re.finditer(script_text):
                            node_name = m.group(1)
                            total_bindings += 1
                            if node_name not in unique_nodes:
                                self.fail(
                                    f"{script_fs.relative_to(ROOT)}: @onready %{node_name} not found as unique_name_in_owner in {scene_path.relative_to(ROOT)}"
                                )

        # Verify ThemeManager touch floor constant is >= 48
        theme_mgr = ROOT / "scripts" / "theme_manager.gd"
        if theme_mgr.is_file():
            tm_text = theme_mgr.read_text(encoding="utf-8")
            m = re.search(r"const\s+MIN_TOUCH_TARGET_PX\s*:=\s*([0-9.]+)", tm_text)
            if m and float(m.group(1)) < MIN_TOUCH_DP:
                self.fail(f"ThemeManager.MIN_TOUCH_TARGET_PX={m.group(1)} < {MIN_TOUCH_DP}")

        self.ok(
            f".tscn bindings & >=48dp touch targets valid ({len(scene_files)} scenes, {total_bindings} %Node bindings, {total_touch_controls} interactive controls)"
        )

    def check_rust_gdscript_bridge(self) -> None:
        lib_rs = ROOT / "rust" / "src" / "lib.rs"
        if not lib_rs.is_file():
            self.fail("Missing rust/src/lib.rs")
            return

        lib_text = lib_rs.read_text(encoding="utf-8")
        exported_funcs = set(
            re.findall(r"#\[func\]\s*(?:#\[[^\]]+\]\s*)*pub\s+fn\s+([A-Za-z0-9_]+)\s*\(", lib_text)
        )
        if not exported_funcs:
            self.fail("No #[func] methods found in rust/src/lib.rs")
            return

        call_re = re.compile(r'_bridge\.call\(\s*"([A-Za-z0-9_]+)"')
        called_methods: set[str] = set()
        for gd_file in sorted((ROOT / "scripts").glob("*.gd")):
            text = gd_file.read_text(encoding="utf-8")
            for m in call_re.finditer(text):
                method = m.group(1)
                called_methods.add(method)
                if method not in exported_funcs:
                    self.fail(
                        f"GDScript {gd_file.relative_to(ROOT)} calls _bridge.call(\"{method}\") which is not exported via #[func] in rust/src/lib.rs"
                    )

        self.ok(
            f"Rust #[func] exports match GDScript calls ({len(exported_funcs)} Rust exports, {len(called_methods)} distinct GDScript calls)"
        )

    def check_packaging_and_budget(self) -> None:
        template_path = ROOT / "packaging" / "android" / "export_presets.cfg.template"
        if not template_path.is_file():
            self.fail("Missing packaging/android/export_presets.cfg.template")
        else:
            tpl = template_path.read_text(encoding="utf-8")
            required_snippets = [
                'name="Android APK"',
                'name="Android AAB"',
                'export_path="dist/libreokey-android.apk"',
                'export_path="dist/libreokey-android.aab"',
                "gradle_build/export_format=0",
                "gradle_build/export_format=1",
                "architectures/arm64-v8a=true",
                "architectures/armeabi-v7a=true",
            ]
            for snippet in required_snippets:
                if snippet not in tpl:
                    self.fail(f"export_presets.cfg.template missing required setting: {snippet}")

        for script_rel in [
            "tools/build_android_gdext.sh",
            "tools/check_bundle_size.sh",
            "tools/render_export_presets.sh",
        ]:
            sp = ROOT / script_rel
            if not sp.is_file():
                self.fail(f"Missing packaging script: {script_rel}")
            elif not os.access(sp, os.X_OK):
                self.fail(f"Packaging script is not executable (+x): {script_rel}")

        assets_dir = ROOT / "assets"
        assets_total = sum(p.stat().st_size for p in assets_dir.rglob("*") if p.is_file())
        if assets_total >= MAX_ASSETS_TOTAL_BYTES:
            self.fail(f"assets/ total size exceeds 1 MB budget: {assets_total} bytes")

        self.ok(
            f"Packaging template, scripts, and asset size budget valid (assets/ = {assets_total / 1024:.1f} KiB)"
        )

    def run(self) -> int:
        self.check_svgs()
        self.check_audio()
        self.check_credits()
        self.check_translations()
        self.check_res_paths()
        self.check_tscn_bindings_and_touch_targets()
        self.check_rust_gdscript_bridge()
        self.check_packaging_and_budget()

        print("=== LibreOkey Android Project Verification ===")
        for line in self.summary:
            print(f"  [PASS] {line}")
        for warn in self.warnings:
            print(f"  [WARN] {warn}")
        for err in self.errors:
            print(f"  [FAIL] {err}", file=sys.stderr)

        if self.errors:
            print(f"\nVerification FAILED with {len(self.errors)} error(s).", file=sys.stderr)
            return 1
        print("\nAll verification checks PASSED.")
        return 0


if __name__ == "__main__":
    raise SystemExit(Verifier().run())
