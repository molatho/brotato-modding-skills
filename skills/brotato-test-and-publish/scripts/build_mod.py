#!/usr/bin/env python3
"""Build a Brotato mod zip from a mod folder and its compiled import cache.

Usage:
    python build_mod.py <mod-folder> [--project <recovered project>] [--out <dist folder>]

The zip root contains:
    mods-unpacked/<namespace>-<name>/...   all files from the mod folder
    .import/<cache files>                  compiled cache files referenced by the mod's
                                           .import sidecars (from <project>/.import or the
                                           workspace .import staging folder)

The builder re-opens the zip and verifies the layout and every referenced import file.

Exit code 0 = built and verified, 1 = validation failure, 2 = usage/IO error.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import zipfile
from pathlib import Path


def find_project(mod_dir: Path, override: str):
    if override:
        project = Path(override).expanduser().resolve()
        if (project / "project.godot").is_file():
            return project
        return None
    mods_root = mod_dir.parent
    candidates = []
    if mods_root.name == "mods-unpacked":
        base = mods_root.parent
        candidates.extend([base / ".game", base])
    else:
        candidates.extend([mod_dir.parent, mod_dir.parent.parent])
    for candidate in candidates:
        if (candidate / "project.godot").is_file():
            return candidate.resolve()
    return None


def import_cache_sources(mod_dir: Path, project: Path | None):
    workspace = mod_dir.parent.parent if mod_dir.parent.name == "mods-unpacked" else None
    staging = workspace / ".import" if workspace is not None else None
    needed = {}
    for sidecar in sorted(mod_dir.rglob("*.import")):
        try:
            text = sidecar.read_text(encoding="utf-8-sig", errors="replace")
        except OSError:
            continue
        for match in re.finditer(r'res://\.import/[^"\s]+', text):
            name = match.group(0).split("/")[-1]
            if not name:
                continue
            exists_project = project is not None and (project / ".import" / name).is_file()
            exists_staging = staging is not None and (staging / name).is_file()
            if not (exists_project or exists_staging):
                raise FileNotFoundError(
                    "import cache file missing for %s: %s" % (sidecar.relative_to(mod_dir).as_posix(), name)
                )
            needed[name] = (project / ".import" / name) if exists_project else (staging / name)
    return needed


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Build a Brotato mod zip with its referenced import cache.")
    parser.add_argument("mod_folder", help="mod folder or its manifest.json")
    parser.add_argument("--project", default="", help="recovered project folder")
    parser.add_argument("--out", default="", help="output folder (default: <workspace or project>/dist)")
    args = parser.parse_args(argv)

    target = Path(args.mod_folder).expanduser().resolve()
    mod_dir = target.parent if target.name == "manifest.json" else target
    if not mod_dir.is_dir():
        print("ERROR: not a directory: %s" % mod_dir)
        return 2

    manifest_path = mod_dir / "manifest.json"
    if not manifest_path.is_file():
        print("ERROR: manifest.json not found in %s" % mod_dir)
        return 1
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        print("ERROR: cannot read manifest.json: %s" % exc)
        return 1
    namespace = manifest.get("namespace")
    name = manifest.get("name")
    if not isinstance(namespace, str) or not isinstance(name, str) or not namespace or not name:
        print("ERROR: manifest namespace/name are required")
        return 1
    mod_id = namespace + "-" + name
    if mod_dir.name != mod_id:
        print("ERROR: mod folder name (%s) must equal manifest id (%s); run validate_manifest" % (mod_dir.name, mod_id))
        return 1

    project = find_project(mod_dir, args.project)
    if args.project and project is None:
        print("ERROR: --project does not contain project.godot")
        return 2

    base = mod_dir.parent.parent if mod_dir.parent.name == "mods-unpacked" else mod_dir.parent
    out_dir = Path(args.out).expanduser().resolve() if args.out else (base / "dist")
    out_dir.mkdir(parents=True, exist_ok=True)
    out_zip = out_dir / (mod_id + ".zip")

    try:
        needed = import_cache_sources(mod_dir, project)
    except FileNotFoundError as exc:
        print("ERROR: %s" % exc)
        return 1

    mod_files = [p for p in sorted(mod_dir.rglob("*")) if p.is_file()]
    try:
        with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as bundle:
            for path in mod_files:
                arcname = "mods-unpacked/%s/%s" % (mod_id, path.relative_to(mod_dir).as_posix())
                bundle.write(path, arcname)
            for cache_name, source in sorted(needed.items()):
                bundle.write(source, ".import/" + cache_name)
    except OSError as exc:
        print("ERROR: writing zip failed: %s" % exc)
        return 2

    errors = []
    with zipfile.ZipFile(out_zip) as bundle:
        names = set(bundle.namelist())
        if "mods-unpacked/%s/manifest.json" % mod_id not in names:
            errors.append("zip is missing mods-unpacked/%s/manifest.json" % mod_id)
        if "mods-unpacked/%s/mod_main.gd" % mod_id not in names:
            errors.append("zip is missing mods-unpacked/%s/mod_main.gd" % mod_id)
        for cache_name in sorted(needed):
            if ".import/" + cache_name not in names:
                errors.append("zip is missing import cache .import/%s" % cache_name)
        for entry in sorted(names):
            if not (entry.startswith(".import/") or entry.startswith("mods-unpacked/%s/" % mod_id)):
                errors.append("unexpected zip root entry: %s" % entry)

    if errors:
        print("ERROR: built zip failed layout verification: %s" % out_zip)
        for error in errors:
            print("  ERROR %s" % error)
        return 1

    print("Built: %s" % out_zip)
    print("  mod files: %d" % len(mod_files))
    print("  import cache files: %d" % len(needed))
    print("  root entries: mods-unpacked/%s/ and .import/ (verified)" % mod_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())
