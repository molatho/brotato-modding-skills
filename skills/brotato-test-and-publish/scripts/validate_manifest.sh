#!/usr/bin/env bash
# validate_manifest.sh - Bash / POSIX-tools validator for Brotato mod manifests.
# Equivalent to validate_manifest.py and validate_manifest.ps1.
# Needs only bash and standard grep/sed/tr. A JSON parser, if present
# (python3, python, node or jq), is used opportunistically to check JSON syntax.
#
# Usage:
#   bash validate_manifest.sh <mod-folder | path/to/manifest.json>
#
# Exit code 0 = valid (warnings allowed), 1 = errors, 2 = usage/IO problem.

set -u

if [ "$#" -ne 1 ]; then
    echo "Usage: bash validate_manifest.sh <mod-folder | path/to/manifest.json>"
    exit 2
fi

target=$1

if [ -f "$target" ] && [ "$(basename -- "$target")" = "manifest.json" ]; then
    manifest=$target
    moddir=$(dirname -- "$target")
elif [ -d "$target" ]; then
    moddir=$target
    manifest="$target/manifest.json"
else
    echo "ERROR: not a file or directory: $target"
    exit 2
fi

if [ ! -f "$manifest" ]; then
    echo "ERROR: missing manifest.json at $manifest"
    exit 1
fi

errors=0
warnings=0
err()  { echo "  ERROR $1"; errors=$((errors + 1)); }
warn() { echo "  WARN  $1"; warnings=$((warnings + 1)); }

# --- JSON syntax check, only if a parser is available -----------------------
if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8-sig"))' "$manifest" >/dev/null 2>&1 \
        || { echo "ERROR: manifest.json is not valid JSON"; exit 1; }
elif command -v python >/dev/null 2>&1; then
    python -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8-sig"))' "$manifest" >/dev/null 2>&1 \
        || { echo "ERROR: manifest.json is not valid JSON"; exit 1; }
elif command -v node >/dev/null 2>&1; then
    node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$manifest" >/dev/null 2>&1 \
        || { echo "ERROR: manifest.json is not valid JSON"; exit 1; }
elif command -v jq >/dev/null 2>&1; then
    jq empty "$manifest" >/dev/null 2>&1 \
        || { echo "ERROR: manifest.json is not valid JSON"; exit 1; }
else
    warn "no JSON parser (python3/python/node/jq) found; skipping JSON syntax validation"
fi

# Flatten to a single whitespace-free line. Fine for the fields we inspect
# (identity strings and id arrays); descriptions are not compared.
flat=$(tr -d '\r\n\t ' < "$manifest")

has_prop() {
    printf '%s' "$flat" | grep -F -q "\"$1\":"
}

# First string value of "key"; prints nothing if absent/not a string.
get_str() {
    local raw prefix val
    raw=$(printf '%s' "$flat" | grep -o "\"$1\":\"[^\"]*\"" | head -n 1)
    [ -n "$raw" ] || return 0
    prefix="\"$1\":\""
    val=${raw#"$prefix"}
    val=${val%\"}
    printf '%s' "$val"
}

# One id per line from the first "key":[...] array.
get_array() {
    local raw inside
    raw=$(printf '%s' "$flat" | grep -o "\"$1\":\[[^]]*\]" | head -n 1)
    [ -n "$raw" ] || return 0
    inside=${raw#*\[}
    inside=${inside%\]*}
    printf '%s' "$inside" | grep -o '"[^"]*"' | sed 's/^"//; s/"$//'
}

NAME_RE='^[a-zA-Z0-9_]{3,}$'
SEMVER_RE='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'

ID_REASON=""
validate_id() {
    local id=$1
    ID_REASON=""
    if [ -z "$id" ]; then
        ID_REASON="mod id is empty"
        return 1
    fi
    local nohyphen=${id//-/}
    local dashes=$(( ${#id} - ${#nohyphen} ))
    if [ "$dashes" -ne 1 ]; then
        ID_REASON="expected exactly one hyphen, got $dashes"
        return 1
    fi
    if [ "${#id}" -lt 7 ]; then
        ID_REASON="too short (${#id} chars, need >= 7)"
        return 1
    fi
    local id_namespace=${id%%-*}
    local id_name=${id#*-}
    if ! [[ "$id_namespace" =~ $NAME_RE ]]; then
        ID_REASON="invalid namespace '$id_namespace'"
        return 1
    fi
    if ! [[ "$id_name" =~ $NAME_RE ]]; then
        ID_REASON="invalid name '$id_name'"
        return 1
    fi
    return 0
}

echo "Validating $(basename -- "$moddir")  ($manifest)"

# --- required root keys ------------------------------------------------------
for key in name namespace version_number website_url description dependencies extra; do
    if ! has_prop "$key"; then
        err "missing required root key: $key"
    fi
done

# --- name / namespace / version ---------------------------------------------
name=$(get_str name)
namespace=$(get_str namespace)
if ! [[ "$name" =~ $NAME_RE ]]; then
    err "name must be a string matching ^[a-zA-Z0-9_]{3,}$ (letters, digits, underscore; >= 3 chars); got '$name'"
fi
if ! [[ "$namespace" =~ $NAME_RE ]]; then
    err "namespace must be a string matching ^[a-zA-Z0-9_]{3,}$ (letters, digits, underscore; >= 3 chars); got '$namespace'"
fi

version=$(get_str version_number)
if ! [[ "$version" =~ $SEMVER_RE ]]; then
    err "version_number must be strict semver x.y.z; got '$version'"
elif [ "${#version}" -gt 16 ]; then
    err "version_number must be <= 16 chars; got ${#version}"
fi

# --- extra.godot -------------------------------------------------------------
if ! printf '%s' "$flat" | grep -F -q '"godot":{'; then
    err "missing extra.godot object"
fi
for key in authors compatible_mod_loader_version compatible_game_version; do
    if ! has_prop "$key"; then
        err "missing required extra.godot key: $key"
    fi
done

if printf '%s' "$flat" | grep -F -q '"compatible_mod_loader_version":"'; then
    warn "compatible_mod_loader_version is a single string; the array form is required in ModLoader 6.x"
else
    while IFS= read -r v; do
        [ -n "$v" ] || continue
        if ! [[ "$v" =~ $SEMVER_RE ]]; then
            err "compatible_mod_loader_version entry is not semver: '$v'"
        fi
    done <<< "$(get_array compatible_mod_loader_version)"
fi

# --- mod id and directory name ----------------------------------------------
mod_id=""
if [ -n "$name" ] && [ -n "$namespace" ]; then
    mod_id="$namespace-$name"
    if ! validate_id "$mod_id"; then
        err "derived mod id '$mod_id' is invalid: $ID_REASON"
    else
        dir_name=$(basename -- "$moddir")
        if [ "$dir_name" != "$mod_id" ]; then
            err "mod directory name '$dir_name' does not match namespace-name '$mod_id'"
        fi
    fi
fi

# --- relationship arrays -----------------------------------------------------
deps=$(get_array dependencies)
opt=$(get_array optional_dependencies)
inc=$(get_array incompatibilities)
lb=$(get_array load_before)

check_list() {
    local field=$1 list=$2 id
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        if ! validate_id "$id"; then
            err "$field entry '$id' is invalid: $ID_REASON"
        fi
        if [ -n "$mod_id" ] && [ "$id" = "$mod_id" ]; then
            err "$field lists the mod's own id ($mod_id)"
        fi
    done <<< "$list"
}
check_list dependencies "$deps"
check_list optional_dependencies "$opt"
check_list incompatibilities "$inc"
check_list load_before "$lb"

check_overlap() {
    local a=$1 b=$2 na=$3 nb=$4 id seen=" "
    [ -n "$a" ] && [ -n "$b" ] || return 0
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        case "$seen" in *" $id "*) continue ;; esac
        seen="$seen$id "
        if printf '%s\n' "$b" | grep -F -x -q -- "$id"; then
            err "ids present in both $na and $nb: $id"
        fi
    done <<< "$a"
}
check_overlap "$deps" "$inc" dependencies incompatibilities
check_overlap "$opt" "$deps" optional_dependencies dependencies
check_overlap "$opt" "$inc" optional_dependencies incompatibilities
check_overlap "$lb" "$deps" load_before dependencies
check_overlap "$lb" "$opt" load_before optional_dependencies
check_overlap "$lb" "$inc" load_before incompatibilities

# --- required files ----------------------------------------------------------
if [ ! -f "$moddir/mod_main.gd" ]; then
    err "missing required file: mod_main.gd (must sit next to manifest.json)"
elif ! grep -Eq '^[[:space:]]*extends[[:space:]]+Node([[:space:]]|$)' "$moddir/mod_main.gd"; then
    warn "mod_main.gd does not declare \"extends Node\""
fi

# --- optional, informative ----------------------------------------------------
if has_prop website_url && [ -z "$(get_str website_url)" ]; then
    warn "website_url is empty (allowed, but must be present)"
fi
if has_prop description && [ -z "$(get_str description)" ]; then
    warn "description is empty"
fi

if [ "$errors" -gt 0 ]; then
    echo ""
    echo "FAIL - $errors error(s), $warnings warning(s)"
    exit 1
fi
echo ""
echo "PASS - manifest and required files look valid ($warnings warning(s))"
exit 0
