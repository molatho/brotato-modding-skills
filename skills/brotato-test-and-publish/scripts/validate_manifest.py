#!/usr/bin/env python3
"""Validate a Brotato mod manifest against the bundled ModLoader 6.3.0 rules.

The loader rejects malformed mods with a FATAL line in
%APPDATA%/Brotato/logs/modloader.log and the mod simply never loads.
This catches those problems before the game launches.

Usage:
    python validate_manifest.py <mod-folder | path/to/manifest.json>

Rules reproduced from res://addons/mod_loader/resources/mod_manifest.gd and
mod_data.gd (Brotato build 1.2.0.6, ModLoader 6.3.0):

  * required root keys and extra.godot keys
  * name / namespace: ^[a-zA-Z0-9_]{3,}$
  * version_number: strict x.y.z semver, <= 16 chars
  * mod id = "<namespace>-<name>"; the mod directory must have that exact name
  * every id in dependencies / optional_dependencies / incompatibilities /
    load_before: exactly one hyphen, >= 7 chars, valid namespace and name
  * a mod may not reference itself
  * no id may appear in two relationship arrays
  * mod_main.gd and manifest.json must exist next to each other

Exit code 0 = valid (warnings allowed), 1 = at least one error.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

NAME_RE = re.compile(r"^[a-zA-Z0-9_]{3,}$")
SEMVER_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")

REQUIRED_ROOT = [
    "name",
    "namespace",
    "version_number",
    "website_url",
    "description",
    "dependencies",
    "extra",
]
REQUIRED_EXTRA = [
    "authors",
    "compatible_mod_loader_version",
    "compatible_game_version",
]

# Pairs the loader checks for overlap (validate_distinct_mod_ids_in_arrays calls).
OVERLAP_PAIRS = [
    ("dependencies", "incompatibilities"),
    ("optional_dependencies", "dependencies"),
    ("optional_dependencies", "incompatibilities"),
    ("load_before", "dependencies"),
    ("load_before", "optional_dependencies"),
    ("load_before", "incompatibilities"),
]


def valid_mod_id(mid: str) -> str | None:
    """Return None if valid, else a reason."""
    if not isinstance(mid, str):
        return "mod id is not a string"
    if mid.count("-") != 1:
        return f"expected exactly one hyphen, got {mid.count('-')}"
    if len(mid) < 7:
        return f"too short ({len(mid)} chars, need >= 7)"
    ns, name = mid.split("-", 1)
    if not NAME_RE.match(ns):
        return f"invalid namespace {ns!r}"
    if not NAME_RE.match(name):
        return f"invalid name {name!r}"
    return None


def validate(mod_dir: Path) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    manifest_path = mod_dir / "manifest.json"

    def err(msg: str) -> None:
        errors.append(msg)

    def warn(msg: str) -> None:
        warnings.append(msg)

    if not manifest_path.is_file():
        err(f"missing manifest.json at {manifest_path}")
        return errors, warnings

    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
    except json.JSONDecodeError as exc:
        err(f"manifest.json is not valid JSON: {exc}")
        return errors, warnings
    if not isinstance(manifest, dict):
        err("manifest.json must contain a JSON object")
        return errors, warnings

    # --- required root keys -------------------------------------------------
    for key in REQUIRED_ROOT:
        if key not in manifest:
            err(f"missing required root key: {key}")

    # --- name / namespace / version ----------------------------------------
    name = manifest.get("name")
    namespace = manifest.get("namespace")
    for field, value in (("name", name), ("namespace", namespace)):
        if not isinstance(value, str) or not NAME_RE.match(value):
            err(
                f"{field} must be a string matching ^[a-zA-Z0-9_]{{3,}}$ "
                f"(letters, digits, underscore; >= 3 chars); got {value!r}"
            )

    version = manifest.get("version_number")
    if not isinstance(version, str) or not SEMVER_RE.match(version):
        err(f"version_number must be strict semver x.y.z; got {version!r}")
    elif len(version) > 16:
        err(f"version_number must be <= 16 chars; got {len(version)}")

    # --- extra.godot ---------------------------------------------------------
    extra = manifest.get("extra")
    godot = extra.get("godot") if isinstance(extra, dict) else None
    if not isinstance(godot, dict):
        err("missing extra.godot object")
        godot = {}
    else:
        for key in REQUIRED_EXTRA:
            if key not in godot:
                err(f"missing required extra.godot key: {key}")

    # compatible_mod_loader_version entries must be semver
    ml_versions = godot.get("compatible_mod_loader_version", [])
    if isinstance(ml_versions, str):
        warn(
            "compatible_mod_loader_version is a single string; the array form is "
            "required in ModLoader 6.x"
        )
    elif isinstance(ml_versions, list):
        for v in ml_versions:
            if not isinstance(v, str) or not SEMVER_RE.match(v):
                err(f"compatible_mod_loader_version entry is not semver: {v!r}")
    elif "compatible_mod_loader_version" in godot:
        err("compatible_mod_loader_version must be an array of semver strings")

    # --- mod id and directory name -----------------------------------------
    mod_id = None
    if isinstance(name, str) and isinstance(namespace, str):
        mod_id = f"{namespace}-{name}"
        reason = valid_mod_id(mod_id)
        if reason:
            err(f"derived mod id {mod_id!r} is invalid: {reason}")
        elif mod_dir.name != mod_id:
            err(
                f"mod directory name {mod_dir.name!r} does not match "
                f"namespace-name {mod_id!r}"
            )

    # --- relationship arrays -------------------------------------------------
    arrays = {
        "dependencies": manifest.get("dependencies", []),
        "optional_dependencies": godot.get("optional_dependencies", []),
        "incompatibilities": godot.get("incompatibilities", []),
        "load_before": godot.get("load_before", []),
    }
    for field, arr in arrays.items():
        if not isinstance(arr, list):
            err(f"{field} must be an array")
            arrays[field] = []
            continue
        for mid in arr:
            reason = valid_mod_id(mid)
            if reason:
                err(f"{field} entry {mid!r} is invalid: {reason}")
            if mod_id is not None and mid == mod_id:
                err(f"{field} lists the mod's own id ({mod_id})")

    for a, b in OVERLAP_PAIRS:
        dupes = sorted(set(arrays[a]) & set(arrays[b]))
        if dupes:
            err(f"ids present in both {a} and {b}: {dupes}")

    # --- required files ------------------------------------------------------
    if not (mod_dir / "mod_main.gd").is_file():
        err("missing required file: mod_main.gd (must sit next to manifest.json)")
    else:
        main_text = (mod_dir / "mod_main.gd").read_text(encoding="utf-8-sig", errors="replace")
        if not re.search(r"(?m)^\s*extends\s+Node\b", main_text):
            warn('mod_main.gd does not declare "extends Node"')

    # --- optional, informative ----------------------------------------------
    if manifest.get("website_url") == "":
        warn("website_url is empty (allowed, but must be present)")
    if isinstance(manifest.get("description"), str) and not manifest["description"].strip():
        warn("description is empty")
    if not isinstance(godot.get("config_schema", {}), dict):
        err("extra.godot.config_schema must be an object")

    return errors, warnings


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2
    target = Path(argv[1]).expanduser().resolve()
    mod_dir = target.parent if target.name == "manifest.json" else target
    if not mod_dir.is_dir():
        print(f"ERROR: not a directory: {mod_dir}")
        return 2

    errors, warnings = validate(mod_dir)
    print(f"Validating {mod_dir.name}  ({mod_dir / 'manifest.json'})")
    for w in warnings:
        print(f"  WARN  {w}")
    for e in errors:
        print(f"  ERROR {e}")
    if errors:
        print(f"\nFAIL - {len(errors)} error(s), {len(warnings)} warning(s)")
        return 1
    print(f"\nPASS - manifest and required files look valid ({len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
