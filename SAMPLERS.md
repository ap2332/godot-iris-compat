# Geometry inputs · 0.16.0

Extends [dynamic MRT](MRT.md) on Godot 4.5.1 Forward+ / Vulkan. This adapter does not implement the full Iris pipeline.

Both stages share a descriptor per used sampler name. Simple grouped declarations are split; standalone names found only in declarations are skipped. This is a lexical test after preprocessing, not dead-code analysis or SPIR-V reflection. Incompatible types and missing active resources reject setup. Explicit `layout(location=N) out vec4` names use the same logical output mapping as `gl_FragData[N]`; locations outside the active list are rejected.

| Geometry sampler | Source |
| --- | --- |
| texture, gtexture, tex, gcolor | BaseMaterial3D albedo, white if absent. gcolor is treated as an atlas alias only here; not a previous scene snapshot. |
| normals | GeometryInstance3D `iris_normals` Texture2D metadata, material normal texture, or flat RGBA8 (128,128,255,255) |
| specular | `iris_specular` Texture2D metadata or zero RGBA8 |
| lightmap | adapter's 16×16 light texture |
| noisetex | deterministic repeating 128×128 RGBA8 noise, same seed as post |
| shadowtex0/1, shadowcolor0/1 | shadow capture, with raw or depth comparison samplers as declared |

Texture inputs are passed through, not converted to LabPBR. Material textures are captured at setup. No automatic custom 3D inputs, geometry history buffers or arbitrary ZIP texture overrides. `at_midBlock.w` for vec4 declarations uses `iris_emission` (integer 0…15 divided by 15). `viewSize` and `pixelSize` follow the actual terrain target. Defaults for MC_HAND_DEPTH and MC_SHADOW_QUALITY are 0.125 and 1.0.

## Tests

From a Godot project with this folder at `res://iris`, after installing glslang per README:

```
godot --script iris/mrt_test.gd
godot --script iris/terrain_probe.gd -- trusted.zip
godot --script iris/terrain_draw_probe.gd -- trusted.zip
```

The fixture verifies material channel routing, shared noise and shadow sizes, explicit outputs and reversed entity MRT order. The compile probe does not bind resources. The draw probe renders a single white quad at 64×64 with built-in shadow capture, reads back each color attachment and prints `id:finite_nonzero_pixels/nonfinite_pixels`. It synchronizes the GPU and is not a benchmark. A nonzero pixel may be alpha alone. A zero attachment can also be intentional. Inspect each line; process success only means the probe ran. No pack assets included.
