# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Français

[0.19.0 · Eau](WATER.md)

[0.18.1 · Paramètres des shaders](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Terrain et ombres](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Textures de géométrie](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Cibles géométriques dynamiques](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Éclairage statique](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Ce projet prend en charge une partie du post-traitement plein écran d’Iris pour Godot 4.5.1 Forward+ / Vulkan. La compatibilité reste partielle.

Placez le dépôt dans `res://iris/`. Chargez uniquement des archives ZIP de confiance. Utilisez l’exemple ci-dessous.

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

Contient du contenu généré par IA. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Actualisation manuelle des ombres à lumière fixe: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Test des ombres, prise en charge partielle. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Terrain et entités statiques avec ombres, prise en charge partielle. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Maillages, instances et ombres dynamiques ; compatibilité partielle](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Ciel, nuages, eau, météo et éclairage (partiel)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Main, couches additives et Final rastérisé (partiel)](README.md#special-layers). iris_program · special_test.gd
