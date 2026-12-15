#!/usr/bin/env bash
# workspace.sh - create and manage a Brotato modding workspace (standard layout).
# Uses bash and default tools (mkdir, ln, cp, grep, sed, sort, find).
#
# Usage:
#   bash workspace.sh init  [workspace-root] [--no-link]
#   bash workspace.sh link  [workspace-root]
#   bash workspace.sh sync  [workspace-root]
#   bash workspace.sh check [workspace-root]
#   bash workspace.sh stage-imports [workspace-root]
#   bash workspace.sh deps add <git-url> [workspace-root]
#   bash workspace.sh deps sync|link|list [workspace-root]
#   bash workspace.sh mods list [workspace-root]
#   bash workspace.sh mods new <Namespace> <Name> [workspace-root]
#
# Commands:
#   init           create dirs, .brotato.json, .gitignore entries and the editor link
#   link           (re)create .game/mods-unpacked -> ../mods-unpacked (symlink)
#   sync           fallback: copy mods-unpacked/ into .game/mods-unpacked/ (additive)
#   check          verify the layout
#   stage-imports  copy the import-cache files your mods need from .game/.import into .import
#   deps add       git-clone a dependency repository into .deps/, link its mod folders into
#                  mods-unpacked/, record the URL in .brotato.json ("deps" array)
#   deps sync      clone missing repos listed in .brotato.json and pull existing ones
#   deps link      (re)create links for clones already under .deps/
#   deps list      show listed repositories and linked dependency mods
#   mods list      show real (non-link) own mods with version, deps and recipe state
#   mods new       create a minimal own-mod shell (manifest, mod_main, playtest recipe, changelog)
#
# Standard layout (paths relative to root; default root = current directory):
#   .game/ .tools/ .deps/ .import/ mods-unpacked/ dist/ .brotato.json

set -u

DIR_GAME=".game"
DIR_TOOLS=".tools"
DIR_MODS="mods-unpacked"
DIR_IMPORT=".import"
DIR_DIST="dist"
DIR_DEPS=".deps"
MARKER=".brotato.json"
GITIGNORE_LINES=(".game/" ".tools/" ".import/" "dist/" ".deps/")
PLAYTEST_RECIPE=".brotato-playtest.json"
PUBLISH_METADATA=".brotato-publish.json"
DEFAULT_MOD_LOADER_VERSION="6.3.0"
DEFAULT_GAME_VERSION="1.2.0.6"

cmd=""
args=()
nolink=0
for arg in "$@"; do
    case "$arg" in
        --no-link)
            nolink=1
            ;;
        *)
            if [ -z "$cmd" ]; then
                cmd="$arg"
            else
                args+=("$arg")
            fi
            ;;
    esac
done

usage() {
    echo "Usage: bash workspace.sh init|link|sync|check|stage-imports [workspace-root] [--no-link]"
    echo "       bash workspace.sh deps add <git-url> [workspace-root]"
    echo "       bash workspace.sh deps sync|link|list [workspace-root]"
    echo "       bash workspace.sh mods list [workspace-root]"
    echo "       bash workspace.sh mods new <Namespace> <Name> [workspace-root]"
}

case "$cmd" in
    ""|help|-h|--help)
        usage
        exit 0
        ;;
esac

if [ "$cmd" != "deps" ] && [ "$cmd" != "mods" ]; then
    root="${args[0]:-$PWD}"
    if [ ! -d "$root" ]; then
        if [ "$cmd" = "init" ]; then
            mkdir -p -- "$root" || { echo "ERROR: cannot create $root"; exit 2; }
        else
            echo "ERROR: workspace root does not exist: $root"
            exit 2
        fi
    fi
    root=$(cd -- "$root" && pwd) || { echo "ERROR: cannot resolve $root"; exit 2; }
fi

write_marker() {
    local path="$root/$MARKER"
    if [ -e "$path" ]; then
        echo "exists (left as is)"
        return
    fi
    cat > "$path" <<'EOF'
{
  "layout": "standard",
  "paths": {
    "game": ".game",
    "tools": ".tools",
    "mods": "mods-unpacked",
    "import": ".import",
    "dist": "dist",
    "deps": ".deps"
  },
  "editor_mods": "link",
  "deps": []
}
EOF
    echo "created"
}

update_gitignore() {
    local path="$root/.gitignore"
    local line
    local missing=()
    for line in "${GITIGNORE_LINES[@]}"; do
        if ! grep -Fqx -- "$line" "$path" 2>/dev/null; then
            missing+=("$line")
        fi
    done
    if [ "${#missing[@]}" -eq 0 ]; then
        echo "already covers the generated folders"
        return
    fi
    if [ -s "$path" ]; then
        printf '\n# Brotato modding workspace (generated; see .brotato.json)\n' >> "$path"
    else
        printf '# Brotato modding workspace (generated; see .brotato.json)\n' > "$path"
    fi
    for line in "${missing[@]}"; do
        printf '%s\n' "$line" >> "$path"
    done
    echo "added ${missing[*]}"
}

make_link() {
    local link="$root/$DIR_GAME/mods-unpacked"
    local target="$root/$DIR_MODS"
    if [ -e "$link" ] || [ -L "$link" ]; then
        if [ -L "$link" ]; then
            echo "exists (link, left as is): $link"
        else
            echo "exists (directory, left as is): $link"
        fi
        return
    fi
    [ -d "$root/$DIR_GAME" ] || { echo "skipped: .game/ is missing"; return; }
    [ -d "$target" ] || { echo "skipped: mods-unpacked/ is missing"; return; }
    if ln -s "../$DIR_MODS" "$link" 2>/dev/null; then
        echo "created: $link -> ../$DIR_MODS"
    else
        echo "FAILED (use sync mode instead)"
    fi
}

sync_mods() {
    local src="$root/$DIR_MODS"
    local game="$root/$DIR_GAME"
    local dst="$root/$DIR_GAME/mods-unpacked"
    [ -d "$src" ] || { echo "skipped: mods-unpacked/ is missing"; return; }
    [ -d "$game" ] || { echo "skipped: .game/ is missing"; return; }
    if [ -L "$dst" ]; then
        echo "skipped: .game/mods-unpacked is a link (link mode is active)"
        return
    fi
    mkdir -p "$dst" || { echo "FAILED: cannot create $dst"; return; }
    if cp -R "$src"/. "$dst"/ 2>/dev/null; then
        echo "copied mods-unpacked/ -> .game/mods-unpacked/ (additive; stale files are kept)"
    else
        echo "FAILED: copy error"
    fi
}

stage_imports() {
    local mods="$root/$DIR_MODS"
    local game_cache="$root/$DIR_GAME/.import"
    local out="$root/$DIR_IMPORT"
    local game_mods="$root/$DIR_GAME/mods-unpacked"
    [ -d "$game_cache" ] || { echo "skipped: .game/.import/ is missing (open the project in Godot first)"; return; }
    mkdir -p "$out" || { echo "FAILED: cannot create $out"; return; }

    local gathered=""
    local dep_names=""
    if [ -d "$mods" ]; then
        local d name part
        for d in "$mods"/*/; do
            [ -d "$d" ] || continue
            name=$(basename "$d")
            if [ -L "${d%/}" ]; then
                dep_names="$dep_names $name"
                continue
            fi
            part=$(grep -rho 'res://\.import/[^"]*' "$d" --include='*.import' 2>/dev/null | sed 's#res://\.import/##' | sort -u)
            if [ -n "$part" ]; then
                gathered="$gathered
$part"
            fi
        done
    fi
    if [ -d "$game_mods" ] && [ ! -L "$game_mods" ]; then
        local d name from_game
        for d in "$game_mods"/*/; do
            [ -d "$d" ] || continue
            name=$(basename "$d")
            case " $dep_names " in
                *" $name "*) continue ;;
            esac
            from_game=$(grep -rho 'res://\.import/[^"]*' "$d" --include='*.import' 2>/dev/null | sed 's#res://\.import/##' | sort -u)
            if [ -n "$from_game" ]; then
                gathered="$gathered
$from_game"
            fi
        done
    fi
    gathered=$(printf '%s\n' "$gathered" | sed '/^$/d' | sort -u)

    local count=0
    local copied=0
    local missing=""
    local name
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        count=$((count + 1))
        if [ -f "$game_cache/$name" ]; then
            cp -f -- "$game_cache/$name" "$out/$name" && copied=$((copied + 1))
        else
            missing="$missing$name
"
        fi
    done <<< "$gathered"

    echo "import cache entries referenced by mod sidecars: $count"
    echo "copied to .import/: $copied"
    if [ -n "$missing" ]; then
        local mcount
        mcount=$(printf '%s\n' "$missing" | sed '/^$/d' | wc -l | tr -d ' ')
        echo "missing from .game/.import/: $mcount"
        printf '%s\n' "$missing" | sed '/^$/d' | head -n 10 | sed 's/^/  - /'
    fi
    if [ -z "$gathered" ]; then
        echo "note: no .import sidecars found under your mods - open the project in Godot first"
    fi
}

check_layout() {
    local failures=0
    local pair key rel
    for pair in "game:$DIR_GAME" "tools:$DIR_TOOLS" "mods:$DIR_MODS" "import:$DIR_IMPORT" "dist:$DIR_DIST" "deps:$DIR_DEPS"; do
        key=${pair%%:*}
        rel=${pair#*:}
        if [ -d "$root/$rel" ]; then
            printf '  %-6s %-15s %s\n' "$key" "$rel" "ok"
        else
            printf '  %-6s %-15s %s\n' "$key" "$rel" "MISSING"
            failures=$((failures + 1))
        fi
    done
    if [ -f "$root/$MARKER" ]; then
        printf '  %-6s %-15s %s\n' "marker" "$MARKER" "ok"
    else
        printf '  %-6s %-15s %s\n' "marker" "$MARKER" "MISSING"
        failures=$((failures + 1))
    fi

    local link="$root/$DIR_GAME/mods-unpacked"
    if [ -e "$link" ] || [ -L "$link" ]; then
        if [ -L "$link" ]; then
            echo "  editor mods (.game/mods-unpacked) ok (link)"
        else
            echo "  editor mods (.game/mods-unpacked) ok (directory)"
        fi
    else
        echo "  editor mods (.game/mods-unpacked) MISSING - run link or sync"
        failures=$((failures + 1))
    fi

    if [ -d "$root/$DIR_GAME" ]; then
        [ -f "$root/$DIR_GAME/project.godot" ] || echo "  warn: .game/project.godot not found (recover the project first)"
        [ -f "$root/$DIR_GAME/steam_data.json" ] || echo "  warn: .game/steam_data.json not found"
    fi

    if [ -f "$root/.gitignore" ]; then
        local absent=""
        local line
        for line in "${GITIGNORE_LINES[@]}"; do
            grep -Fqx -- "$line" "$root/.gitignore" || absent="$absent $line"
        done
        [ -z "$absent" ] || echo "  warn: .gitignore is missing:$absent"
    else
        echo "  warn: .gitignore is missing"
    fi

    if [ "$failures" -gt 0 ]; then
        echo
        echo "FAIL - $failures item(s) missing"
        return 1
    fi
    echo
    echo "OK - standard workspace layout"
    return 0
}

ensure_gitignore_line() {
    local file="$1"
    local line="$2"
    if [ ! -f "$file" ]; then
        printf '%s\n' "$line" > "$file"
        return
    fi
    grep -Fqx -- "$line" "$file" 2>/dev/null || printf '%s\n' "$line" >> "$file"
}

read_dep_urls() {
    local marker="$root/$MARKER"
    [ -f "$marker" ] || return 0
    local flat
    flat=$(tr -d '\r\n\t ' < "$marker")
    printf '%s' "$flat" | grep -o '"deps":\[[^]]*\]' | head -n 1 | sed 's/^"deps":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//'
}

add_dep_url() {
    local url="$1"
    local marker="$root/$MARKER"
    if [ ! -f "$marker" ]; then
        echo "ERROR: .brotato.json not found; run init first"
        return 1
    fi
    if read_dep_urls | grep -Fqx -- "$url"; then
        return 0
    fi

    if command -v python3 >/dev/null 2>&1; then
        if python3 - "$marker" "$url" <<'PY'
import json, sys
path, url = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8-sig") as f:
    data = json.load(f)
deps = data.get("deps", [])
if not isinstance(deps, list):
    deps = []
if url not in deps:
    deps.append(url)
data["deps"] = deps
with open(path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
        then
            return 0
        fi
    fi

    if command -v node >/dev/null 2>&1; then
        if node - "$marker" "$url" <<'JS'
const fs = require("fs");
const path = process.argv[2];
const url = process.argv[3];
const data = JSON.parse(fs.readFileSync(path, "utf8"));
const deps = Array.isArray(data.deps) ? data.deps : [];
if (!deps.includes(url)) deps.push(url);
data.deps = deps;
fs.writeFileSync(path, JSON.stringify(data, null, 2) + "\n");
JS
        then
            return 0
        fi
    fi

    # No JSON parser available: edit the deps array textually (formats produced by the
    # other scripts/init are already pretty-printed).
    local tmp="${marker}.tmp.$$"
    if awk -v url="$url" '
BEGIN { state=0; n=0; done=0 }
{
  line=$0
  if (state==0 && done==0 && line ~ /"deps"[[:space:]]*:[[:space:]]*\[/) {
    if (line ~ /"deps"[[:space:]]*:[[:space:]]*\[\][[:space:]]*,?[[:space:]]*$/) {
      sub(/"deps"[[:space:]]*:[[:space:]]*\[\]/, "\"deps\": [\"" url "\"]", line)
      print line; done=1; next
    }
    if (line ~ /\]/ && match(line, /\][[:space:]]*,?[[:space:]]*$/)) {
      line = substr(line, 1, RSTART-1) ", \"" url "\"" substr(line, RSTART)
      print line; done=1; next
    }
    state=1; n=0; n++; lines[n]=line; next
  }
  if (state==1) {
    n++; lines[n]=line
    if (line ~ /^[[:space:]]*\][[:space:]]*,?[[:space:]]*$/) {
      last=0
      for (i=2; i<n; i++) {
        if (lines[i] ~ /^[[:space:]]*$/) continue
        if (lines[i] ~ /^[[:space:]]*\]/) continue
        last=i
      }
      if (last>0 && lines[last] !~ /,[[:space:]]*$/) {
        sub(/[[:space:]]*$/, "", lines[last])
        lines[last] = lines[last] ","
      }
      for (i=1; i<n; i++) print lines[i]
      print "    \"" url "\""
      print lines[n]
      state=2; done=1; next
    }
    next
  }
  print
}
END { if (done==0) exit 3 }
' "$marker" > "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$marker"
        return 0
    fi
    rm -f "$tmp"

    # Marker without a "deps" key: add one before the final closing brace.
    if awk -v url="$url" '
{ lines[++n]=$0 }
END {
  last=0
  for (i=n; i>=1; i--) { if (lines[i] ~ /^[[:space:]]*}[[:space:]]*$/) { last=i; break } }
  if (last==0) exit 3
  prev=last-1
  while (prev>0 && lines[prev] ~ /^[[:space:]]*$/) prev--
  if (prev>0 && lines[prev] !~ /,[[:space:]]*$/) {
    sub(/[[:space:]]*$/, "", lines[prev])
    lines[prev] = lines[prev] ","
  }
  for (i=1; i<last; i++) print lines[i]
  print "  \"deps\": [\"" url "\"]"
  for (i=last; i<=n; i++) print lines[i]
}
' "$marker" > "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$marker"
        return 0
    fi
    rm -f "$tmp"
    echo "ERROR: could not update .brotato.json (unsupported format)"
    return 1
}

repo_slug() {
    local url="$1"
    local path repo parent owner slug
    url=$(printf '%s' "$url" | tr '\\' '/')
    url="${url%.git}"
    url="${url%/}"
    case "$url" in
        *"://"*)
            path="${url#*://}"
            path="${path#*/}"
            ;;
        *@*:*)
            path="${url#*:}"
            ;;
        *)
            path="$url"
            ;;
    esac
    repo="${path##*/}"
    parent="${path%/*}"
    owner="${parent##*/}"
    if [ -n "$parent" ] && [ "$parent" != "$path" ]; then
        slug="$owner-$repo"
    else
        slug="$repo"
    fi
    printf '%s\n' "$slug" | sed 's/[^A-Za-z0-9._-]/-/g'
}

link_dependency_mods() {
    local deps_dir="$root/$DIR_DEPS"
    local mods_dir="$root/$DIR_MODS"
    if [ ! -d "$deps_dir" ]; then
        echo "no .deps/ directory; add a repository with: deps add <url>"
        return
    fi
    mkdir -p "$mods_dir"
    local linked=0
    local already=0
    local conflicts=0
    local repo
    for repo in "$deps_dir"/*; do
        [ -d "$repo" ] || continue
        local name
        name=$(basename "$repo")
        case "$name" in
            .*) continue ;;
        esac
        local mf
        while IFS= read -r mf; do
            [ -n "$mf" ] || continue
            case "$mf" in
                *"/.git/"*) continue ;;
            esac
            local modsrc
            modsrc=$(dirname "$mf")
            [ -f "$modsrc/mod_main.gd" ] || continue
            local modname
            modname=$(basename "$modsrc")
            local mflat mns mname
            mflat=$(tr -d '\r\n\t ' < "$mf")
            mns=$(printf '%s' "$mflat" | grep -o '"namespace":"[^"]*"' | head -n 1 | sed 's/^"namespace":"//; s/"$//')
            mname=$(printf '%s' "$mflat" | grep -o '"name":"[^"]*"' | head -n 1 | sed 's/^"name":"//; s/"$//')
            if [ -n "$mns" ] && [ -n "$mname" ]; then
                modname="$mns-$mname"
            fi
            local target="$mods_dir/$modname"
            if [ -e "$target" ] || [ -L "$target" ]; then
                if [ -L "$target" ]; then
                    already=$((already + 1))
                else
                    conflicts=$((conflicts + 1))
                    echo "warn: $target is a real directory, not a dependency link; left as is"
                fi
                continue
            fi
            local rel="../${modsrc#$root/}"
            if ln -s "$rel" "$target" 2>/dev/null; then
                linked=$((linked + 1))
                echo "linked dependency: $target -> $modsrc"
            else
                echo "ERROR: could not link $target"
            fi
        done < <(find "$repo" -name manifest.json -type f 2>/dev/null | sort)
    done

    ensure_gitignore_line "$root/.gitignore" "$DIR_DEPS/"
    local p
    for p in "$mods_dir"/*; do
        if [ -L "$p" ]; then
            ensure_gitignore_line "$root/.gitignore" "$DIR_MODS/$(basename "$p")"
        fi
    done
    echo "dependency mods linked: $linked (already present: $already, conflicts: $conflicts)"
}

report_missing_deps() {
    local mods_dir="$root/$DIR_MODS"
    [ -d "$mods_dir" ] || return 0
    local present=""
    local d
    for d in "$mods_dir"/*; do
        if [ -d "$d" ]; then
            present="$present$(basename "$d")
"
        fi
    done
    local missing=""
    local mf
    for mf in "$mods_dir"/*/manifest.json; do
        [ -f "$mf" ] || continue
        local modname
        modname=$(basename "$(dirname "$mf")")
        local deps
        deps=$(tr -d '\r\n\t ' < "$mf" | grep -o '"dependencies":\[[^]]*\]' | head -n 1 | sed 's/^"dependencies":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//')
        local dep
        while IFS= read -r dep; do
            [ -n "$dep" ] || continue
            if ! printf '%s\n' "$present" | grep -Fqx -- "$dep"; then
                missing="$missing$modname -> $dep
"
            fi
        done <<< "$deps"
    done
    if [ -n "$missing" ]; then
        echo "warn: missing required mod dependencies:"
        printf '%s\n' "$missing" | sed '/^$/d' | sort -u | sed 's/^/  /'
    fi
}

deps_add() {
    local url="$1"
    if [ -z "$url" ]; then
        echo "ERROR: deps add needs a git repository URL"
        return 2
    fi
    if [ ! -d "$root" ]; then
        echo "ERROR: workspace root does not exist: $root"
        return 2
    fi
    if [ ! -f "$root/$MARKER" ]; then
        echo "ERROR: .brotato.json not found; run init first"
        return 1
    fi
    mkdir -p "$root/$DIR_DEPS" "$root/$DIR_MODS"
    local slug
    slug=$(repo_slug "$url")
    local dest="$root/$DIR_DEPS/$slug"
    if [ -d "$dest" ]; then
        echo "repository already present: $dest (use 'deps sync' to update)"
    else
        if ! git clone --depth 1 -- "$url" "$dest" >/dev/null 2>&1; then
            echo "ERROR: git clone failed"
            return 1
        fi
        echo "cloned: $url -> $dest"
    fi
    if ! add_dep_url "$url"; then
        echo "warn: dependency URL was not recorded in .brotato.json (clone/link still performed)"
    fi
    link_dependency_mods
    report_missing_deps
    return 0
}

deps_sync() {
    if [ ! -d "$root" ]; then
        echo "ERROR: workspace root does not exist: $root"
        return 2
    fi
    local urls
    urls=$(read_dep_urls)
    if [ -z "$urls" ]; then
        echo "no dependency repositories listed in .brotato.json; add one with: deps add <url>"
        return 0
    fi
    mkdir -p "$root/$DIR_DEPS" "$root/$DIR_MODS"
    local url
    while IFS= read -r url; do
        [ -n "$url" ] || continue
        local slug
        slug=$(repo_slug "$url")
        local dest="$root/$DIR_DEPS/$slug"
        if [ -d "$dest/.git" ]; then
            if git -C "$dest" pull --ff-only >/dev/null 2>&1; then
                echo "updated: $url"
            else
                echo "warn: could not update $url"
            fi
        elif [ -d "$dest" ]; then
            echo "warn: $dest exists but is not a git clone; skipped"
        else
            if git clone --depth 1 -- "$url" "$dest" >/dev/null 2>&1; then
                echo "cloned: $url -> $dest"
            else
                echo "ERROR: git clone failed for $url"
            fi
        fi
    done <<< "$urls"
    link_dependency_mods
    report_missing_deps
    return 0
}

deps_list() {
    local urls
    urls=$(read_dep_urls)
    if [ -z "$urls" ]; then
        echo "no dependency repositories listed in .brotato.json"
    fi
    local url
    while IFS= read -r url; do
        [ -n "$url" ] || continue
        local dest="$root/$DIR_DEPS/$(repo_slug "$url")"
        if [ -d "$dest" ]; then
            echo "  $url  [cloned]"
        else
            echo "  $url  [not cloned]"
        fi
    done <<< "$urls"
    if [ -d "$root/$DIR_MODS" ]; then
        local p
        for p in "$root/$DIR_MODS"/*; do
            if [ -L "$p" ]; then
                echo "  link: $p"
            fi
        done
    fi
}

mods_list() {
    local mods_dir="$root/$DIR_MODS"
    if [ ! -d "$mods_dir" ]; then
        echo "ERROR: mods-unpacked/ is missing: $mods_dir"
        return 2
    fi
    local own=()
    local d
    for d in "$mods_dir"/*; do
        [ -d "$d" ] || continue
        [ -L "$d" ] && continue
        case "$(basename "$d")" in
            .*) continue ;;
        esac
        [ -f "$d/manifest.json" ] || continue
        own+=("$d")
    done
    if [ "${#own[@]}" -eq 0 ]; then
        echo "no own mods found under $mods_dir"
        return 0
    fi
    echo "Workspace: $root"
    echo "Own mods (${#own[@]}):"
    for d in "${own[@]}"; do
        local modname mf flat namespace name version deps optional
        modname=$(basename "$d")
        mf="$d/manifest.json"
        flat=$(tr -d '\r\n\t ' < "$mf" 2>/dev/null)
        if [ -z "$flat" ]; then
            echo "  $modname  ERROR: manifest.json is empty or unreadable"
            continue
        fi
        namespace=$(printf '%s' "$flat" | grep -o '"namespace":"[^"]*"' | head -n 1 | sed 's/^"namespace":"//; s/"$//')
        name=$(printf '%s' "$flat" | grep -o '"name":"[^"]*"' | head -n 1 | sed 's/^"name":"//; s/"$//')
        version=$(printf '%s' "$flat" | grep -o '"version_number":"[^"]*"' | head -n 1 | sed 's/^"version_number":"//; s/"$//')
        [ -n "$version" ] || version="?"
        deps=$(printf '%s' "$flat" | grep -o '"dependencies":\[[^]]*\]' | head -n 1 | sed 's/^"dependencies":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' || true)
        optional=$(printf '%s' "$flat" | grep -o '"optional_dependencies":\[[^]]*\]' | head -n 1 | sed 's/^"optional_dependencies":\[//; s/\]$//' | grep -o '"[^"]*"' | sed 's/^"//; s/"$//' || true)
        local deps_text="none" optional_text="" dep
        if [ -n "$deps" ]; then
            deps_text=""
            while IFS= read -r dep; do
                [ -n "$dep" ] || continue
                deps_text="${deps_text:+$deps_text, }$dep"
            done <<< "$deps"
        fi
        if [ -n "$optional" ]; then
            while IFS= read -r dep; do
                [ -n "$dep" ] || continue
                optional_text="${optional_text:+$optional_text, }$dep"
            done <<< "$optional"
        fi
        local missing="" dep
        while IFS= read -r dep; do
            [ -n "$dep" ] || continue
            if [ ! -d "$mods_dir/$dep" ]; then
                missing="${missing:+$missing, }$dep"
            fi
        done <<< "$deps"
        local recipe="no"
        [ -f "$d/$PLAYTEST_RECIPE" ] && recipe="yes"
        local line="  $modname  $version  deps: $deps_text"
        [ -n "$optional_text" ] && line="$line  optional: $optional_text"
        line="$line  recipe: $recipe"
        [ -n "$missing" ] && line="$line  MISSING: $missing"
        echo "$line"
        if [ -n "$namespace" ] && [ -n "$name" ] && [ "$namespace-$name" != "$modname" ]; then
            echo "      warn: manifest id is $namespace-$name, folder is $modname"
        fi
    done
    return 0
}

mods_new() {
    local namespace="$1" name="$2"
    if [ ! -d "$root" ]; then
        echo "ERROR: workspace root does not exist: $root"
        return 2
    fi
    if [ ! -f "$root/$MARKER" ]; then
        echo "ERROR: .brotato.json not found; run init first"
        return 1
    fi
    local mods_dir="$root/$DIR_MODS"
    if [ ! -d "$mods_dir" ]; then
        echo "ERROR: mods-unpacked/ is missing; run init first"
        return 1
    fi
    case "$namespace" in
        ''|*[!A-Za-z0-9_]*)
            echo "ERROR: namespace and name must match ^[A-Za-z0-9_]{3,}$"
            return 1
            ;;
    esac
    case "$name" in
        ''|*[!A-Za-z0-9_]*)
            echo "ERROR: namespace and name must match ^[A-Za-z0-9_]{3,}$"
            return 1
            ;;
    esac
    if [ "${#namespace}" -lt 3 ] || [ "${#name}" -lt 3 ]; then
        echo "ERROR: namespace and name must match ^[A-Za-z0-9_]{3,}$"
        return 1
    fi
    local mod_id="$namespace-$name"
    local folder="$mods_dir/$mod_id"
    if [ -e "$folder" ] || [ -L "$folder" ]; then
        echo "ERROR: mod folder already exists: $folder"
        return 1
    fi
    local docs_dir="$root/docs/mods/$mod_id"
    mkdir -p "$folder" "$docs_dir" || { echo "ERROR: could not create mod files"; return 2; }
    cat > "$folder/manifest.json" <<EOF || { echo "ERROR: could not create manifest.json"; return 2; }
{
  "name": "$name",
  "namespace": "$namespace",
  "version_number": "0.1.0",
  "website_url": "",
  "description": "TODO: describe this mod.",
  "dependencies": [],
  "extra": {
    "godot": {
      "authors": [
        "TODO"
      ],
      "compatible_mod_loader_version": [
        "$DEFAULT_MOD_LOADER_VERSION"
      ],
      "compatible_game_version": [
        "$DEFAULT_GAME_VERSION"
      ]
    }
  }
}
EOF
    cat > "$folder/mod_main.gd" <<EOF || { echo "ERROR: could not create mod_main.gd"; return 2; }
extends Node

const MOD_ID := "$mod_id"
const LOG_NAME := "$name:Main"


func _init() -> void:
    # Install script extensions here only; content registration belongs after
    # autoloads exist (_ready() + call_deferred).
    ModLoaderLog.info("Loaded " + MOD_ID, LOG_NAME)
EOF
    cat > "$folder/$PLAYTEST_RECIPE" <<'EOF' || { echo "ERROR: could not create playtest recipe"; return 2; }
{
  "character": "character_well_rounded",
  "items": [],
  "weapons": [],
  "seconds": 12
}
EOF
    cat > "$folder/$PUBLISH_METADATA" <<'EOF' || { echo "ERROR: could not create publish metadata"; return 2; }
{
  "workshop_id": "",
  "preview": "",
  "visibility": "",
  "tags": [],
  "last_published_version": "",
  "last_published_at": "",
  "last_published_zip": ""
}
EOF
    cat > "$docs_dir/CHANGELOG.md" <<EOF || { echo "ERROR: could not create changelog"; return 2; }
# $mod_id changelog

## Unreleased
EOF
    echo "created mod: $folder"
    echo "created recipe: $folder/$PLAYTEST_RECIPE"
    echo "created publish metadata: $folder/$PUBLISH_METADATA"
    echo "created changelog: $docs_dir/CHANGELOG.md"
    echo "next: edit manifest.json (authors/description), implement mod_main.gd, then validate/build/test"
    return 0
}

init_workspace() {
    echo "Workspace: $root"
    local d
    for d in "$DIR_GAME" "$DIR_TOOLS" "$DIR_MODS" "$DIR_IMPORT" "$DIR_DIST" "$DIR_DEPS"; do
        mkdir -p "$root/$d"
    done
    echo "dirs: ok"
    echo "marker: $(write_marker)"
    echo "gitignore: $(update_gitignore)"
    if [ "$nolink" -eq 1 ]; then
        echo "editor link: skipped (--no-link); run sync after each change"
    else
        echo "editor link: $(make_link)"
    fi
    echo "next: recover the game into .game/ (brotato-mod-setup) and create mods under mods-unpacked/"
}

case "$cmd" in
    init)
        init_workspace
        exit 0
        ;;
    link)
        if [ ! -d "$root/$DIR_GAME" ]; then
            echo "ERROR: .game/ is missing; create the layout first with: init"
            exit 1
        fi
        echo "editor link: $(make_link)"
        exit 0
        ;;
    sync)
        echo "editor sync: $(sync_mods)"
        exit 0
        ;;
    check)
        check_layout
        exit $?
        ;;
    stage-imports)
        stage_imports
        exit 0
        ;;
    mods)
        action="${args[0]:-}"
        case "$action" in
            list)
                root="${args[1]:-$PWD}"
                if [ ! -d "$root" ]; then
                    echo "ERROR: workspace root does not exist: $root"
                    exit 2
                fi
                root=$(cd -- "$root" && pwd) || exit 2
                mods_list
                exit $?
                ;;
            new)
                if [ "${#args[@]}" -lt 3 ]; then
                    echo "ERROR: mods new needs <Namespace> <Name> [workspace-root]"
                    exit 2
                fi
                if [ "${#args[@]}" -gt 4 ]; then
                    echo "ERROR: too many arguments for mods new"
                    exit 2
                fi
                namespace="${args[1]}"
                name="${args[2]}"
                root="${args[3]:-$PWD}"
                if [ ! -d "$root" ]; then
                    echo "ERROR: workspace root does not exist: $root"
                    exit 2
                fi
                root=$(cd -- "$root" && pwd) || exit 2
                mods_new "$namespace" "$name"
                exit $?
                ;;
            *)
                echo "ERROR: mods needs an action: list | new"
                exit 2
                ;;
        esac
        ;;
    deps)
        action="${args[0]:-}"
        case "$action" in
            add)
                if [ "${#args[@]}" -lt 2 ]; then
                    echo "ERROR: deps add needs a git repository URL"
                    exit 2
                fi
                url="${args[1]}"
                root="${args[2]:-$PWD}"
                if [ ! -d "$root" ]; then
                    echo "ERROR: workspace root does not exist: $root"
                    exit 2
                fi
                root=$(cd -- "$root" && pwd) || exit 2
                deps_add "$url"
                exit $?
                ;;
            sync|link|list)
                root="${args[1]:-$PWD}"
                if [ ! -d "$root" ]; then
                    echo "ERROR: workspace root does not exist: $root"
                    exit 2
                fi
                root=$(cd -- "$root" && pwd) || exit 2
                case "$action" in
                    sync)
                        deps_sync
                        exit $?
                        ;;
                    link)
                        link_dependency_mods
                        report_missing_deps
                        exit 0
                        ;;
                    list)
                        deps_list
                        exit 0
                        ;;
                esac
                ;;
            *)
                echo "ERROR: deps needs an action: add | sync | link | list"
                exit 2
                ;;
        esac
        ;;
    *)
        echo "Unknown command: $cmd"
        usage
        exit 2
        ;;
esac
