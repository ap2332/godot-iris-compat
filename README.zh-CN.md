# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · 简体中文

[0.19.0 · 水面渲染](WATER.md)

[0.18.1 · 光影包设置](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · 地形与阴影衔接](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · 几何纹理绑定](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · 动态几何渲染目标](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · 静态光照传播](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

本项目支持在 Godot 4.5.1 Forward+ / Vulkan 中运行部分 Iris 全屏后处理功能，但不支持完整的 Iris。

将本仓库放入 `res://iris/`。仅加载可信来源的 ZIP 文件。请参考以下示例。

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

包含 AI 生成内容。 [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · 固定光源下可手动刷新移动网格阴影: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — 原包阴影测试，非完整兼容. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — 地形与实体接收原包阴影，仅静态网格，非完整兼容. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [动态网格、实例与阴影；仅部分兼容](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [天空、云、水面、天气与动态光照图（部分支持）](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [手部、加色图层和光栅化 Final（部分支持）](README.md#special-layers). iris_program · special_test.gd
