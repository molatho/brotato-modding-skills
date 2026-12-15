#!/usr/bin/env bash
# Build a Brotato mod zip from a mod folder and its compiled import cache.
#
# Usage:
#   bash build_mod.sh <mod-folder> [--project <recovered project>] [--out <dist folder>]
#   bash build_mod.sh --all [workspace-root] [--project <recovered project>] [--out <dist folder>]
#
# Zip root: mods-unpacked/<namespace>-<name>/... and .import/<cache files>.
# The builder re-opens the zip and verifies the layout and referenced import files.
#
# Exit code 0 = built and verified, 1 = validation failure, 2 = usage/IO error.

set -u

usage() {
    cat <<'EOF'
Usage: bash build_mod.sh <mod-folder> [--project <recovered project>] [--out <dist folder>]
       bash build_mod.sh --all [workspace-root] [--project <recovered project>] [--out <dist folder>]

Exit code 0 = built and verified, 1 = validation failure, 2 = usage/IO error.
EOF
}

mod_arg=""
project_arg=""
out_arg=""
all_mods=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --project) [ "$#" -ge 2 ] || { echo "ERROR: --project needs a folder"; exit 2; }; project_arg="$2"; shift 2 ;;
        --project=*) project_arg="${1#*=}"; shift ;;
        --out) [ "$#" -ge 2 ] || { echo "ERROR: --out needs a folder"; exit 2; }; out_arg="$2"; shift 2 ;;
        --out=*) out_arg="${1#*=}"; shift ;;
        --all) all_mods=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "ERROR: unknown option: $1"; exit 2 ;;
        *)
            if [ -n "$mod_arg" ]; then echo "ERROR: unexpected argument: $1"; exit 2; fi
            mod_arg="$1"; shift ;;
    esac
done
if [ "$all_mods" -eq 1 ]; then
    root_arg="${mod_arg:-$PWD}"
    if [ ! -d "$root_arg" ]; then
        echo "ERROR: workspace root does not exist: $root_arg"
        exit 2
    fi
    root_path=$(cd "$root_arg" && pwd) || exit 2
    if [ "$(basename "$root_path")" = "mods-unpacked" ]; then
        mods_root="$root_path"
    else
        mods_root="$root_path/mods-unpacked"
    fi
    if [ ! -d "$mods_root" ]; then
        echo "ERROR: mods-unpacked/ not found under: $root_arg"
        exit 2
    fi
    mods=()
    for d in "$mods_root"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        case "$(basename "$d")" in
            .*) continue ;;
        esac
        [ -f "$d/manifest.json" ] || continue
        mods+=("$d")
    done
    if [ "${#mods[@]}" -eq 0 ]; then
        echo "ERROR: no own mods found under $mods_root"
        exit 1
    fi
    echo "Building all own mods under $mods_root"
    saw_validation=0
    saw_usage=0
    for d in "${mods[@]}"; do
        child_args=("$d")
        if [ -n "$project_arg" ]; then child_args+=("--project" "$project_arg"); fi
        if [ -n "$out_arg" ]; then child_args+=("--out" "$out_arg"); fi
        bash "$0" "${child_args[@]}"
        code=$?
        if [ "$code" -eq 1 ]; then
            saw_validation=1
        elif [ "$code" -ne 0 ]; then
            saw_usage=1
        fi
    done
    if [ "$saw_validation" -eq 1 ]; then exit 1; fi
    if [ "$saw_usage" -eq 1 ]; then exit 2; fi
    exit 0
fi
if [ -z "$mod_arg" ]; then usage; exit 2; fi
if [ ! -e "$mod_arg" ]; then echo "ERROR: does not exist: $mod_arg"; exit 2; fi
if [ -f "$mod_arg" ]; then
    if [ "$(basename "$mod_arg")" != "manifest.json" ]; then echo "ERROR: not a directory: $mod_arg"; exit 2; fi
    moddir=$(cd "$(dirname "$mod_arg")" && pwd) || exit 2
else
    moddir=$(cd "$mod_arg" && pwd) || exit 2
fi
manifest="$moddir/manifest.json"
if [ ! -f "$manifest" ]; then echo "ERROR: manifest.json not found in $moddir"; exit 1; fi

json_string() {
    grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" "$manifest" 2>/dev/null \
        | head -n 1 | sed 's/^[^:]*:[[:space:]]*"//; s/"$//'
}
namespace=$(json_string namespace)
name=$(json_string name)
if [ -z "$namespace" ] || [ -z "$name" ]; then
    echo "ERROR: manifest namespace/name are required"
    exit 1
fi
modid="$namespace-$name"
if [ "$(basename "$moddir")" != "$modid" ]; then
    echo "ERROR: mod folder name ($(basename "$moddir")) must equal manifest id ($modid); run validate_manifest"
    exit 1
fi

mods_root=$(dirname "$moddir")
project=""
if [ -n "$project_arg" ]; then
    project=$(cd "$project_arg" 2>/dev/null && pwd) || { echo "ERROR: --project does not contain project.godot"; exit 2; }
    [ -f "$project/project.godot" ] || { echo "ERROR: --project does not contain project.godot"; exit 2; }
else
    candidates=()
    if [ "$(basename "$mods_root")" = "mods-unpacked" ]; then
        base=$(dirname "$mods_root")
        candidates+=("$base/.game" "$base")
    else
        candidates+=("$(dirname "$moddir")" "$(dirname "$(dirname "$moddir")")")
    fi
    for candidate in "${candidates[@]}"; do
        if [ -f "$candidate/project.godot" ]; then project=$(cd "$candidate" && pwd) || exit 2; break; fi
    done
fi

workspace=""
staging=""
if [ "$(basename "$mods_root")" = "mods-unpacked" ]; then
    workspace=$(dirname "$mods_root")
    staging="$workspace/.import"
fi
if [ -n "$out_arg" ]; then
    outdir="$out_arg"
else
    if [ -n "$workspace" ]; then base="$workspace"; else base=$(dirname "$moddir"); fi
    outdir="$base/dist"
fi
mkdir -p "$outdir" || exit 2
outdir=$(cd "$outdir" && pwd) || exit 2
outzip="$outdir/$modid.zip"

tmp=$(mktemp -d) || exit 2
needed_file=$(mktemp) || { rm -rf "$tmp"; exit 2; }
trap 'rm -rf "$tmp" "$needed_file"' EXIT
: > "$needed_file"

while IFS= read -r -d '' sidecar; do
    refs=$(grep -oE 'res://\.import/[^"[:space:]]+' "$sidecar" 2>/dev/null || true)
    [ -n "$refs" ] || continue
    while IFS= read -r ref; do
        [ -n "$ref" ] || continue
        cname=${ref##*/}
        if [ -n "$project" ] && [ -f "$project/.import/$cname" ]; then
            printf '%s\n' "$cname" >> "$needed_file"
        elif [ -n "$staging" ] && [ -f "$staging/$cname" ]; then
            printf '%s\n' "$cname" >> "$needed_file"
        else
            echo "ERROR: import cache file missing for ${sidecar#"$moddir"/}: $cname"
            exit 1
        fi
    done < <(printf '%s\n' "$refs")
done < <(find "$moddir" -type f -name '*.import' -print0 2>/dev/null)
sort -u "$needed_file" -o "$needed_file"

dest="$tmp/mods-unpacked/$modid"
mkdir -p "$dest" || exit 2
cp -a "$moddir/." "$dest/" || exit 2
find "$dest" -type f -name '.brotato-*' -delete 2>/dev/null || true
if [ -s "$needed_file" ]; then
    mkdir -p "$tmp/.import" || exit 2
    while IFS= read -r cname; do
        [ -n "$cname" ] || continue
        if [ -n "$project" ] && [ -f "$project/.import/$cname" ]; then
            cp -f "$project/.import/$cname" "$tmp/.import/$cname" || exit 2
        else
            cp -f "$staging/$cname" "$tmp/.import/$cname" || exit 2
        fi
    done < "$needed_file"
fi

if [ -f "$outzip" ]; then rm -f "$outzip" || exit 2; fi
if command -v python3 >/dev/null 2>&1; then
    python3 - "$tmp" "$outzip" <<'PY' || exit 2
import os, sys, zipfile
root, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as bundle:
    for dirpath, _, filenames in os.walk(root):
        for filename in filenames:
            path = os.path.join(dirpath, filename)
            arcname = os.path.relpath(path, root).replace(os.sep, "/")
            bundle.write(path, arcname)
PY
elif command -v zip >/dev/null 2>&1; then
    entries=(mods-unpacked)
    [ -d "$tmp/.import" ] && entries+=(.import)
    (cd "$tmp" && zip -qrD "$outzip" "${entries[@]}") || exit 2
else
    echo "ERROR: python3 or zip is required to build the archive"
    exit 2
fi

namelist="$tmp/namelist.txt"
: > "$namelist"
if command -v python3 >/dev/null 2>&1; then
    python3 - "$outzip" "$namelist" <<'PY' || exit 2
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as bundle:
    with open(sys.argv[2], "w", encoding="utf-8") as handle:
        for name in bundle.namelist():
            handle.write(name + "\n")
PY
elif command -v unzip >/dev/null 2>&1; then
    unzip -Z1 "$outzip" > "$namelist" || exit 2
else
    echo "ERROR: python3 or unzip is required to verify the archive"
    exit 2
fi

errors=0
if ! grep -Fqx "mods-unpacked/$modid/manifest.json" "$namelist"; then
    echo "ERROR: zip is missing mods-unpacked/$modid/manifest.json"; errors=$((errors + 1))
fi
if ! grep -Fqx "mods-unpacked/$modid/mod_main.gd" "$namelist"; then
    echo "ERROR: zip is missing mods-unpacked/$modid/mod_main.gd"; errors=$((errors + 1))
fi
while IFS= read -r cname; do
    [ -n "$cname" ] || continue
    if ! grep -Fqx ".import/$cname" "$namelist"; then
        echo "ERROR: zip is missing import cache .import/$cname"; errors=$((errors + 1))
    fi
done < "$needed_file"
unexpected=$(grep -vE "^(mods-unpacked/$modid/|\.import/)" "$namelist" || true)
if [ -n "$unexpected" ]; then
    while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        echo "ERROR: unexpected zip root entry: $entry"; errors=$((errors + 1))
    done <<< "$unexpected"
fi
if [ "$errors" -gt 0 ]; then
    echo "ERROR: built zip failed layout verification: $outzip"
    exit 1
fi

mod_file_count=$(find "$moddir" -type f ! -name '.brotato-*' | wc -l | tr -d ' ')
needed_count=$(wc -l < "$needed_file" | tr -d ' ')
echo "Built: $outzip"
echo "  mod files: $mod_file_count"
echo "  import cache files: $needed_count"
echo "  root entries: mods-unpacked/$modid/ and .import/ (verified)"
exit 0
