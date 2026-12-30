# Modrinth browser

Add `modrinth_panel.gd` to an always-processing CanvasLayer. The panel uses `modrinth.gd` and the public Modrinth v2 API. No API key is necessary. The host must handle the mouse, pause, and renderer swap.

1. Connect `apply_requested(path)` to a function that builds a new effect. Keep the active effect until the candidate succeeds.
2. Call `open(startup_zip, current_filename)` to list the startup file and cached builds. An empty search lists popular Iris shaders. Select a project and its version, then select **Download & apply**.
3. Call `finish(success, message)` on both success and failure. This unlocks the panel. On success the panel closes. On failure show the error and retain the active renderer. Do not switch concurrently or remove the panel during a request.

Only primary Iris ZIP files from the Modrinth CDN up to 32 MiB are listed. The browser checks the transfer against the size and SHA-1 in the API response. It checks archive paths, the entry count, and the presence of a root `shaders/` fragment program. It does not extract files. It caches each version under `user://iris-modrinth/`. The library works offline. Per-pack options use the existing SHA-256 content key.

Only load trusted projects. These checks do not authenticate authors, limit expanded shader size, sandbox GPU code, or ensure compatibility. The shader compiler can stall the host. This is an independent integration, not a Modrinth endorsement. This code includes AI-generated content.
