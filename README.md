# Godot Iris Compat · experimental post-processing

[繁體中文](README.zh-TW.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Français](README.fr.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Italiano](README.it.md) · [Nederlands](README.nl.md)

A narrow Iris-style shaderpack reader for **Godot 4.5.1 Forward+ / Vulkan**. GDScript only. Independent project, not affiliated with Iris or Mojang. Not a general Minecraft shaderpack runtime.

## Integration

Place this repository in `res://iris/`. In a scene with a WorldEnvironment:

```gdscript
var fx := preload("res://iris/effect.gd").new()

func _ready():
    var compositor := Compositor.new()
    compositor.compositor_effects = [fx]
    $WorldEnvironment.compositor = compositor
    fx.loaded.connect(func(message, ok): print(ok, ": ", message))
    fx.load_zip("res://example.zip")
```

Set `fx.enabled = false` to bypass. Call `load_zip` again to replace the pack. Connect before loading (parse errors signal synchronously). Failed parsing or compilation keeps the previous pipelines. Include ZIPs explicitly in export filters.

**Trusted ZIPs only.** Shader code runs directly on your GPU. There is no sandbox or execution timeout. Source limits are checked after ZIP decompression; avoid untrusted archives.

## Version 0.2.0 · dimensions and color targets

`fx.load_zip(path, -1, 0)` runs the normal chain. The last argument selects world0, world-1 or world1 by numeric ID. A dimension with fragment files takes precedence over the root; stages are never mixed across directories. Use `fx.load_zip(path, 1)` for **final-only preview** when final.fsh declares a single colortex1 input. This explicitly substitutes Godot scene color for that slot, skipping all composite stages; it is not full pack rendering. Preview never activates automatically.

Static DRAWBUFFERS and RENDERTARGETS lists map gl_FragData slots to colortex0–15. Targets are viewport-sized RGBA16F, allocated on first write, independently flipped; each auxiliary input must be produced earlier in the same frame. Unused allocations persist until viewport buffers are reset. Different conditional target lists are rejected rather than guessed. MC_VERSION=12104 and MC_RENDER_QUALITY=1.0 are fixed compatibility defines, not auto-detected.

## Supported profile

Use forward-slash paths from the ZIP root. `shaders/composite.fsh`, `composite1.fsh` … `composite99.fsh` (numeric order), then `shaders/final.fsh`; any subset. Example `shaders/final.fsh`:

```glsl
#version 120
uniform sampler2D colortex0;
varying vec2 texcoord;
void main() {
    vec3 c = texture2D(colortex0, texcoord).rgb;
    gl_FragColor = vec4(c * vec3(1.1, 1.0, 0.9), 1.0);
}
```

- Literal quoted includes relative to the source or `/` for `shaders/`. Lazy ZIP reads; includes expand before conditionals. 4 MiB unique source, 16M expanded characters, 32 levels.
- `colortex0`–`colortex15`, `texcoord` or `texCoord` (top-left origin), approximate `gl_FragCoord.xy`, `texture2D`, `texture2DLod`, `gl_FragColor` or `gl_FragData[n]`. Float `aspectRatio`, `viewWidth`, `viewHeight`, `frameTimeCounter` (engine uptime); int `frameCounter` (active callbacks). Declare each uniform separately.
- `pack.gd` rewrites a small text subset to GLSL 450 compute, **not** an AST translator. `effect.gd` builds SPIR-V and pipelines on the render thread, dispatches 8×8 groups after transparent geometry, with one scratch texture for scene color and up to two per auxiliary target (8 bytes/pixel each). Odd scene-write counts append a copy dispatch. Godot still applies tonemapping afterward. Use default Forward+ HDR scene format.
- No vertex programs, fragment derivatives/discard, depth, dynamic MRT layouts, geometry, shadows, properties, custom textures, history or full Iris uniforms. Unsupported files are ignored; unsupported shader features may fail compilation or produce incorrect output. No compatibility claims for commercial or community packs.

Run loader tests from this folder with `godot --headless --script tests.gd` (editor build). GPU rendering requires a graphical Vulkan session.

Contains AI-generated content. Original material: choose [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md).
