#!/usr/bin/env python3
"""Prepare and publish a built Brotato mod to the Steam Workshop.

Usage:
    python publish_mod.py <mod-folder> [--workspace ROOT] [--zip ZIP]
                           [--preview IMAGE] [--visibility VALUE] [--tags CSV]
                           [--workshop-id ID] [--new] [--upload]
                           [--workshop-page] [--record ID] [--godot PATH] [--timeout SECONDS]

Modes:
    (default)          validate and print the planned upload (no side effects)
    --upload           upload/update through a command-line GodotSteam uploader
    --workshop-page    scaffold docs/mods/<ModId>/WORKSHOP.md and exit
    --record ID        record an item id after an upload done elsewhere

Per-mod bookkeeping is stored in <mod-folder>/.brotato-publish.json. Paths in
that file may be workspace-relative or absolute. The helper reads the existing
file, preserves unrelated keys, and writes workshop_id / configuration / last
published version/date/zip after a successful upload.

The official GodotWorkshopUtility.exe is a GUI application; the automated path
uses the same Steam Workshop APIs from a local GodotSteam scene. Steam must be
running and logged in. No Steam credentials are read or stored. The uploader
queries an existing item's title and preserves it; the mod id is used only for
new items or an empty title.

Exit codes: 0 success, 1 validation/publish failure, 2 usage/IO error.
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

APP_ID = 1942280
METADATA_FILE = ".brotato-publish.json"
VISIBILITY = {"public": 0, "friends": 1, "private": 2, "unlisted": 3}
UPLOADER_REL = Path("references") / "examples" / "workshop_uploader"
DEFAULT_TIMEOUT = 120
KNOWN_ORDER = [
    "workshop_id",
    "preview",
    "visibility",
    "tags",
    "last_published_version",
    "last_published_at",
    "last_published_zip",
]
KNOWN_DEFAULTS = {
    "workshop_id": "",
    "preview": "",
    "visibility": "",
    "tags": [],
    "last_published_version": "",
    "last_published_at": "",
    "last_published_zip": "",
}


def utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def find_workspace(mod_dir: Path, override: str) -> Path:
    if override:
        return Path(override).expanduser().resolve()
    candidate = mod_dir
    for _ in range(4):
        candidate = candidate.parent
        if (candidate / ".brotato.json").is_file():
            return candidate
    if mod_dir.parent.name == "mods-unpacked":
        return mod_dir.parent.parent
    return mod_dir.parent


def load_manifest(mod_dir: Path):
    manifest_path = mod_dir / "manifest.json"
    if not manifest_path.is_file():
        print("ERROR: manifest.json not found in %s" % mod_dir)
        return None
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        print("ERROR: cannot read manifest.json: %s" % exc)
        return None
    namespace = manifest.get("namespace")
    name = manifest.get("name")
    version = manifest.get("version_number")
    if not isinstance(namespace, str) or not isinstance(name, str) or not isinstance(version, str):
        print("ERROR: manifest namespace, name and version_number must be strings")
        return None
    mod_id = "%s-%s" % (namespace, name)
    if mod_dir.name != mod_id:
        print("ERROR: mod folder name (%s) must equal manifest id (%s)" % (mod_dir.name, mod_id))
        return None
    return manifest, mod_id, version


def load_metadata(path: Path):
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        print("ERROR: cannot read %s: %s" % (path, exc))
        return None
    if not isinstance(data, dict):
        print("ERROR: %s must contain a JSON object" % path)
        return None
    return data


def write_metadata(path: Path, metadata: dict) -> bool:
    ordered = {}
    for key in KNOWN_ORDER:
        ordered[key] = metadata.get(key, KNOWN_DEFAULTS[key])
    for key, value in metadata.items():
        if key not in ordered:
            ordered[key] = value
    try:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(ordered, indent=2, ensure_ascii=False) + "\n")
    except OSError as exc:
        print("ERROR: cannot write %s: %s" % (path, exc))
        return False
    return True


def workshop_page_text(manifest: dict, mod_id: str, version: str, metadata: dict) -> str:
    def string_list(key):
        value = manifest.get(key, [])
        if not isinstance(value, list):
            return []
        return [item for item in value if isinstance(item, str) and item.strip()]

    def display_list(values):
        return ", ".join(values) if values else "(none)"

    workshop_id = metadata.get("workshop_id", "")
    preview = metadata.get("preview", "")
    visibility = metadata.get("visibility", "")
    tags = metadata.get("tags", [])
    if not isinstance(tags, list) or not all(isinstance(tag, str) for tag in tags):
        tags = []
    description = manifest.get("description", "")
    dependencies = string_list("dependencies")
    optional_dependencies = string_list("optional_dependencies")
    lines = [
        "# Workshop page - %s" % mod_id,
        "",
        "This file is a local copy/checklist for the Steam Workshop page. `publish_mod` does not",
        "parse or upload it. Use it to keep the page description, change notes, and dependency",
        "list ready while the helper uploads the zip, preview, tags, visibility, and title.",
        "",
        "## Helper-managed fields",
        "",
        "- Workshop item: %s" % (workshop_id or "(not set)"),
        "- Preview: %s" % (preview or "(none)"),
        "- Visibility: %s" % (visibility or "(leave unchanged)"),
        "- Tags: %s" % display_list(tags),
        "- Manifest version: %s" % version,
        "",
        "The title is set to the mod id only when creating an item or when the Workshop title",
        "is empty. If a title already exists on the Workshop page, uploads retain it.",
        "",
        "## Manual page fields",
        "",
        "### Title",
        "",
        "Suggested title / mod id: `%s`" % mod_id,
        "",
        "If you set a custom title on the Steam Workshop page, the helper preserves it.",
        "",
        "### Description",
        "",
        "Manifest description: %s" % (description or "(empty)"),
        "",
        "<!-- Paste or write the Workshop page description here. -->",
        "",
        "### Required dependencies",
        "",
        "Declared in manifest.json: %s" % display_list(dependencies),
        "Optional dependencies: %s" % display_list(optional_dependencies),
        "",
        "Dependencies are not bundled in the zip; list/subscribe them on the Steam Workshop page.",
        "",
        "### Change notes",
        "",
        "<!-- Paste the change notes for the next published update here. -->",
        "",
        "### Screenshots and additional images",
        "",
        "<!-- Add screenshots or extra images on the Workshop page. -->",
        "",
        "## Upload checklist",
        "",
        "- [ ] Description matches this copy",
        "- [ ] Change notes written",
        "- [ ] Required dependencies listed on the Workshop page",
        "- [ ] Preview, tags, and visibility set in `.brotato-publish.json`",
        "- [ ] Title checked; leave it blank/unchanged to let the helper use the mod id",
        "",
    ]
    return "\n".join(lines)


def normalize_id(value) -> str:
    text = str(value).strip()
    if not text.isdigit() or int(text) <= 0:
        return ""
    return str(int(text))


def split_tags(value: str) -> list:
    return [part.strip() for part in value.split(",") if part.strip()]


def resolve_path(workspace: Path, value: str) -> Path:
    path = Path(value).expanduser()
    if not path.is_absolute():
        path = workspace / path
    return path.resolve()


def validate_preview(workspace: Path, value: str):
    if not value:
        return None, None
    path = resolve_path(workspace, value)
    if not path.is_file():
        return None, "preview image not found: %s" % path
    if path.suffix.lower() not in (".png", ".jpg", ".jpeg"):
        return None, "preview image must be .png, .jpg or .jpeg: %s" % path
    try:
        size = path.stat().st_size
    except OSError as exc:
        return None, "cannot stat preview image: %s" % exc
    if size <= 0:
        return None, "preview image is empty: %s" % path
    if size > 1_000_000:
        return None, "preview image is larger than 1 MB: %s" % path
    return path, None


def find_godot(workspace: Path, override: str):
    if override:
        path = Path(override).expanduser().resolve()
        return path if path.is_file() else None
    tools = workspace / ".tools" / "godotsteam"
    if tools.is_dir():
        for pattern in ("*editor*.exe", "*editor*"):
            candidates = sorted(path for path in tools.rglob(pattern) if path.is_file())
            if candidates:
                return candidates[0]
    return None


def meta_string(metadata: dict, key: str):
    value = metadata.get(key, "")
    if value is None:
        return ""
    if isinstance(value, str):
        return value
    return None


def meta_tags(metadata: dict):
    value = metadata.get("tags", [])
    if value is None:
        return []
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        return None
    return [item.strip() for item in value if item.strip()]


def stage_uploader(stage: Path, skill_root: Path):
    source = skill_root / UPLOADER_REL
    if not (source / "project.godot").is_file() or not (source / "uploader.gd").is_file():
        return None, "uploader example project not found under %s" % source
    try:
        if stage.exists():
            shutil.rmtree(stage)
        shutil.copytree(source, stage)
    except OSError as exc:
        return None, "cannot stage uploader at %s: %s" % (stage, exc)
    return stage, None


def run_uploader(stage: Path, godot: Path, config: dict, timeout: int):
    config_path = stage / "config.json"
    result_path = stage / "result.json"
    try:
        with open(config_path, "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(config, indent=2, ensure_ascii=False) + "\n")
        if result_path.exists():
            result_path.unlink()
    except OSError as exc:
        return None, "cannot write uploader config: %s" % exc
    env = dict(os.environ)
    env["BROTATO_PUBLISH_CONFIG"] = str(config_path)
    command = [str(godot), "--path", str(stage), "--no-window"]
    try:
        process = subprocess.run(
            command,
            cwd=str(stage),
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return None, "uploader timed out after %d seconds" % timeout
    except OSError as exc:
        return None, "cannot start uploader: %s" % exc
    if not result_path.is_file():
        detail = "\n".join((process.stdout + "\n" + process.stderr).splitlines()[-20:])
        return None, "uploader wrote no result (exit %s)%s" % (
            process.returncode,
            ("\n" + detail) if detail.strip() else "",
        )
    try:
        result = json.loads(result_path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        return None, "cannot read uploader result: %s" % exc
    if not isinstance(result, dict):
        return None, "uploader result is not a JSON object"
    return result, None


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Prepare or publish a built Brotato mod to the Steam Workshop.")
    parser.add_argument("mod_folder", help="mod folder or its manifest.json")
    parser.add_argument("--workspace", default="", help="workspace root (default: derived from the mod folder)")
    parser.add_argument("--zip", default="", help="built zip (default: <workspace>/dist/<mod id>.zip)")
    parser.add_argument("--preview", default=None, help="preview image path (workspace-relative or absolute)")
    parser.add_argument("--visibility", default=None, help="public | friends | private | unlisted; omit to leave unchanged")
    parser.add_argument("--tags", default=None, help="comma-separated Workshop tags; omit to leave unchanged")
    parser.add_argument("--workshop-id", default="", help="update this Workshop item id instead of the metadata id")
    parser.add_argument("--new", action="store_true", help="create a new Workshop item (for --upload; previews in prepare mode)")
    parser.add_argument("--upload", action="store_true", help="upload/update through Steam")
    parser.add_argument("--record", default=None, metavar="ID", help="record an existing Workshop item id and exit")
    parser.add_argument("--workshop-page", "--page", dest="workshop_page", action="store_true", help="scaffold docs/mods/<ModId>/WORKSHOP.md and exit; never overwrites an existing page file")
    parser.add_argument("--godot", default="", help="GodotSteam editor executable")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT, help="uploader timeout in seconds (default 120)")
    args = parser.parse_args(argv)

    target = Path(args.mod_folder).expanduser().resolve()
    mod_dir = target.parent if target.name == "manifest.json" else target
    if not mod_dir.is_dir():
        print("ERROR: not a directory: %s" % mod_dir)
        return 2

    if args.timeout < 1:
        print("ERROR: --timeout must be at least 1")
        return 2

    loaded = load_manifest(mod_dir)
    if loaded is None:
        return 1
    manifest, mod_id, version = loaded
    workspace = find_workspace(mod_dir, args.workspace)
    if not workspace.is_dir():
        print("ERROR: workspace root does not exist: %s" % workspace)
        return 2
    metadata_path = mod_dir / METADATA_FILE
    metadata = load_metadata(metadata_path)
    if metadata is None:
        return 1

    if args.workshop_page:
        if (args.upload or args.record is not None or args.new or args.workshop_id
                or args.preview is not None or args.visibility is not None or args.tags is not None):
            print("ERROR: --workshop-page cannot be combined with upload/record/new/workshop-id/preview/visibility/tags")
            return 2
        page_path = workspace / "docs" / "mods" / mod_id / "WORKSHOP.md"
        if page_path.is_file():
            print("workshop page exists: %s; not overwritten" % page_path)
            return 0
        try:
            page_path.parent.mkdir(parents=True, exist_ok=True)
            with open(page_path, "w", encoding="utf-8", newline="\n") as f:
                f.write(workshop_page_text(manifest, mod_id, version, metadata) + "\n")
        except OSError as exc:
            print("ERROR: cannot write %s: %s" % (page_path, exc))
            return 2
        print("created workshop page: %s" % page_path)
        return 0

    if args.record is not None:
        if args.upload or args.new or args.workshop_id:
            print("ERROR: --record cannot be combined with --upload, --new, or --workshop-id")
            return 2
        recorded = normalize_id(args.record)
        if not recorded:
            print("ERROR: --record needs a positive numeric Workshop item id")
            return 1
        if args.preview is not None:
            preview_path, error = validate_preview(workspace, args.preview)
            if error:
                print("ERROR: %s" % error)
                return 1
            metadata["preview"] = args.preview.strip()
        if args.visibility is not None:
            visibility = args.visibility.strip().lower()
            if visibility and visibility not in VISIBILITY:
                print("ERROR: --visibility must be public, friends, private, or unlisted")
                return 1
            metadata["visibility"] = visibility
        if args.tags is not None:
            metadata["tags"] = split_tags(args.tags)
        metadata["workshop_id"] = recorded
        if not write_metadata(metadata_path, metadata):
            return 2
        print("recorded workshop_id %s in %s" % (recorded, metadata_path))
        return 0

    if args.new and args.workshop_id:
        print("ERROR: --new and --workshop-id are mutually exclusive")
        return 2

    current_id = normalize_id(metadata.get("workshop_id", ""))
    if metadata.get("workshop_id", "") not in ("", None) and not current_id:
        print("ERROR: metadata workshop_id is not a positive numeric id: %s" % metadata.get("workshop_id"))
        return 1

    if args.preview is not None:
        preview_value = args.preview
    else:
        preview_value = meta_string(metadata, "preview")
        if preview_value is None:
            print("ERROR: metadata preview must be a string")
            return 1
    preview_path, error = validate_preview(workspace, preview_value)
    if error:
        print("ERROR: %s" % error)
        return 1

    if args.visibility is not None:
        visibility_value = args.visibility
    else:
        visibility_value = meta_string(metadata, "visibility")
        if visibility_value is None:
            print("ERROR: metadata visibility must be a string")
            return 1
    visibility_value = visibility_value.strip().lower()
    if visibility_value and visibility_value not in VISIBILITY:
        print("ERROR: visibility must be public, friends, private, or unlisted: %s" % visibility_value)
        return 1

    if args.tags is not None:
        tags_value = split_tags(args.tags)
    else:
        tags_value = meta_tags(metadata)
        if tags_value is None:
            print("ERROR: metadata tags must be an array of strings")
            return 1

    if args.new:
        if current_id:
            print("ERROR: metadata already has workshop_id %s; remove it to create a new item" % current_id)
            return 1
        effective_id = ""
    else:
        override_id = normalize_id(args.workshop_id) if args.workshop_id else ""
        if args.workshop_id and not override_id:
            print("ERROR: --workshop-id needs a positive numeric id")
            return 1
        effective_id = override_id or current_id

    if args.upload and not args.new and not effective_id:
        print("ERROR: no workshop_id; use --new for a first upload or --record after an upload elsewhere")
        return 1

    zip_value = args.zip.strip() if args.zip else "dist/%s.zip" % mod_id
    zip_path = resolve_path(workspace, zip_value)
    if not zip_path.is_file() or zip_path.stat().st_size <= 0:
        print("ERROR: built zip not found or empty: %s" % zip_path)
        print("       Build it first with brotato-test-and-publish's build_mod.")
        return 1
    if zip_path.suffix.lower() != ".zip":
        print("ERROR: upload content must be a .zip: %s" % zip_path)
        return 1

    godot = find_godot(workspace, args.godot)
    if godot is None:
        print("ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot")
        return 2

    skill_root = Path(__file__).resolve().parent.parent
    stage = workspace / ".tools" / "publish-uploader"
    staged, error = stage_uploader(stage, skill_root)
    if error:
        print("ERROR: %s" % error)
        return 2

    print("mod: %s (%s)" % (mod_id, version))
    print("zip: %s" % zip_path)
    if effective_id:
        print("workshop item: %s" % effective_id)
    elif args.new:
        print("workshop item: (new item)")
    else:
        print("workshop item: (not set; first upload needs --new)")
    print("preview: %s" % (preview_path if preview_path else "(none)"))
    print("visibility: %s" % (visibility_value if visibility_value else "(leave unchanged)"))
    print("tags: %s" % (", ".join(tags_value) if tags_value else "(leave unchanged)"))
    print("title: %s (sets only a new/empty title; existing Workshop title retained)" % mod_id)
    print("metadata: %s (%s)" % (metadata_path, "present" if metadata_path.is_file() else "will be created on success"))
    print("tool: %s" % godot)
    if not args.upload:
        print("prepare only - add --upload to publish")
        return 0

    config = {
        "action": "upload",
        "app_id": APP_ID,
        "new_item": bool(args.new),
        "workshop_id": effective_id,
        "content_folder": str(zip_path),
        "title": mod_id,
        "result_path": str(stage / "result.json"),
    }
    if preview_path:
        config["preview"] = str(preview_path)
    if visibility_value:
        config["visibility"] = VISIBILITY[visibility_value]
    if tags_value:
        config["tags"] = tags_value

    result, error = run_uploader(stage, godot, config, args.timeout)
    if error:
        print("ERROR: %s" % error)
        return 1
    print("steam result: ok=%s result=%s message=%s" % (
        result.get("ok"), result.get("result"), result.get("message")))
    if result.get("title_preserved") is True:
        print("title: existing Workshop title retained")
    if result.get("needs_tos"):
        print("Steam requires the Workshop legal agreement. Accept it in Steam, then rerun.")
    result_id = normalize_id(result.get("workshop_id", ""))
    if result_id:
        print("workshop_id: %s" % result_id)

    if result_id:
        metadata["workshop_id"] = result_id
    if args.preview is not None:
        metadata["preview"] = args.preview.strip()
    if args.visibility is not None:
        metadata["visibility"] = visibility_value
    if args.tags is not None:
        metadata["tags"] = tags_value
    if result.get("ok") is True:
        metadata["last_published_version"] = version
        metadata["last_published_at"] = utc_now()
        metadata["last_published_zip"] = zip_value
    if result.get("ok") is True or result_id:
        if not write_metadata(metadata_path, metadata):
            return 2
    if result.get("ok") is True:
        print("published %s %s" % (mod_id, version))
        return 0
    print("publish failed; %s" % ("the new item id was recorded" if result_id else "no item id was recorded"))
    return 1


if __name__ == "__main__":
    sys.exit(main())
