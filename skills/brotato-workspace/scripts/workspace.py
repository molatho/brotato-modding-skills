#!/usr/bin/env python3
"""Create and manage a Brotato modding workspace in the standard layout.

Usage:
    python workspace.py init  [workspace-root] [--no-link]
    python workspace.py link  [workspace-root]
    python workspace.py sync  [workspace-root]
    python workspace.py check [workspace-root]
    python workspace.py stage-imports [workspace-root]
    python workspace.py deps add  <git-url> [workspace-root]
    python workspace.py deps sync [workspace-root]
    python workspace.py deps link [workspace-root]
    python workspace.py deps list [workspace-root]
    python workspace.py mods list [workspace-root]
    python workspace.py mods new  <Namespace> <Name> [workspace-root]

Commands:
    init           create the layout, .brotato.json, .gitignore entries, editor link
    link           (re)create .game/mods-unpacked -> ../mods-unpacked
    sync           fallback: copy mods-unpacked/ into .game/mods-unpacked/ (additive)
    check          verify the layout
    stage-imports  copy the import-cache files your mods need from .game/.import into .import
    deps add       git-clone a dependency repository into .deps/, link its mod folders into
                   mods-unpacked/, and record the URL in .brotato.json ("deps" array)
    deps sync      clone missing repositories listed in .brotato.json and pull the existing ones
    deps link      (re)create links for the repositories already cloned under .deps/
    deps list      show listed repositories and currently linked dependency mods
    mods list      show the real (non-link) mods in mods-unpacked/ with version, deps and recipe state
    mods new       create a minimal own-mod shell (manifest, mod_main, playtest recipe, changelog)

Standard layout (paths relative to the workspace root; default = current directory):
    .game/          recovered Godot project (generated, not committed)
    .tools/         GDRE, GodotSteam, steamcmd, ... (generated, not committed)
    .import/        import staging for packaged mods (generated, not committed)
    mods-unpacked/  mod sources (committed)
    dist/           built mod zips (generated, not committed)
    .deps/          git clones of dependency mod repositories (generated, not committed)
    .brotato.json   layout marker + "deps" list of dependency repo URLs (committed)

Dependency repos are cloned into .deps/<owner>-<repo>/; every folder inside them that has a
manifest.json + mod_main.gd is linked into mods-unpacked/<mod-id> (junction/symlink), so the
editor loads it like any other mod. Links are added to .gitignore; the dependency sources stay
in .deps/ and are never copied into your own mod folders.

Only the standard layout is handled here. For a custom layout, the agent records the
paths in .brotato.json and works from those directly.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

DIRS = {
    "game": ".game",
    "tools": ".tools",
    "mods": "mods-unpacked",
    "import": ".import",
    "dist": "dist",
    "deps": ".deps",
}
MARKER = ".brotato.json"
GITIGNORE_LINES = [".game/", ".tools/", ".import/", "dist/", ".deps/"]
MOD_ID_PART_RE = re.compile(r"^[A-Za-z0-9_]{3,}$")
PLAYTEST_RECIPE = ".brotato-playtest.json"
PUBLISH_METADATA = ".brotato-publish.json"
DEFAULT_MOD_LOADER_VERSION = "6.3.0"
DEFAULT_GAME_VERSION = "1.2.0.6"


def marker_data() -> dict:
    return {
        "layout": "standard",
        "paths": {
            "game": ".game",
            "tools": ".tools",
            "mods": "mods-unpacked",
            "import": ".import",
            "dist": "dist",
            "deps": ".deps",
        },
        "editor_mods": "link",
        "deps": [],
    }


def write_marker(root: Path) -> str:
    marker = root / MARKER
    if marker.exists():
        return "exists (left as is)"
    with open(marker, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(marker_data(), indent=2) + "\n")
    return "created"


def update_gitignore(root: Path) -> list:
    path = root / ".gitignore"
    existing = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    added = [line for line in GITIGNORE_LINES if line not in existing]
    if not added:
        return []
    lines = existing[:]
    if lines and lines[-1].strip() != "":
        lines.append("")
    lines.append("# Brotato modding workspace (generated; see .brotato.json)")
    lines.extend(added)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return added


def read_marker(root: Path):
    marker = root / MARKER
    if not marker.is_file():
        return None
    try:
        return json.loads(marker.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return None


def read_dep_urls(root: Path) -> list:
    data = read_marker(root)
    if not isinstance(data, dict):
        return []
    urls = data.get("deps", [])
    if not isinstance(urls, list):
        return []
    return [u for u in urls if isinstance(u, str)]


def write_dep_urls(root: Path, urls: list) -> None:
    marker = root / MARKER
    data = read_marker(root)
    if not isinstance(data, dict):
        data = marker_data()
    data["deps"] = list(urls)
    with open(marker, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(data, indent=2) + "\n")


def repo_slug(url: str) -> str:
    """owner-repo style folder name derived from a git URL."""
    s = url.strip().rstrip("/")
    if s.endswith(".git"):
        s = s[:-4]
    if "://" in s:
        path = s.split("://", 1)[1]
        path = path.split("/", 1)[1] if "/" in path else path
    elif s.count("@") == 1 and ":" in s and "://" not in s:
        path = s.split(":", 1)[1]
    else:
        path = s.replace("\\", "/")
    parts = [p for p in path.split("/") if p]
    if len(parts) >= 2:
        slug = "%s-%s" % (parts[-2], parts[-1])
    elif parts:
        slug = parts[-1]
    else:
        slug = "dependency"
    return re.sub(r"[^A-Za-z0-9._-]", "-", slug)


def add_gitignore_extra(root: Path, lines: list) -> None:
    path = root / ".gitignore"
    existing = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    new = []
    for line in lines:
        if line and line not in existing:
            new.append(line)
            existing.append(line)
    if not new:
        return
    with open(path, "a", encoding="utf-8", newline="\n") as f:
        f.write("\n# Brotato dependency links (generated)\n")
        f.write("\n".join(new) + "\n")


def link_dependency_mods(root: Path) -> None:
    deps_dir = root / DIRS["deps"]
    mods_dir = root / DIRS["mods"]
    if not deps_dir.is_dir():
        print("no .deps/ directory; add a repository with: deps add <url>")
        return
    mods_dir.mkdir(parents=True, exist_ok=True)

    linked = 0
    already = 0
    conflicts = 0
    for repo in sorted(p for p in deps_dir.iterdir() if p.is_dir() and not p.name.startswith(".")):
        for manifest in sorted(repo.rglob("manifest.json")):
            if ".git" in manifest.parts:
                continue
            mod_source = manifest.parent
            if not (mod_source / "mod_main.gd").is_file():
                continue
            name = mod_source.name
            try:
                data = json.loads(manifest.read_text(encoding="utf-8-sig"))
                ns = data.get("namespace")
                nm = data.get("name")
                if isinstance(ns, str) and isinstance(nm, str) and ns and nm:
                    name = "%s-%s" % (ns, nm)
            except (OSError, ValueError):
                pass
            target = mods_dir / name
            if target.exists() or target.is_symlink():
                if is_link(target):
                    already += 1
                else:
                    conflicts += 1
                    print("warn: %s is a real directory, not a dependency link; left as is" % target)
                continue
            try:
                if os.name == "nt":
                    result = subprocess.run(
                        ["cmd", "/c", "mklink", "/J", str(target), str(mod_source)],
                        capture_output=True, text=True,
                    )
                    if result.returncode != 0:
                        print("ERROR: could not link %s: %s" % (target, (result.stderr or result.stdout).strip()))
                        continue
                else:
                    os.symlink(os.path.relpath(str(mod_source), str(target.parent)), str(target))
            except OSError as exc:
                print("ERROR: could not link %s: %s" % (target, exc))
                continue
            linked += 1
            print("linked dependency: %s -> %s" % (target, mod_source))

    add_gitignore_extra(root, [DIRS["deps"] + "/"] + [
        "%s/%s" % (DIRS["mods"], p.name)
        for p in mods_dir.iterdir() if p.is_dir() and is_link(p)
    ])
    print("dependency mods linked: %d (already present: %d, conflicts: %d)" % (linked, already, conflicts))


def report_missing_deps(root: Path) -> None:
    mods_dir = root / DIRS["mods"]
    if not mods_dir.is_dir():
        return
    present = {p.name for p in mods_dir.iterdir() if p.is_dir()}
    missing = []
    for manifest in sorted(mods_dir.glob("*/manifest.json")):
        try:
            data = json.loads(manifest.read_text(encoding="utf-8-sig"))
        except (OSError, ValueError):
            continue
        deps = data.get("dependencies", [])
        if isinstance(deps, list):
            for dep in deps:
                if isinstance(dep, str) and dep not in present:
                    missing.append("%s -> %s" % (manifest.parent.name, dep))
    if missing:
        print("warn: missing required mod dependencies:")
        for line in sorted(set(missing)):
            print("  " + line)


def git_run(args: list):
    return subprocess.run(["git"] + args, capture_output=True, text=True)


def deps_add(root: Path, url: str) -> int:
    url = url.strip()
    if not url:
        print("ERROR: deps add needs a git repository URL")
        return 2
    if not root.is_dir():
        print("ERROR: workspace root does not exist: %s" % root)
        return 2
    if not (root / MARKER).is_file():
        print("ERROR: .brotato.json not found; run init first")
        return 1
    (root / DIRS["deps"]).mkdir(parents=True, exist_ok=True)
    (root / DIRS["mods"]).mkdir(parents=True, exist_ok=True)

    slug = repo_slug(url)
    dest = root / DIRS["deps"] / slug
    if dest.exists():
        print("repository already present: %s (use 'deps sync' to update)" % dest)
    else:
        result = git_run(["clone", "--depth", "1", url, str(dest)])
        if result.returncode != 0:
            print("ERROR: git clone failed: %s" % (result.stderr or result.stdout).strip())
            return 1
        print("cloned: %s -> %s" % (url, dest))

    urls = read_dep_urls(root)
    if url not in urls:
        urls.append(url)
        write_dep_urls(root, urls)

    link_dependency_mods(root)
    report_missing_deps(root)
    return 0


def deps_sync(root: Path) -> int:
    if not root.is_dir():
        print("ERROR: workspace root does not exist: %s" % root)
        return 2
    urls = read_dep_urls(root)
    if not urls:
        print("no dependency repositories listed in .brotato.json; add one with: deps add <url>")
        return 0
    (root / DIRS["deps"]).mkdir(parents=True, exist_ok=True)
    (root / DIRS["mods"]).mkdir(parents=True, exist_ok=True)
    for url in urls:
        dest = root / DIRS["deps"] / repo_slug(url)
        if (dest / ".git").exists():
            result = git_run(["-C", str(dest), "pull", "--ff-only"])
            if result.returncode != 0:
                print("warn: could not update %s: %s" % (url, (result.stderr or result.stdout).strip()))
            else:
                print("updated: %s" % url)
        elif dest.exists():
            print("warn: %s exists but is not a git clone; skipped" % dest)
        else:
            result = git_run(["clone", "--depth", "1", url, str(dest)])
            if result.returncode != 0:
                print("ERROR: git clone failed for %s: %s" % (url, (result.stderr or result.stdout).strip()))
            else:
                print("cloned: %s -> %s" % (url, dest))
    link_dependency_mods(root)
    report_missing_deps(root)
    return 0


def deps_list(root: Path) -> int:
    urls = read_dep_urls(root)
    if not urls:
        print("no dependency repositories listed in .brotato.json")
    for url in urls:
        dest = root / DIRS["deps"] / repo_slug(url)
        print("  %s  [%s]" % (url, "cloned" if dest.exists() else "not cloned"))
    mods_dir = root / DIRS["mods"]
    if mods_dir.is_dir():
        for p in sorted(mods_dir.iterdir()):
            if p.is_dir() and is_link(p):
                print("  link: %s" % p)
    return 0


def is_link(path: Path) -> bool:
    try:
        if path.is_symlink():
            return True
        if os.name == "nt":
            attrs = os.lstat(str(path)).st_file_attributes
            return bool(attrs & 0x400)  # FILE_ATTRIBUTE_REPARSE_POINT (junction/symlink)
    except (OSError, AttributeError):
        return False
    return False


def own_mod_dirs(root: Path) -> list:
    """Real (non-link) mod folders under mods-unpacked/ that have a manifest."""
    mods_dir = root / DIRS["mods"]
    found = []
    if not mods_dir.is_dir():
        return found
    for entry in sorted(mods_dir.iterdir(), key=lambda p: p.name):
        if entry.name.startswith(".") or not entry.is_dir() or is_link(entry):
            continue
        if (entry / "manifest.json").is_file():
            found.append(entry)
    return found


def read_manifest(entry: Path):
    try:
        data = json.loads((entry / "manifest.json").read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        return None, str(exc)
    if not isinstance(data, dict):
        return None, "manifest.json is not a JSON object"
    return data, None


def string_list(value) -> list:
    return [item for item in value if isinstance(item, str)] if isinstance(value, list) else []


def mods_list(root: Path) -> int:
    mods_dir = root / DIRS["mods"]
    if not mods_dir.is_dir():
        print("ERROR: mods-unpacked/ is missing: %s" % mods_dir)
        return 2
    own = own_mod_dirs(root)
    if not own:
        print("no own mods found under %s" % mods_dir)
        return 0
    present = {entry.name for entry in mods_dir.iterdir() if entry.is_dir()}
    print("Workspace: %s" % root)
    print("Own mods (%d):" % len(own))
    for entry in own:
        data, error = read_manifest(entry)
        if data is None:
            print("  %s  ERROR: %s" % (entry.name, error))
            continue
        version = data.get("version_number") if isinstance(data.get("version_number"), str) else "?"
        required = string_list(data.get("dependencies"))
        optional = string_list(data.get("optional_dependencies"))
        missing = [dep for dep in required if dep not in present]
        manifest_id = "%s-%s" % (data.get("namespace", ""), data.get("name", ""))
        line = "  %s  %s  deps: %s" % (
            entry.name,
            version,
            ", ".join(required) if required else "none",
        )
        if optional:
            line += "  optional: " + ", ".join(optional)
        recipe = "yes" if (entry / PLAYTEST_RECIPE).is_file() else "no"
        line += "  recipe: " + recipe
        if missing:
            line += "  MISSING: " + ", ".join(missing)
        print(line)
        if manifest_id != entry.name and data.get("namespace") and data.get("name"):
            print("      warn: manifest id is %s, folder is %s" % (manifest_id, entry.name))
    return 0


def mods_new(root: Path, namespace: str, name: str) -> int:
    if not root.is_dir():
        print("ERROR: workspace root does not exist: %s" % root)
        return 2
    if not (root / MARKER).is_file():
        print("ERROR: .brotato.json not found; run init first")
        return 1
    mods_dir = root / DIRS["mods"]
    if not mods_dir.is_dir():
        print("ERROR: mods-unpacked/ is missing; run init first")
        return 1
    if not MOD_ID_PART_RE.match(namespace) or not MOD_ID_PART_RE.match(name):
        print("ERROR: namespace and name must match ^[A-Za-z0-9_]{3,}$")
        return 1
    mod_id = "%s-%s" % (namespace, name)
    folder = mods_dir / mod_id
    if folder.exists() or is_link(folder):
        print("ERROR: mod folder already exists: %s" % folder)
        return 1

    manifest = {
        "name": name,
        "namespace": namespace,
        "version_number": "0.1.0",
        "website_url": "",
        "description": "TODO: describe this mod.",
        "dependencies": [],
        "extra": {
            "godot": {
                "authors": ["TODO"],
                "compatible_mod_loader_version": [DEFAULT_MOD_LOADER_VERSION],
                "compatible_game_version": [DEFAULT_GAME_VERSION],
            }
        },
    }
    mod_main = '''extends Node

const MOD_ID := "%s"
const LOG_NAME := "%s:Main"


func _init() -> void:
    # Install script extensions here only; content registration belongs after
    # autoloads exist (_ready() + call_deferred).
    ModLoaderLog.info("Loaded " + MOD_ID, LOG_NAME)
''' % (mod_id, name)
    playtest = {
        "character": "character_well_rounded",
        "items": [],
        "weapons": [],
        "seconds": 12,
    }
    publish = {
        "workshop_id": "",
        "preview": "",
        "visibility": "",
        "tags": [],
        "last_published_version": "",
        "last_published_at": "",
        "last_published_zip": "",
    }
    docs_dir = root / "docs" / "mods" / mod_id
    try:
        folder.mkdir(parents=True)
        with open(folder / "manifest.json", "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(manifest, indent=2) + "\n")
        with open(folder / "mod_main.gd", "w", encoding="utf-8", newline="\n") as f:
            f.write(mod_main)
        with open(folder / PLAYTEST_RECIPE, "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(playtest, indent=2) + "\n")
        with open(folder / PUBLISH_METADATA, "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(publish, indent=2) + "\n")
        docs_dir.mkdir(parents=True, exist_ok=True)
        with open(docs_dir / "CHANGELOG.md", "w", encoding="utf-8", newline="\n") as f:
            f.write("# %s changelog\n\n## Unreleased\n" % mod_id)
    except OSError as exc:
        print("ERROR: could not create mod files: %s" % exc)
        return 2
    print("created mod: %s" % folder)
    print("created recipe: %s" % (folder / PLAYTEST_RECIPE))
    print("created publish metadata: %s" % (folder / PUBLISH_METADATA))
    print("created changelog: %s" % (docs_dir / "CHANGELOG.md"))
    print("next: edit manifest.json (authors/description), implement mod_main.gd, then validate/build/test")
    return 0


def make_link(root: Path) -> str:
    link = root / DIRS["game"] / "mods-unpacked"
    target = root / DIRS["mods"]
    if link.exists() or link.is_symlink():
        kind = "link" if is_link(link) else "directory"
        return "exists (%s, left as is): %s" % (kind, link)
    if not (root / DIRS["game"]).is_dir():
        return "skipped: .game/ is missing"
    if not target.is_dir():
        return "skipped: mods-unpacked/ is missing"
    try:
        if os.name == "nt":
            result = subprocess.run(
                ["cmd", "/c", "mklink", "/J", str(link), str(target)],
                capture_output=True, text=True,
            )
            if result.returncode != 0:
                detail = (result.stderr or result.stdout or "").strip()
                return "FAILED (use sync mode instead): " + detail
        else:
            os.symlink(os.path.relpath(str(target), str(link.parent)), str(link))
    except OSError as exc:
        return "FAILED (use sync mode instead): %s" % exc
    return "created: %s -> %s" % (link, target)


def sync_mods(root: Path) -> str:
    src = root / DIRS["mods"]
    dst = root / DIRS["game"] / "mods-unpacked"
    if not src.is_dir():
        return "skipped: mods-unpacked/ is missing"
    if not (root / DIRS["game"]).is_dir():
        return "skipped: .game/ is missing"
    if dst.exists() and is_link(dst):
        return "skipped: .game/mods-unpacked is a link (link mode is active)"
    try:
        dst.mkdir(parents=True, exist_ok=True)
        shutil.copytree(str(src), str(dst), dirs_exist_ok=True)
    except OSError as exc:
        return "FAILED: %s" % exc
    return "copied mods-unpacked/ -> .game/mods-unpacked/ (additive; stale files are kept)"


def stage_imports(root: Path) -> int:
    mods = root / DIRS["mods"]
    game_cache = root / DIRS["game"] / ".import"
    out = root / DIRS["import"]
    if not game_cache.is_dir():
        print("skipped: .game/.import/ is missing (open the project in Godot first)")
        return 0
    out.mkdir(parents=True, exist_ok=True)

    sidecars = []
    dep_names = set()
    if mods.is_dir():
        for mod_dir in sorted(p for p in mods.iterdir() if p.is_dir()):
            if is_link(mod_dir):
                dep_names.add(mod_dir.name)
                continue
            sidecars.extend(mod_dir.rglob("*.import"))
    # In sync mode the editor writes sidecars next to the copy under .game/.
    game_mods = root / DIRS["game"] / "mods-unpacked"
    if game_mods.is_dir() and not is_link(game_mods):
        for mod_dir in sorted(p for p in game_mods.iterdir() if p.is_dir()):
            if mod_dir.name in dep_names:
                continue
            sidecars.extend(mod_dir.rglob("*.import"))

    names = set()
    for sidecar in sidecars:
        if not sidecar.is_file():
            continue
        try:
            text = sidecar.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for match in re.finditer(r"res://\.import/([^\"']+)", text):
            names.add(match.group(1))

    copied = 0
    missing = []
    for name in sorted(names):
        src = game_cache / name
        if src.is_file():
            try:
                shutil.copy2(str(src), str(out / name))
                copied += 1
            except OSError as exc:
                missing.append("%s (%s)" % (name, exc))
        else:
            missing.append(name)

    print("import cache entries referenced by mod sidecars: %d" % len(names))
    print("copied to .import/: %d" % copied)
    if missing:
        print("missing from .game/.import/: %d" % len(missing))
        for item in missing[:10]:
            print("  - %s" % item)
    if not sidecars:
        print("note: no .import sidecars found under mods-unpacked/ - open the project in Godot first")
    return 0


def check_layout(root: Path) -> int:
    failures = []
    for key, rel in DIRS.items():
        path = root / rel
        ok = path.is_dir()
        print("  %-6s %-15s %s" % (key, rel, "ok" if ok else "MISSING"))
        if not ok:
            failures.append(rel)

    marker = root / MARKER
    print("  marker %-15s %s" % (MARKER, "ok" if marker.is_file() else "MISSING"))
    if not marker.is_file():
        failures.append(MARKER)

    link = root / DIRS["game"] / "mods-unpacked"
    if link.exists():
        print("  editor mods (.game/mods-unpacked) ok (%s)" % ("link" if is_link(link) else "directory"))
    else:
        print("  editor mods (.game/mods-unpacked) MISSING - run link or sync")
        failures.append(".game/mods-unpacked")

    game = root / DIRS["game"]
    if game.is_dir():
        if not (game / "project.godot").is_file():
            print("  warn: .game/project.godot not found (recover the project first)")
        if not (game / "steam_data.json").is_file():
            print("  warn: .game/steam_data.json not found")

    gitignore = root / ".gitignore"
    if gitignore.is_file():
        text = gitignore.read_text(encoding="utf-8")
        absent = [line for line in GITIGNORE_LINES if line not in text.splitlines()]
        if absent:
            print("  warn: .gitignore is missing: %s" % ", ".join(absent))
    else:
        print("  warn: .gitignore is missing")

    if failures:
        print("\nFAIL - missing: %s" % ", ".join(failures))
        return 1
    print("\nOK - standard workspace layout")
    return 0


def init_workspace(root: Path, link: bool) -> int:
    print("Workspace: %s" % root)
    root.mkdir(parents=True, exist_ok=True)
    for rel in DIRS.values():
        (root / rel).mkdir(parents=True, exist_ok=True)
    print("dirs: ok")
    print("marker: %s" % write_marker(root))
    added = update_gitignore(root)
    print("gitignore: %s" % (("added " + ", ".join(added)) if added else "already covers the generated folders"))
    if link:
        print("editor link: %s" % make_link(root))
    else:
        print("editor link: skipped (--no-link); run sync after each change")
    print("next: recover the game into .game/ (brotato-mod-setup) and create mods under mods-unpacked/")
    return 0


def main(argv: list) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    command = argv[0]
    args = argv[1:]
    no_link = "--no-link" in args
    args = [a for a in args if a != "--no-link"]

    if command == "mods":
        if not args:
            print("ERROR: mods needs an action: list | new")
            return 2
        action = args[0]
        rest = args[1:]
        if action == "list":
            root = Path(rest[0]).expanduser().resolve() if rest else Path.cwd().resolve()
            if not root.is_dir():
                print("ERROR: workspace root does not exist: %s" % root)
                return 2
            return mods_list(root)
        if action == "new":
            if len(rest) < 2:
                print("ERROR: mods new needs <Namespace> <Name> [workspace-root]")
                return 2
            namespace, name = rest[0], rest[1]
            root = Path(rest[2]).expanduser().resolve() if len(rest) > 2 else Path.cwd().resolve()
            if len(rest) > 3:
                print("ERROR: too many arguments for mods new")
                return 2
            return mods_new(root, namespace, name)
        print("Unknown mods action: %s" % action)
        return 2

    if command == "deps":
        if not args:
            print("ERROR: deps needs an action: add | sync | link | list")
            return 2
        action = args[0]
        rest = args[1:]
        if action == "add":
            if not rest:
                print("ERROR: deps add needs a git repository URL")
                return 2
            url = rest[0]
            root = Path(rest[1]).expanduser().resolve() if len(rest) > 1 else Path.cwd().resolve()
            return deps_add(root, url)
        if action in ("sync", "link", "list"):
            root = Path(rest[0]).expanduser().resolve() if rest else Path.cwd().resolve()
            if not root.is_dir():
                print("ERROR: workspace root does not exist: %s" % root)
                return 2
            if action == "sync":
                return deps_sync(root)
            if action == "list":
                return deps_list(root)
            link_dependency_mods(root)
            report_missing_deps(root)
            return 0
        print("Unknown deps action: %s" % action)
        return 2

    root = Path(args[0]).expanduser().resolve() if args else Path.cwd().resolve()

    if command == "init":
        return init_workspace(root, link=not no_link)

    if not root.is_dir():
        print("ERROR: workspace root does not exist: %s" % root)
        return 2

    if command == "link":
        if not (root / DIRS["game"]).is_dir():
            print("ERROR: .game/ is missing; create the layout first with: init")
            return 1
        print("editor link: %s" % make_link(root))
        return 0
    if command == "sync":
        print("editor sync: %s" % sync_mods(root))
        return 0
    if command == "check":
        return check_layout(root)
    if command == "stage-imports":
        return stage_imports(root)

    print("Unknown command: %s" % command)
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
