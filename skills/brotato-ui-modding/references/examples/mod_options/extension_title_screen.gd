# Semantically equivalent reference script for
# dami-ModOptions/extensions/ui/menus/title_screen/title_screen.gd.
# Pattern: same tab injection as the pause menu, but driven from the
# title screen's own node tree.
extends "res://ui/menus/title_screen/title_screen.gd"

const TAB_SCENE := "res://mods-unpacked/MyName-CoolThing/ui/my_tab.tscn"

onready var menu_options = $Menus/MenuOptions


func _ready() -> void:
    var button_container = menu_options.get_node_or_null("Buttons/HBoxContainer2")
    var button_controller = menu_options.get_node_or_null("Buttons")
    if button_container == null or button_controller == null:
        ModLoaderLog.warning("title screen layout changed", "CoolThing")
        return

    var last_button_index = button_container.get_child_count() - 2
    var last_button = button_container.get_child(last_button_index)
    var tab_button = last_button.duplicate()
    tab_button.name = "ButtonMyTab"
    button_container.add_child_below_node(last_button, tab_button)
    tab_button.connect("pressed", button_controller, "_change_tab", [last_button_index])
    tab_button.text = "My Mod"

    button_controller.buttons_tab_np.push_back(tab_button.get_path())
    button_controller.tab_container.add_child(load(TAB_SCENE).instance())
    button_controller.buttons_tab.push_back(tab_button)
