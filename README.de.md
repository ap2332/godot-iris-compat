# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Deutsch

[0.19.0 · Wasser](WATER.md)

[0.18.1 · Shader-Einstellungen](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Gelände und Schatten](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Geometrietexturen](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Dynamische Geometrieziele](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Statische Beleuchtung](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Dieses Projekt unterstützt einen Teil der Iris-Vollbildnachbearbeitung für Godot 4.5.1 Forward+ / Vulkan. Es ist kein vollständiger Iris-Ersatz.

Lege das Repository in `res://iris/` ab. Lade ausschließlich vertrauenswürdige ZIP-Dateien. Verwende dazu das folgende Beispiel.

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

Enthält KI-generierte Inhalte. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Manuelle Schattenaktualisierung bei festem Licht: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Schattentest, teilweise Unterstützung. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Statisches Gelände und Objekte mit Schatten; teilweise Unterstützung. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Bewegte Meshes, Instanzen und Schatten; nur teilweise kompatibel](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Himmel, Wolken, Wasser, Wetter und Lichttextur (teilweise)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Hand, additive Ebenen und gerastertes Final (teilweise)](README.md#special-layers). iris_program · special_test.gd
