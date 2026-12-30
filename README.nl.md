# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Nederlands

[0.19.0 · Water](WATER.md)

[0.18.1 · Shaderinstellingen](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Terrein en schaduwen](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Geometrietexturen](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Dynamische geometriedoelen](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Statische verlichting](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Dit project ondersteunt een deel van de schermvullende Iris-nabewerking voor Godot 4.5.1 Forward+ / Vulkan. Het is geen volledige vervanging voor Iris.

Plaats de repository in `res://iris/`. Laad alleen ZIP-bestanden die je vertrouwt. Gebruik het onderstaande voorbeeld.

Windows x64: `powershell -NoProfile -File setup.ps1` · Linux: `IRIS_GLSLANG=/usr/bin/glslangValidator`

```gdscript
var fx := preload("res://iris/effect.gd").new()

func _ready():
    var compositor := Compositor.new()
    compositor.compositor_effects = fx.with_opaque_depth()
    $WorldEnvironment.compositor = compositor
    fx.loaded.connect(func(message, ok): print(ok, ": ", message))
    fx.load_zip("res://example.zip")
```

Bevat door AI gegenereerde inhoud. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Handmatige schaduwverversing bij vast licht: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Schaduwtest, gedeeltelijke ondersteuning. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Statisch terrein en objecten met schaduw, gedeeltelijke ondersteuning. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Bewegende meshes, instanties en schaduwen; gedeeltelijke ondersteuning](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Lucht, wolken, water, weer en lichtkaart (gedeeltelijk)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Hand, additieve lagen en gerasterde Final (gedeeltelijk)](README.md#special-layers). iris_program · special_test.gd
