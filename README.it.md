# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Italiano

[0.19.0 · Acqua](WATER.md)

[0.18.1 · Impostazioni shader](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Terreno e ombre](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Texture della geometria](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Destinazioni dinamiche della geometria](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Illuminazione statica](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Il progetto supporta parte della post-elaborazione a schermo intero di Iris per Godot 4.5.1 Forward+ / Vulkan. La compatibilità è parziale.

Inserisci il repository in `res://iris/`. Carica soltanto archivi ZIP affidabili. Usa l’esempio seguente.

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

Include contenuti generati dall’IA. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Aggiornamento manuale delle ombre con luce fissa: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Test delle ombre, supporto parziale. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Terreno ed entità statiche con ombre, supporto parziale. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Mesh, istanze e ombre dinamiche; compatibilità parziale](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Cielo, nuvole, acqua, meteo e illuminazione (parziale)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Mano, livelli additivi e Final rasterizzato (parziale)](README.md#special-layers). iris_program · special_test.gd
