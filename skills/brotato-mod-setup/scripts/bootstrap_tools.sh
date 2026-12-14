#!/usr/bin/env bash
# Find the Brotato install, fetch pinned modding tools, and copy steam_data.json.
#
# Usage:
#   bash bootstrap_tools.sh [workspace] [--game-dir <Brotato folder>]
#
# Outputs:
#   <workspace>/.tools/gdre/          GDRE Tools v2.7.4 (pinned)
#   <workspace>/.tools/godotsteam/    GodotSteam v3.28 (pinned)
#   <workspace>/.game/steam_data.json copied from the Brotato install
#
# Exit codes: 0 success, 1 validation failure, 2 usage/IO error.
# Targets Linux and macOS (including WSL when --game-dir or WSL Steam discovery finds the game).

set -u

GDRE_VERSION="v2.7.4"
GODOTSTEAM_VERSION="v3.28"
GDRE_NAME=""
GDRE_URL=""
GDRE_HASH=""
GODOTSTEAM_NAME=""
GODOTSTEAM_URL=""
GODOTSTEAM_HASH=""

usage() {
    cat <<'EOF'
Usage: bootstrap_tools.sh [workspace] [--game-dir <Brotato folder>]

Finds the Brotato install, downloads pinned GDRE and GodotSteam releases into
<workspace>/.tools/, verifies their SHA-256 hashes, extracts them, and copies
steam_data.json into <workspace>/.game/.

Exit codes: 0 success, 1 validation failure, 2 usage/IO error.
EOF
}

workspace="."
game_dir=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --game-dir)
            if [ "$#" -lt 2 ]; then
                echo "ERROR: --game-dir needs a folder"
                exit 2
            fi
            game_dir="$2"
            shift 2
            ;;
        --game-dir=*)
            game_dir="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "ERROR: unknown option: $1"
            exit 2
            ;;
        *)
            if [ "$workspace" != "." ]; then
                echo "ERROR: unexpected argument: $1"
                exit 2
            fi
            workspace="$1"
            shift
            ;;
    esac
done

if [ ! -d "$workspace" ]; then
    echo "ERROR: workspace root does not exist: $workspace"
    exit 2
fi
workspace=$(cd "$workspace" && pwd) || exit 2

case "$(uname -s)" in
    Linux*) platform="linux" ;;
    Darwin*) platform="macos" ;;
    *)
        echo "ERROR: bootstrap_tools.sh targets Linux/macOS; use bootstrap_tools.ps1 or .py on this host"
        exit 2
        ;;
esac

if [ "$platform" = "linux" ]; then
    GDRE_NAME="GDRE_tools-v2.7.4-linux.zip"
    GDRE_URL="https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-linux.zip"
    GDRE_HASH="3dc4f1244dda62e41e0c952ac00a69e60e07f3b0d5a211164806bf9d41a54758"
    GODOTSTEAM_NAME="linux64-g36-s161-gs328.zip"
    GODOTSTEAM_URL="https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/linux64-g36-s161-gs328.zip"
    GODOTSTEAM_HASH="3eb264ecbc15126ac0754efdb9e2fa7bf99dcea5ad97b2d7a26552686113dfb5"
else
    GDRE_NAME="GDRE_tools-v2.7.4-macos.zip"
    GDRE_URL="https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-macos.zip"
    GDRE_HASH="a148b9509c2826fcc238e81c21005bf3128bdcee1a87c3f79ad943a205aa2170"
    GODOTSTEAM_NAME="macos-g36-s161-gs328.zip"
    GODOTSTEAM_URL="https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/macos-g36-s161-gs328.zip"
    GODOTSTEAM_HASH="5d8b355aeae7156a8bb8ef15292e420df12a2f6974efebec1b09973fd20e72c7"
fi

sha256_of() {
    local file="$1" out=""
    if command -v sha256sum >/dev/null 2>&1; then
        out=$(sha256sum "$file" | awk '{print $1}')
    elif command -v shasum >/dev/null 2>&1; then
        out=$(shasum -a 256 "$file" | awk '{print $1}')
    elif command -v python3 >/dev/null 2>&1; then
        out=$(python3 - "$file" <<'PY'
import hashlib, sys
h = hashlib.sha256()
with open(sys.argv[1], "rb") as f:
    for chunk in iter(lambda: f.read(1024 * 1024), b""):
        h.update(chunk)
print(h.hexdigest())
PY
)
    else
        return 1
    fi
    printf '%s' "$out" | tr 'A-Z' 'a-z'
}

download_file() {
    local url="$1" dest="$2" expected="$3"
    expected=$(printf '%s' "$3" | tr 'A-Z' 'a-z')
    local partial="$dest.part"
    if [ -f "$dest" ]; then
        local existing
        existing=$(sha256_of "$dest") || { echo "ERROR: cannot hash $dest"; return 2; }
        if [ "$existing" = "$expected" ]; then
            echo "cached: $dest"
            return 0
        fi
    fi
    mkdir -p "$(dirname "$dest")" || return 2
    echo "downloading: $url"
    if command -v curl >/dev/null 2>&1; then
        if ! curl -fL --retry 3 --silent --show-error -o "$partial" "$url"; then
            rm -f "$partial"
            return 2
        fi
    elif command -v wget >/dev/null 2>&1; then
        if ! wget -q -O "$partial" "$url"; then
            rm -f "$partial"
            return 2
        fi
    else
        echo "ERROR: curl or wget is required to download tools"
        return 2
    fi
    local actual
    actual=$(sha256_of "$partial") || { rm -f "$partial"; echo "ERROR: cannot hash download"; return 2; }
    if [ "$actual" != "$expected" ]; then
        rm -f "$partial"
        echo "SHA-256 mismatch for $(basename "$dest"): got $actual, expected $expected"
        return 1
    fi
    mv -f "$partial" "$dest" || return 2
    echo "verified: $(basename "$dest")"
    return 0
}

extract_archive() {
    local archive="$1" dest="$2" marker_text="$3"
    local marker="$dest/.bootstrap"
    if [ -f "$marker" ] && [ "$(cat "$marker" 2>/dev/null)" = "$marker_text" ]; then
        echo "already extracted: $dest"
        return 0
    fi
    mkdir -p "$dest" || return 2
    if command -v unzip >/dev/null 2>&1; then
        unzip -oq "$archive" -d "$dest" || return 2
    elif command -v python3 >/dev/null 2>&1; then
        if ! python3 - "$archive" "$dest" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as bundle:
    bundle.extractall(sys.argv[2])
PY
        then
            return 2
        fi
    else
        echo "ERROR: unzip or python3 is required to extract tools"
        return 2
    fi
    if [ "$platform" = "macos" ]; then
        local nested
        for nested in "$dest/macos_editor.zip" "$dest/macos.zip"; do
            if [ -f "$nested" ]; then
                if command -v unzip >/dev/null 2>&1; then
                    unzip -oq "$nested" -d "$dest" || return 2
                elif command -v python3 >/dev/null 2>&1; then
                    python3 - "$nested" "$dest" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as bundle:
    bundle.extractall(sys.argv[2])
PY
                fi
            fi
        done
    fi
    find "$dest" -type f \( -name 'godotsteam*' -o -name 'gdre_tools*' \) -exec chmod +x {} + 2>/dev/null || true
    printf '%s\n' "$marker_text" > "$marker" || return 2
    echo "extracted: $dest"
    return 0
}

windows_to_posix_path() {
    local p="$1"
    case "$p" in
        [A-Za-z]:\\*|[A-Za-z]:/*)
            local drive="${p:0:1}"
            local rest="${p:2}"
            rest=$(printf '%s' "$rest" | tr '\\' '/')
            drive=$(printf '%s' "$drive" | tr 'A-Z' 'a-z')
            printf '/mnt/%s%s' "$drive" "$rest"
            ;;
        *)
            printf '%s' "$p"
            ;;
    esac
}

library_paths() {
    local root="$1" vdf="$1/steamapps/libraryfolders.vdf" raw
    printf '%s\n' "$root"
    [ -f "$vdf" ] || return 0
    while IFS= read -r raw; do
        [ -n "$raw" ] || continue
        raw=$(printf '%s' "$raw" | sed 's/\\\\/\\/g')
        printf '%s\n' "$(windows_to_posix_path "$raw")"
    done < <(sed -n \
        -e 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' \
        -e 's/^[[:space:]]*"[0-9][0-9]*"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' \
        "$vdf")
}

steam_roots=(
    "$HOME/.steam/steam"
    "$HOME/.local/share/Steam"
    "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    "$HOME/Library/Application Support/Steam"
)
if [ -d "/mnt/c/Program Files (x86)/Steam" ]; then
    steam_roots+=("/mnt/c/Program Files (x86)/Steam")
fi

find_game_dir() {
    if [ -n "$game_dir" ]; then
        if [ -f "$game_dir/Brotato.pck" ]; then
            printf '%s\n' "$game_dir"
            return 0
        fi
        return 1
    fi
    local root lib candidate
    for root in "${steam_roots[@]}"; do
        [ -d "$root" ] || continue
        while IFS= read -r lib; do
            [ -n "$lib" ] || continue
            candidate="$lib/steamapps/common/Brotato"
            if [ -f "$candidate/Brotato.pck" ]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done < <(library_paths "$root")
    done
    return 1
}

game=$(find_game_dir) || {
    echo "ERROR: Brotato install not found; pass --game-dir <.../steamapps/common/Brotato>"
    exit 2
}
game=$(cd "$game" && pwd) || exit 2
echo "Brotato install: $game"

tools_dir="$workspace/.tools"
gdre_dir="$tools_dir/gdre"
godotsteam_dir="$tools_dir/godotsteam"
downloads="$tools_dir/_downloads"
mkdir -p "$downloads" "$gdre_dir" "$godotsteam_dir" || exit 2

download_file "$GDRE_URL" "$downloads/$GDRE_NAME" "$GDRE_HASH"
rc=$?
if [ "$rc" -ne 0 ]; then
    [ "$rc" -eq 1 ] && exit 1
    exit 2
fi
extract_archive "$downloads/$GDRE_NAME" "$gdre_dir" "GDRE $GDRE_VERSION $GDRE_NAME" || exit 2

download_file "$GODOTSTEAM_URL" "$downloads/$GODOTSTEAM_NAME" "$GODOTSTEAM_HASH"
rc=$?
if [ "$rc" -ne 0 ]; then
    [ "$rc" -eq 1 ] && exit 1
    exit 2
fi
extract_archive "$downloads/$GODOTSTEAM_NAME" "$godotsteam_dir" "GodotSteam $GODOTSTEAM_VERSION $GODOTSTEAM_NAME" || exit 2

editor=$(find "$godotsteam_dir" -type f -name '*editor*' 2>/dev/null | head -n 1)
if [ -n "$editor" ]; then
    echo "GodotSteam editor: $editor"
else
    echo "GodotSteam editor: not found under $godotsteam_dir"
fi

gdre_exe=$(find "$gdre_dir" -type f \( -name 'gdre_tools' -o -name 'gdre_tools.exe' -o -name 'gdre_tools.x86_64' \) 2>/dev/null | head -n 1)
if [ -n "$gdre_exe" ]; then
    echo "GDRE executable: $gdre_exe"
else
    echo "GDRE executable: not found under $gdre_dir"
fi

project_dir="$workspace/.game"
mkdir -p "$project_dir" || exit 2
source_data="$game/steam_data.json"
target_data="$project_dir/steam_data.json"
if [ ! -f "$source_data" ]; then
    echo "ERROR: steam_data.json not found in $game"
    exit 1
fi
cp -f "$source_data" "$target_data" || exit 2
echo "copied: $source_data -> $target_data"
printf '1942280\n' > "$project_dir/steam_appid.txt" || exit 2
echo "created: $project_dir/steam_appid.txt (keeps editor runs from restarting the Steam game)"

if [ -n "$gdre_exe" ]; then
    echo "next recovery command:"
    printf '  "%s" --headless --recover="%s" --output="%s"\n' "$gdre_exe" "$game/Brotato.pck" "$project_dir"
fi
exit 0
