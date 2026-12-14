#!/usr/bin/env bash
# Open the recovered project in the editor and wait for CSV translation import.
#
# Godot 3.6 does not finish the first filesystem scan with --editor --quit; this
# helper opens the editor, polls the .csv.import sidecars until all dest_files
# .translation resources exist, then closes the editor (unless --keep-open).
#
# Usage:
#   bash import_assets.sh [workspace] [--project DIR] [--godot PATH] [--timeout SECONDS]
#                         [--no-window] [--keep-open]
#
# Exit codes: 0 success, 1 import failed/timeout, 2 usage/IO error.

set -u

workspace="."
project_arg=""
godot_arg=""
timeout=120
no_window=0
keep_open=0

usage() {
    cat <<'EOF'
Usage: bash import_assets.sh [workspace] [--project DIR] [--godot PATH] [--timeout SECONDS]
                             [--no-window] [--keep-open]

Exit code 0 = success, 1 = import failed/timeout, 2 = usage/IO error.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --project) [ "$#" -ge 2 ] || { echo "ERROR: --project needs a folder"; exit 2; }; project_arg="$2"; shift 2 ;;
        --project=*) project_arg="${1#*=}"; shift ;;
        --godot) [ "$#" -ge 2 ] || { echo "ERROR: --godot needs a path"; exit 2; }; godot_arg="$2"; shift 2 ;;
        --godot=*) godot_arg="${1#*=}"; shift ;;
        --timeout) [ "$#" -ge 2 ] || { echo "ERROR: --timeout needs seconds"; exit 2; }; timeout="$2"; shift 2 ;;
        --timeout=*) timeout="${1#*=}"; shift ;;
        --no-window) no_window=1; shift ;;
        --keep-open) keep_open=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "ERROR: unknown option: $1"; exit 2 ;;
        *)
            if [ "$workspace" != "." ]; then echo "ERROR: unexpected argument: $1"; exit 2; fi
            workspace="$1"; shift ;;
    esac
done

if [ ! -d "$workspace" ]; then echo "ERROR: workspace root does not exist: $workspace"; exit 2; fi
workspace=$(cd "$workspace" && pwd) || exit 2

project=""
if [ -n "$project_arg" ]; then
    project=$(cd "$project_arg" 2>/dev/null && pwd) || { echo "ERROR: recovered project not found (need project.godot)"; exit 2; }
elif [ -f "$workspace/.game/project.godot" ]; then
    project="$workspace/.game"
elif [ -f "$workspace/project.godot" ]; then
    project="$workspace"
fi
if [ -z "$project" ] || [ ! -f "$project/project.godot" ]; then
    echo "ERROR: recovered project not found (need project.godot)"
    exit 2
fi

godot="$godot_arg"
if [ -z "$godot" ] && [ -d "$workspace/.tools/godotsteam" ]; then
    godot=$(find "$workspace/.tools/godotsteam" -type f -name '*editor*' 2>/dev/null | head -n 1)
fi
if [ -z "$godot" ] || [ ! -f "$godot" ]; then
    echo "ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot"
    exit 2
fi
godot=$(cd "$(dirname "$godot")" && pwd)/"$(basename "$godot")"

if [ "$(cat "$project/steam_appid.txt" 2>/dev/null)" != "1942280" ]; then
    printf '1942280\n' > "$project/steam_appid.txt" || exit 2
fi

csv_file=$(mktemp) || exit 2
trap 'rm -f "$csv_file"' EXIT
{
    find "$project" -type f -name '*.csv' 2>/dev/null
    [ -d "$workspace/mods-unpacked" ] && find "$workspace/mods-unpacked" -type f -name '*.csv' 2>/dev/null
} | sort -u > "$csv_file"

csv_count=$(wc -l < "$csv_file" | tr -d ' ')
if [ "$csv_count" -eq 0 ]; then
    echo "No CSV files found under the project or mods-unpacked; nothing to import."
    exit 0
fi

echo "project: $project"
echo "godot: $godot"
echo "CSV files: $csv_count"

log_dir="$workspace/.tools"
mkdir -p "$log_dir" || exit 2
editor_log="$log_dir/import-assets-editor.log"
args=(--path "$project" --editor)
[ "$no_window" -eq 1 ] && args+=(--no-window)
(
    cd "$project" || exit 2
    exec "$godot" "${args[@]}"
) >"$editor_log" 2>&1 &
pid=$!

pending_file=$(mktemp) || { rm -f "$csv_file"; exit 2; }
trap 'rm -f "$csv_file" "$pending_file"' EXIT
SECONDS=0

while true; do
    : > "$pending_file"
    while IFS= read -r csv; do
        [ -n "$csv" ] || continue
        sidecar="$csv.import"
        if [ ! -f "$sidecar" ]; then
            printf '%s (.import sidecar not generated yet)\n' "$csv" >> "$pending_file"
            continue
        fi
        refs=$(grep -oE 'res://[^"]+\.translation' "$sidecar" 2>/dev/null || true)
        while IFS= read -r ref; do
            [ -n "$ref" ] || continue
            rel=${ref#res://}
            if [ ! -f "$project/$rel" ] && [ ! -f "$workspace/$rel" ]; then
                printf '%s (%s not generated)\n' "$csv" "$ref" >> "$pending_file"
            fi
        done < <(printf '%s\n' "$refs")
    done < "$csv_file"
    if [ ! -s "$pending_file" ]; then
        break
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
        echo "ERROR: editor exited before translations finished"
        sed 's/^/  missing: /' "$pending_file"
        exit 1
    fi
    if [ "$SECONDS" -ge "$timeout" ]; then
        echo "ERROR: timed out after $timeout seconds waiting for translation import"
        sed 's/^/  missing: /' "$pending_file"
        if [ "$keep_open" -eq 0 ]; then
            kill "$pid" 2>/dev/null || true
        fi
        exit 1
    fi
    sleep 0.5
done

sleep 1
echo "Translations generated for $csv_count CSV file(s)."
if [ "$keep_open" -eq 1 ]; then
    echo "Editor left open (log: $editor_log)."
    exit 0
fi
kill "$pid" 2>/dev/null || true
exit 0
