#!/usr/bin/env bash
# Launch the recovered Brotato project in an isolated test profile.
#
# Usage:
#   bash launch_test.sh [workspace] [--project DIR] [--godot PATH] [--no-window]
#                       [--smoke] [--smoke-out FILE]
#                       [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
#                       [--timeout SECONDS]
#
# Isolation: the child process gets XDG_DATA_HOME (Linux) or HOME (macOS)
# pointed at <workspace>/.tools/test-user, so user:// (saves, settings, logs,
# mod configs) is not the real profile. Settings for known users are pre-created
# with fullscreen=false and volume 0.1 on all channels.
#
# Smoke mode: sets BROTATO_SMOKE_TEST=1 and BROTATO_SMOKE_TEST_OUT=<file>; the
# mod's smoke helper writes a JSON result and quits.
#
# Playtest mode: sets BROTATO_PLAYTEST=1, BROTATO_PLAYTEST_OUT=<file>, and
# BROTATO_PLAYTEST_SECONDS=<seconds>; the playtest helper starts a real run,
# writes a JSON result, and quits. The current godot.log and modloader.log are
# then scanned for runtime errors (shutdown-only engine noise is ignored).
#
# Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.

set -u

workspace="."
project=""
godot=""
no_window=0
smoke=0
smoke_out=""
playtest=0
playtest_seconds=12
playtest_out=""
timeout=0

usage() {
    cat <<'EOF'
Usage: bash launch_test.sh [workspace] [--project DIR] [--godot PATH] [--no-window]
                           [--smoke] [--smoke-out FILE]
                           [--playtest] [--playtest-seconds SECONDS] [--playtest-out FILE]
                           [--timeout SECONDS]

Launches the recovered project in an isolated test profile.
Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
EOF
}

scan_log_errors() {
    local log="$1" matches=""
    [ -f "$log" ] || return 0
    if [ "$(basename "$log")" = "modloader.log" ]; then
        matches=$(grep -E '(^|[[:space:]])(ERROR|FATAL)([[:space:]:]|$)' "$log" 2>/dev/null | grep -vE 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit' || true)
    else
        matches=$(grep -E '^(SCRIPT ERROR:|Parse Error:|ERROR:|FATAL)' "$log" 2>/dev/null | grep -vE 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit' || true)
    fi
    if [ -n "$matches" ]; then
        while IFS= read -r line; do
            printf '%s: %s\n' "$(basename "$log")" "$line"
        done <<< "$matches"
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --project) [ "$#" -ge 2 ] || { echo "ERROR: --project needs a folder"; exit 2; }; project="$2"; shift 2 ;;
        --project=*) project="${1#*=}"; shift ;;
        --godot) [ "$#" -ge 2 ] || { echo "ERROR: --godot needs a path"; exit 2; }; godot="$2"; shift 2 ;;
        --godot=*) godot="${1#*=}"; shift ;;
        --no-window) no_window=1; shift ;;
        --smoke) smoke=1; shift ;;
        --smoke-out) [ "$#" -ge 2 ] || { echo "ERROR: --smoke-out needs a file"; exit 2; }; smoke_out="$2"; shift 2 ;;
        --smoke-out=*) smoke_out="${1#*=}"; shift ;;
        --playtest) playtest=1; shift ;;
        --playtest-seconds) [ "$#" -ge 2 ] || { echo "ERROR: --playtest-seconds needs seconds"; exit 2; }; playtest_seconds="$2"; shift 2 ;;
        --playtest-seconds=*) playtest_seconds="${1#*=}"; shift ;;
        --playtest-out) [ "$#" -ge 2 ] || { echo "ERROR: --playtest-out needs a file"; exit 2; }; playtest_out="$2"; shift 2 ;;
        --playtest-out=*) playtest_out="${1#*=}"; shift ;;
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

if [ "$smoke" -eq 1 ] && [ "$playtest" -eq 1 ]; then
    echo "ERROR: --smoke and --playtest are mutually exclusive"
    exit 2
fi
if [ "$playtest" -eq 1 ]; then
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
fi

echo "project: $project"
echo "godot: $godot"
echo "isolated user dir: $test_user"
echo "profiles: $profiles"
if [ "$smoke" -eq 1 ]; then
    echo "smoke result: $result_path"
elif [ "$playtest" -eq 1 ]; then
    echo "playtest result: $result_path"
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
if [ "$smoke" -eq 1 ]; then
    isolate_env+=(BROTATO_SMOKE_TEST=1 "BROTATO_SMOKE_TEST_OUT=$result_path")
elif [ "$playtest" -eq 1 ]; then
    isolate_env+=(BROTATO_PLAYTEST=1 "BROTATO_PLAYTEST_OUT=$result_path" "BROTATO_PLAYTEST_SECONDS=$playtest_seconds")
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

if [ "$timed_out" -eq 1 ]; then
    exit 0
fi
exit "$exit_code"
