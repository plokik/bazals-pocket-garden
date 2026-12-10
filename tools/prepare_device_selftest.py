"""Prepare an isolated Bazal QA project; never edit the playable source project.

The generated Android package has its own sandbox. Only this mirror enables
the self-test autoload. This tool neither installs apps nor controls a device.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil

MARKER = "bazal-device-selftest-mirror-v1"
MODES = {
    "screenshots": {"package": "com.howtogrow.deviceaudit", "name": "Bazal QA",
                    "folder": "device-selftest-20261101", "feature": "device_selftest",
                    "version": "0.72.0-rc62-device-qa1"},
    "performance": {"package": "com.howtogrow.deviceperformance", "name": "Bazal QA Performance",
                    "folder": "device-selftest-performance-20261101", "feature": "device_performance",
                    "version": "0.72.0-rc62-device-performance1"},
    "render": {"package": "com.howtogrow.devicerender", "name": "Bazal QA Render",
               "folder": "device-selftest-render-20261101", "feature": "device_render",
               "version": "0.72.0-rc62-device-render1"},
}


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError(f"Expected exactly one setting: {old[:100]}")
    return text.replace(old, new, 1)


def prepare(source, output, sync_only=False, mode="screenshots"):
    variant = MODES[mode]
    source = source.resolve(strict=True)
    output = output.resolve()
    expected_parent = (source / ".godot" / variant["folder"]).resolve()
    if output != expected_parent / "project" or output == source:
        raise RuntimeError("Output must be the designated isolated QA mirror")
    marker_path = output / ".qa-mirror.json"
    if output.exists():
        marker = json.loads(marker_path.read_text()) if marker_path.is_file() else {}
        if marker.get("marker") != MARKER or marker.get("mode", "screenshots") != mode or marker.get("source") != str(source):
            raise RuntimeError("Refusing an existing unmarked output folder")
    else:
        output.mkdir(parents=True)
        marker_path.write_text(json.dumps({"marker": MARKER, "source": str(source), "mode": mode}), encoding="utf-8")
    if not sync_only:
        for name in ("assets", "data", "scripts"):
            shutil.copytree(source / name, output / name, dirs_exist_ok=True)
        for name in ("main.tscn", "startup.tscn"):
            shutil.copy2(source / name, output / name)
        shutil.copytree(source / "android" / "build", output / "android" / "build",
                        dirs_exist_ok=True, ignore=shutil.ignore_patterns(".gradle", "build"))
        for item in (source / "android").iterdir():
            if item.is_file():
                shutil.copy2(item, output / "android" / item.name)
        (output / ".godot").mkdir(exist_ok=True)
        shutil.copytree(source / ".godot" / "imported", output / ".godot" / "imported", dirs_exist_ok=True)
        for name in ("global_script_class_cache.cfg", "uid_cache.bin"):
            if (source / ".godot" / name).is_file():
                shutil.copy2(source / ".godot" / name, output / ".godot" / name)

    config = (source / "project.godot").read_text(encoding="utf-8-sig")
    config = replace_once(config, "[autoload]\n", '[autoload]\n\nDeviceAudit="*res://qa/device_audit.gd"\n')
    config = replace_once(config, 'config/name="Bazal’s Pocket Garden"', f'config/name="{variant["name"]}"')
    (output / "project.godot").write_text(config, encoding="utf-8")
    preset = (source / "export_presets.cfg").read_text(encoding="utf-8-sig").split("[preset.1]", 1)[0]
    preset = replace_once(preset, 'name="Android"', 'name="Android Device QA"')
    preset = replace_once(preset, 'custom_features=""', f'custom_features="{variant["feature"]}"')
    preset = replace_once(preset, 'package/unique_name="com.howtogrow.game"', f'package/unique_name="{variant["package"]}"')
    preset = replace_once(preset, 'package/name="Bazal’s Pocket Garden"', f'package/name="{variant["name"]}"')
    preset = replace_once(preset, 'version/code=79', 'version/code=1')
    preset = replace_once(preset, 'version/name="0.72.0-rc62"', f'version/name="{variant["version"]}"')
    (output / "export_presets.cfg").write_text(preset, encoding="utf-8")

    qa_dir = output / "qa"
    qa_dir.mkdir(exist_ok=True)
    harness = source / "tools" / "device_selftest" / "device_audit.gd"
    if harness.is_file():
        shutil.copy2(harness, qa_dir / "device_audit.gd")

    protected = [source / "project.godot", source / "export_presets.cfg", source / "main.tscn", source / "startup.tscn"]
    protected.extend(p for name in ("scripts", "data") for p in (source / name).rglob("*") if p.is_file())
    manifest = {
        "marker": MARKER, "mode": mode, "package": variant["package"], "production_package": "com.howtogrow.game",
        "source": str(source), "mirror": str(output), "harness_present": harness.is_file(),
        "source_hashes": {p.relative_to(source).as_posix(): sha(p) for p in protected},
        "limits": ["No OS input/control permissions", "Own Android sandbox only", "Not a production APK", "Native report export requires user confirmation"],
    }
    if harness.is_file():
        manifest["harness_sha256"] = sha(harness)
    (output.parent / "mirror-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"status": "QA_MIRROR_PREPARED", "path": str(output), "package": variant["package"],
                      "harness_present": harness.is_file(), "protected_files": len(protected)}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--sync-only", action="store_true")
    parser.add_argument("--mode", choices=MODES, default="screenshots")
    args = parser.parse_args()
    prepare(args.source, args.output, args.sync_only, args.mode)
