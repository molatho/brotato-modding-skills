# Manual fallback — tool bootstrap

The files in this directory (`bootstrap_tools.py`, `bootstrap_tools.ps1`, `bootstrap_tools.sh`) are
conveniences. If you or the user do not want to execute code from this repository, perform the
steps below by hand. The result is the same: GodotSteam and GDRE in `.tools/`, plus
`steam_data.json` and `steam_appid.txt` in `.game/`. Commands are run from the workspace root; use
the platform-appropriate form.

## 1. Find the Brotato install

Do not assume `C:\Program Files (x86)\Steam`; the library may be elsewhere (for example
`D:\SteamLibrary`).

Windows:

1. Read the Steam install path from `HKCU:\Software\Valve\Steam` (`SteamPath`), or try
   `C:\Program Files (x86)\Steam` and `C:\Program Files\Steam`.
2. Read `<Steam>\steamapps\libraryfolders.vdf` and collect every `"path"` value (unescape `\\` to
   `\`). Also include the Steam folder itself.
3. For each library folder, look for
   `<library>\steamapps\common\Brotato\Brotato.pck`; that folder is the game folder.

Linux/macOS: check the usual roots and their `steamapps/libraryfolders.vdf` the same way:

- `~/.steam/steam`
- `~/.local/share/Steam`
- `~/Library/Application Support/Steam` (macOS)

If discovery fails, use the game folder the user gives you.

## 2. Create the tool directories

```text
<workspace>/.tools/gdre/
<workspace>/.tools/godotsteam/
<workspace>/.tools/_downloads/
<workspace>/.game/
```

## 3. Download the pinned releases

Do **not** use the old GitHub GodotSteam v3.28 asset links — they are dead. Use Codeberg for
GodotSteam and GitHub for GDRE. Download the asset for the current platform:

| Tool | Platform | Asset | URL | SHA-256 |
|---|---|---|---|---|
| GodotSteam v3.28 | Windows 64 | `win64-g36-s161-gs328.zip` | <https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/win64-g36-s161-gs328.zip> | `48a793803ccafc5c310c129543420c195ef1c2648f46285584a258490309ffde` |
| GodotSteam v3.28 | Linux 64 | `linux64-g36-s161-gs328.zip` | <https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/linux64-g36-s161-gs328.zip> | `3eb264ecbc15126ac0754efdb9e2fa7bf99dcea5ad97b2d7a26552686113dfb5` |
| GodotSteam v3.28 | macOS | `macos-g36-s161-gs328.zip` | <https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/macos-g36-s161-gs328.zip> | `5d8b355aeae7156a8bb8ef15292e420df12a2f6974efebec1b09973fd20e72c7` |
| GDRE v2.7.4 | Windows | `GDRE_tools-v2.7.4-windows.zip` | <https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-windows.zip> | `af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad` |
| GDRE v2.7.4 | Linux | `GDRE_tools-v2.7.4-linux.zip` | <https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-linux.zip> | `3dc4f1244dda62e41e0c952ac00a69e60e07f3b0d5a211164806bf9d41a54758` |
| GDRE v2.7.4 | macOS | `GDRE_tools-v2.7.4-macos.zip` | <https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-macos.zip> | `a148b9509c2826fcc238e81c21005bf3128bdcee1a87c3f79ad943a205aa2170` |

For example, on Windows PowerShell:

```powershell
$downloads = Join-Path $PWD '.tools\_downloads'
New-Item -ItemType Directory -Force $downloads | Out-Null
Invoke-WebRequest 'https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-windows.zip' -OutFile "$downloads\GDRE_tools-v2.7.4-windows.zip"
Invoke-WebRequest 'https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/win64-g36-s161-gs328.zip' -OutFile "$downloads\win64-g36-s161-gs328.zip"
Get-FileHash "$downloads\GDRE_tools-v2.7.4-windows.zip" -Algorithm SHA256
Get-FileHash "$downloads\win64-g36-s161-gs328.zip" -Algorithm SHA256
```

On Linux/macOS:

```sh
mkdir -p .tools/_downloads
curl -fL -o .tools/_downloads/gdre.zip 'https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-linux.zip'
curl -fL -o .tools/_downloads/godotsteam.zip 'https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/linux64-g36-s161-gs328.zip'
sha256sum .tools/_downloads/gdre.zip .tools/_downloads/godotsteam.zip
```

Compare against the table above before extracting. A mismatch means the download is wrong.

## 4. Extract to `.tools/`

Windows PowerShell:

```powershell
Expand-Archive "$downloads\GDRE_tools-v2.7.4-windows.zip" -DestinationPath "$PWD\.tools\gdre" -Force
Expand-Archive "$downloads\win64-g36-s161-gs328.zip" -DestinationPath "$PWD\.tools\godotsteam" -Force
```

Linux/macOS:

```sh
mkdir -p .tools/gdre .tools/godotsteam
unzip -oq .tools/_downloads/gdre.zip -d .tools/gdre
unzip -oq .tools/_downloads/godotsteam.zip -d .tools/godotsteam
chmod +x .tools/gdre/gdre_tools* .tools/godotsteam/godotsteam* 2>/dev/null || true
```

The macOS GodotSteam archive contains `macos_editor.zip` and `macos.zip`; extract those too so the
editor is usable.

Expected files:

- Windows: `.tools/gdre/gdre_tools.exe`, `.tools/godotsteam/godotsteam.36.editor.windows.64.exe`
- Linux: `.tools/gdre/gdre_tools.x86_64`, `.tools/godotsteam/godotsteam.36.editor.linux.64`
- macOS: the extracted GodotSteam editor (the archive names are platform-specific)

## 5. Copy `steam_data.json` and create `steam_appid.txt`

```text
<game>/steam_data.json  ->  <workspace>/.game/steam_data.json
<workspace>/.game/steam_appid.txt  contains  1942280
```

Windows: `Copy-Item "<game>\steam_data.json" .game\steam_data.json` and
`Set-Content .game\steam_appid.txt '1942280' -Encoding ascii`.
POSIX: `cp "<game>/steam_data.json" .game/steam_data.json` and
`printf '1942280\n' > .game/steam_appid.txt`.

`steam_appid.txt` matters: without it the editor binary may call
`SteamAPI_RestartAppIfNecessary` and relaunch the **installed** game through Steam (using the real
profile) instead of running the recovered project.

## 6. Next: recovery command

GDRE 2.7.4 uses `--output`, not `--output-dir`:

```text
<gdre-exe> --headless --recover="<game>/Brotato.pck" --output="<workspace>/.game"
```

Windows example: `".tools\gdre\gdre_tools.exe" --headless --recover="D:\SteamLibrary\steamapps\common\Brotato\Brotato.pck" --output=".game"`.
Open `references/environment.md` for the GUI route and the expected recovery noise.
