# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · 繁體中文

[0.19.0 · 水面渲染](WATER.md)

[0.18.1 · 光影包設定](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · 地形與陰影串接](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · 幾何紋理綁定](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · 動態幾何渲染目標](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · 靜態光照傳播](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

本專案支援在 Godot 4.5.1 Forward+ / Vulkan 中執行部分 Iris 全螢幕後處理功能，但不提供完整的 Iris 相容性。

將此儲存庫放入 `res://iris/`。僅載入可信來源的 ZIP 檔案。請參照下方範例。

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

包含 AI 生成內容。 [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.5.0：在載入 ZIP 前可用 `await fx.capture_static_shadows(self, light, Vector3.ZERO, 80.0, 2048)` 擷取一次靜態網格的雙層正交陰影。採自訂材質色和法線編碼，不執行光影包本身的陰影程式，也不追蹤移動物件。

0.6.0：新增 Forward+ 世界法線、平滑度轉接、跨幀歷史、ZIP PNG 與部分 3D 紋理。僅限無降雨、透明材質與實體繪製的靜態地形才可啟用 `dry_terrain_only`。不等於執行原包幾何程式。

0.7.0 · 固定光源下可手動刷新移動網格陰影: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — 原包陰影測試，非完整相容. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — 地形與實體接收原包陰影，僅靜態網格，非完整相容. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [可移動的網格、實例與陰影；仍是部分相容](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [天空、雲、水面、天氣與可更新光照圖（部分支援）](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [手部、加色圖層及光柵化 Final（部分支援）](README.md#special-layers). iris_program · special_test.gd
