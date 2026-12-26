# Geometry MRT · 0.15.0

The raster adapter uses the terrain fragment program's **active** `DRAWBUFFERS` or `RENDERTARGETS` list, in declaration order. It shares one RGBA16F texture per active ID (0–15, up to eight simultaneous attachments) plus D32 depth. A layer may reorder or omit targets; writes to omitted locations are masked. A layer requesting an extra target fails setup. There is no implicit allocation of colortex0, and missing producers still fail. This is not support for arbitrary per-pack formats, clears or independent layer framebuffers.

Vertex and fragment programs can link grouped scalar, vector and matrix varyings by name and type. Matrix columns reserve consecutive locations. Use standalone declarations; interface blocks and arrays are not implemented. Camera uniforms needed by the vertex wrapper can now be implicit.

When requested, the vertex stride grows from 64 to 96 bytes. `at_tangent` uses mesh tangents (an orthogonal fallback without UV handedness if absent). `mc_midTexCoord` uses `iris_mid_uv` (Vector2, default 0.5,0.5). `at_midBlock` uses `iris_block_center` (Vector3, local mesh AABB center by default), relative to each vertex, transformed and scaled by 64. These per-object hints are approximations for multi-block meshes, not automatic voxelization.

## Reproduce in a Godot 4.5.1 Forward+ project

Install glslang as in the README. From the project root, with this repository under `iris/`:

```sh
godot --script iris/mrt_test.gd
godot --script iris/terrain_probe.gd -- /absolute/path/to/trusted.zip
```

The first test builds its own local ZIP. Terrain writes `[12,0]` and entities `[0,12]`. It checks vertex inputs, grouped varyings, a mat3, two color attachments plus depth and red/green GPU readbacks. The second command compiles each terrain pair independently; **COMPILED does not mean linked or rendered**. Only use trusted archives. No third-party pack is bundled.
