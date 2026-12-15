# Publish examples

- `references/examples/workshop_uploader/` — minimal Godot 3.6/GodotSteam project used by
  `publish_mod` to create/update a Steam Workshop item without the official GUI. It is adapted from
  the API sequence in Blobfish-Games/godot-workshop-utility's `main.gd`/`steam_service.gd`. Do not
  run it by hand; the helper stages a copy under `<workspace>/.tools/publish-uploader/` and supplies
  a JSON request through `BROTATO_PUBLISH_CONFIG`.
