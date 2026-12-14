#!/usr/bin/env python3
"""Find the Brotato install, fetch pinned modding tools, and copy steam_data.json.

Usage:
    bootstrap_tools.py [workspace] [--game-dir <Brotato folder>]

Outputs:
    <workspace>/.tools/gdre/          GDRE Tools v2.7.4 (pinned)
    <workspace>/.tools/godotsteam/    GodotSteam v3.28 (pinned)
    <workspace>/.game/steam_data.json copied from the Brotato install

Exit codes: 0 success, 1 validation failure, 2 usage/IO error.
"""
import argparse
import hashlib
import os
import platform
import re
import shutil
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

APP_ID = "1942280"

GDRE_VERSION = "v2.7.4"
GODOTSTEAM_VERSION = "v3.28"

GDRE_ASSETS = {
    "windows": (
        "GDRE_tools-v2.7.4-windows.zip",
        "https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-windows.zip",
        "af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad",
    ),
    "linux": (
        "GDRE_tools-v2.7.4-linux.zip",
        "https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-linux.zip",
        "3dc4f1244dda62e41e0c952ac00a69e60e07f3b0d5a211164806bf9d41a54758",
    ),
    "macos": (
        "GDRE_tools-v2.7.4-macos.zip",
        "https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-macos.zip",
        "a148b9509c2826fcc238e81c21005bf3128bdcee1a87c3f79ad943a205aa2170",
    ),
}

GODOTSTEAM_ASSETS = {
    "windows": (
        "win64-g36-s161-gs328.zip",
        "https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/win64-g36-s161-gs328.zip",
        "48a793803ccafc5c310c129543420c195ef1c2648f46285584a258490309ffde",
    ),
    "linux": (
        "linux64-g36-s161-gs328.zip",
        "https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/linux64-g36-s161-gs328.zip",
        "3eb264ecbc15126ac0754efdb9e2fa7bf99dcea5ad97b2d7a26552686113dfb5",
    ),
    "macos": (
        "macos-g36-s161-gs328.zip",
        "https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/macos-g36-s161-gs328.zip",
        "5d8b355aeae7156a8bb8ef15292e420df12a2f6974efebec1b09973fd20e72c7",
    ),
}


def detect_platform():
    if sys.platform.startswith("win"):
        return "windows"
    if sys.platform == "darwin":
        return "macos"
    if sys.platform.startswith("linux"):
        return "linux"
    return None


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def steam_root_candidates(platform_name):
    roots = []
    if platform_name == "windows":
        try:
            import winreg
            keys = [
                (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"),
                (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam"),
                (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Valve\Steam"),
            ]
            for hive, subkey in keys:
                try:
                    with winreg.OpenKey(hive, subkey) as key:
                        for value_name in ("SteamPath", "InstallPath"):
                            try:
                                value, _ = winreg.QueryValueEx(key, value_name)
                                roots.append(Path(value))
                            except OSError:
                                pass
                except OSError:
                    pass
        except ImportError:
            pass
        roots.extend([
            Path(r"C:\Program Files (x86)\Steam"),
            Path(r"C:\Program Files\Steam"),
        ])
    elif platform_name == "macos":
        roots.append(Path.home() / "Library" / "Application Support" / "Steam")
    else:
        roots.extend([
            Path.home() / ".steam" / "steam",
            Path.home() / ".local" / "share" / "Steam",
            Path.home() / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam",
        ])
    return roots


def steam_library_paths(steam_root):
    """Return steam_root plus the library folders listed in libraryfolders.vdf."""
    libraries = [steam_root]
    vdf = steam_root / "steamapps" / "libraryfolders.vdf"
    if vdf.is_file():
        try:
            text = vdf.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            text = ""
        # Current format: "path" "D:\\SteamLibrary"
        for match in re.finditer(r'"path"\s+"([^"]+)"', text):
            libraries.append(Path(match.group(1).replace("\\\\", "\\")))
        # Older format: "1" "D:\\SteamLibrary"
        for match in re.finditer(r'^\s*"\d+"\s+"([^"]+)"\s*$', text, re.MULTILINE):
            libraries.append(Path(match.group(1).replace("\\\\", "\\")))
    unique = []
    seen = set()
    for library in libraries:
        try:
            key = str(library.resolve()).lower()
        except OSError:
            key = str(library).lower()
        if key not in seen:
            seen.add(key)
            unique.append(library)
    return unique


def find_game_dir(platform_name, override):
    if override:
        game = Path(override).expanduser()
        if (game / "Brotato.pck").is_file():
            return game
        return None

    for root in steam_root_candidates(platform_name):
        if not root.is_dir():
            continue
        for library in steam_library_paths(root):
            game = library / "steamapps" / "common" / "Brotato"
            if (game / "Brotato.pck").is_file():
                return game
    return None


def is_inside(path, directory):
    try:
        path.resolve().relative_to(directory.resolve())
        return True
    except ValueError:
        return False


def download(url, destination, expected_hash):
    expected_hash = expected_hash.lower()
    if destination.is_file() and sha256(destination) == expected_hash:
        print("cached: %s" % destination)
        return
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".part")
    print("downloading: %s" % url)
    request = urllib.request.Request(
        url, headers={"User-Agent": "brotato-modding-skills/bootstrap_tools"}
    )
    with urllib.request.urlopen(request, timeout=120) as response, open(partial, "wb") as handle:
        shutil.copyfileobj(response, handle, length=1024 * 1024)
    actual = sha256(partial)
    if actual != expected_hash:
        partial.unlink()
        raise ValueError(
            "SHA-256 mismatch for %s: got %s, expected %s"
            % (destination.name, actual, expected_hash)
        )
    partial.replace(destination)
    print("verified: %s" % destination.name)


def extract(archive, destination, marker_text, platform_name):
    marker = destination / ".bootstrap"
    if marker.is_file() and marker.read_text(encoding="utf-8").strip() == marker_text:
        print("already extracted: %s" % destination)
        return
    destination.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as bundle:
        for member in bundle.namelist():
            if not is_inside(destination / member, destination):
                raise ValueError("unsafe archive member: %s" % member)
        bundle.extractall(destination)
    if platform_name == "macos":
        for nested in ("macos_editor.zip", "macos.zip"):
            nested_path = destination / nested
            if nested_path.is_file():
                with zipfile.ZipFile(nested_path) as bundle:
                    bundle.extractall(destination)
    marker.write_text(marker_text + "\n", encoding="utf-8")
    print("extracted: %s" % destination)


def find_file(root, patterns):
    for pattern in patterns:
        for candidate in root.rglob(pattern):
            if candidate.is_file():
                return candidate
    return None


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Find Brotato, fetch pinned GDRE/GodotSteam into .tools/, copy steam_data.json."
    )
    parser.add_argument("workspace", nargs="?", default=".", help="workspace root (default: .)")
    parser.add_argument("--game-dir", default="", help="Brotato install folder (skips Steam discovery)")
    args = parser.parse_args(argv)

    workspace = Path(args.workspace).expanduser().resolve()
    if not workspace.is_dir():
        print("ERROR: workspace root does not exist: %s" % workspace)
        return 2

    platform_name = detect_platform()
    if platform_name is None:
        print("ERROR: unsupported platform: %s" % sys.platform)
        return 2

    game_dir = find_game_dir(platform_name, args.game_dir)
    if game_dir is None or not game_dir.is_dir():
        print("ERROR: Brotato install not found; pass --game-dir <.../steamapps/common/Brotato>")
        return 2
    game_dir = game_dir.resolve()
    print("Brotato install: %s" % game_dir)

    tools_dir = workspace / ".tools"
    gdre_dest = tools_dir / "gdre"
    godotsteam_dest = tools_dir / "godotsteam"
    downloads = tools_dir / "_downloads"
    downloads.mkdir(parents=True, exist_ok=True)

    try:
        for destination, assets in (
            (gdre_dest, GDRE_ASSETS[platform_name]),
            (godotsteam_dest, GODOTSTEAM_ASSETS[platform_name]),
        ):
            name, url, expected_hash = assets
            archive = downloads / name
            download(url, archive, expected_hash)
            extract(archive, destination, "GDRE %s %s" % (GDRE_VERSION, name) if destination == gdre_dest else "GodotSteam %s %s" % (GODOTSTEAM_VERSION, name), platform_name)
    except ValueError as exc:
        print("ERROR: %s" % exc)
        return 1
    except (OSError, urllib.error.URLError) as exc:
        print("ERROR: %s" % exc)
        return 2

    editor = find_file(godotsteam_dest, ["godotsteam*editor*.exe", "godotsteam*editor*", "*editor*"])
    gdre_exe = find_file(gdre_dest, ["gdre_tools.exe", "gdre_tools.x86_64", "gdre_tools"])
    if editor:
        print("GodotSteam editor: %s" % editor)
    else:
        print("GodotSteam editor: not found under %s" % godotsteam_dest)
    if gdre_exe:
        print("GDRE executable: %s" % gdre_exe)
    else:
        print("GDRE executable: not found under %s" % gdre_dest)

    project_dir = workspace / ".game"
    project_dir.mkdir(parents=True, exist_ok=True)
    source_data = game_dir / "steam_data.json"
    target_data = project_dir / "steam_data.json"
    if not source_data.is_file():
        print("ERROR: steam_data.json not found in %s" % game_dir)
        return 1
    shutil.copy2(source_data, target_data)
    print("copied: %s -> %s" % (source_data, target_data))
    appid_file = project_dir / "steam_appid.txt"
    appid_file.write_text(APP_ID + "\n", encoding="utf-8")
    print("created: %s (keeps editor runs from restarting the Steam game)" % appid_file)

    if gdre_exe:
        print("next recovery command:")
        print('  "%s" --headless --recover="%s" --output="%s"'
              % (gdre_exe, game_dir / "Brotato.pck", project_dir))
    return 0


if __name__ == "__main__":
    sys.exit(main())
