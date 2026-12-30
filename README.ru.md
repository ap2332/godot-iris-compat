# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Русский

[0.19.0 · Вода](WATER.md)

[0.18.1 · Настройки шейдеров](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Ландшафт и тени](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Текстуры геометрии](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Динамические цели рендеринга геометрии](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Статическое освещение](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Проект поддерживает часть полноэкранной постобработки Iris в Godot 4.5.1 Forward+ / Vulkan. Полной совместимости с Iris нет.

Поместите репозиторий в `res://iris/`. Загружайте только ZIP-архивы из доверенных источников. Используйте пример ниже.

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

Включает материалы, созданные ИИ. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Ручное обновление теней при фиксированном свете: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Тест теней, частичная поддержка. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Тени на статическом ландшафте и объектах, частичная поддержка. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Движущиеся объекты, экземпляры и тени; частичная поддержка](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Небо, облака, вода, погода и освещение (частично)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Рука, аддитивные слои и растеризация Final (частично)](README.md#special-layers). iris_program · special_test.gd
