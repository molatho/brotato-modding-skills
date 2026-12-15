# Character visuals (game 1.2.0.6)

A character's `icon` field is **UI icon art only**. It does not change the character
sprite in the run or the large preview in the selection screen.

The visible character is built from these layers:

| Layer | Where it lives | What changes it |
|---|---|---|
| Base body | `Animation/Sprite` (in-game) and `Character/Sprite` (preview) — both use `res://entities/units/player/potato.png` | the two script extensions below |
| Shadow | `Animation/Shadow` (in-game) and `Character/Shadow` (preview) — the vanilla shadow also uses `potato.png` as its silhouette | the same two extensions; swap it with the body so it does not stay potato-shaped |
| Overlay appearances | `item_appearances` on the `CharacterData`, each `is_character_appearance = true` | character `.tres` data (eyes, mouth, hair, robe, …) |
| Selection/UI icon | `icon` on the character `ItemData` | the resource `icon` |

So an empty `item_appearances` still shows the **base potato body** in the run and
in the preview; only the small/selection icon changes. Add overlays for details,
and replace the base body when the character should not be a potato.

## Replace the body — two script extensions

The body replacement needs both consumers of the base sprite. See the local
equivalents:

- `references/examples/character_visuals/player_extension.gd` — extends
  `res://entities/units/player/player.gd`, swaps `Animation/Sprite` **and
  `Animation/Shadow`** for the custom textures when
  `RunData.get_player_character(player_index).my_id` is the character, and restores
  both defaults otherwise. It applies in `_ready()` and after
  `apply_items_effects()`.
- `references/examples/character_visuals/character_panel_extension.gd` — extends
  `res://ui/menus/ingame/character_panel_ui.gd`, swaps `Character/Sprite` and
  `Character/Shadow` in `set_data()` and **restores both default textures in the
  `else` branch** when the user selects another character. Without that restore,
  the previous custom body and shadow remain on the next preview.

Install both from `mod_main.gd::_init()`:

```gdscript
ModLoaderMod.install_script_extension(
    "res://mods-unpacked/MyName-CoolThing/extensions/entities/units/player/player.gd"
)
ModLoaderMod.install_script_extension(
    "res://mods-unpacked/MyName-CoolThing/extensions/ui/menus/ingame/character_panel_ui.gd"
)
```

**Do not forget the shadow.** In vanilla both the player and the preview draw
`Animation/Shadow` / `Character/Shadow` from the same body silhouette texture, darkened and
squashed. If the extensions replace only the body, the shadow remains the default potato
silhouette. Both examples therefore swap the shadow with the body and restore it with the
defaults. They use a `SHADOW_TEXTURE` constant that points at the custom body silhouette by
default; point it at dedicated shadow art if you want a separate shape.

`Animation/Legs`, `Animation/Highlight` and the preview's other `Sprite` children stay
separate; body art should match the vanilla layering and anchor, not try to replace the whole
scene. Overlay `item_appearances` can still be used on top of the custom body.

**Do not call `._ready()` in the extension's `_ready()`.** The base `_ready` still runs; an
explicit call runs it twice, and vanilla `player.gd` asserts in
`init_effect_behaviors()` (`init_effect_behaviors should only be called once`). The local
examples omit the super call.

## Scaling — do not scale the node

The player's `AnimationPlayer` owns these properties:

```
Animation/Sprite:scale
Animation:scale
```

Setting `_animation_node.scale = Vector2(1.2, 1.2)` or `self.scale` is overwritten
by the running animation every frame. The working recipe is to **upscale the
texture art itself to 1.2×** (resample to 1.2× the pixel dimensions, keeping the
same canvas/anchor) so the existing animation scaling still applies. The same
precaution applies to any custom `item_appearances` sprite: draw it at the intended
size; do not rely on a node-scale override in a script.

## Checklist

- [ ] `icon` is the menu icon; body/preview art is handled by the two extensions.
- [ ] The player extension restores the default body **and shadow** for all other characters.
- [ ] The preview extension restores both default textures when switching away.
- [ ] The custom shadow matches the custom body silhouette (or uses dedicated shadow art).
- [ ] The extensions do not call `._ready()` from their `_ready()` override.
- [ ] Size is in the texture (1.2× if needed), not in a runtime node scale.
- [ ] Test both the in-run character and the selection-screen preview after
      switching from another character back to the custom one.
