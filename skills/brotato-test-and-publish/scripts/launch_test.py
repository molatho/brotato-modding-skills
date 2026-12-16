#!/usr/bin/env python3
"""Launch the recovered Brotato project in an isolated test profile.

Usage:
    launch_test.py [workspace] [--project DIR] [--godot PATH] [--no-window]
                   [--mod MOD-ID] [--all-mods] [--all-subscriptions]
                   [--local-zip ZIP] [--exclude-subscription MOD-ID]
                   [--smoke] [--smoke-out FILE]
                   [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
                   [--progress] [--progress-out FILE] [--fresh-profile]
                   [--timeout SECONDS]

Isolation:
    The child process gets APPDATA (Windows) / XDG_DATA_HOME (Linux) / HOME
    (macOS) pointed at <workspace>/.tools/test-user, so the game's user://
    (saves, settings, logs, mod configs) is not the real profile. Settings for
    every known Steam user id are pre-created with fullscreen=false and volume
    0.1 on all channels. --fresh-profile clears that isolated game-data folder
    before launch and never touches the real profile.

Mod selection:
    --mod MOD-ID writes an isolated ModLoader user profile enabling only that
    mod and its required dependency closure; --all-mods enables every mod in
    mods-unpacked/. When --mod is used, its per-mod .brotato-playtest.json
    recipe supplies defaults for playtest/progress fields, and the helper target
    variables only let that mod's smoke/playtest/progress helper run. In
    isolated target mode the non-active mod ids are also temporarily written to
    the ModLoader editor options profile's disabled_mods list so their
    manifests/configs are skipped; the original file is restored afterward.
    Without --mod all mods are active and no recipe is loaded.
    --all-subscriptions activates the user's subscribed Workshop zips. Because
    the editor test path loads zip mods through resource packs, local mods are
    staged as explicit --local-zip packages for that mode.

Smoke mode:
    Sets BROTATO_SMOKE_TEST=1 and BROTATO_SMOKE_TEST_OUT=<file>; the mod's smoke
    helper (see references/examples/smoke_test.gd) writes a JSON result and
    quits. Without the helper this waits until the timeout and fails.

Playtest mode:
    Sets BROTATO_PLAYTEST=1, BROTATO_PLAYTEST_OUT=<file>, and
    BROTATO_PLAYTEST_SECONDS=<seconds>; the playtest helper (see
    references/examples/playtest.gd) starts a real run, lets it play, writes a
    JSON result, and quits. After the process exits the current godot.log and
    modloader.log are scanned for runtime errors (shutdown-only engine noise is
    ignored). The result reports the starting inventory. Without the helper or
    its hook this waits until the timeout and fails.

Progress mode:
    Sets BROTATO_PROGRESS_TEST=1 and BROTATO_PROGRESS_TEST_OUT=<file>; the
    progress helper (see references/examples/progress_test.gd) completes the
    recipe/helper challenge ids with platform reporting disabled, verifies
    their reward unlocks, and reports/validates the automatic starting
    inventory. An already-completed challenge fails the run; use
    --fresh-profile for a deterministic chain test. The logs are scanned like
    playtest mode.

Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile
from contextlib import contextmanager
from pathlib import Path

SETTINGS_JSON = (
    '{"current_profile_id":0,"settings":{"fullscreen":false,'
    '"volume":{"ambient":0.1,"master":0.1,"music":0.1,"sound":0.1}}}\n'
)
SMOKE_ENV = "BROTATO_SMOKE_TEST"
SMOKE_OUT_ENV = "BROTATO_SMOKE_TEST_OUT"
SMOKE_MOD_ENV = "BROTATO_SMOKE_TEST_MOD"
PLAYTEST_ENV = "BROTATO_PLAYTEST"
PLAYTEST_OUT_ENV = "BROTATO_PLAYTEST_OUT"
PLAYTEST_SECONDS_ENV = "BROTATO_PLAYTEST_SECONDS"
PLAYTEST_MOD_ENV = "BROTATO_PLAYTEST_MOD"
PLAYTEST_CHARACTER_ENV = "BROTATO_PLAYTEST_CHARACTER"
PLAYTEST_ITEMS_ENV = "BROTATO_PLAYTEST_ITEMS"
PLAYTEST_WEAPONS_ENV = "BROTATO_PLAYTEST_WEAPONS"
PROGRESS_ENV = "BROTATO_PROGRESS_TEST"
PROGRESS_OUT_ENV = "BROTATO_PROGRESS_TEST_OUT"
PROGRESS_MOD_ENV = "BROTATO_PROGRESS_TEST_MOD"
PROGRESS_CHARACTER_ENV = "BROTATO_PROGRESS_TEST_CHARACTER"
PROGRESS_CHALLENGES_ENV = "BROTATO_PROGRESS_TEST_CHALLENGES"
PROGRESS_EXPECTED_ITEMS_ENV = "BROTATO_PROGRESS_TEST_EXPECTED_ITEMS"
PROGRESS_EXPECTED_WEAPONS_ENV = "BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS"
PLAYTEST_DEFAULT_SECONDS = 12
PLAYTEST_RECIPE_NAME = ".brotato-playtest.json"
IGNORED_LOG_FRAGMENTS = (
    'Condition "_first != nullptr" is true.',
    "ObjectDB instances leaked at exit",
    "Resources still in use at exit",
    "There are still MemoryPool allocs in use at exit",
    "CrashReporter: Failed to find engine logs",
)


def detect_platform():
    if sys.platform.startswith("win"):
        return "windows"
    if sys.platform == "darwin":
        return "macos"
    if sys.platform.startswith("linux"):
        return "linux"
    return None


def steam_roots(platform_name):
    roots = []
    if platform_name == "windows":
        try:
            import winreg
            for hive, subkey in (
                (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"),
                (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam"),
            ):
                try:
                    with winreg.OpenKey(hive, subkey) as key:
                        for name in ("SteamPath", "InstallPath"):
                            try:
                                value, _ = winreg.QueryValueEx(key, name)
                                roots.append(Path(value))
                            except OSError:
                                pass
                except OSError:
                    pass
        except ImportError:
            pass
        roots.extend([Path(r"C:\Program Files (x86)\Steam"), Path(r"C:\Program Files\Steam")])
    elif platform_name == "macos":
        roots.append(Path.home() / "Library" / "Application Support" / "Steam")
    else:
        roots.extend([
            Path.home() / ".steam" / "steam",
            Path.home() / ".local" / "share" / "Steam",
            Path.home() / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam",
        ])
    return roots


def steam_user_ids(platform_name):
    ids = []
    for root in steam_roots(platform_name):
        for vdf in (root / "config" / "loginusers.vdf", root / "config" / "config.vdf"):
            if not vdf.is_file():
                continue
            try:
                text = vdf.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            for match in re.finditer(r'"(7656119\d{10})"', text):
                if match.group(1) not in ids:
                    ids.append(match.group(1))
    return ids


def real_brotato_user_dir(platform_name):
    if platform_name == "windows":
        base = os.environ.get("APPDATA")
        return Path(base) / "Brotato" if base else None
    if platform_name == "macos":
        return Path.home() / "Library" / "Application Support" / "Brotato"
    base = os.environ.get("XDG_DATA_HOME")
    if base:
        return Path(base) / "Brotato"
    return Path.home() / ".local" / "share" / "Brotato"


def profile_ids(platform_name):
    ids = []
    real = real_brotato_user_dir(platform_name)
    if real is not None and real.is_dir():
        try:
            for child in real.iterdir():
                if not child.is_dir():
                    continue
                if not re.match(r"^\d{17}$", child.name) and child.name != "user":
                    continue
                if child.name not in ids:
                    ids.append(child.name)
        except OSError:
            pass
    for steam_id in steam_user_ids(platform_name):
        if steam_id not in ids:
            ids.append(steam_id)
    if "user" not in ids:
        ids.append("user")
    return ids


def find_godot(workspace, override):
    if override:
        return Path(override).expanduser()
    tools = workspace / ".tools" / "godotsteam"
    if tools.is_dir():
        candidates = []
        for pattern in ("*editor*.exe", "*editor*"):
            candidates.extend(sorted(tools.rglob(pattern)))
        for candidate in candidates:
            if candidate.is_file():
                return candidate
    return None


def game_user_dir(test_user, platform_name):
    if platform_name == "macos":
        return test_user / "Library" / "Application Support" / "Brotato"
    return test_user / "Brotato"


def reset_test_profile(test_user, platform_name):
    target = game_user_dir(test_user, platform_name)
    try:
        if target.exists():
            shutil.rmtree(target)
    except OSError as exc:
        return "cannot reset isolated profile %s: %s" % (target, exc)
    return None


@contextmanager
def temporary_disabled_mods(project, disabled):
    """Hide unrelated mods from ModLoader's metadata/config scan for one run.

    The isolated user profile only controls is_active after ModLoader has already
    loaded every manifest and config. The editor options profile's disabled_mods
    list is what makes ModLoader skip setup entirely. Patch it for the child
    process and restore the exact original bytes afterward.
    """
    if not disabled:
        yield None
        return
    path = project / "addons" / "mod_loader" / "options" / "profiles" / "editor.tres"
    if not path.is_file():
        print("warn: ModLoader editor options profile not found; unrelated mods can still log during scan")
        yield None
        return
    try:
        original = path.read_bytes()
        text = original.decode("utf-8-sig")
    except (OSError, UnicodeError) as exc:
        print("warn: cannot read ModLoader editor options profile: %s" % exc)
        yield None
        return
    replacement = "disabled_mods = [ %s ]" % ", ".join(json.dumps(mod_id) for mod_id in sorted(disabled))
    new_text, count = re.subn(r"(?m)^disabled_mods\s*=\s*\[[^\]]*\]", replacement, text, count=1)
    if count != 1:
        print("warn: disabled_mods line not found in ModLoader editor options profile; scan isolation may be incomplete")
        yield None
        return
    try:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(new_text)
    except OSError as exc:
        print("warn: cannot patch ModLoader editor options profile: %s" % exc)
        yield None
        return
    try:
        yield path
    finally:
        try:
            path.write_bytes(original)
        except OSError as exc:
            print("ERROR: cannot restore ModLoader editor options profile %s: %s" % (path, exc))


def write_test_profiles(test_user, platform_name):
    base = game_user_dir(test_user, platform_name)
    created = []
    for profile_id in profile_ids(platform_name):
        directory = base / profile_id
        directory.mkdir(parents=True, exist_ok=True)
        settings = directory / "settings.json"
        settings.write_text(SETTINGS_JSON, encoding="utf-8")
        created.append(profile_id)
    return created


def find_mods_dir(workspace, project):
    for candidate in (workspace / "mods-unpacked", project / "mods-unpacked"):
        if candidate.is_dir():
            return candidate
    return None


def read_mod_index(mods_dir):
    mods = {}
    if mods_dir is None:
        return mods
    try:
        entries = sorted(mods_dir.iterdir(), key=lambda path: path.name)
    except OSError:
        return mods
    for entry in entries:
        if entry.name.startswith(".") or not entry.is_dir():
            continue
        manifest = entry / "manifest.json"
        if not manifest.is_file():
            continue
        dependencies = []
        try:
            data = json.loads(manifest.read_text(encoding="utf-8-sig"))
            deps = data.get("dependencies", []) if isinstance(data, dict) else []
            dependencies = [dep for dep in deps if isinstance(dep, str)] if isinstance(deps, list) else []
        except (OSError, ValueError):
            pass
        mods[entry.name] = {"dir": entry, "dependencies": dependencies}
    return mods


def dependency_closure(mods, target):
    if target not in mods:
        return set(), ["unknown mod: %s" % target]
    active = set()
    missing = set()
    stack = [target]
    while stack:
        current = stack.pop()
        if current in active:
            continue
        if current not in mods:
            missing.add(current)
            continue
        active.add(current)
        for dependency in mods[current]["dependencies"]:
            if dependency not in mods:
                missing.add(dependency)
            elif dependency not in active:
                stack.append(dependency)
    return active, sorted(missing)


def write_mod_profile(test_user, platform_name, mods, active):
    if not mods:
        return None
    if platform_name == "macos":
        base = test_user / "Library" / "Application Support" / "Brotato"
    else:
        base = test_user / "Brotato"
    try:
        base.mkdir(parents=True, exist_ok=True)
        entries = {}
        for mod_id in sorted(mods):
            entry = {"is_active": mod_id in active}
            if mod_id in active:
                entry["current_config"] = "default"
            entries[mod_id] = entry
        data = {
            "current_profile": "default",
            "profiles": {"default": {"mod_list": entries}},
        }
        path = base / "mod_user_profiles.json"
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, indent=2)
            f.write("\n")
        return path
    except OSError:
        return None


def workshop_content_dir(platform_name):
    candidates = []
    real = real_brotato_user_dir(platform_name)
    if real is not None:
        profile_path = real / "mod_user_profiles.json"
        try:
            data = json.loads(profile_path.read_text(encoding="utf-8-sig"))
        except (OSError, ValueError):
            data = None
        if isinstance(data, dict):
            profiles = data.get("profiles", {})
            profile = profiles.get(data.get("current_profile", "default"), {})
            entries = profile.get("mod_list", {}) if isinstance(profile, dict) else {}
            if isinstance(entries, dict):
                for entry in entries.values():
                    if not isinstance(entry, dict) or not entry.get("is_active"):
                        continue
                    zip_path = entry.get("zip_path")
                    if isinstance(zip_path, str) and zip_path:
                        candidate = Path(zip_path).expanduser().parent.parent
                        if candidate.name == "1942280":
                            candidates.append(candidate)
    for root in steam_roots(platform_name):
        candidates.append(root / "steamapps" / "workshop" / "content" / "1942280")
    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    return None


def zip_mod_ids(zip_path):
    try:
        with zipfile.ZipFile(zip_path) as archive:
            mod_ids = set()
            for name in archive.namelist():
                parts = name.split("/")
                if len(parts) == 3 and parts[0] == "mods-unpacked" and parts[2] == "manifest.json":
                    mod_ids.add(parts[1])
            return mod_ids
    except (OSError, zipfile.BadZipFile):
        return set()


def read_subscription_mods(workshop_dir, skip_mod_ids):
    subscriptions = {}
    for folder in sorted(workshop_dir.iterdir(), key=lambda path: path.name):
        if not folder.is_dir():
            continue
        for zip_path in sorted(folder.glob("*.zip")):
            mod_ids = zip_mod_ids(zip_path)
            if not mod_ids or mod_ids & skip_mod_ids:
                continue
            for mod_id in sorted(mod_ids):
                subscriptions.setdefault(mod_id, zip_path.resolve())
    return subscriptions


def stage_subscription_mods(workspace, subscriptions, local_zip_paths=()):
    stage_dir = workspace / ".tools" / "test-subscription-mods"
    stage_dir.mkdir(parents=True, exist_ok=True)
    for old_zip in stage_dir.glob("*.zip"):
        try:
            old_zip.unlink()
        except OSError:
            pass
    for zip_path in local_zip_paths:
        shutil.copy2(zip_path, stage_dir / Path(zip_path).name)
    for mod_id, zip_path in subscriptions.items():
        source = Path(zip_path)
        target_name = "%s__%s" % (source.parent.name, source.name)
        shutil.copy2(source, stage_dir / target_name)
    return stage_dir


def add_subscription_profile_entries(profile_path, subscriptions):
    try:
        data = json.loads(profile_path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return 0
    try:
        entries = data["profiles"]["default"]["mod_list"]
    except (KeyError, TypeError):
        return 0
    if not isinstance(entries, dict):
        return 0
    for mod_id, zip_path in subscriptions.items():
        if mod_id in entries:
            continue
        entries[mod_id] = {
            "is_active": True,
            "current_config": "default",
            "zip_path": str(zip_path).replace("\\", "/"),
        }
    represented = sum(1 for mod_id in subscriptions if mod_id in entries)
    try:
        with open(profile_path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, indent=2)
            f.write("\n")
    except OSError:
        return 0
    return represented


def load_playtest_recipe(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as exc:
        return None, "cannot read %s: %s" % (path, exc)
    if not isinstance(data, dict):
        return None, "%s must contain a JSON object" % path
    character = data.get("character")
    if not isinstance(character, str) or not character.strip():
        return None, "%s needs a non-empty string \"character\"" % path
    items = data.get("items", [])
    weapons = data.get("weapons", [])
    if not isinstance(items, list) or not all(isinstance(item, str) for item in items):
        return None, "%s \"items\" must be an array of strings" % path
    if not isinstance(weapons, list) or not all(isinstance(item, str) for item in weapons):
        return None, "%s \"weapons\" must be an array of strings" % path
    challenges = data.get("challenges", [])
    if not isinstance(challenges, list) or not all(isinstance(item, str) for item in challenges):
        return None, "%s \"challenges\" must be an array of strings" % path

    def optional_string_array(field):
        if field not in data:
            return None, None
        value = data.get(field)
        if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
            return None, "%s \"%s\" must be an array of strings" % (path, field)
        return [item.strip() for item in value if item.strip()], None

    expected_items, error = optional_string_array("expected_starting_items")
    if error:
        return None, error
    expected_weapons, error = optional_string_array("expected_starting_weapons")
    if error:
        return None, error

    seconds = data.get("seconds", PLAYTEST_DEFAULT_SECONDS)
    if isinstance(seconds, bool) or not isinstance(seconds, int) or seconds < 1:
        return None, "%s \"seconds\" must be an integer >= 1" % path
    return {
        "character": character.strip(),
        "items": [item.strip() for item in items if item.strip()],
        "weapons": [item.strip() for item in weapons if item.strip()],
        "challenges": [item.strip() for item in challenges if item.strip()],
        "expected_starting_items": expected_items,
        "expected_starting_weapons": expected_weapons,
        "seconds": seconds,
    }, None


def resolve_workspace_path(workspace, value, default_rel):
    path = Path(value).expanduser() if value else workspace / default_rel
    if not path.is_absolute():
        path = workspace / path
    return path.resolve()


def newest_log(test_user, name):
    candidates = []
    try:
        candidates = [path for path in test_user.rglob(name) if path.is_file()]
    except OSError:
        pass
    if not candidates:
        return None
    return max(candidates, key=lambda path: path.stat().st_mtime)


def scan_playtest_logs(test_user):
    logs = []
    errors = []
    for name in ("godot.log", "modloader.log"):
        path = newest_log(test_user, name)
        if path is None:
            continue
        logs.append(path)
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError as exc:
            errors.append("%s: cannot read: %s" % (name, exc))
            continue
        for line in lines:
            if name == "modloader.log":
                is_error = re.search(r"(^|\s)(ERROR|FATAL)\b", line) is not None
            else:
                is_error = line.startswith(("SCRIPT ERROR:", "Parse Error:", "ERROR:", "FATAL"))
            if not is_error:
                continue
            if any(fragment in line for fragment in IGNORED_LOG_FRAGMENTS):
                continue
            errors.append("%s: %s" % (name, line))
    return logs, errors


def main(argv=None):
    parser = argparse.ArgumentParser(description="Launch the recovered Brotato project in an isolated test profile.")
    parser.add_argument("workspace", nargs="?", default=".", help="workspace root (default: .)")
    parser.add_argument("--project", default="", help="recovered project folder (default: <workspace>/.game)")
    parser.add_argument("--godot", default="", help="GodotSteam editor executable")
    parser.add_argument("--no-window", action="store_true", help="pass --no-window (headless-style run)")
    parser.add_argument("--mod", default="", help="target mod id; isolate it plus required dependencies and use its playtest recipe")
    parser.add_argument("--all-mods", action="store_true", help="with --mod, enable every mod instead of only the target and its required dependencies")
    parser.add_argument("--all-subscriptions", action="store_true", help="load the user's subscribed Workshop zips; implies all local mods")
    parser.add_argument("--local-zip", action="append", default=[], help="with --all-subscriptions, substitute this local mod zip for its subscribed version (repeatable)")
    parser.add_argument("--exclude-subscription", action="append", default=[], help="with --all-subscriptions, omit the subscribed zip containing this mod id (repeatable)")
    mode_group = parser.add_mutually_exclusive_group()
    mode_group.add_argument("--smoke", action="store_true", help="enable BROTATO_SMOKE_TEST and expect a content result file")
    mode_group.add_argument("--playtest", action="store_true", help="enable BROTATO_PLAYTEST and expect a gameplay result plus clean logs")
    mode_group.add_argument("--progress", action="store_true", help="enable BROTATO_PROGRESS_TEST and verify challenge rewards plus starting inventory")
    parser.add_argument("--smoke-out", default="", help="smoke result JSON path (default: <workspace>/.tools/test-results/smoke_test.json)")
    parser.add_argument("--playtest-seconds", type=int, default=None, help="gameplay run duration in seconds (default: recipe seconds, else 12)")
    parser.add_argument("--playtest-out", default="", help="playtest result JSON path (default: <workspace>/.tools/test-results/playtest.json)")
    parser.add_argument("--progress-out", default="", help="progress result JSON path (default: <workspace>/.tools/test-results/progress.json)")
    parser.add_argument("--fresh-profile", action="store_true", help="delete the isolated test profile's game data before launching (never the real profile)")
    parser.add_argument("--timeout", type=int, default=0, help="kill after N seconds (smoke defaults to 60; progress to 60; playtest to seconds + 30)")
    args = parser.parse_args(argv)

    if args.playtest_seconds is not None and args.playtest_seconds < 1:
        print("ERROR: --playtest-seconds must be at least 1")
        return 2

    platform_name = detect_platform()
    if platform_name is None:
        print("ERROR: unsupported platform: %s" % sys.platform)
        return 2

    workspace = Path(args.workspace).expanduser().resolve()
    if not workspace.is_dir():
        print("ERROR: workspace root does not exist: %s" % workspace)
        return 2
    project = Path(args.project).expanduser() if args.project else workspace / ".game"
    if not project.is_dir() or not (project / "project.godot").is_file():
        print("ERROR: recovered project not found (need project.godot): %s" % project)
        return 2
    project = project.resolve()
    appid_file = project / "steam_appid.txt"
    try:
        appid_ok = appid_file.read_text(encoding="utf-8").strip() == "1942280"
    except OSError:
        appid_ok = False
    if not appid_ok:
        appid_file.write_text("1942280\n", encoding="utf-8")
        print("created: %s" % appid_file)

    godot = find_godot(workspace, args.godot)
    if godot is None or not godot.is_file():
        print("ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot")
        return 2
    godot = godot.resolve()

    test_user = workspace / ".tools" / "test-user"
    test_user.mkdir(parents=True, exist_ok=True)
    if args.fresh_profile:
        reset_error = reset_test_profile(test_user, platform_name)
        if reset_error:
            print("ERROR: %s" % reset_error)
            return 2
        print("fresh profile: cleared %s" % game_user_dir(test_user, platform_name))
    profiles = write_test_profiles(test_user, platform_name)

    env = dict(os.environ)
    if platform_name == "windows":
        env["APPDATA"] = str(test_user)
    elif platform_name == "linux":
        env["XDG_DATA_HOME"] = str(test_user)
    else:
        env["HOME"] = str(test_user)

    mods_dir = find_mods_dir(workspace, project)
    mod_index = read_mod_index(mods_dir)
    target = args.mod.strip()
    active_mods = set(mod_index)
    if target:
        closure, missing = dependency_closure(mod_index, target)
        if target not in mod_index:
            print("ERROR: unknown mod for --mod: %s" % target)
            return 2
        if missing:
            print("ERROR: --mod %s has missing required dependencies: %s" % (target, ", ".join(missing)))
            return 1
        active_mods = set(mod_index) if args.all_mods else closure
        env[SMOKE_MOD_ENV] = target
        env[PLAYTEST_MOD_ENV] = target
        env[PROGRESS_MOD_ENV] = target
    if args.all_subscriptions:
        active_mods = set(mod_index)

    profile_path = None
    staging_dir = None
    if mod_index:
        profile_path = write_mod_profile(test_user, platform_name, mod_index, active_mods)
        if profile_path is None:
            print("ERROR: could not write the isolated ModLoader user profile under %s" % test_user)
            return 2

    if args.all_subscriptions:
        if profile_path is None:
            print("ERROR: --all-subscriptions needs a mods-unpacked profile")
            return 2
        workshop_dir = workshop_content_dir(platform_name)
        if workshop_dir is None:
            print("ERROR: could not find a subscribed Workshop content directory")
            return 2
        local_zip_paths = []
        for value in args.local_zip:
            local_zip = Path(value).expanduser()
            if not local_zip.is_absolute():
                local_zip = workspace / local_zip
            local_zip = local_zip.resolve()
            if not local_zip.is_file():
                print("ERROR: local zip not found: %s" % local_zip)
                return 2
            local_zip_paths.append(local_zip)
        local_zip_mod_ids = set()
        for local_zip in local_zip_paths:
            local_zip_mod_ids.update(zip_mod_ids(local_zip))
        excluded_mod_ids = set(args.exclude_subscription)
        if target and target not in local_zip_mod_ids:
            print("ERROR: --all-subscriptions with --mod requires --local-zip for the target")
            return 2
        subscriptions = read_subscription_mods(workshop_dir, local_zip_mod_ids | excluded_mod_ids)
        represented = add_subscription_profile_entries(profile_path, subscriptions)
        if not subscriptions or represented != len(subscriptions):
            print("ERROR: could not add all subscribed Workshop mods to the test profile")
            return 2
        staging_dir = stage_subscription_mods(workspace, subscriptions, local_zip_paths)
        print("workshop subscriptions: %d from %s" % (len(subscriptions), workshop_dir))
        print("local packages: %d" % len(local_zip_paths))
        print("staged subscription zips: %s" % staging_dir)

    playtest_seconds = PLAYTEST_DEFAULT_SECONDS
    recipe = None
    recipe_path = None
    if args.playtest or args.progress:
        if target:
            recipe_path = mod_index[target]["dir"] / PLAYTEST_RECIPE_NAME
            if recipe_path.is_file():
                recipe, error = load_playtest_recipe(recipe_path)
                if error:
                    print("ERROR: invalid playtest recipe: %s" % error)
                    return 1
            else:
                print("warn: no playtest recipe at %s; using helper defaults/env" % recipe_path)
        if args.playtest:
            if args.playtest_seconds is not None:
                playtest_seconds = args.playtest_seconds
            else:
                env_seconds = env.get(PLAYTEST_SECONDS_ENV, "")
                if env_seconds:
                    try:
                        playtest_seconds = int(env_seconds)
                    except ValueError:
                        print("ERROR: BROTATO_PLAYTEST_SECONDS must be an integer")
                        return 2
                    if playtest_seconds < 1:
                        print("ERROR: BROTATO_PLAYTEST_SECONDS must be at least 1")
                        return 2
                elif recipe is not None:
                    playtest_seconds = recipe["seconds"]
            if recipe is not None:
                if PLAYTEST_CHARACTER_ENV not in env:
                    env[PLAYTEST_CHARACTER_ENV] = recipe["character"]
                if PLAYTEST_ITEMS_ENV not in env:
                    env[PLAYTEST_ITEMS_ENV] = ",".join(recipe["items"])
                if PLAYTEST_WEAPONS_ENV not in env:
                    env[PLAYTEST_WEAPONS_ENV] = ",".join(recipe["weapons"])
        if args.progress:
            env[PROGRESS_ENV] = "1"
            if recipe is not None:
                if PROGRESS_CHARACTER_ENV not in env:
                    env[PROGRESS_CHARACTER_ENV] = recipe["character"]
                if PROGRESS_CHALLENGES_ENV not in env and recipe["challenges"]:
                    env[PROGRESS_CHALLENGES_ENV] = ",".join(recipe["challenges"])
                if PROGRESS_EXPECTED_ITEMS_ENV not in env and recipe["expected_starting_items"] is not None:
                    expected_value = ",".join(recipe["expected_starting_items"]) or "__BROTATO_EMPTY__"
                    env[PROGRESS_EXPECTED_ITEMS_ENV] = expected_value
                if PROGRESS_EXPECTED_WEAPONS_ENV not in env and recipe["expected_starting_weapons"] is not None:
                    expected_value = ",".join(recipe["expected_starting_weapons"]) or "__BROTATO_EMPTY__"
                    env[PROGRESS_EXPECTED_WEAPONS_ENV] = expected_value

    result_path = None
    if args.smoke:
        result_path = resolve_workspace_path(workspace, args.smoke_out, Path(".tools") / "test-results" / "smoke_test.json")
        result_path.parent.mkdir(parents=True, exist_ok=True)
        if result_path.exists():
            try:
                result_path.unlink()
            except OSError as exc:
                print("ERROR: cannot remove old smoke result: %s" % exc)
                return 2
        env[SMOKE_ENV] = "1"
        env[SMOKE_OUT_ENV] = str(result_path)
        if args.timeout == 0:
            args.timeout = 60
    elif args.playtest:
        result_path = resolve_workspace_path(workspace, args.playtest_out, Path(".tools") / "test-results" / "playtest.json")
        result_path.parent.mkdir(parents=True, exist_ok=True)
        if result_path.exists():
            try:
                result_path.unlink()
            except OSError as exc:
                print("ERROR: cannot remove old playtest result: %s" % exc)
                return 2
        env[PLAYTEST_ENV] = "1"
        env[PLAYTEST_OUT_ENV] = str(result_path)
        env[PLAYTEST_SECONDS_ENV] = str(playtest_seconds)
        if args.timeout == 0:
            args.timeout = playtest_seconds + 30
    elif args.progress:
        result_path = resolve_workspace_path(workspace, args.progress_out, Path(".tools") / "test-results" / "progress.json")
        result_path.parent.mkdir(parents=True, exist_ok=True)
        if result_path.exists():
            try:
                result_path.unlink()
            except OSError as exc:
                print("ERROR: cannot remove old progress result: %s" % exc)
                return 2
        env[PROGRESS_OUT_ENV] = str(result_path)
        if args.timeout == 0:
            args.timeout = 60

    command = [str(godot), "--path", str(project)]
    if args.no_window:
        command.append("--no-window")
    if staging_dir is not None:
        command.append("--mods-path=%s" % staging_dir)

    print("project: %s" % project)
    print("godot: %s" % godot)
    print("isolated user dir: %s" % test_user)
    print("profiles: %s" % ", ".join(profiles))
    if mod_index:
        if target:
            mode = "all" if args.all_mods else "isolated"
            print("mods: %s target=%s active=%d" % (mode, target, len(active_mods)))
        else:
            print("mods: all active=%d" % len(active_mods))
        print("active mods: %s" % ", ".join(sorted(active_mods)))
        print("mod profile: %s" % profile_path)
    else:
        print("mods: none (no mods-unpacked/ manifest found)")
    if recipe is not None:
        print("test recipe: %s" % recipe_path)
        if args.playtest:
            print("playtest seconds: %d" % playtest_seconds)
    if args.smoke:
        print("smoke result: %s" % result_path)
    elif args.playtest:
        print("playtest result: %s" % result_path)
    elif args.progress:
        print("progress result: %s" % result_path)
    if platform_name == "macos":
        print("logs: %s/Library/Application Support/Brotato/logs/" % test_user)
    else:
        print("logs: %s/Brotato/logs/" % test_user)

    disabled_mods = sorted(set(mod_index) - active_mods) if target and not args.all_mods else []
    if disabled_mods:
        print("modloader scan isolation: disabled %d unrelated mod(s) via editor options" % len(disabled_mods))

    with temporary_disabled_mods(project, disabled_mods):
        try:
            process = subprocess.Popen(command, cwd=str(project), env=env)
        except OSError as exc:
            print("ERROR: cannot start Godot: %s" % exc)
            return 2

        timed_out = False
        try:
            if args.timeout > 0:
                try:
                    process.wait(timeout=args.timeout)
                except subprocess.TimeoutExpired:
                    timed_out = True
                    process.terminate()
                    try:
                        process.wait(timeout=10)
                    except subprocess.TimeoutExpired:
                        process.kill()
                    print("timeout: terminated the game after %s seconds" % args.timeout)
            else:
                process.wait()
        except KeyboardInterrupt:
            process.terminate()
            print("interrupted")
            return 130

    if args.smoke:
        if not result_path.is_file():
            print("SMOKE FAIL: no result file written (timed_out=%s, exit=%s)" % (timed_out, process.returncode))
            return 1
        try:
            result = json.loads(result_path.read_text(encoding="utf-8-sig"))
        except (OSError, ValueError) as exc:
            print("SMOKE FAIL: cannot read result: %s" % exc)
            return 1
        print("SMOKE: %s" % json.dumps(result, indent=2))
        if result.get("ok") is True:
            return 0
        return 1

    if args.playtest:
        result_ok = False
        if not result_path.is_file():
            print("PLAYTEST FAIL: no result file written (timed_out=%s, exit=%s)" % (timed_out, process.returncode))
        else:
            try:
                result = json.loads(result_path.read_text(encoding="utf-8-sig"))
            except (OSError, ValueError) as exc:
                print("PLAYTEST FAIL: cannot read result: %s" % exc)
            else:
                print("PLAYTEST: %s" % json.dumps(result, indent=2))
                result_ok = result.get("ok") is True
                if not result_ok:
                    print("PLAYTEST FAIL: result ok is not true")

        logs, errors = scan_playtest_logs(test_user)
        if logs:
            print("PLAYTEST logs: %s" % ", ".join(str(path) for path in logs))
        else:
            print("PLAYTEST FAIL: no godot.log or modloader.log under %s" % test_user)
        if errors:
            print("PLAYTEST LOG ERRORS (%d):" % len(errors))
            for line in errors:
                print("  " + line)
        elif logs:
            print("PLAYTEST logs clean")

        if timed_out:
            print("PLAYTEST FAIL: timed out")
        if result_ok and not timed_out and logs and not errors:
            print("PLAYTEST OK")
            return 0
        return 1

    if args.progress:
        result_ok = False
        if not result_path.is_file():
            print("PROGRESS FAIL: no result file written (timed_out=%s, exit=%s)" % (timed_out, process.returncode))
        else:
            try:
                result = json.loads(result_path.read_text(encoding="utf-8-sig"))
            except (OSError, ValueError) as exc:
                print("PROGRESS FAIL: cannot read result: %s" % exc)
            else:
                print("PROGRESS: %s" % json.dumps(result, indent=2))
                result_ok = result.get("ok") is True
                if not result_ok:
                    print("PROGRESS FAIL: result ok is not true")

        logs, errors = scan_playtest_logs(test_user)
        if logs:
            print("PROGRESS logs: %s" % ", ".join(str(path) for path in logs))
        else:
            print("PROGRESS FAIL: no godot.log or modloader.log under %s" % test_user)
        if errors:
            print("PROGRESS LOG ERRORS (%d):" % len(errors))
            for line in errors:
                print("  " + line)
        elif logs:
            print("PROGRESS logs clean")

        if timed_out:
            print("PROGRESS FAIL: timed out")
        if result_ok and not timed_out and logs and not errors:
            print("PROGRESS OK")
            return 0
        return 1

    if timed_out:
        return 0
    return process.returncode if process.returncode is not None else 2


if __name__ == "__main__":
    sys.exit(main())
