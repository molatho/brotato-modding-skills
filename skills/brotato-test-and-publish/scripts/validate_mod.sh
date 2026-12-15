#!/usr/bin/env bash
# Validate a mod beyond its manifest (game 1.2.0.6).
#
# Checks:
#   * every literal res:// reference in .gd/.tscn/.tres/.import/.gdshader resolves
#   * every imported asset and CSV has its .import sidecar
#   * every res://.import/<cache> reference exists in project .import or workspace .import
#
# This does NOT repeat the manifest rules; run validate_manifest first.
#
# Usage:
#   bash validate_mod.sh <mod-folder> [--project <recovered project>]
#   bash validate_mod.sh --all [workspace-root] [--project <recovered project>]
#
# Exit code 0 = no errors, 1 = at least one error, 2 = usage/IO error.

set -u

usage() {
    cat <<'EOF'
Usage: bash validate_mod.sh <mod-folder> [--project <recovered project>]
       bash validate_mod.sh --all [workspace-root] [--project <recovered project>]

Exit code 0 = no errors, 1 = at least one error, 2 = usage/IO error.
EOF
}

mod_arg=""
project_arg=""
all_mods=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --project)
            [ "$#" -ge 2 ] || { echo "ERROR: --project needs a folder"; exit 2; }
            project_arg="$2"
            shift 2
            ;;
        --project=*)
            project_arg="${1#*=}"
            shift
            ;;
        --all)
            all_mods=1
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
            if [ -n "$mod_arg" ]; then
                echo "ERROR: unexpected argument: $1"
                exit 2
            fi
            mod_arg="$1"
            shift
            ;;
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
    echo "Validating all own mods under $mods_root"
    saw_validation=0
    saw_usage=0
    for d in "${mods[@]}"; do
        child_args=("$d")
        if [ -n "$project_arg" ]; then
            child_args+=("--project" "$project_arg")
        fi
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
if [ -z "$mod_arg" ]; then
    usage
    exit 2
fi
if [ ! -e "$mod_arg" ]; then
    echo "ERROR: does not exist: $mod_arg"
    exit 2
fi
if [ -f "$mod_arg" ]; then
    if [ "$(basename "$mod_arg")" != "manifest.json" ]; then
        echo "ERROR: not a directory: $mod_arg"
        exit 2
    fi
    moddir=$(cd "$(dirname "$mod_arg")" && pwd) || exit 2
else
    moddir=$(cd "$mod_arg" && pwd) || exit 2
fi

mods_root=$(dirname "$moddir")
project=""
if [ -n "$project_arg" ]; then
    project=$(cd "$project_arg" 2>/dev/null && pwd) || {
        echo "ERROR: --project does not contain project.godot: $project_arg"
        exit 2
    }
    if [ ! -f "$project/project.godot" ]; then
        echo "ERROR: --project does not contain project.godot: $project_arg"
        exit 2
    fi
else
    candidates=()
    if [ "$(basename "$mods_root")" = "mods-unpacked" ]; then
        base=$(dirname "$mods_root")
        candidates+=("$base/.game" "$base")
    else
        candidates+=("$(dirname "$moddir")" "$(dirname "$(dirname "$moddir")")")
    fi
    for candidate in "${candidates[@]}"; do
        if [ -f "$candidate/project.godot" ]; then
            project=$(cd "$candidate" && pwd) || exit 2
            break
        fi
    done
fi

staging=""
if [ "$(basename "$mods_root")" = "mods-unpacked" ]; then
    staging="$(dirname "$mods_root")/.import"
fi

echo "Validating (mod checks) $(basename "$moddir")"
if [ -z "$project" ]; then
    echo "  WARN  recovered project not found; game/dependency res:// refs and import caches were not checked"
else
    echo "  project: $project"
fi

missing_file=$(mktemp) || exit 2
trap 'rm -f "$missing_file"' EXIT
checked_refs=0

while IFS= read -r -d '' file; do
    ext="${file##*.}"
    ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
    rel="${file#"$moddir"/}"
    if [ "$ext" = "gd" ]; then
        refs=$(sed 's/^[[:space:]]*#.*//' "$file" | grep -oE "res://[^\"'<>),;[:space:]]+" || true)
    else
        refs=$(grep -oE "res://[^\"'<>),;[:space:]]+" "$file" || true)
    fi
    [ -n "$refs" ] || continue
    while IFS= read -r ref; do
        [ -n "$ref" ] || continue
        case "$ref" in
            *%*|*{*|*\}*|*\**) continue ;;
        esac
        ref=$(printf '%s' "$ref" | sed 's/[.,:]$//')
        path=${ref#res://}
        checked=1
        exists=0
        case "$path" in
            mods-unpacked/*)
                rest=${path#mods-unpacked/}
                if [ "$(basename "$mods_root")" = "mods-unpacked" ]; then
                    target="$mods_root/$rest"
                    [ -e "$target" ] && exists=1
                elif [ -n "$project" ]; then
                    target="$project/mods-unpacked/$rest"
                    [ -e "$target" ] && exists=1
                else
                    checked=0
                fi
                ;;
            .import/*)
                name=${path#.import/}
                if [ -n "$project" ] && [ -f "$project/.import/$name" ]; then
                    exists=1
                elif [ -n "$staging" ] && [ -f "$staging/$name" ]; then
                    exists=1
                elif [ -z "$project" ] && [ -z "$staging" ]; then
                    checked=0
                fi
                ;;
            *)
                if [ -n "$project" ]; then
                    target="$project/$path"
                    [ -e "$target" ] && exists=1
                else
                    checked=0
                fi
                ;;
        esac
        if [ "$checked" -eq 1 ]; then
            checked_refs=$((checked_refs + 1))
            if [ "$exists" -eq 0 ]; then
                printf '%s|%s\n' "$ref" "$rel" >> "$missing_file"
            fi
        fi
    done < <(printf '%s\n' "$refs")
done < <(find "$moddir" -type f \( -name '*.gd' -o -name '*.tscn' -o -name '*.tres' -o -name '*.import' -o -name '*.gdshader' \) -print0 2>/dev/null)

missing_count=0
if [ -s "$missing_file" ]; then
    missing_count=$(awk -F'|' '!seen[$1]++{n++} END{print n+0}' "$missing_file")
    awk -F'|' '!seen[$1]++ { print "  ERROR missing res:// target: " $1 " (referenced in " $2 ")" }' "$missing_file"
fi

asset_errors=0
while IFS= read -r -d '' file; do
    ext="${file##*.}"
    ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
    case "$ext" in
        png|jpg|jpeg|webp|svg|ogg|wav|mp3|ttf|otf|glb|gltf|obj|dae|csv) ;;
        *) continue ;;
    esac
    if [ ! -f "$file.import" ]; then
        rel="${file#"$moddir"/}"
        if [ "$ext" = "csv" ]; then
            echo "  ERROR translation CSV has not been imported (missing $(basename "$file").import): $rel"
        else
            echo "  ERROR asset has not been imported (missing $(basename "$file").import): $rel"
        fi
        asset_errors=$((asset_errors + 1))
    fi
done < <(find "$moddir" -type f -print0 2>/dev/null)

echo "  res:// references checked: $checked_refs"
total_errors=$((missing_count + asset_errors))
warnings=0
[ -z "$project" ] && warnings=1
if [ "$total_errors" -gt 0 ]; then
    echo
    echo "FAIL - $total_errors error(s), $warnings warning(s)"
    exit 1
fi
echo
echo "PASS - mod checks clean ($warnings warning(s))"
exit 0
