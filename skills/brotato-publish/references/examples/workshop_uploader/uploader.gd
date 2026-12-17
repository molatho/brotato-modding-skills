# Command-line Steam Workshop uploader for Brotato mods (Godot 3.6 + GodotSteam 3.x).
# Adapted from the API sequence in Blobfish-Games/godot-workshop-utility's
# main.gd/steam_service.gd (startItemUpdate, setItemTitle/Content/Preview/Tags,
# submitItemUpdate, item_created/item_updated callbacks). The official utility is
# GUI-only; this scene exposes the same upload operation through a JSON request.
# Existing item titles are queried first and preserved; the configured title is
# only set for new items or an existing item whose title is empty.
#
# The helper script (publish_mod.*) writes BROTATO_PUBLISH_CONFIG=<json path> and
# copies this project to <workspace>/.tools/publish-uploader. Config keys:
#   action: "check" | "upload"
#   app_id: 1942280
#   new_item: bool            (upload only)
#   workshop_id: string       (empty for new_item)
#   content_folder: string    (absolute path to the mod zip)
#   title: string             (used for new items or an empty existing title; existing titles are retained)
#   preview: string           (absolute image path, optional)
#   preview_only: bool        (existing item only; update only the preview image)
#   visibility: int           (0 public, 1 friends, 2 private, 3 unlisted; optional)
#   tags: [string]            (optional; empty means leave unchanged)
#   result_path: string       (absolute path for the JSON result)
# Steam must already be running and logged in. No credentials are handled here.
extends Node

const DEFAULT_APP_ID := 1942280
const RESULT_OK := 1

var _config := {}
var _result_path := ""
var _action := "check"
var _app_id := DEFAULT_APP_ID
var _new_item := false
var _workshop_id := ""
var _needs_tos := false
var _finished := false
var _steam_ready := false
var _update_handle := 0
var _title_query_handle := 0
var _title_query_active := false
var _title_preserved := false


func _ready() -> void:
    var config_path := OS.get_environment("BROTATO_PUBLISH_CONFIG")
    if config_path == "":
        print("BROTATO_PUBLISH no config path (BROTATO_PUBLISH_CONFIG)")
        get_tree().quit(2)
        return
    var parsed = _read_json(config_path)
    if typeof(parsed) != TYPE_DICTIONARY:
        print("BROTATO_PUBLISH cannot read config: ", config_path)
        get_tree().quit(2)
        return
    _config = parsed
    _result_path = str(_config.get("result_path", ""))
    _action = str(_config.get("action", "check"))
    _app_id = int(_config.get("app_id", DEFAULT_APP_ID))
    _new_item = bool(_config.get("new_item", false))
    _workshop_id = str(_config.get("workshop_id", ""))

    Steam.connect("item_created", self, "_on_item_created")
    Steam.connect("item_updated", self, "_on_item_updated")
    Steam.connect("ugc_query_completed", self, "_on_ugc_query_completed")

    OS.set_environment("SteamAppId", str(_app_id))
    OS.set_environment("SteamGameId", str(_app_id))
    var init_result = Steam.steamInitEx()
    if int(init_result.get("status", 1)) != 0:
        _finish(false, int(init_result.get("status", 1)),
            "Steam initialization failed: " + str(init_result))
        return
    _steam_ready = true
    if not Steam.loggedOn():
        _finish(false, 21, "Steam is not logged on")
        return

    if _action == "check":
        _finish(true, RESULT_OK, "Steam is ready", {
            "steam_id": str(Steam.getSteamID()),
            "persona": str(Steam.getPersonaName()),
        })
        return

    if _action != "upload":
        _finish(false, 8, "Unsupported action: " + _action)
        return

    if bool(_config.get("preview_only", false)) and _new_item:
        _finish(false, 8, "preview_only is only valid for an existing item")
        return

    if _new_item:
        if not _workshop_id.empty():
            _finish(false, 8, "new_item cannot have a workshop_id")
            return
        Steam.createItem(_app_id, Steam.WORKSHOP_FILE_TYPE_COMMUNITY)
        return

    if _workshop_id.empty() or not _workshop_id.is_valid_integer():
        _finish(false, 8, "An existing upload needs a numeric workshop_id")
        return
    _begin_existing_update()


func _process(_delta: float) -> void:
    if _steam_ready and not _finished:
        Steam.run_callbacks()


func _begin_existing_update() -> void:
    # The official uploader overwrites the title. Preserve a title the author
    # set on the Workshop page: query it first and only fall back to our title
    # when the item's title is definitely empty. On any query failure, keep the
    # existing title rather than risk clobbering it.
    _title_query_handle = Steam.createQueryUGCDetailsRequest([int(_workshop_id)])
    if _title_query_handle == 0:
        _start_update(true)
        return
    _title_query_active = true
    Steam.sendQueryUGCRequest(_title_query_handle)


func _on_ugc_query_completed(handle: int, result: int, results_returned: int, _total_matching: int, _cached: bool) -> void:
    if not _title_query_active or handle != _title_query_handle:
        return
    _title_query_active = false
    var keep_title := true
    if result == RESULT_OK and results_returned > 0:
        var details = Steam.getQueryUGCResult(handle, 0)
        if typeof(details) == TYPE_DICTIONARY and details.has("title"):
            var existing_title := str(details.get("title", ""))
            if existing_title.empty():
                keep_title = false
    Steam.releaseQueryUGCRequest(_title_query_handle)
    _title_query_handle = 0
    _title_preserved = keep_title
    _start_update(keep_title)


func _start_update(keep_title: bool = false) -> void:
    if _finished:
        return
    _update_handle = Steam.startItemUpdate(_app_id, int(_workshop_id))
    if _update_handle == 0:
        _finish(false, 8, "startItemUpdate returned no handle")
        return

    if bool(_config.get("preview_only", false)):
        var preview_only := str(_config.get("preview", ""))
        if preview_only.empty() or not File.new().file_exists(preview_only):
            _finish(false, 9, "Preview image not found: " + preview_only)
            return
        if not Steam.setItemPreview(_update_handle, preview_only):
            _finish(false, 8, "setItemPreview failed")
            return
        Steam.submitItemUpdate(_update_handle, "")
        return

    if not keep_title:
        var title := str(_config.get("title", ""))
        if title.empty():
            _finish(false, 8, "No title supplied")
            return
        if not Steam.setItemTitle(_update_handle, title):
            _finish(false, 8, "setItemTitle failed")
            return

    var content := str(_config.get("content_folder", ""))
    if content.empty() or not File.new().file_exists(content):
        _finish(false, 9, "Upload zip not found: " + content)
        return
    if not Steam.setItemContent(_update_handle, content):
        _finish(false, 9, "setItemContent failed")
        return

    var preview := str(_config.get("preview", ""))
    if not preview.empty():
        if not File.new().file_exists(preview):
            _finish(false, 9, "Preview image not found: " + preview)
            return
        if not Steam.setItemPreview(_update_handle, preview):
            _finish(false, 8, "setItemPreview failed")
            return

    if _config.has("visibility") and _config["visibility"] != null:
        var visibility := int(_config["visibility"])
        if visibility < 0 or visibility > 3:
            _finish(false, 8, "Invalid visibility value: " + str(visibility))
            return
        if not Steam.setItemVisibility(_update_handle, visibility):
            _finish(false, 8, "setItemVisibility failed")
            return

    if _config.has("tags") and typeof(_config["tags"]) == TYPE_ARRAY:
        var tags: Array = _config["tags"]
        if tags.size() > 0 and not Steam.setItemTags(_update_handle, tags):
            _finish(false, 8, "setItemTags failed")
            return

    Steam.submitItemUpdate(_update_handle, "")


func _on_item_created(result: int, file_id: int, needs_tos: bool) -> void:
    if result == RESULT_OK and file_id > 0:
        _workshop_id = str(file_id)
        _needs_tos = _needs_tos or needs_tos
        print("BROTATO_PUBLISH created item ", _workshop_id)
        _start_update(false)
    else:
        _finish(false, result, "Workshop item creation failed", {"needs_tos": needs_tos})


func _on_item_updated(result: int, needs_tos: bool) -> void:
    _finish(result == RESULT_OK, result, "Workshop item updated" if result == RESULT_OK else "Workshop item update failed", {"needs_tos": needs_tos})


func _finish(ok: bool, result: int, message: String, extra: Dictionary = {}) -> void:
    if _finished:
        return
    _finished = true
    if bool(extra.get("needs_tos", false)) or _needs_tos:
        _needs_tos = true
    var result_data := {
        "ok": ok,
        "action": _action,
        "result": result,
        "workshop_id": _workshop_id,
        "message": message,
        "needs_tos": _needs_tos,
        "title_preserved": _title_preserved,
    }
    for key in extra.keys():
        if key != "needs_tos":
            result_data[key] = extra[key]
    print("BROTATO_PUBLISH result=", result_data)
    if not _result_path.empty():
        var file := File.new()
        var err := file.open(_result_path, File.WRITE)
        if err == OK:
            file.store_string(JSON.print(result_data, "  ", true))
            file.close()
        else:
            print("BROTATO_PUBLISH could not write result ", _result_path, " (error ", err, ")")
    get_tree().quit(0 if ok else 1)


func _read_json(path: String):
    var file := File.new()
    if file.open(path, File.READ) != OK:
        return null
    var text := file.get_as_text()
    file.close()
    return parse_json(text)
