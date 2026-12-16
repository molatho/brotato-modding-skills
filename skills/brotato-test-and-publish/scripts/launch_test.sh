#!/usr/bin/env bash
# Launch the recovered Brotato project in an isolated test profile.
#
# Usage:
#   bash launch_test.sh [workspace] [--project DIR] [--godot PATH] [--no-window]
#                       [--mod MOD-ID] [--all-mods]
#                       [--smoke] [--smoke-out FILE]
#                       [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
#                       [--progress] [--progress-out FILE] [--fresh-profile]
#                       [--timeout SECONDS]
#
# Isolation: the child process gets XDG_DATA_HOME (Linux) or HOME (macOS)
# pointed at <workspace>/.tools/test-user, so user:// (saves, settings, logs,
# mod configs) is not the real profile. Settings for known users are pre-created
# with fullscreen=false and volume 0.1 on all channels.
#
# Mod selection: --mod MOD-ID enables only that mod and its required dependency
# closure, loads its .brotato-playtest.json recipe, and sets the helper target
# variables. --all-mods enables every mod instead (still using the target recipe
# when --mod is supplied). Without --mod all mods are active.
#
# Smoke mode: sets BROTATO_SMOKE_TEST=1 and BROTATO_SMOKE_TEST_OUT=<file>; the
# mod's smoke helper writes a JSON result and quits.
#
# Playtest mode: sets BROTATO_PLAYTEST=1, BROTATO_PLAYTEST_OUT=<file>, and
# BROTATO_PLAYTEST_SECONDS=<seconds>; the playtest helper starts a real run,
# writes a JSON result, and quits. The current godot.log and modloader.log are
# then scanned for runtime errors (shutdown-only engine noise is ignored).
#
# Progress mode: sets BROTATO_PROGRESS_TEST=1 and BROTATO_PROGRESS_TEST_OUT=<file>;
# the progress helper completes configured win challenges, checks reward unlocks,
# and reports the run-start inventory. --fresh-profile clears the isolated test
# profile before launch (never the real profile). With --mod, unrelated mods are
# also added to the active ModLoader editor options profile's disabled_mods list
# for the duration of the run, so their manifests/configs are not scanned.
#
# Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.

set -u

modloader_options_path=""
modloader_options_backup=""
restore_modloader_options() {
    if [ -n "$modloader_options_backup" ] && [ -f "$modloader_options_backup" ]; then
        cp "$modloader_options_backup" "$modloader_options_path" 2>/dev/null || true
        rm -f "$modloader_options_backup"
        modloader_options_backup=""
    fi
}
trap 'restore_modloader_options' EXIT

workspace="."
project=""
godot=""
no_window=0
mod=""
all_mods=0
smoke=0
smoke_out=""
playtest=0
playtest_seconds=""
playtest_seconds_set=0
playtest_out=""
progress=0
progress_out=""
fresh_profile=0
timeout=0

usage() {
    cat <<'EOF'
Usage: bash launch_test.sh [workspace] [--project DIR] [--godot PATH] [--no-window]
                           [--mod MOD-ID] [--all-mods]
                           [--smoke] [--smoke-out FILE]
                           [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
                           [--progress] [--progress-out FILE] [--fresh-profile]
                           [--timeout SECONDS]

Launches the recovered project in an isolated test profile.
Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
EOF
}

scan_log_errors() {
    local log="$1" matches=""
    [ -f "$log" ] || return 0
    if [ "$(basename "$log")" = "modloader.log" ]; then
        matches=$(grep -E '(^|[[:space:]])(ERROR|FATAL)([[:space:]:]|$)' "$log" 2>/dev/null | grep -vE 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit|CrashReporter: Failed to find engine logs' || true)
    else
        matches=$(grep -E '^(SCRIPT ERROR:|Parse Error:|ERROR:|FATAL)' "$log" 2>/dev/null | grep -vE 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit|CrashReporter: Failed to find engine logs' || true)
    fi
    if [ -n "$matches" ]; then
        while IFS= read -r line; do
            printf '%s: %s\n' "$(basename "$log")" "$line"
        done <<< "$matches"
    fi
}

contains_value() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [ "$item" = "$needle" ]; then return 0; fi
    done
    return 1
}

join_comma() {
    local out="" item
    for item in "$@"; do
        [ -n "$item" ] || continue
        out="${out:+$out, }$item"
    done
    printf '%s' "$out"
}

mod_index_of() {
    local needle="$1" i
    for ((i = 0; i < ${#mod_ids[@]}; i++)); do
        if [ "${mod_ids[$i]}" = "$needle" ]; then
            echo "$i"
            return 0
        fi
    done
    return 1
}

load_mods() {
    mod_ids=()
    mod_deps=()
    mod_dirs=()
    [ -n "$mods_dir" ] || return 0
    local d id mf flat deps
    for d in "$mods_dir"/*; do
        [ -d "$d" ] || continue
        id=$(basename "$d")
        case "$id" in
            .*) continue ;;
        esac
        mf="$d/manifest.json"
        [ -f "$mf" ] || continue
        flat=$(tr -d '\r\n\t ' < "$mf" 2>/dev/null)
        deps=$(printf '%s' "$flat" | grep -o '"dependencies":\[[^]]*\]' | head -n 1 | sed 's/^"dependencies":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' || true)
        mod_ids+=("$id")
        mod_deps+=("$deps")
        mod_dirs+=("$d")
    done
}

load_recipe() {
    local path="$1"
    recipe_character=""
    recipe_items=""
    recipe_weapons=""
    recipe_seconds=""
    recipe_challenges=""
    recipe_expected_items=""
    recipe_expected_weapons=""
    recipe_expected_items_set=0
    recipe_expected_weapons_set=0
    if command -v python3 >/dev/null 2>&1; then
        local out
        if ! out=$(python3 - "$path" <<'PY'
import json, sys

path = sys.argv[1]
try:
    with open(path, encoding="utf-8-sig") as f:
        data = json.load(f)
except Exception as exc:
    print("ERROR: invalid playtest recipe: %s: %s" % (path, exc), file=sys.stderr)
    sys.exit(1)
if not isinstance(data, dict):
    print("ERROR: invalid playtest recipe: %s must contain a JSON object" % path, file=sys.stderr)
    sys.exit(1)
character = data.get("character")
if not isinstance(character, str) or not character.strip():
    print("ERROR: invalid playtest recipe: %s needs a non-empty string \"character\"" % path, file=sys.stderr)
    sys.exit(1)
def string_array(field, optional=False):
    if optional and field not in data:
        return None
    value = data.get(field, [])
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        print("ERROR: invalid playtest recipe: %s \"%s\" must be an array of strings" % (path, field), file=sys.stderr)
        sys.exit(1)
    return [item.strip() for item in value if item.strip()]
items = string_array("items")
weapons = string_array("weapons")
challenges = string_array("challenges") or []
expected_items = string_array("expected_starting_items", True)
expected_weapons = string_array("expected_starting_weapons", True)
seconds = data.get("seconds", 12)
if isinstance(seconds, bool) or not isinstance(seconds, int) or seconds < 1:
    print("ERROR: invalid playtest recipe: %s \"seconds\" must be an integer >= 1" % path, file=sys.stderr)
    sys.exit(1)
print(character.strip())
print(",".join(items))
print(",".join(weapons))
print(seconds)
print(",".join(challenges))
print(",".join(expected_items or []))
print(",".join(expected_weapons or []))
print("1" if expected_items is not None else "0")
print("1" if expected_weapons is not None else "0")
PY
        ); then
            return 1
        fi
        recipe_character=$(printf '%s\n' "$out" | sed -n '1p')
        recipe_items=$(printf '%s\n' "$out" | sed -n '2p')
        recipe_weapons=$(printf '%s\n' "$out" | sed -n '3p')
        recipe_seconds=$(printf '%s\n' "$out" | sed -n '4p')
        recipe_challenges=$(printf '%s\n' "$out" | sed -n '5p')
        recipe_expected_items=$(printf '%s\n' "$out" | sed -n '6p')
        recipe_expected_weapons=$(printf '%s\n' "$out" | sed -n '7p')
        recipe_expected_items_set=$(printf '%s\n' "$out" | sed -n '8p')
        recipe_expected_weapons_set=$(printf '%s\n' "$out" | sed -n '9p')
        return 0
    fi
    local flat
    flat=$(tr -d '\r\n\t ' < "$path" 2>/dev/null) || flat=""
    if [ -z "$flat" ]; then
        echo "ERROR: invalid playtest recipe: $path is empty"
        return 1
    fi
    recipe_character=$(printf '%s' "$flat" | grep -o '"character":"[^"]*"' | head -n 1 | sed 's/^"character":"//; s/"$//')
    if [ -z "$recipe_character" ]; then
        echo "ERROR: invalid playtest recipe: $path needs a non-empty string \"character\""
        return 1
    fi
    if printf '%s' "$flat" | grep -q '"items":'; then
        if ! printf '%s' "$flat" | grep -q '"items":\['; then
            echo "ERROR: invalid playtest recipe: $path \"items\" must be an array of strings"
            return 1
        fi
        recipe_items=$(printf '%s' "$flat" | grep -o '"items":\[[^]]*\]' | head -n 1 | sed 's/^"items":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//')
    fi
    if printf '%s' "$flat" | grep -q '"weapons":'; then
        if ! printf '%s' "$flat" | grep -q '"weapons":\['; then
            echo "ERROR: invalid playtest recipe: $path \"weapons\" must be an array of strings"
            return 1
        fi
        recipe_weapons=$(printf '%s' "$flat" | grep -o '"weapons":\[[^]]*\]' | head -n 1 | sed 's/^"weapons":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//')
    fi
    if printf '%s' "$flat" | grep -q '"challenges":'; then
        if ! printf '%s' "$flat" | grep -q '"challenges":\['; then
            echo "ERROR: invalid playtest recipe: $path \"challenges\" must be an array of strings"
            return 1
        fi
        recipe_challenges=$(printf '%s' "$flat" | grep -o '"challenges":\[[^]]*\]' | head -n 1 | sed 's/^"challenges":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//')
    fi
    if printf '%s' "$flat" | grep -q '"expected_starting_items":'; then
        if ! printf '%s' "$flat" | grep -q '"expected_starting_items":\['; then
            echo "ERROR: invalid playtest recipe: $path \"expected_starting_items\" must be an array of strings"
            return 1
        fi
        recipe_expected_items=$(printf '%s' "$flat" | grep -o '"expected_starting_items":\[[^]]*\]' | head -n 1 | sed 's/^"expected_starting_items":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//')
        recipe_expected_items_set=1
    fi
    if printf '%s' "$flat" | grep -q '"expected_starting_weapons":'; then
        if ! printf '%s' "$flat" | grep -q '"expected_starting_weapons":\['; then
            echo "ERROR: invalid playtest recipe: $path \"expected_starting_weapons\" must be an array of strings"
            return 1
        fi
        recipe_expected_weapons=$(printf '%s' "$flat" | grep -o '"expected_starting_weapons":\[[^]]*\]' | head -n 1 | sed 's/^"expected_starting_weapons":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//')
        recipe_expected_weapons_set=1
    fi
    if printf '%s' "$flat" | grep -q '"seconds":'; then
        recipe_seconds=$(printf '%s' "$flat" | grep -o '"seconds":[0-9][0-9]*' | head -n 1 | sed 's/.*://')
        if [ -z "$recipe_seconds" ] || [ "$recipe_seconds" -lt 1 ] 2>/dev/null; then
            echo "ERROR: invalid playtest recipe: $path \"seconds\" must be an integer >= 1"
            return 1
        fi
    else
        recipe_seconds=12
    fi
    return 0
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --project) [ "$#" -ge 2 ] || { echo "ERROR: --project needs a folder"; exit 2; }; project="$2"; shift 2 ;;
        --project=*) project="${1#*=}"; shift ;;
        --godot) [ "$#" -ge 2 ] || { echo "ERROR: --godot needs a path"; exit 2; }; godot="$2"; shift 2 ;;
        --godot=*) godot="${1#*=}"; shift ;;
        --no-window) no_window=1; shift ;;
        --mod) [ "$#" -ge 2 ] || { echo "ERROR: --mod needs a mod id"; exit 2; }; mod="$2"; shift 2 ;;
        --mod=*) mod="${1#*=}"; shift ;;
        --all-mods) all_mods=1; shift ;;
        --smoke) smoke=1; shift ;;
        --smoke-out) [ "$#" -ge 2 ] || { echo "ERROR: --smoke-out needs a file"; exit 2; }; smoke_out="$2"; shift 2 ;;
        --smoke-out=*) smoke_out="${1#*=}"; shift ;;
        --playtest) playtest=1; shift ;;
        --playtest-seconds) [ "$#" -ge 2 ] || { echo "ERROR: --playtest-seconds needs seconds"; exit 2; }; playtest_seconds="$2"; playtest_seconds_set=1; shift 2 ;;
        --playtest-seconds=*) playtest_seconds="${1#*=}"; playtest_seconds_set=1; shift ;;
        --playtest-out) [ "$#" -ge 2 ] || { echo "ERROR: --playtest-out needs a file"; exit 2; }; playtest_out="$2"; shift 2 ;;
        --playtest-out=*) playtest_out="${1#*=}"; shift ;;
        --progress) progress=1; shift ;;
        --progress-out) [ "$#" -ge 2 ] || { echo "ERROR: --progress-out needs a file"; exit 2; }; progress_out="$2"; shift 2 ;;
        --progress-out=*) progress_out="${1#*=}"; shift ;;
        --fresh-profile) fresh_profile=1; shift ;;
        --timeout) [ "$#" -ge 2 ] || { echo "ERROR: --timeout needs seconds"; exit 2; }; timeout="$2"; shift 2 ;;
        --timeout=*) timeout="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "ERROR: unknown option: $1"; exit 2 ;;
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

mode_count=$((smoke + playtest + progress))
if [ "$mode_count" -gt 1 ]; then
    echo "ERROR: --smoke, --playtest, and --progress are mutually exclusive"
    exit 2
fi
if [ "$playtest_seconds_set" -eq 1 ]; then
    case "$playtest_seconds" in
        ''|*[!0-9]*) echo "ERROR: --playtest-seconds must be an integer"; exit 2 ;;
    esac
    if [ "$playtest_seconds" -lt 1 ]; then
        echo "ERROR: --playtest-seconds must be at least 1"
        exit 2
    fi
fi

case "$(uname -s)" in
    Linux*) platform="linux" ;;
    Darwin*) platform="macos" ;;
    *)
        echo "ERROR: launch_test.sh targets Linux/macOS; use launch_test.ps1 or .py on this host"
        exit 2
        ;;
esac

if [ ! -d "$workspace" ]; then
    echo "ERROR: workspace root does not exist: $workspace"
    exit 2
fi
workspace=$(cd "$workspace" && pwd) || exit 2

if [ -z "$project" ]; then
    project="$workspace/.game"
fi
if [ ! -f "$project/project.godot" ]; then
    echo "ERROR: recovered project not found (need project.godot): $project"
    exit 2
fi
project=$(cd "$project" && pwd) || exit 2
if [ "$(cat "$project/steam_appid.txt" 2>/dev/null)" != "1942280" ]; then
    printf '1942280\n' > "$project/steam_appid.txt" || exit 2
    echo "created: $project/steam_appid.txt"
fi

if [ -z "$godot" ]; then
    if [ -d "$workspace/.tools/godotsteam" ]; then
        godot=$(find "$workspace/.tools/godotsteam" -type f -name '*editor*' 2>/dev/null | head -n 1)
    fi
fi
if [ -z "$godot" ] || [ ! -f "$godot" ]; then
    echo "ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot"
    exit 2
fi
godot=$(cd "$(dirname "$godot")" && pwd)/"$(basename "$godot")"

test_user="$workspace/.tools/test-user"
mkdir -p "$test_user" || exit 2

if [ "$platform" = "macos" ]; then
    real_user_root="$HOME/Library/Application Support/Brotato"
else
    real_user_root="${XDG_DATA_HOME:-$HOME/.local/share}/Brotato"
fi

profile_ids=()
add_profile() {
    local id="$1" existing
    [ -n "$id" ] || return 0
    for existing in "${profile_ids[@]}"; do
        [ "$existing" = "$id" ] && return 0
    done
    profile_ids+=("$id")
}

if [ -d "$real_user_root" ]; then
    for dir in "$real_user_root"/*; do
        [ -d "$dir" ] || continue
        name=$(basename "$dir")
        case "$name" in
            7656119??????????|user) add_profile "$name" ;;
        esac
    done
fi

steam_roots=(
    "$HOME/.steam/steam"
    "$HOME/.local/share/Steam"
    "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    "$HOME/Library/Application Support/Steam"
)
for root in "${steam_roots[@]}"; do
    vdf="$root/config/loginusers.vdf"
    [ -f "$vdf" ] || continue
    while IFS= read -r id; do
        add_profile "$id"
    done < <(grep -oE '"(7656119[0-9]{10})"' "$vdf" 2>/dev/null | tr -d '"')
done
add_profile "user"

if [ "$platform" = "macos" ]; then
    test_user_base="$test_user/Library/Application Support/Brotato"
else
    test_user_base="$test_user/Brotato"
fi

if [ "$fresh_profile" -eq 1 ]; then
    rm -rf "$test_user_base"
    echo "fresh profile: cleared $test_user_base"
fi

profiles=""
for id in "${profile_ids[@]}"; do
    dir="$test_user_base/$id"
    mkdir -p "$dir" || exit 2
    printf '{"current_profile_id":0,"settings":{"fullscreen":false,"volume":{"ambient":0.1,"master":0.1,"music":0.1,"sound":0.1}}}\n' > "$dir/settings.json" || exit 2
    if [ -z "$profiles" ]; then
        profiles="$id"
    else
        profiles="$profiles, $id"
    fi
done

mods_dir=""
if [ -d "$workspace/mods-unpacked" ]; then
    mods_dir="$workspace/mods-unpacked"
elif [ -d "$project/mods-unpacked" ]; then
    mods_dir="$project/mods-unpacked"
fi
load_mods

target_mod="$mod"
active_mods=()
if [ "${#mod_ids[@]}" -gt 0 ]; then
    active_mods=("${mod_ids[@]}")
fi
if [ -n "$target_mod" ]; then
    if ! mod_index_of "$target_mod" >/dev/null; then
        echo "ERROR: unknown mod for --mod: $target_mod"
        exit 2
    fi
    closure=()
    pending=("$target_mod")
    missing=()
    while [ "${#pending[@]}" -gt 0 ]; do
        last=$(( ${#pending[@]} - 1 ))
        current="${pending[$last]}"
        unset "pending[$last]"
        if [ "${#closure[@]}" -gt 0 ] && contains_value "$current" "${closure[@]}"; then
            continue
        fi
        idx=$(mod_index_of "$current") || { missing+=("$current"); continue; }
        closure+=("$current")
        if [ -n "${mod_deps[$idx]}" ]; then
            while IFS= read -r dep; do
                [ -n "$dep" ] || continue
                if mod_index_of "$dep" >/dev/null; then
                    pending+=("$dep")
                else
                    missing+=("$dep")
                fi
            done <<< "${mod_deps[$idx]}"
        fi
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        missing_text=$(printf '%s\n' "${missing[@]}" | sort -u | tr '\n' ',' | sed 's/,$//; s/,/, /g')
        echo "ERROR: --mod $target_mod has missing required dependencies: $missing_text"
        exit 1
    fi
    if [ "$all_mods" -eq 0 ]; then
        active_mods=("${closure[@]}")
    fi
fi

disabled_mods=()
if [ -n "$target_mod" ] && [ "$all_mods" -eq 0 ]; then
    for id in "${mod_ids[@]}"; do
        if ! contains_value "$id" "${active_mods[@]}"; then
            disabled_mods+=("$id")
        fi
    done
fi

profile_path=""
if [ "${#mod_ids[@]}" -gt 0 ]; then
    profile_path="$test_user_base/mod_user_profiles.json"
    {
        printf '{\n  "current_profile": "default",\n  "profiles": {\n    "default": {\n      "mod_list": {\n'
        first_entry=1
        for id in "${mod_ids[@]}"; do
            if [ "$first_entry" -eq 1 ]; then
                first_entry=0
            else
                printf ',\n'
            fi
            if [ "${#active_mods[@]}" -gt 0 ] && contains_value "$id" "${active_mods[@]}"; then
                printf '        "%s": {"is_active": true, "current_config": "default"}' "$id"
            else
                printf '        "%s": {"is_active": false}' "$id"
            fi
        done
        printf '\n      }\n    }\n  }\n}\n'
    } > "$profile_path" || exit 2
fi

recipe_path=""
recipe_loaded=0
recipe_character=""
recipe_items=""
recipe_weapons=""
recipe_seconds=""
if [ "$playtest" -eq 1 ] || [ "$progress" -eq 1 ]; then
    if [ -n "$target_mod" ]; then
        recipe_idx=$(mod_index_of "$target_mod")
        recipe_path="${mod_dirs[$recipe_idx]}/.brotato-playtest.json"
        if [ -f "$recipe_path" ]; then
            if ! load_recipe "$recipe_path"; then
                exit 1
            fi
            recipe_loaded=1
        else
            echo "warn: no playtest recipe at $recipe_path; using helper defaults/env"
        fi
    fi
    if [ "$playtest" -eq 1 ]; then
        if [ "$playtest_seconds_set" -eq 1 ]; then
            :
        elif [ -n "${BROTATO_PLAYTEST_SECONDS-}" ]; then
            case "${BROTATO_PLAYTEST_SECONDS}" in
                ''|*[!0-9]*) echo "ERROR: BROTATO_PLAYTEST_SECONDS must be an integer >= 1"; exit 2 ;;
            esac
            if [ "$BROTATO_PLAYTEST_SECONDS" -lt 1 ]; then
                echo "ERROR: BROTATO_PLAYTEST_SECONDS must be an integer >= 1"
                exit 2
            fi
            playtest_seconds="$BROTATO_PLAYTEST_SECONDS"
        elif [ "$recipe_loaded" -eq 1 ]; then
            playtest_seconds="$recipe_seconds"
        else
            playtest_seconds=12
        fi
    fi
fi

result_path=""
if [ "$smoke" -eq 1 ]; then
    if [ -z "$smoke_out" ]; then
        result_path="$workspace/.tools/test-results/smoke_test.json"
    else
        case "$smoke_out" in
            /*) result_path="$smoke_out" ;;
            *) result_path="$workspace/$smoke_out" ;;
        esac
    fi
    mkdir -p "$(dirname "$result_path")" || exit 2
    rm -f "$result_path"
    if [ "$timeout" -eq 0 ]; then
        timeout=60
    fi
elif [ "$playtest" -eq 1 ]; then
    if [ -z "$playtest_out" ]; then
        result_path="$workspace/.tools/test-results/playtest.json"
    else
        case "$playtest_out" in
            /*) result_path="$playtest_out" ;;
            *) result_path="$workspace/$playtest_out" ;;
        esac
    fi
    mkdir -p "$(dirname "$result_path")" || exit 2
    rm -f "$result_path"
    if [ "$timeout" -eq 0 ]; then
        timeout=$((playtest_seconds + 30))
    fi
elif [ "$progress" -eq 1 ]; then
    if [ -z "$progress_out" ]; then
        result_path="$workspace/.tools/test-results/progress.json"
    else
        case "$progress_out" in
            /*) result_path="$progress_out" ;;
            *) result_path="$workspace/$progress_out" ;;
        esac
    fi
    mkdir -p "$(dirname "$result_path")" || exit 2
    rm -f "$result_path"
    if [ "$timeout" -eq 0 ]; then
        timeout=60
    fi
fi

echo "project: $project"
echo "godot: $godot"
echo "isolated user dir: $test_user"
echo "profiles: $profiles"
if [ "${#mod_ids[@]}" -gt 0 ]; then
    active_text=""
    if [ "${#active_mods[@]}" -gt 0 ]; then
        active_text=$(join_comma "${active_mods[@]}")
    fi
    if [ -n "$target_mod" ]; then
        if [ "$all_mods" -eq 1 ]; then
            echo "mods: all target=$target_mod active=${#active_mods[@]}"
        else
            echo "mods: isolated target=$target_mod active=${#active_mods[@]}"
        fi
    else
        echo "mods: all active=${#active_mods[@]}"
    fi
    echo "active mods: $active_text"
    echo "mod profile: $profile_path"
    if [ "${#disabled_mods[@]}" -gt 0 ]; then
        echo "modloader scan isolation: disabled ${#disabled_mods[@]} unrelated mod(s) via editor options"
    fi
else
    echo "mods: none (no mods-unpacked/ manifest found)"
fi
if [ "$recipe_loaded" -eq 1 ]; then
    echo "test recipe: $recipe_path"
    if [ "$playtest" -eq 1 ]; then
        echo "playtest seconds: $playtest_seconds"
    fi
fi
if [ "$smoke" -eq 1 ]; then
    echo "smoke result: $result_path"
elif [ "$playtest" -eq 1 ]; then
    echo "playtest result: $result_path"
elif [ "$progress" -eq 1 ]; then
    echo "progress result: $result_path"
fi
echo "logs: $test_user_base/logs/"

args=(--path "$project")
if [ "$no_window" -eq 1 ]; then
    args+=(--no-window)
fi

if [ "$platform" = "macos" ]; then
    isolate_env=(HOME="$test_user")
else
    isolate_env=(XDG_DATA_HOME="$test_user")
fi
if [ -n "$target_mod" ]; then
    if [ "$smoke" -eq 1 ]; then
        isolate_env+=("BROTATO_SMOKE_TEST_MOD=$target_mod")
    fi
    if [ "$playtest" -eq 1 ]; then
        isolate_env+=("BROTATO_PLAYTEST_MOD=$target_mod")
    fi
    if [ "$progress" -eq 1 ]; then
        isolate_env+=("BROTATO_PROGRESS_TEST_MOD=$target_mod")
    fi
fi
if [ "$smoke" -eq 1 ]; then
    isolate_env+=(BROTATO_SMOKE_TEST=1 "BROTATO_SMOKE_TEST_OUT=$result_path")
elif [ "$playtest" -eq 1 ]; then
    isolate_env+=(BROTATO_PLAYTEST=1 "BROTATO_PLAYTEST_OUT=$result_path" "BROTATO_PLAYTEST_SECONDS=$playtest_seconds")
    if [ "$recipe_loaded" -eq 1 ]; then
        if [ -z "${BROTATO_PLAYTEST_CHARACTER+x}" ]; then
            isolate_env+=("BROTATO_PLAYTEST_CHARACTER=$recipe_character")
        fi
        if [ -z "${BROTATO_PLAYTEST_ITEMS+x}" ]; then
            isolate_env+=("BROTATO_PLAYTEST_ITEMS=$recipe_items")
        fi
        if [ -z "${BROTATO_PLAYTEST_WEAPONS+x}" ]; then
            isolate_env+=("BROTATO_PLAYTEST_WEAPONS=$recipe_weapons")
        fi
    fi
elif [ "$progress" -eq 1 ]; then
    isolate_env+=(BROTATO_PROGRESS_TEST=1 "BROTATO_PROGRESS_TEST_OUT=$result_path")
    if [ "$recipe_loaded" -eq 1 ]; then
        if [ -z "${BROTATO_PROGRESS_TEST_CHARACTER+x}" ]; then
            isolate_env+=("BROTATO_PROGRESS_TEST_CHARACTER=$recipe_character")
        fi
        if [ -z "${BROTATO_PROGRESS_TEST_CHALLENGES+x}" ] && [ -n "$recipe_challenges" ]; then
            isolate_env+=("BROTATO_PROGRESS_TEST_CHALLENGES=$recipe_challenges")
        fi
        if [ -z "${BROTATO_PROGRESS_TEST_EXPECTED_ITEMS+x}" ] && [ "$recipe_expected_items_set" -eq 1 ]; then
            expected_values="$recipe_expected_items"
            [ -n "$expected_values" ] || expected_values="__BROTATO_EMPTY__"
            isolate_env+=("BROTATO_PROGRESS_TEST_EXPECTED_ITEMS=$expected_values")
        fi
        if [ -z "${BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS+x}" ] && [ "$recipe_expected_weapons_set" -eq 1 ]; then
            expected_values="$recipe_expected_weapons"
            [ -n "$expected_values" ] || expected_values="__BROTATO_EMPTY__"
            isolate_env+=("BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS=$expected_values")
        fi
    fi
fi

if [ "${#disabled_mods[@]}" -gt 0 ]; then
    modloader_options_path="$project/addons/mod_loader/options/profiles/editor.tres"
    if [ -f "$modloader_options_path" ]; then
        modloader_options_backup="$test_user/modloader-editor-options.bak"
        if cp "$modloader_options_path" "$modloader_options_backup"; then
            disabled_text=""
            for id in "${disabled_mods[@]}"; do
                if [ -n "$disabled_text" ]; then
                    disabled_text="$disabled_text, "
                fi
                disabled_text="$disabled_text\"$id\""
            done
            tmp_options=$(mktemp "$test_user/modloader-editor-options.XXXXXX") || exit 2
            if sed "s|^disabled_mods[[:space:]]*=.*\$|disabled_mods = [ $disabled_text ]|" "$modloader_options_path" > "$tmp_options" && mv "$tmp_options" "$modloader_options_path"; then
                :
            else
                rm -f "$tmp_options"
                echo "ERROR: cannot patch ModLoader editor options profile"
                exit 2
            fi
        else
            modloader_options_backup=""
            echo "warn: cannot back up ModLoader editor options profile; scan isolation may be incomplete"
        fi
    else
        echo "warn: ModLoader editor options profile not found; unrelated mods can still log during scan"
    fi
fi

(
    cd "$project" || exit 2
    exec env "${isolate_env[@]}" "$godot" "${args[@]}"
) >/dev/null 2>&1 &
pid=$!

timed_out=0
SECONDS=0
while kill -0 "$pid" 2>/dev/null; do
    if [ "$timeout" -gt 0 ] && [ "$SECONDS" -ge "$timeout" ]; then
        timed_out=1
        kill "$pid" 2>/dev/null || true
        sleep 1
        kill -9 "$pid" 2>/dev/null || true
        break
    fi
    sleep 0.2
done
wait "$pid"
exit_code=$?
restore_modloader_options
if [ "$timed_out" -eq 1 ] && [ "$timeout" -gt 0 ]; then
    echo "timeout: terminated the game after $timeout seconds"
fi

if [ "$smoke" -eq 1 ]; then
    if [ ! -f "$result_path" ]; then
        echo "SMOKE FAIL: no result file written (timed_out=$timed_out, exit=$exit_code)"
        exit 1
    fi
    echo "SMOKE:"
    cat "$result_path"
    echo
    ok="false"
    if command -v python3 >/dev/null 2>&1; then
        ok=$(python3 - "$result_path" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        data = json.load(f)
    print("true" if data.get("ok") is True else "false")
except Exception:
    print("false")
PY
)
    elif grep -qE '"ok"[[:space:]]*:[[:space:]]*true' "$result_path"; then
        ok="true"
    fi
    if [ "$ok" = "true" ]; then
        exit 0
    fi
    exit 1
fi

if [ "$playtest" -eq 1 ]; then
    result_ok="false"
    if [ ! -f "$result_path" ]; then
        echo "PLAYTEST FAIL: no result file written (timed_out=$timed_out, exit=$exit_code)"
    else
        echo "PLAYTEST:"
        cat "$result_path"
        echo
        if command -v python3 >/dev/null 2>&1; then
            result_ok=$(python3 - "$result_path" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        data = json.load(f)
    print("true" if data.get("ok") is True else "false")
except Exception:
    print("false")
PY
)
        elif grep -qE '"ok"[[:space:]]*:[[:space:]]*true' "$result_path"; then
            result_ok="true"
        fi
        if [ "$result_ok" != "true" ]; then
            echo "PLAYTEST FAIL: result ok is not true"
        fi
    fi

    log_dir="$test_user_base/logs"
    log_files=()
    for name in godot.log modloader.log; do
        if [ -f "$log_dir/$name" ]; then
            log_files+=("$log_dir/$name")
        fi
    done
    if [ "${#log_files[@]}" -gt 0 ]; then
        echo "PLAYTEST logs: ${log_files[*]}"
    else
        echo "PLAYTEST FAIL: no godot.log or modloader.log under $log_dir"
    fi
    errors=$(for log in "${log_files[@]}"; do scan_log_errors "$log"; done)
    if [ -n "$errors" ]; then
        count=$(printf '%s\n' "$errors" | grep -c '^')
        echo "PLAYTEST LOG ERRORS ($count):"
        printf '%s\n' "$errors" | sed 's/^/  /'
    elif [ "${#log_files[@]}" -gt 0 ]; then
        echo "PLAYTEST logs clean"
    fi
    if [ "$timed_out" -ne 0 ]; then
        echo "PLAYTEST FAIL: timed out"
    fi
    if [ "$result_ok" = "true" ] && [ "$timed_out" -eq 0 ] && [ "${#log_files[@]}" -gt 0 ] && [ -z "$errors" ]; then
        echo "PLAYTEST OK"
        exit 0
    fi
    exit 1
fi

if [ "$progress" -eq 1 ]; then
    result_ok="false"
    if [ ! -f "$result_path" ]; then
        echo "PROGRESS FAIL: no result file written (timed_out=$timed_out, exit=$exit_code)"
    else
        echo "PROGRESS:"
        cat "$result_path"
        echo
        if command -v python3 >/dev/null 2>&1; then
            result_ok=$(python3 - "$result_path" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        data = json.load(f)
    print("true" if data.get("ok") is True else "false")
except Exception:
    print("false")
PY
)
        elif grep -qE '"ok"[[:space:]]*:[[:space:]]*true' "$result_path"; then
            result_ok="true"
        fi
        if [ "$result_ok" != "true" ]; then
            echo "PROGRESS FAIL: result ok is not true"
        fi
    fi

    log_dir="$test_user_base/logs"
    log_files=()
    for name in godot.log modloader.log; do
        if [ -f "$log_dir/$name" ]; then
            log_files+=("$log_dir/$name")
        fi
    done
    if [ "${#log_files[@]}" -gt 0 ]; then
        echo "PROGRESS logs: ${log_files[*]}"
    else
        echo "PROGRESS FAIL: no godot.log or modloader.log under $log_dir"
    fi
    errors=$(for log in "${log_files[@]}"; do scan_log_errors "$log"; done)
    if [ -n "$errors" ]; then
        count=$(printf '%s\n' "$errors" | grep -c '^')
        echo "PROGRESS LOG ERRORS ($count):"
        printf '%s\n' "$errors" | sed 's/^/  /'
    elif [ "${#log_files[@]}" -gt 0 ]; then
        echo "PROGRESS logs clean"
    fi
    if [ "$timed_out" -ne 0 ]; then
        echo "PROGRESS FAIL: timed out"
    fi
    if [ "$result_ok" = "true" ] && [ "$timed_out" -eq 0 ] && [ "${#log_files[@]}" -gt 0 ] && [ -z "$errors" ]; then
        echo "PROGRESS OK"
        exit 0
    fi
    exit 1
fi

if [ "$timed_out" -eq 1 ]; then
    exit 0
fi
exit "$exit_code"
