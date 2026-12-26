# ![2332's Godot-Iris Compat Layer](docs/assets/2332s-wordmark-white.svg)

[繁體中文](README.zh-TW.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Français](README.fr.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Italiano](README.it.md) · [Nederlands](README.nl.md)

[0.15.0 · Dynamic geometry targets](MRT.md) · `mrt_test.gd` / `terrain_probe.gd`

[0.14.0 · Static lighting](LIGHT.md) · `iris_light_uv2` / `update_emitters` / `blend.*`

A narrow Iris-style shaderpack reader for **Godot 4.5.1 Forward+ / Vulkan**. GDScript with an external Khronos glslang preprocessor. Independent project, not affiliated with Iris or Mojang. Not a general Minecraft shaderpack runtime.

## 0.12.0 · prerequisites

Run `powershell -NoProfile -File setup.ps1` once from this folder on Windows x64. The script verifies and installs [Khronos glslang 16.7.0](https://github.com/KhronosGroup/glslang/releases/tag/16.7.0) under LocalAppData. Alternatively install it separately and set `IRIS_GLSLANG` to an absolute executable path (Linux default: /usr/bin/glslangValidator). External tools have their own licenses; no binaries are redistributed. Desktop only. A missing tool rejects the load, not a silent fallback.

## Integration

Place this repository in `res://iris/`. In a scene with a WorldEnvironment:

```gdscript
var fx := preload("res://iris/effect.gd").new()

func _ready():
    var compositor := Compositor.new()
    compositor.compositor_effects = fx.with_opaque_depth()
    $WorldEnvironment.compositor = compositor
    fx.loaded.connect(func(message, ok): print(ok, ": ", message))
    fx.load_zip("res://example.zip")
```

Set `fx.enabled = false` to bypass. Call `load_zip` again to replace the pack. Connect before loading (parse errors signal synchronously). Failed parsing or compilation keeps the previous pipelines. Include ZIPs explicitly in export filters.

**Trusted ZIPs only.** Shader code runs directly on your GPU. There is no sandbox or execution timeout. Source limits are checked after ZIP decompression; avoid untrusted archives.

## Shader inputs

- Preprocessing: glslang -E in 450 compatibility mode, including nested conditionals, function macros, defined, undef and arithmetic. The last active DRAWBUFFERS or RENDERTARGETS comment wins. Stages run synchronously at load time, not per frame. ZIP includes remain literal and expand before preprocessing. Missing includes in inactive branches are tolerated. Literal and single-switch `program.*.enabled` rules use selected settings defaults. Ambiguous expressions stay scheduled. Named float/vec2–4 outputs with explicit locations map to MRT slots. This is not a general Iris settings evaluator.
- Plain GLSL bool/int/uint/float, vector, matrix and fixed-size numeric array uniforms become one std140 UBO per pass (16 KiB maximum; explicit offsets, 16-byte column strides). Simple scalar defaults are retained. Structs, arbitrary initializer expressions and user uniform blocks are outside the profile. Unprovided game values default to zero. Supply matching values via `fx.set_uniforms({"rainStrength": 0.2})` (replaces overrides). Built-ins include frameTime, view size, camera positions, near/far, gbufferProjection and gbufferModelView with inverses.
- Real scene depth becomes R32F via 1 − reverseZ, near=0/far=1. depthtex0/gdepthtex is post-transparent, depthtex1 and depthtex2 share the optional pre-transparent snapshot (no hand stage). Matrices undo Vulkan Y and depth correction. UVs are top-left; invert UV.y for OpenGL NDC reconstruction. noisetex is repeat-filtered deterministic 128² RGBA8. Legacy gcolor, gdepth, gnormal, composite and gaux1–4 alias color slots 0–7; missing producers still fail.
- For externally rendered shadow maps, call `fx.bind_texture("shadowtex0", texture_rid, sampler_rid)` before loading. Supply a comparison sampler and depth texture for sampler2DShadow. Borrowed RenderingDevice RIDs must remain valid until the effect is replaced or freed. Alternatively use the static capture below.

## Dimensions and color targets

`fx.load_zip(path, -1, 0)` runs the normal chain. The last argument selects world0, world-1 or world1 by numeric ID. A dimension with fragment files takes precedence over the root; stages are never mixed across directories. Use `fx.load_zip(path, 1)` for **final-only preview** when final.fsh declares a single colortex1 input. This explicitly substitutes Godot scene color for that slot, skipping all composite stages; it is not full pack rendering. Preview never activates automatically.

Preprocessed DRAWBUFFERS and RENDERTARGETS lists map gl_FragData slots to colortex0–15. Targets are viewport-sized RGBA16F, allocated on first write, independently flipped; auxiliary inputs require a producer or an explicit bridge binding. The color context resets after a successful reload. MC_VERSION=12104 and MC_RENDER_QUALITY=1.0 are fixed compatibility defines, not auto-detected.

## Supported profile

Use forward-slash paths from the ZIP root. `shaders/deferred.fsh` through `deferred99.fsh` before transparency, then `shaders/composite.fsh`, `composite1.fsh` … `composite99.fsh` (numeric order), then `shaders/final.fsh`; any subset. Example `shaders/final.fsh`:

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
- `pack.gd` rewrites a small text subset to GLSL 450 compute, **not** an AST translator. `effect.gd` builds SPIR-V and pipelines on the render thread, dispatches 8×8 groups before and after transparent geometry, with one scratch texture for scene color and up to two per auxiliary target (8 bytes/pixel each). Odd scene-write counts append a copy dispatch. Godot still applies tonemapping afterward. Use default Forward+ HDR scene format.
- No general vertex programs, fragment derivatives/discard, runtime variable MRT layouts, general pack gbuffers, general pack shadow programs, general properties evaluation, arbitrary textures or full Iris uniforms. Unsupported files are ignored; unsupported shader features may fail compilation or produce incorrect output. No compatibility claims for commercial or community packs.

Run loader tests from this folder with `godot --headless --script tests.gd` (editor build). GPU rendering requires a graphical Vulkan session.

Contains AI-generated content. Original material: choose [MIT-0](LICENSE-mit-0.md) / [0BSD](LICENSE-0bsd.md) / [CC0-1.0](LICENSE-cc0.md).

### Phase validation

Use `with_opaque_depth()` for deferred. Scene color is written back before transparent draws. Auxiliary targets persist across that boundary; eligible history targets also persist across frames. `depthtex0` refers to the opaque snapshot before transparency and resolved scene depth afterward. Previous projection and view are initialized from the current camera on the first frame. Use one effect per camera. `OUTSIDE SUBSET` lists additional fragment and compute candidates, not necessarily active programs. Successful loading only validates the supported subset.

From a Forward+ project run `godot --script res://iris/gpu_test.gd`. This checks transparent blending between passes and MRT transfer by reading back center and corner pixels. It does not test pack-specific geometry or shadows.

### Static shadows (optional)

Before loading any ZIP, after adding scene meshes to the tree, call `if not await fx.capture_static_shadows(self, light, Vector3.ZERO, 80.0, 2048): return`. One fixed light volume per effect. After moving casters, call `await fx.refresh_shadows(self)` from the main thread. Wait for completion before requesting another update. Refresh reuses the maps and pipeline but rebuilds triangles on the CPU; avoid large crowds or automatic per-frame updates. Two orthographic D32 maps span ±radius around the center. Light-space +Z points toward the light. `shadowtex0` includes translucent casters, `shadowtex1` excludes them; both support raw and comparison sampling. `shadowcolor0` holds nearest caster tint/opacity, `shadowcolor1` encodes a rasterized face normal. These are bridge conventions, not pack-defined encodings. Four maps use 64 MiB at 2048², excluding temporary geometry. Matrices use world coordinates, not camera-relative coordinates.

Supports triangle MeshInstance3D and visible 3D MultiMeshInstance3D instances and constant material color or linear `iris_shadow_tint` Color metadata. No skinning, per-instance colors, cutout textures, shader displacement, shadow distortion or ZIP shadow programs in the default mode. Godot lighting remains active. Run `godot --script res://iris/shadow_test.gd` inside the host project to check depth, color, projection and comparison sampling.

### Scene bridge (experimental)

`shaders/iris-bridge.txt` containing `normal-material` opts into a fullscreen adapter. When requested, it converts Forward+ normals to world space (4) and encodes smoothness, a uniform mask and sky factor (6). It also recognizes a narrow terrain source signature. Another profile copies lit scene color to 1. These are approximations, not original geometry programs. Only set `fx.dry_terrain_only = true` before loading for opaque dry terrain without entity draws: in the normal profile this permits declared clear-only inputs 3/12/13. Keep it off for other scenes.

Read-before-write targets with `colortexNClear = false` and an actual writer get per-view history. Selected properties bind ZIP PNGs and raw R8/RGB8/RGB16F volumes (64 MiB decoded budget, not a decompression limit). A narrow linker handles selected vertex-independent fullscreen expressions, not general VSH execution. Run `godot --script res://iris/bridge_test.gd` for the GPU readback test. Third-party packs may have separate licensing and attribution requirements.

## ZIP shadow pairs

Opt in **before** loading post effects. Pass a trusted ZIP as the last argument: `await fx.capture_static_shadows(self, light, Vector3.ZERO, 80.0, 2048, path)`. Check the returned bool. No automatic fallback. Create a new effect to change the pair. The program runs at capture and explicit refresh, not each frame. Fixed world0 light volume. This is a raster draw, not a fragment-to-compute conversion.

Tested with Miniature 2.19. Light-space positions, UV0, material alpha, optional MeshInstance3D/MultiMeshInstance3D metadata `iris_block_id`, BaseMaterial3D albedo texture (white for untextured surfaces), simple varyings, two RGBA outputs and separate stage UBOs. Only shadow view/projection and their inverses are supplied; other uniforms use defaults. No atlas transforms, lightmaps, arbitrary attributes, voxel writes, general sampler sets or full pack geometry. Distorted maps require a matching receiver. Miniature's final fragment alone is **not** that receiver.

Host project commands (Forward+/Vulkan, glslang installed):

```sh
godot --script iris/shadow_state_test.gd
godot --script iris/pack_shadow_test.gd -- ../packs/miniature-shader.zip
godot --script iris/shadow_probe.gd -- ../packs/*.zip
```

The probe only compiles stage sources. The two tests draw and read pixels. The second requires a user-supplied ZIP.

## Opaque geometry

Trusted Miniature 2.19 world0 only. After installing the compositor pair, before loading any post programs:

```gdscript
if not await fx.capture_static_shadows(self, sun, Vector3.ZERO, 80., 2048, path): return
if not await fx.capture_terrain(self): return
fx.load_zip(path)
```

This snapshots visible opaque MeshInstance3D and 3D MultiMeshInstance3D triangle surfaces with normals and BaseMaterial3D or no material. ShaderMaterial and transparent surfaces stay native. Set metadata before capture: iris_terrain=false excludes a mesh; iris_entity_id selects gbuffers_entities instead of gbuffers_terrain; iris_block_id sets mc_Entity.x; iris_light_uv is a normalized Vector2 (block, sky). Uses a generated 16×16 light ramp, not Minecraft lighting. At least one terrain mesh is required. Set worldTime, fogColor, skyColor, screenBrightness and eyeBrightnessSmooth via set_uniforms as appropriate.

The camera updates automatically. Transforms stay fixed until explicitly refreshed. refresh_shadows only updates casters. Recreate the effect after changing geometry or the archive. No skinned meshes or full pack semantics. For opt-in sky and water see below. Fixed DRAWBUFFERS:067, RGBA16F and D32, shared depth, camera-relative shadow matrix. The pre-transparent merge preserves native pixels when the pack has no visible fragment. Godot still renders the scene and applies its own post-processing.

GPU check: `godot --script iris/terrain_test.gd -- ../packs/miniature-shader.zip`. The fixture turns off native shadows and uses a different native material color as a control.

## Instance streaming

After the opaque geometry setup above, call on the main thread after movement (Miniature 2.19 subset). Do not overlap caster updates:

```gdscript
if not fx.refresh_geometry(): return # queues terrain + entities
if not await fx.refresh_casters(): return # redraws both ZIP shadow layers
```

Each surface uses one instanced draw with local vertices, inverse-transpose normals and an 80-byte transform/tint record per allocated instance. 3D MultiMesh supports visible_instance_count, instance colors and transforms, not custom data. Only initially visible objects are registered. Set iris_static=true before capture on permanently fixed meshes to exclude their records from updates, including visibility changes. The maps are still rasterized each refresh. CPU reads dynamic transforms, not vertex arrays. Keep the same mesh, material, MultiMesh resource, ID, light and capacity. Recreate the effect for structural changes. For a complete caster rescan only, use refresh_shadows(scene). No general shaderpack SSBO or compute support.

GPU regression: `godot --script iris/instances_test.gd -- ../packs/miniature-shader.zip`. Checks instance selection, color, parent/child movement, shadow response and retained vertex buffer.

## Environment layers

Miniature 2.19, world0 only. Before capture set mesh metadata **iris_program** to skybasic (one centered 2×2 QuadMesh in clip space, skyColor from uniforms), clouds (textured plane), water (iris_block_id=10008) or weather (rain quads). Keep proxy meshes out of the native camera via layers and disable their shadows. Water needs matching Godot proxy depth for Final. Override captured albedo via **iris_material** (BaseMaterial3D). Keep at least one opaque terrain receiver. Sky renders first at far depth, then opaque geometry, clouds, water and weather with fixed alpha blending and masked MRT writes. No general transparency sorting or custom properties blending. Geometry runs before the native transparent stage.

Call fx.set_lightmap(image) after capture to queue a linear 16×16 RGBA8 image without mipmaps (block X, sky Y). Otherwise the generated ramp remains. This does not simulate Minecraft light propagation. Run layers_test.gd with the same ZIP argument as instances_test.gd. No third-party shaderpack included.

## Special layers

Miniature 2.19, world0 terrain mode: set **iris_program** before capture to **hand** (ordinary camera-relative model, writes 0/6/7), **spidereyes** (src alpha + one) or **armor_glint** (src color + one). The last two test depth but do not write it, and add to color 0 only. Use a Camera3D child with streamed transforms for held props. Provide your own UVs and textures. No dedicated held-item projection, animation or Minecraft lighting simulation.

The terrain path now links the original final.vsh (texUV/ftransform profile) to final.fsh on a fullscreen triangle. Other post modes retain compute translation. Godot still handles output tonemapping. Version checks in shaders.properties recognize simple numeric MC_VERSION comparisons (12104); unknown expressions are not proof of a disabled stage. Colorwheel mod programs are not implemented. This is not full Iris parity.

Run from the host project:

    godot --path . --script iris/special_test.gd -- /absolute/path/to/miniature-shader.zip
