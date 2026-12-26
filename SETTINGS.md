# ZIP settings · 0.18.0

Use trusted local ZIPs only. The settings model is independent of the preview scene. It does not select code by pack name. The renderer still supports only a subset of Iris.

## Connect the model

Create a new model and effect for each configuration. Use the same path for the scan and all render stages. Add the panel to a CanvasLayer before you open it.

```gdscript
var data := preload("res://iris/settings.gd").new()
if not data.scan(path, OS.get_locale()): return
var fx := preload("res://iris/effect.gd").new()
fx.settings = data
fx.overrides = data.saved()
var panel := preload("res://iris/settings_panel.gd").new()
hud.add_child(panel)
panel.apply_requested.connect(rebuild_scene)
panel.open(data, fx.overrides)
```

In `rebuild_scene(values)`, check `data.valid(values)` and assign a copy to the new effect before shadow capture, terrain capture and ZIP load. Call `data.save(values)` only after a successful load. Local JSON files use the ZIP SHA-256 digest as the key. A new archive has separate preferences. No ZIP contents change.

The loader replaces recognized declaration lines before include expansion and GLSL preprocessing. It accepts switch macros, value lists, and selected constants. Conflicting defaults or lists exclude a key. The panel reads nested screens, sliders, language labels and profiles. It validates inherited profiles as a unit. A failed profile does not change the draft.

## Limits

The scan uses pattern matching, not a GLSL parser. It can count internal or inactive options. It does not fully evaluate conditional properties, program directives in profiles, or Java property escapes. The panel does not reproduce columns, colors or exact layout. A parsed option does not guarantee a supported rendering feature. The renderer does not resize shadow maps from pack constants. The host must rebuild the pipeline. This is not incremental hot reload. The JSON store is not an Iris import format.

## Tests

Run these commands from a Godot 4.5.1 project with the library at `res://iris`.

```sh
godot --headless --script iris/settings_test.gd
godot --headless --script iris/settings_probe.gd -- PACK.zip
```

The probe prints the file name, candidate count, page count, valid/total profiles and label count. It does not compile shaders.

## Java text formatting · 0.18.1

The panel reads the 16 legacy colors (§0–§f), bold (§l), italic (§o), underline (§n), strike (§m), obfuscation (§k) and reset (§r). A new color clears the active styles. Labels use Godot theme fonts with shadows. The obfuscation effect substitutes random letters. Font metrics can differ from Minecraft. The renderer inserts literal text, not BBCode. Run `godot --headless --script iris/mc_text_test.gd` to test the parser.
