# Godot Iris Compat · experimental post-processing

[English](README.md) · 繁體中文

在 Godot 4.5.1 Forward+ / Vulkan 中執行部分 Iris 全螢幕後處理，並非完整的 Iris。

將此儲存庫放入 res://iris/，參考下方範例載入可信任的 ZIP。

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
