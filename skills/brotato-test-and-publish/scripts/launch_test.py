#!/usr/bin/env python3
"""Launch the recovered Brotato project in an isolated test profile.

Usage:
    launch_test.py [workspace] [--project DIR] [--godot PATH] [--no-window]
                   [--smoke] [--smoke-out FILE]
                   [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
                   [--timeout SECONDS]

Isolation:
    The child process gets APPDATA (Windows) / XDG_DATA_HOME (Linux) / HOME
    (macOS) pointed at <workspace>/.tools/test-user, so the game's user://
    (saves, settings, logs, mod configs) is not the real profile. Settings for
    every known Steam user id are pre-created with fullscreen=false and volume
    0.1 on all channels.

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
    ignored). Without the helper or its hook this waits until the timeout and
    fails.

Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

SETTINGS_JSON = (
    '{"current_profile_id":0,"settings":{"fullscreen":false,'
    '"volume":{"ambient":0.1,"master":0.1,"music":0.1,"sound":0.1}}}\n'
)
SMOKE_ENV = "BROTATO_SMOKE_TEST"
SMOKE_OUT_ENV = "BROTATO_SMOKE_TEST_OUT"
PLAYTEST_ENV = "BROTATO_PLAYTEST"
PLAYTEST_OUT_ENV = "BROTATO_PLAYTEST_OUT"
PLAYTEST_SECONDS_ENV = "BROTATO_PLAYTEST_SECONDS"
PLAYTEST_DEFAULT_SECONDS = 12
IGNORED_LOG_FRAGMENTS = (
    'Condition "_first != nullptr" is true.',
    "ObjectDB instances leaked at exit",
    "Resources still in use at exit",
    "There are still MemoryPool allocs in use at exit",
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


def write_test_profiles(test_user, platform_name):
    if platform_name == "macos":
        base = test_user / "Library" / "Application Support" / "Brotato"
    else:
        base = test_user / "Brotato"
    created = []
    for profile_id in profile_ids(platform_name):
        directory = base / profile_id
        directory.mkdir(parents=True, exist_ok=True)
        settings = directory / "settings.json"
        settings.write_text(SETTINGS_JSON, encoding="utf-8")
        created.append(profile_id)
    return created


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
    mode_group = parser.add_mutually_exclusive_group()
    mode_group.add_argument("--smoke", action="store_true", help="enable BROTATO_SMOKE_TEST and expect a content result file")
    mode_group.add_argument("--playtest", action="store_true", help="enable BROTATO_PLAYTEST and expect a gameplay result plus clean logs")
    parser.add_argument("--smoke-out", default="", help="smoke result JSON path (default: <workspace>/.tools/test-results/smoke_test.json)")
    parser.add_argument("--playtest-seconds", type=int, default=PLAYTEST_DEFAULT_SECONDS, help="gameplay run duration in seconds (default: 12)")
    parser.add_argument("--playtest-out", default="", help="playtest result JSON path (default: <workspace>/.tools/test-results/playtest.json)")
    parser.add_argument("--timeout", type=int, default=0, help="kill after N seconds (smoke mode defaults to 60; playtest mode to seconds + 30)")
    args = parser.parse_args(argv)

    if args.playtest and args.playtest_seconds < 1:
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
    profiles = write_test_profiles(test_user, platform_name)

    env = dict(os.environ)
    if platform_name == "windows":
        env["APPDATA"] = str(test_user)
    elif platform_name == "linux":
        env["XDG_DATA_HOME"] = str(test_user)
    else:
        env["HOME"] = str(test_user)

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
        env[PLAYTEST_SECONDS_ENV] = str(args.playtest_seconds)
        if args.timeout == 0:
            args.timeout = args.playtest_seconds + 30

    command = [str(godot), "--path", str(project)]
    if args.no_window:
        command.append("--no-window")

    print("project: %s" % project)
    print("godot: %s" % godot)
    print("isolated user dir: %s" % test_user)
    print("profiles: %s" % ", ".join(profiles))
    if args.smoke:
        print("smoke result: %s" % result_path)
    elif args.playtest:
        print("playtest result: %s" % result_path)
    if platform_name == "macos":
        print("logs: %s/Library/Application Support/Brotato/logs/" % test_user)
    else:
        print("logs: %s/Brotato/logs/" % test_user)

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

    if timed_out:
        return 0
    return process.returncode if process.returncode is not None else 2


if __name__ == "__main__":
    sys.exit(main())
