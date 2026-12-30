# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Español

[0.19.0 · Agua](WATER.md)

[0.18.1 · Ajustes de shaders](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Terreno y sombras](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Texturas de geometría](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Destinos de geometría dinámicos](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Iluminación estática](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Este proyecto admite parte del posprocesado de pantalla completa de Iris para Godot 4.5.1 Forward+ / Vulkan. No sustituye a Iris por completo.

Coloca el repositorio en `res://iris/`. Carga únicamente archivos ZIP de confianza. Consulta el ejemplo siguiente.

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

Incluye contenido generado por IA. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Actualización manual de sombras con luz fija: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Prueba de sombras, compatibilidad parcial. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Terreno y entidades estáticas con sombras; soporte parcial. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Mallas, instancias y sombras dinámicas; compatibilidad parcial](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Cielo, nubes, agua, clima y mapa de luz (parcial)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Mano, capas aditivas y Final rasterizado (parcial)](README.md#special-layers). iris_program · special_test.gd
