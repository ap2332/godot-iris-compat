# ![Godot Iris Shaderpack Compat Layer](docs/assets/godot-iris-shaderpack-compat-layer.svg)

[English](README.md) · 한국어

[0.19.0 · 수면](WATER.md)

[0.18.1 · 셰이더 설정](SETTINGS.md) · `settings_panel.gd`

[0.17.0 · 지형과 그림자](BRIDGE.md) · Complementary Reimagined / Unbound

[0.16.0 · 지오메트리 텍스처](SAMPLERS.md) · `terrain_draw_probe.gd`

[0.15.0 · 동적 지오메트리 렌더 타깃](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · 정적 조명](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

이 프로젝트는 Godot 4.5.1 Forward+ / Vulkan에서 Iris 전체 화면 후처리의 일부를 지원합니다. 완전한 호환성을 제공하지는 않습니다.

저장소를 `res://iris/`에 배치하세요. 신뢰할 수 있는 ZIP 파일만 불러오세요. 다음 예제를 참조하세요.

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

AI 생성 콘텐츠를 포함합니다. [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md)

0.7.0 · 고정 광원의 그림자를 수동 갱신: `await fx.refresh_shadows(self)` (MeshInstance3D / MultiMeshInstance3D).

0.8.0 · Miniature 2.19 — 그림자 테스트, 부분 지원. [shadow.vsh + shadow.fsh](README.md#zip-shadow-pairs)

0.9.0 · Miniature 2.19 — 정적 지형 및 개체 그림자, 부분 지원. [capture_terrain](README.md#opaque-geometry)

0.10.0 · Miniature 2.19 — [동적 메시, 인스턴스 및 그림자 (부분 지원)](README.md#instance-streaming). `fx.refresh_geometry()` · `await fx.refresh_casters()`

0.11.0 · Miniature 2.19 — [하늘, 구름, 수면, 날씨와 라이트맵 (부분 지원)](README.md#environment-layers). `iris_program` · `set_lightmap(image)`

0.12.0 · Miniature 2.19 — [손, 가산 레이어 및 Final 래스터화 (부분 지원)](README.md#special-layers). iris_program · special_test.gd
