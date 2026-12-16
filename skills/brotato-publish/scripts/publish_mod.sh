#!/usr/bin/env bash
# Prepare and publish a built Brotato mod to the Steam Workshop.
#
# Usage:
#   bash publish_mod.sh <mod-folder> [--workspace ROOT] [--zip ZIP]
#                       [--preview IMAGE] [--visibility VALUE] [--tags CSV]
#                       [--workshop-id ID] [--new] [--upload]
#                       [--workshop-page] [--record ID] [--godot PATH] [--timeout SECONDS]
#
# Modes:
#   (default)     validate and print the planned upload (no side effects)
#   --upload      upload/update through a command-line GodotSteam uploader
#   --workshop-page  scaffold docs/mods/<ModId>/WORKSHOP.md and exit
#   --record ID   record an item id after an upload done elsewhere
#
# Bookkeeping is stored in <mod-folder>/.brotato-publish.json. The helper uses
# the same Steam Workshop APIs as GodotWorkshopUtility.exe, but runs headless
# through the pinned GodotSteam executable. Steam must be running and logged in.
# Existing Workshop titles are preserved; the mod id is used only for new items
# or an empty title.
# Exit codes: 0 success, 1 validation/publish failure, 2 usage/IO error.

set -u

APP_ID="1942280"
METADATA_FILE=".brotato-publish.json"
DEFAULT_TIMEOUT=120

usage() {
    cat <<'EOF'
Usage: bash publish_mod.sh <mod-folder> [--workspace ROOT] [--zip ZIP]
                           [--preview IMAGE] [--visibility public|friends|private|unlisted]
                           [--tags CSV] [--workshop-id ID] [--new] [--upload]
                           [--workshop-page] [--record ID] [--godot PATH] [--timeout SECONDS]

Modes:
  (default)     validate and print the planned upload (no side effects)
  --upload      upload/update through Steam
  --workshop-page  scaffold docs/mods/<ModId>/WORKSHOP.md and exit
  --record ID   record an existing Workshop item id and exit

Bookkeeping: <mod-folder>/.brotato-publish.json
Exit codes: 0 success, 1 validation/publish failure, 2 usage/IO error.
EOF
}

mod_arg=""
workspace_arg=""
zip_arg=""
preview_arg=""
visibility_arg=""
tags_arg=""
workshop_id_arg=""
new_flag=0
upload_flag=0
workshop_page_flag=0
record_arg=""
record_given=0
godot_arg=""
timeout=120
preview_given=0
visibility_given=0
tags_given=0
workshop_id_given=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --workspace) [ "$#" -ge 2 ] || { echo "ERROR: --workspace needs a folder"; exit 2; }; workspace_arg="$2"; shift 2 ;;
        --workspace=*) workspace_arg="${1#*=}"; shift ;;
        --zip) [ "$#" -ge 2 ] || { echo "ERROR: --zip needs a file"; exit 2; }; zip_arg="$2"; shift 2 ;;
        --zip=*) zip_arg="${1#*=}"; shift ;;
        --preview) [ "$#" -ge 2 ] || { echo "ERROR: --preview needs a file"; exit 2; }; preview_arg="$2"; preview_given=1; shift 2 ;;
        --preview=*) preview_arg="${1#*=}"; preview_given=1; shift ;;
        --visibility) [ "$#" -ge 2 ] || { echo "ERROR: --visibility needs a value"; exit 2; }; visibility_arg="$2"; visibility_given=1; shift 2 ;;
        --visibility=*) visibility_arg="${1#*=}"; visibility_given=1; shift ;;
        --tags) [ "$#" -ge 2 ] || { echo "ERROR: --tags needs a CSV"; exit 2; }; tags_arg="$2"; tags_given=1; shift 2 ;;
        --tags=*) tags_arg="${1#*=}"; tags_given=1; shift ;;
        --workshop-id) [ "$#" -ge 2 ] || { echo "ERROR: --workshop-id needs an id"; exit 2; }; workshop_id_arg="$2"; workshop_id_given=1; shift 2 ;;
        --workshop-id=*) workshop_id_arg="${1#*=}"; workshop_id_given=1; shift ;;
        --new) new_flag=1; shift ;;
        --upload) upload_flag=1; shift ;;
        --workshop-page|--page) workshop_page_flag=1; shift ;;
        --record) [ "$#" -ge 2 ] || { echo "ERROR: --record needs an id"; exit 2; }; record_arg="$2"; record_given=1; shift 2 ;;
        --record=*) record_arg="${1#*=}"; record_given=1; shift ;;
        --godot) [ "$#" -ge 2 ] || { echo "ERROR: --godot needs a path"; exit 2; }; godot_arg="$2"; shift 2 ;;
        --godot=*) godot_arg="${1#*=}"; shift ;;
        --timeout) [ "$#" -ge 2 ] || { echo "ERROR: --timeout needs seconds"; exit 2; }; timeout="$2"; shift 2 ;;
        --timeout=*) timeout="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "ERROR: unknown option: $1"; exit 2 ;;
        *)
            if [ -n "$mod_arg" ]; then echo "ERROR: unexpected argument: $1"; exit 2; fi
            mod_arg="$1"; shift ;;
    esac
done

if [ -z "$mod_arg" ]; then usage; exit 2; fi
case "$timeout" in
    ''|*[!0-9]*) echo "ERROR: --timeout must be a positive integer"; exit 2 ;;
esac
if [ "$timeout" -lt 1 ]; then echo "ERROR: --timeout must be at least 1"; exit 2; fi

json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

normalize_id() {
    local value="$1"
    case "$value" in
        ''|*[!0-9]*) return 1 ;;
    esac
    value=$(printf '%s' "$value" | sed 's/^0*//')
    [ -n "$value" ] || return 1
    printf '%s' "$value"
}

split_tags_csv() {
    local value="$1" part
    SPLIT_TAGS=()
    local IFS=','
    for part in $value; do
        part=$(printf '%s' "$part" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
        [ -n "$part" ] && SPLIT_TAGS+=("$part")
    done
}

find_workspace_root() {
    local dir="$1" override="$2" candidate i parent
    if [ -n "$override" ]; then
        if [ ! -d "$override" ]; then
            echo "ERROR: workspace root does not exist: $override" >&2
            return 1
        fi
        (cd "$override" && pwd)
        return 0
    fi
    candidate="$dir"
    for i in 1 2 3 4; do
        candidate=$(dirname "$candidate")
        if [ -f "$candidate/.brotato.json" ]; then
            echo "$candidate"
            return 0
        fi
    done
    parent=$(dirname "$dir")
    if [ "$(basename "$parent")" = "mods-unpacked" ]; then
        dirname "$parent"
    else
        echo "$parent"
    fi
}

find_godot_path() {
    local workspace="$1" override="$2" candidate
    if [ -n "$override" ]; then
        if [ -f "$override" ]; then
            local dir
            dir=$(cd "$(dirname "$override")" && pwd) || return 1
            printf '%s/%s' "$dir" "$(basename "$override")"
            return 0
        fi
        return 1
    fi
    if [ -d "$workspace/.tools/godotsteam" ]; then
        candidate=$(find "$workspace/.tools/godotsteam" -type f -name '*editor*.exe' 2>/dev/null | sort | head -n 1)
        if [ -z "$candidate" ]; then
            candidate=$(find "$workspace/.tools/godotsteam" -type f -name '*editor*' 2>/dev/null | sort | head -n 1)
        fi
        if [ -n "$candidate" ]; then
            printf '%s' "$candidate"
            return 0
        fi
    fi
    return 1
}

validate_preview_path() {
    local workspace="$1" value="$2" path ext size dir
    PREVIEW_PATH=""
    [ -n "$value" ] || return 0
    path="$value"
    case "$path" in
        /*) ;;
        *) path="$workspace/$path" ;;
    esac
    if [ ! -f "$path" ]; then
        echo "ERROR: preview image not found: $path"
        return 1
    fi
    ext="${path##*.}"
    ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
    case "$ext" in
        png|jpg|jpeg) ;;
        *) echo "ERROR: preview image must be .png, .jpg or .jpeg: $path"; return 1 ;;
    esac
    size=$(wc -c < "$path" | tr -d ' ')
    if [ "$size" -le 0 ]; then echo "ERROR: preview image is empty: $path"; return 1; fi
    if [ "$size" -gt 1000000 ]; then echo "ERROR: preview image is larger than 1 MB: $path"; return 1; fi
    dir=$(cd "$(dirname "$path")" && pwd) || return 1
    PREVIEW_PATH="$dir/$(basename "$path")"
    return 0
}

load_metadata() {
    META_WORKSHOP_ID=""
    META_PREVIEW=""
    META_VISIBILITY=""
    META_TAG_ITEMS=()
    META_LAST_VERSION=""
    META_LAST_AT=""
    META_LAST_ZIP=""
    [ -f "$METADATA_PATH" ] || return 0

    if command -v python3 >/dev/null 2>&1; then
        local out
        if ! out=$(python3 - "$METADATA_PATH" <<'PY'
import json, sys

path = sys.argv[1]
try:
    with open(path, encoding="utf-8-sig") as f:
        data = json.load(f)
except Exception as exc:
    print("ERROR: cannot read %s: %s" % (path, exc), file=sys.stderr)
    sys.exit(1)
if not isinstance(data, dict):
    print("ERROR: %s must contain a JSON object" % path, file=sys.stderr)
    sys.exit(1)

def get_string(key):
    value = data.get(key, "")
    if value is None:
        return ""
    if key == "workshop_id" and isinstance(value, int) and not isinstance(value, bool):
        return str(value)
    if not isinstance(value, str):
        print("ERROR: metadata %s must be a string" % key, file=sys.stderr)
        sys.exit(1)
    return value

tags = data.get("tags", [])
if tags is None:
    tags = []
if not isinstance(tags, list) or not all(isinstance(item, str) for item in tags):
    print("ERROR: metadata tags must be an array of strings", file=sys.stderr)
    sys.exit(1)
print(get_string("workshop_id"))
print(get_string("preview"))
print(get_string("visibility"))
print("|".join(item.strip() for item in tags if item.strip()))
print(get_string("last_published_version"))
print(get_string("last_published_at"))
print(get_string("last_published_zip"))
PY
        ); then
            return 1
        fi
        META_WORKSHOP_ID=$(printf '%s\n' "$out" | sed -n '1p')
        META_PREVIEW=$(printf '%s\n' "$out" | sed -n '2p')
        META_VISIBILITY=$(printf '%s\n' "$out" | sed -n '3p')
        local tag_line
        tag_line=$(printf '%s\n' "$out" | sed -n '4p')
        META_LAST_VERSION=$(printf '%s\n' "$out" | sed -n '5p')
        META_LAST_AT=$(printf '%s\n' "$out" | sed -n '6p')
        META_LAST_ZIP=$(printf '%s\n' "$out" | sed -n '7p')
        if [ -n "$tag_line" ]; then
            local IFS='|'
            read -r -a META_TAG_ITEMS <<< "$tag_line"
        fi
        return 0
    fi

    local flat
    flat=$(tr -d '\r\n\t' < "$METADATA_PATH" 2>/dev/null) || flat=""
    if [ -z "$flat" ]; then
        echo "ERROR: cannot read $METADATA_PATH"
        return 1
    fi
    case "$flat" in
        \{*\})
            ;;
        *)
            echo "ERROR: $METADATA_PATH must contain a JSON object"
            return 1
            ;;
    esac
    local raw_id
    raw_id=$(printf '%s' "$flat" | grep -o '"workshop_id"[[:space:]]*:[[:space:]]*[^,}]*' | head -n 1 | sed 's/^[^:]*:[[:space:]]*//; s/^"//; s/"$//')
    META_WORKSHOP_ID="$raw_id"
    local field value
    for field in preview visibility last_published_version last_published_at last_published_zip; do
        value=$(printf '%s' "$flat" | grep -o "\"$field\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
        case "$field" in
            preview) META_PREVIEW="$value" ;;
            visibility) META_VISIBILITY="$value" ;;
            last_published_version) META_LAST_VERSION="$value" ;;
            last_published_at) META_LAST_AT="$value" ;;
            last_published_zip) META_LAST_ZIP="$value" ;;
        esac
    done
    local tags
    tags=$(printf '%s' "$flat" | grep -o '"tags"[[:space:]]*:[[:space:]]*\[[^]]*\]' | head -n 1 | sed 's/^[^:]*:[[:space:]]*\[//; s/\]$//' || true)
    if [ -n "$tags" ]; then
        local tag
        while IFS= read -r tag; do
            tag=$(printf '%s' "$tag" | sed 's/^"//; s/"$//')
            [ -n "$tag" ] && META_TAG_ITEMS+=("$tag")
        done < <(printf '%s\n' "$tags" | grep -o '"[^"]*"')
    fi
    return 0
}

write_metadata() {
    local tags_json="[]" first=1 tag escaped
    if [ "${#META_TAG_ITEMS[@]}" -gt 0 ]; then
        tags_json="["
        for tag in "${META_TAG_ITEMS[@]}"; do
            escaped=$(json_escape "$tag")
            if [ "$first" -eq 1 ]; then
                first=0
            else
                tags_json+=", "
            fi
            tags_json+="\"$escaped\""
        done
        tags_json+="]"
    fi
    {
        printf '{\n'
        printf '  "workshop_id": "%s",\n' "$(json_escape "$META_WORKSHOP_ID")"
        printf '  "preview": "%s",\n' "$(json_escape "$META_PREVIEW")"
        printf '  "visibility": "%s",\n' "$(json_escape "$META_VISIBILITY")"
        printf '  "tags": %s,\n' "$tags_json"
        printf '  "last_published_version": "%s",\n' "$(json_escape "$META_LAST_VERSION")"
        printf '  "last_published_at": "%s",\n' "$(json_escape "$META_LAST_AT")"
        printf '  "last_published_zip": "%s"\n' "$(json_escape "$META_LAST_ZIP")"
        printf '}\n'
    } > "$METADATA_PATH" || { echo "ERROR: cannot write $METADATA_PATH"; return 2; }
    return 0
}

write_uploader_config() {
    local config_path="$1" result_path="$2" new_json visibility_json tags_json first escaped visibility_number
    if [ "$new_flag" -eq 1 ]; then new_json="true"; else new_json="false"; fi
    if [ -n "$VISIBILITY_VALUE" ]; then
        case "$VISIBILITY_VALUE" in
            public) visibility_number=0 ;;
            friends) visibility_number=1 ;;
            private) visibility_number=2 ;;
            unlisted) visibility_number=3 ;;
        esac
        visibility_json="$visibility_number"
    else
        visibility_json="null"
    fi
    tags_json="[]"
    if [ "${#META_TAG_ITEMS[@]}" -gt 0 ]; then
        tags_json="["
        first=1
        for tag in "${META_TAG_ITEMS[@]}"; do
            escaped=$(json_escape "$tag")
            if [ "$first" -eq 1 ]; then first=0; else tags_json+=", "; fi
            tags_json+="\"$escaped\""
        done
        tags_json+="]"
    fi
    cat > "$config_path" <<EOF
{
  "action": "upload",
  "app_id": $APP_ID,
  "new_item": $new_json,
  "workshop_id": "$(json_escape "$EFFECTIVE_ID")",
  "content_folder": "$(json_escape "$ZIP_PATH")",
  "title": "$(json_escape "$MOD_ID")",
  "preview": "$(json_escape "$PREVIEW_PATH")",
  "visibility": $visibility_json,
  "tags": $tags_json,
  "result_path": "$(json_escape "$result_path")"
}
EOF
}

parse_result() {
    local result_path="$1" flat
    RESULT_OK=0
    RESULT_ID=""
    RESULT_CODE=""
    RESULT_TOS=0
    RESULT_TITLE_PRESERVED=0
    RESULT_MESSAGE=""
    [ -f "$result_path" ] || return 1
    flat=$(tr -d '\r\n\t' < "$result_path" 2>/dev/null) || flat=""
    [ -n "$flat" ] || return 1
    if grep -qE '"ok"[[:space:]]*:[[:space:]]*true' "$result_path" 2>/dev/null; then RESULT_OK=1; fi
    if grep -qE '"needs_tos"[[:space:]]*:[[:space:]]*true' "$result_path" 2>/dev/null; then RESULT_TOS=1; fi
    if grep -qE '"title_preserved"[[:space:]]*:[[:space:]]*true' "$result_path" 2>/dev/null; then RESULT_TITLE_PRESERVED=1; fi
    RESULT_ID=$(printf '%s' "$flat" | grep -o '"workshop_id"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
    RESULT_CODE=$(printf '%s' "$flat" | grep -o '"result"[[:space:]]*:[[:space:]]*[0-9]*' | head -n 1 | sed 's/^[^:]*:[[:space:]]*//')
    RESULT_MESSAGE=$(printf '%s' "$flat" | grep -o '"message"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
    return 0
}

write_workshop_page() {
    local page="$1" dependencies="$2" optional_dependencies="$3" description="$4" tags_text="$5"
    local workshop_text preview_text visibility_text
    if [ -n "$META_WORKSHOP_ID" ]; then workshop_text="$META_WORKSHOP_ID"; else workshop_text="(not set)"; fi
    if [ -n "$META_PREVIEW" ]; then preview_text="$META_PREVIEW"; else preview_text="(none)"; fi
    if [ -n "$META_VISIBILITY" ]; then visibility_text="$META_VISIBILITY"; else visibility_text="(leave unchanged)"; fi
    {
        printf '# Workshop page - %s\n\n' "$MOD_ID"
        printf '%s\n' 'This file is a local copy/checklist for the Steam Workshop page. publish_mod does not'
        printf '%s\n' 'parse or upload it. Use it to keep the page description, change notes, and dependency'
        printf '%s\n' 'list ready while the helper uploads the zip, preview, tags, visibility, and title.'
        printf '\n%s\n\n' '## Helper-managed fields'
        printf -- '- Workshop item: %s\n' "$workshop_text"
        printf -- '- Preview: %s\n' "$preview_text"
        printf -- '- Visibility: %s\n' "$visibility_text"
        printf -- '- Tags: %s\n' "$tags_text"
        printf -- '- Manifest version: %s\n\n' "$version"
        printf '%s\n' 'The title is set to the mod id only when creating an item or when the Workshop title'
        printf '%s\n\n' 'is empty. If a title already exists on the Workshop page, uploads retain it.'
        printf '%s\n\n' '## Manual page fields'
        printf '%s\n\n' '### Title'
        printf 'Suggested title / mod id: %s\n\n' "$MOD_ID"
        printf '%s\n\n' 'If you set a custom title on the Steam Workshop page, the helper preserves it.'
        printf '%s\n\n' '### Description'
        printf 'Manifest description: %s\n\n' "$description"
        printf '%s\n\n' '<!-- Paste or write the Workshop page description here. -->'
        printf '%s\n\n' '### Required dependencies'
        printf 'Declared in manifest.json: %s\n' "$dependencies"
        printf 'Optional dependencies: %s\n\n' "$optional_dependencies"
        printf '%s\n\n' 'Dependencies are not bundled in the zip; list/subscribe them on the Steam Workshop page.'
        printf '%s\n\n' '### Change notes'
        printf '%s\n\n' '<!-- Paste the change notes for the next published update here. -->'
        printf '%s\n\n' '### Screenshots and additional images'
        printf '%s\n\n' '<!-- Add screenshots or extra images on the Workshop page. -->'
        printf '%s\n\n' '## Upload checklist'
        printf '%s\n' '- [ ] Description matches this copy'
        printf '%s\n' '- [ ] Change notes written'
        printf '%s\n' '- [ ] Required dependencies listed on the Workshop page'
        printf '%s\n' '- [ ] Preview, tags, and visibility set in .brotato-publish.json'
        printf '%s\n' '- [ ] Title checked; leave it blank/unchanged to let the helper use the mod id'
    } > "$page"
}

run_uploader() {
    local godot="$1"
    local stage="$2"
    local config_path="$stage/config.json"
    local result_path="$stage/result.json"
    local log_path="$stage/uploader.log"
    local pid timed_out=0 start elapsed
    : > "$log_path" || { echo "ERROR: cannot write $log_path"; return 2; }
    rm -f "$result_path"
    write_uploader_config "$config_path" "$result_path" || return 2
    (
        cd "$stage" || exit 2
        exec env BROTATO_PUBLISH_CONFIG="$config_path" "$godot" --path "$stage" --no-window
    ) > "$log_path" 2>&1 &
    pid=$!
    start=$SECONDS
    while kill -0 "$pid" 2>/dev/null; do
        elapsed=$((SECONDS - start))
        if [ "$elapsed" -ge "$timeout" ]; then
            timed_out=1
            kill "$pid" 2>/dev/null || true
            sleep 1
            kill -9 "$pid" 2>/dev/null || true
            break
        fi
        sleep 0.2
    done
    wait "$pid" 2>/dev/null
    if [ "$timed_out" -eq 1 ]; then
        echo "ERROR: uploader timed out after $timeout seconds"
        return 1
    fi
    if [ ! -f "$result_path" ]; then
        echo "ERROR: uploader wrote no result"
        tail -n 20 "$log_path" 2>/dev/null | sed 's/^/  /'
        return 1
    fi
    return 0
}

if [ ! -e "$mod_arg" ]; then
    echo "ERROR: does not exist: $mod_arg"
    exit 2
fi
if [ -f "$mod_arg" ]; then
    if [ "$(basename "$mod_arg")" != "manifest.json" ]; then
        echo "ERROR: not a directory: $mod_arg"
        exit 2
    fi
    MOD_DIR=$(cd "$(dirname "$mod_arg")" && pwd) || exit 2
else
    if [ ! -d "$mod_arg" ]; then
        echo "ERROR: not a directory: $mod_arg"
        exit 2
    fi
    MOD_DIR=$(cd "$mod_arg" && pwd) || exit 2
fi
if [ ! -f "$MOD_DIR/manifest.json" ]; then
    echo "ERROR: manifest.json not found in $MOD_DIR"
    exit 1
fi
manifest_flat=$(tr -d '\r\n\t ' < "$MOD_DIR/manifest.json" 2>/dev/null) || manifest_flat=""
namespace=$(printf '%s' "$manifest_flat" | grep -o '"namespace":"[^"]*"' | head -n 1 | sed 's/^"namespace":"//; s/"$//')
name=$(printf '%s' "$manifest_flat" | grep -o '"name":"[^"]*"' | head -n 1 | sed 's/^"name":"//; s/"$//')
version=$(printf '%s' "$manifest_flat" | grep -o '"version_number":"[^"]*"' | head -n 1 | sed 's/^"version_number":"//; s/"$//')
if [ -z "$namespace" ] || [ -z "$name" ] || [ -z "$version" ]; then
    echo "ERROR: manifest namespace, name and version_number must be strings"
    exit 1
fi
MOD_ID="$namespace-$name"
if [ "$(basename "$MOD_DIR")" != "$MOD_ID" ]; then
    echo "ERROR: mod folder name ($(basename "$MOD_DIR")) must equal manifest id ($MOD_ID)"
    exit 1
fi

WORKSPACE=$(find_workspace_root "$MOD_DIR" "$workspace_arg") || exit 2
if [ -z "$WORKSPACE" ] || [ ! -d "$WORKSPACE" ]; then
    echo "ERROR: workspace root does not exist: $WORKSPACE"
    exit 2
fi
METADATA_PATH="$MOD_DIR/$METADATA_FILE"
load_metadata || exit 1

if [ "$workshop_page_flag" -eq 1 ]; then
    if [ "$upload_flag" -eq 1 ] || [ "$record_given" -eq 1 ] || [ "$new_flag" -eq 1 ] || [ "$workshop_id_given" -eq 1 ] || [ "$preview_given" -eq 1 ] || [ "$visibility_given" -eq 1 ] || [ "$tags_given" -eq 1 ]; then
        echo "ERROR: --workshop-page cannot be combined with upload/record/new/workshop-id/preview/visibility/tags"
        exit 2
    fi
    page_path="$WORKSPACE/docs/mods/$MOD_ID/WORKSHOP.md"
    if [ -f "$page_path" ]; then
        echo "workshop page exists: $page_path; not overwritten"
        exit 0
    fi
    deps_json=$(printf '%s' "$manifest_flat" | grep -o '"dependencies":\[[^]]*\]' | head -n 1 || true)
    dependencies=$(printf '%s' "$deps_json" | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//' || true)
    [ -n "$dependencies" ] || dependencies="(none)"
    optional_json=$(printf '%s' "$manifest_flat" | grep -o '"optional_dependencies":\[[^]]*\]' | head -n 1 || true)
    optional_dependencies=$(printf '%s' "$optional_json" | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' | tr '\n' ',' | sed 's/,$//' || true)
    [ -n "$optional_dependencies" ] || optional_dependencies="(none)"
    description=$(grep -o '"description"[[:space:]]*:[[:space:]]*"[^"]*"' "$MOD_DIR/manifest.json" | head -n 1 | sed 's/^"description"[[:space:]]*:[[:space:]]*"//; s/"$//' || true)
    [ -n "$description" ] || description="(empty)"
    tags_text="(none)"
    if [ "${#META_TAG_ITEMS[@]}" -gt 0 ]; then
        tags_text=$(IFS=','; printf '%s' "${META_TAG_ITEMS[*]}" | sed 's/,/, /g')
    fi
    mkdir -p "$(dirname "$page_path")" || { echo "ERROR: cannot create ${page_path}"; exit 2; }
    if ! write_workshop_page "$page_path" "$dependencies" "$optional_dependencies" "$description" "$tags_text"; then
        echo "ERROR: cannot write $page_path"
        exit 2
    fi
    echo "created workshop page: $page_path"
    exit 0
fi

if [ "$record_given" -eq 1 ]; then
    if [ "$upload_flag" -eq 1 ] || [ "$new_flag" -eq 1 ] || { [ "$workshop_id_given" -eq 1 ] && [ -n "$workshop_id_arg" ]; }; then
        echo "ERROR: --record cannot be combined with --upload, --new, or --workshop-id"
        exit 2
    fi
    if ! RECORDED=$(normalize_id "$record_arg"); then
        echo "ERROR: --record needs a positive numeric Workshop item id"
        exit 1
    fi
    if [ "$preview_given" -eq 1 ]; then
        validate_preview_path "$WORKSPACE" "$preview_arg" || exit 1
        META_PREVIEW="$preview_arg"
    fi
    if [ "$visibility_given" -eq 1 ]; then
        VISIBILITY_VALUE=$(printf '%s' "$visibility_arg" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
        case "$VISIBILITY_VALUE" in
            ''|public|friends|private|unlisted) ;;
            *) echo "ERROR: --visibility must be public, friends, private, or unlisted"; exit 1 ;;
        esac
        META_VISIBILITY="$VISIBILITY_VALUE"
    fi
    if [ "$tags_given" -eq 1 ]; then
        split_tags_csv "$tags_arg"
        META_TAG_ITEMS=("${SPLIT_TAGS[@]}")
    fi
    META_WORKSHOP_ID="$RECORDED"
    write_metadata || exit 2
    echo "recorded workshop_id $RECORDED in $METADATA_PATH"
    exit 0
fi

if [ "$new_flag" -eq 1 ] && [ "$workshop_id_given" -eq 1 ] && [ -n "$workshop_id_arg" ]; then
    echo "ERROR: --new and --workshop-id are mutually exclusive"
    exit 2
fi

CURRENT_ID=""
if [ -n "$META_WORKSHOP_ID" ]; then
    if ! CURRENT_ID=$(normalize_id "$META_WORKSHOP_ID"); then
        echo "ERROR: metadata workshop_id is not a positive numeric id: $META_WORKSHOP_ID"
        exit 1
    fi
fi

if [ "$preview_given" -eq 1 ]; then PREVIEW_VALUE="$preview_arg"; else PREVIEW_VALUE="$META_PREVIEW"; fi
validate_preview_path "$WORKSPACE" "$PREVIEW_VALUE" || exit 1
if [ "$preview_given" -eq 1 ]; then META_PREVIEW="$preview_arg"; fi

if [ "$visibility_given" -eq 1 ]; then VISIBILITY_VALUE="$visibility_arg"; else VISIBILITY_VALUE="$META_VISIBILITY"; fi
VISIBILITY_VALUE=$(printf '%s' "$VISIBILITY_VALUE" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
case "$VISIBILITY_VALUE" in
    ''|public|friends|private|unlisted) ;;
    *) echo "ERROR: visibility must be public, friends, private, or unlisted: $VISIBILITY_VALUE"; exit 1 ;;
esac
if [ "$visibility_given" -eq 1 ]; then META_VISIBILITY="$VISIBILITY_VALUE"; fi

if [ "$tags_given" -eq 1 ]; then
    split_tags_csv "$tags_arg"
    META_TAG_ITEMS=("${SPLIT_TAGS[@]}")
fi

if [ "$new_flag" -eq 1 ]; then
    if [ -n "$CURRENT_ID" ]; then
        echo "ERROR: metadata already has workshop_id $CURRENT_ID; remove it to create a new item"
        exit 1
    fi
    EFFECTIVE_ID=""
else
    OVERRIDE_ID=""
    if [ "$workshop_id_given" -eq 1 ] && [ -n "$workshop_id_arg" ]; then
        if ! OVERRIDE_ID=$(normalize_id "$workshop_id_arg"); then
            echo "ERROR: --workshop-id needs a positive numeric id"
            exit 1
        fi
    fi
    if [ -n "$OVERRIDE_ID" ]; then EFFECTIVE_ID="$OVERRIDE_ID"; else EFFECTIVE_ID="$CURRENT_ID"; fi
fi

if [ "$upload_flag" -eq 1 ] && [ "$new_flag" -eq 0 ] && [ -z "$EFFECTIVE_ID" ]; then
    echo "ERROR: no workshop_id; use --new for a first upload or --record after an upload elsewhere"
    exit 1
fi

if [ -n "$zip_arg" ]; then ZIP_VALUE="$zip_arg"; else ZIP_VALUE="dist/$MOD_ID.zip"; fi
ZIP_VALUE=$(printf '%s' "$ZIP_VALUE" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
case "$ZIP_VALUE" in
    /*) ZIP_PATH="$ZIP_VALUE" ;;
    *) ZIP_PATH="$WORKSPACE/$ZIP_VALUE" ;;
esac
ZIP_DIR=$(cd "$(dirname "$ZIP_PATH")" 2>/dev/null && pwd) || {
    echo "ERROR: built zip not found: $ZIP_PATH"
    exit 1
}
ZIP_PATH="$ZIP_DIR/$(basename "$ZIP_PATH")"
if [ ! -f "$ZIP_PATH" ]; then
    echo "ERROR: built zip not found: $ZIP_PATH"
    echo "       Build it first with brotato-test-and-publish's build_mod."
    exit 1
fi
if [ "$(wc -c < "$ZIP_PATH" | tr -d ' ')" -le 0 ]; then
    echo "ERROR: built zip is empty: $ZIP_PATH"
    exit 1
fi
zip_ext="${ZIP_PATH##*.}"
zip_ext=$(printf '%s' "$zip_ext" | tr 'A-Z' 'a-z')
if [ "$zip_ext" != "zip" ]; then
    echo "ERROR: upload content must be a .zip: $ZIP_PATH"
    exit 1
fi

GODOT_PATH=$(find_godot_path "$WORKSPACE" "$godot_arg") || {
    echo "ERROR: GodotSteam editor not found; run the setup bootstrap or pass --godot"
    exit 2
}
SKILL_ROOT=$(cd "$(dirname "$0")/.." && pwd) || exit 2
UPLOADER_SOURCE="$SKILL_ROOT/references/examples/workshop_uploader"
if [ ! -f "$UPLOADER_SOURCE/project.godot" ] || [ ! -f "$UPLOADER_SOURCE/uploader.gd" ]; then
    echo "ERROR: uploader example project not found under $UPLOADER_SOURCE"
    exit 2
fi
STAGE="$WORKSPACE/.tools/publish-uploader"
rm -rf "$STAGE"
mkdir -p "$STAGE" || exit 2
cp -R "$UPLOADER_SOURCE/." "$STAGE/" || exit 2

echo "mod: $MOD_ID ($version)"
echo "zip: $ZIP_PATH"
if [ -n "$EFFECTIVE_ID" ]; then
    echo "workshop item: $EFFECTIVE_ID"
elif [ "$new_flag" -eq 1 ]; then
    echo "workshop item: (new item)"
else
    echo "workshop item: (not set; first upload needs --new)"
fi
if [ -n "$PREVIEW_PATH" ]; then echo "preview: $PREVIEW_PATH"; else echo "preview: (none)"; fi
if [ -n "$VISIBILITY_VALUE" ]; then echo "visibility: $VISIBILITY_VALUE"; else echo "visibility: (leave unchanged)"; fi
if [ "${#META_TAG_ITEMS[@]}" -gt 0 ]; then
    echo "tags: $(IFS=','; printf '%s' "${META_TAG_ITEMS[*]}" | sed 's/,/, /g')"
else
    echo "tags: (leave unchanged)"
fi
echo "title: $MOD_ID (sets only a new/empty title; existing Workshop title retained)"
if [ -f "$METADATA_PATH" ]; then echo "metadata: $METADATA_PATH (present)"; else echo "metadata: $METADATA_PATH (will be created on success)"; fi
echo "tool: $GODOT_PATH"
if [ "$upload_flag" -eq 0 ]; then
    echo "prepare only - add --upload to publish"
    exit 0
fi

run_uploader "$GODOT_PATH" "$STAGE"
upload_code=$?
if [ "$upload_code" -ne 0 ]; then
    exit "$upload_code"
fi
parse_result "$STAGE/result.json" || { echo "ERROR: cannot read uploader result"; exit 1; }
if ! RESULT_ID=$(normalize_id "$RESULT_ID"); then RESULT_ID=""; fi
if [ "$RESULT_OK" -eq 1 ]; then ok_text="True"; else ok_text="False"; fi
echo "steam result: ok=$ok_text result=$RESULT_CODE message=$RESULT_MESSAGE"
if [ "$RESULT_TITLE_PRESERVED" -eq 1 ]; then
    echo "title: existing Workshop title retained"
fi
if [ "$RESULT_TOS" -eq 1 ]; then
    echo "Steam requires the Workshop legal agreement. Accept it in Steam, then rerun."
fi
if [ -n "$RESULT_ID" ]; then echo "workshop_id: $RESULT_ID"; fi

if [ -n "$RESULT_ID" ]; then META_WORKSHOP_ID="$RESULT_ID"; fi
if [ "$RESULT_OK" -eq 1 ]; then
    if [ -z "$META_WORKSHOP_ID" ] && [ -n "$EFFECTIVE_ID" ]; then META_WORKSHOP_ID="$EFFECTIVE_ID"; fi
    META_LAST_VERSION="$version"
    META_LAST_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    META_LAST_ZIP="$ZIP_VALUE"
    if [ "$preview_given" -eq 1 ]; then META_PREVIEW="$preview_arg"; fi
    if [ "$visibility_given" -eq 1 ]; then META_VISIBILITY="$VISIBILITY_VALUE"; fi
    write_metadata || exit 2
    echo "published $MOD_ID $version"
    exit 0
fi
if [ -n "$RESULT_ID" ]; then
    if [ "$preview_given" -eq 1 ]; then META_PREVIEW="$preview_arg"; fi
    if [ "$visibility_given" -eq 1 ]; then META_VISIBILITY="$VISIBILITY_VALUE"; fi
    write_metadata || exit 2
    echo "publish failed; the new item id was recorded"
else
    echo "publish failed; no item id was recorded"
fi
exit 1
