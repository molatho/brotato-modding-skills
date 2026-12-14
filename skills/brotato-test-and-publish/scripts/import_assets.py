#!/usr/bin/env python3
"""Open the recovered project in the editor and wait for CSV translation import.

Godot 3.6 does not finish the first filesystem scan with `--editor --quit`; the CSV
translations are generated only after the scan completes. This helper opens the
editor, polls the .csv.import sidecars for their dest_files until every .translation
exists, then closes the editor (unless --keep-open).

Usage:
    import_assets.py [workspace] [--project DIR] [--godot PATH] [--timeout SECONDS]
                     [--no-window] [--keep-open]

Exit codes: 0 success, 1 import failed/timeout, 2 usage/IO error.
"""
import argparse
import re
import subprocess
import sys
import time
from pathlib import Path


def find_project(workspace, override):
    if override:
        project = Path(override).expanduser().resolve()
        return project if (project / "project.godot").is_file() else None
    candidate = workspace / ".game"
    if (candidate / "project.godot").is_file():
        return candidate
    if (workspace / "project.godot").is_file():
        return workspace
    return None


def find_godot(workspace, override):
    if override:
        return Path(override).expanduser()
    tools = workspace / ".tools" / "godotsteam"
    if tools.is_dir():
        for pattern in ("*editor*.exe", "*editor*"):
            for candidate in sorted(tools.rglob(pattern)):
                if candidate.is_file():
                    return candidate
    return None


def source_csvs(project, workspace):
    candidates = []
    for root in (project, workspace / "mods-unpacked"):
        if root.is_dir():
            candidates.extend(root.rglob("*.csv"))
    unique = {}
    for csv_path in candidates:
        try:
            key = str(csv_path.resolve())
        except OSError:
            key = str(csv_path)
        unique[key] = csv_path
    return sorted(unique.values(), key=lambda p: str(p))


def translation_refs(sidecar):
    try:
        text = sidecar.read_text(encoding="utf-8-sig", errors="replace")
    except OSError:
        return []
    return re.findall(r'"(res://[^"]+\.translation)"', text)


def translation_exists(ref, project, workspace):
    relative = ref[len("res://"):]
    if (project / relative).is_file():
        return True
    if workspace is not None and (workspace / relative).is_file():
        return True
    return False


def main(argv=None):
    parser = argparse.ArgumentParser(description="Wait for Godot's CSV translation import in the opened editor.")
    parser.add_argument("workspace", nargs="?", default=".", help="workspace root (default: .)")
    parser.add_argument("--project", default="", help="recovered project folder (default: <workspace>/.game)")
    parser.add_argument("--godot", default="", help="GodotSteam editor executable")
    parser.add_argument("--timeout", type=int, default=120, help="seconds to wait (default: 120)")
    parser.add_argument("--no-window", action="store_true", help="pass --no-window to the editor")
    parser.add_argument("--keep-open", action="store_true", help="leave the editor open after import succeeds")
    args = parser.parse_args(argv)

    workspace = Path(args.workspace).expanduser().resolve()
    if not workspace.is_dir():
        print("ERROR: workspace root does not exist: %s" % workspace)
        return 2
    project = find_project(workspace, args.project)
    if project is None:
        print("ERROR: recovered project not found (need project.godot)")
        return 2
    godot = find_godot(workspace, args.godot)
    if godot is None or not godot.is_file():
        print("ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot")
        return 2
    godot = godot.resolve()

    appid_file = project / "steam_appid.txt"
    try:
        appid_ok = appid_file.read_text(encoding="utf-8").strip() == "1942280"
    except OSError:
        appid_ok = False
    if not appid_ok:
        appid_file.write_text("1942280\n", encoding="utf-8")

    csv_files = source_csvs(project, workspace)
    if not csv_files:
        print("No CSV files found under the project or mods-unpacked; nothing to import.")
        return 0

    print("project: %s" % project)
    print("godot: %s" % godot)
    print("CSV files: %d" % len(csv_files))

    command = [str(godot), "--path", str(project), "--editor"]
    if args.no_window:
        command.append("--no-window")
    try:
        process = subprocess.Popen(command, cwd=str(project))
    except OSError as exc:
        print("ERROR: cannot start Godot editor: %s" % exc)
        return 2

    deadline = time.monotonic() + args.timeout
    missing = []
    while True:
        missing = []
        for csv_path in csv_files:
            sidecar = csv_path.with_name(csv_path.name + ".import")
            if not sidecar.is_file():
                missing.append("%s (.import sidecar not generated yet)" % csv_path)
                continue
            refs = translation_refs(sidecar)
            if not refs:
                continue
            for ref in refs:
                if not translation_exists(ref, project, workspace):
                    missing.append("%s (%s not generated)" % (csv_path, ref))
        if not missing:
            break
        if process.poll() is not None:
            print("ERROR: editor exited before translations finished (exit %s)" % process.returncode)
            for item in missing:
                print("  missing: %s" % item)
            return 1
        if time.monotonic() >= deadline:
            print("ERROR: timed out after %s seconds waiting for translation import" % args.timeout)
            for item in missing:
                print("  missing: %s" % item)
            if not args.keep_open:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
            return 1
        time.sleep(0.5)

    time.sleep(1.0)
    print("Translations generated for %d CSV file(s)." % len(csv_files))
    if args.keep_open:
        print("Editor left open.")
        return 0
    process.terminate()
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        process.kill()
    return 0


if __name__ == "__main__":
    sys.exit(main())
