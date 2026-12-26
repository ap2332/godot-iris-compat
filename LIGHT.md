# Static light grid · 0.13.0

Optional scene input, independent of the pack. Build on the main thread before terrain capture:

```gdscript
var grid := preload("res://iris/light_grid.gd").new()
var solid := {Vector3i(1,2,0): true}
var lamps := {Vector3i(0,0,0): 14}
if grid.bake(Vector3i(8,4,8), solid, lamps):
    # Before each SurfaceTool.add_vertex, choose the adjacent air cell:
    surface.set_uv2(grid.uv(Vector3i(1,1,0)))
    obj.set_meta("iris_light_uv2", true)
```

Coordinates are grid-local integers. Size is positive, ≤512 per axis and ≤262144 total cells. Solid dictionary keys occlude direct sky (15) and flood fill. Both fields attenuate one level per six-axis step. Sources clamp to 0–15. UV2 points at texel centers in a 16×16 LUT (block, sky). With no opt-in or no UV2 the per-object `iris_light_uv` remains in use. Do not reuse baked Godot lightmap UVs. Instanced geometry shares vertex data. Changing occupancy requires rebuilding and recapturing, not a transform update. No automatic voxelization, translucent attenuation, chunk streaming or full Minecraft simulation.

Test: `godot --headless --path . --script light_grid_test.gd` from this project. Tests sky leakage, detours around an opaque cell, bounds, rebaking, opt-in vertex packing and fallback.

## 0.14.0 · moving sources and transparency

`grid.update_emitters({cell: level})` adjusts block light by propagating changed values until neighboring maxima stabilize. Zero removes a source. Occupancy and sky remain fixed until bake. For an existing MeshInstance3D set `iris_light_uv2` and `iris_dynamic_light` before capture. After changing the grid, pass a PackedVector2Array of updated `grid.uv` samples in original vertex order to `fx.terrain.update_light_uv(obj, surface_index, coords)`. This queues a render-thread update of that surface's expanded vertex range. Topology must not change. Only opted-in surfaces retain a CPU copy. Use the relevant layer for non-terrain objects.

Water, cloud and weather batches sort far-to-near by instance origin within each family. Does not sort triangles or interleave different families. Sorted layers with multiple instances issue one draw per instance. Active `blend.gbuffers_NAME[.colortexN]` rules accept `off` or separate RGB and alpha source/destination factors. Supported: ZERO, ONE, SRC/DST_COLOR, SRC/DST_ALPHA and ONE_MINUS variants. Attachment overrides use logical colortex numbers, not output locations. Unknown property branches remain unresolved. Single-output Final maps location 0 to display, not an intermediate attachment.

`order_test.gd` takes a local Miniature 2.19 ZIP like `layers_test.gd` and checks two overlapping colored instances while swapping their depth twice. `light_grid_test.gd` compares incremental changes against fresh bakes.
