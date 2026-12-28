# Terrain and shadow inputs · 0.17.0

Use trusted ZIP files only. This version supports a subset of the Iris pipeline. It does not reproduce all Minecraft rendering stages.

1. Call `capture_static_shadows` with the ZIP path. Then call `capture_terrain` with the same scene.
2. Set `dry_terrain_only` only for the dry terrain preview. This permits zero input for required, explicitly clearable channels 3, 12 and 13 if terrain does not write them. This option does not simulate water or entities.
3. Call `load_zip` with the same ZIP path. Check the `loaded` signal and the list of omitted programs.

The adapter uses the terrain attachments where their depth passes the scene depth test. Elsewhere, it keeps native scene color. The `texUV` profile uses a raster final pass. The other supported profile uses a compute conversion of the fragment program, not the original final vertex shader.

The shadow adapter links scalar and vector inputs by type and name. It accepts flat integer inputs. The extended vertex record includes the normal, `iris_mid_uv` and `iris_light_uv`. It does not update per-vertex light values in the static shadow pass. Normal and texture matrices are approximate.

Use `texture.gbuffers.gaux4=lib/mask.png` to supply a ZIP image. The path is relative to `shaders/`. Shadow inputs use `texture.shadow.*` first, then `texture.gbuffers.*`. Global inputs include `texture.noise`. If the pack does not supply noise, the adapter generates it. The image loader accepts PNG and a limited set of raw 3D layouts. It does not generate mipmaps. The property index is not a full conditional evaluator.

## GPU test

Run `godot --path <project> --script iris/shadow_image_test.gd` with this repository at `res://iris`. The test makes a ZIP with a blue mask. Both stages must sample the mask. The test checks the shadow edge, alpha cutout and block ID changes. It needs no third-party pack.

## Static inventory

Run `godot --headless --path PROJECT --script res://iris/scan.gd -- DIRECTORY` with an absolute path to trusted archives. Each JSON line lists SHA-256, dimension, settings and source programs. `inventory.gd` accepts optional boolean switch defaults. This static scan does not claim compilation or execution. The renderer captures static shadows on request. Call `refresh_shadows` after a change to light direction or casters. It does not refresh on every frame.

## Early fragment programs (0.21.0)

Run `godot --path <project> --script res://iris/early_test.gd` with Forward+.
The test uses `early.json`. It checks two sizes, removes one shadow pass,
restores it, then rejects an unsupported compute program in strict mode.
Set `trace_enabled` to inspect fullscreen submissions. Resource IDs identify
textures, not pixels. The test checks the output pixel separately.

`begin`, `shadowcomp`, and `prepare` run before the terrain bridge. Capture
static shadows before loading a pack that uses `shadowcomp`. Repeat the
capture and rebuild bindings when the light, casters, or shadow region change.
This is not a per-frame shadow draw. Shadow outputs use indices 0 and 1 only.
Strict mode checks stage inventory and unresolved conditions. It does not
prove that all GLSL or all scene inputs are supported.
