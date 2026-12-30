# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · 日本語

[0.19.0 · 水面](WATER.md)

[0.18.1 · シェーダー設定](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · 地形と影の連携](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · ジオメトリ用テクスチャ](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · 動的なジオメトリ描画先](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · 静的な光の伝播](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

このプロジェクトは Godot 4.5.1 Forward+ / Vulkan で Iris の全画面ポスト処理の一部を実行します。完全互換ではありません。

リポジトリを `res://iris/` に配置してください。信頼できる ZIP ファイルだけを読み込んでください。以下の例を参考にしてください。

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

AI 生成コンテンツを含みます。 [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · 固定光源で影を手動更新: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — 影のテスト、部分対応. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — 静的な地形とエンティティの影、部分対応. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [動的なメッシュ、インスタンスと影（部分対応）](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [空、雲、水面、天候、ライトマップ（部分対応）](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [手、加算レイヤーと Final のラスタライズ（部分対応）](README.md#special-layers). iris_program · special_test.gd
