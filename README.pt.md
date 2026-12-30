# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · Português

[0.19.0 · Água](WATER.md)

[0.18.1 · Configurações de shaders](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · Terreno e sombras](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · Texturas de geometria](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · Alvos de geometria dinâmicos](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Iluminação estática](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

Este projeto oferece suporte a parte do pós-processamento em tela inteira do Iris no Godot 4.5.1 Forward+ / Vulkan. A compatibilidade é parcial.

Coloque o repositório em `res://iris/`. Carregue apenas arquivos ZIP confiáveis. Use o exemplo a seguir.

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

Inclui conteúdo gerado por IA. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · Atualização manual das sombras com luz fixa: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — Teste de sombras, suporte parcial. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — Terreno e entidades estáticas com sombras, suporte parcial. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [Malhas, instâncias e sombras dinâmicas; compatibilidade parcial](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [Céu, nuvens, água, clima e iluminação (parcial)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [Mão, camadas aditivas e Final rasterizado (parcial)](README.md#special-layers). iris_program · special_test.gd
