# Water and deferred inputs

Set `iris_program` to `water` on a mesh. Set `iris_block_id` before shadow and geometry capture. Use `preload("block_ids.gd").lookup(zip, "minecraft:water", fallback)` for simple block entries. The helper accepts plain names, the minecraft namespace and continued lines. It does not evaluate conditions, tags or states. Conflicting entries use the fallback.

The renderer plans the union of active geometry targets before it compiles the stages. It supports up to eight RGBA16F attachments. A layer cannot change attachments outside its write mask. If a sorted layer requests `depthtex1`, the renderer copies D32 depth before the sorted layers. The copy uses the geometry camera (near 0, far 1), not native reverse Z. It excludes native-only objects.

A sorted layer can request a deferred `colortexN` or `gaux1` to `gaux4` input. ZIP textures take precedence. The renderer then draws the sorted layers after deferred processing and before composite. It binds the current sides of the deferred buffers. It rejects missing producers and same-layer feedback. This path assumes one view and a compatible Forward+ framebuffer. It does not implement the full Iris stage order, water-specific post depth replacement, mip chains or all material rules.

Run `godot --path PROJECT --script iris/mrt_test.gd`. A synthetic pack writes terrain to 12 and 0, reverses the entity locations, writes deferred output 5, and samples it as gaux2. Water also checks the opaque depth and legacy fog range. The test expects red and cyan pixels with layout `[12,0,3]`.
