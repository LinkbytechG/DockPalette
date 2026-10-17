# DockPalette development

- Prefer codebase-memory-mcp graph tools for code discovery: search_graph, trace_path, get_code_snippet, query_graph, get_architecture. Fall back to file searches if the graph has insufficient results, or for non-code/configuration text.
- Read README.md and docs/V1.md for scope. Keep this a native macOS utility with no external runtime dependencies.
- Default activation is Option + Command plus pointer movement, keeping the panel open on key release until an icon is clicked. Release-to-open remains optional. Option + Space belongs to another user app and must remain unregistered by default.
- Never modify the system Dock preferences or move the system Dock. Dock import/sync is read-only and must preserve the existing launcher list on read failures.
- Keep application positions stable and preserve user configuration. Do not use the user's live settings for destructive test cases; DOCKPALETTE_DATA_DIR can isolate GUI test state.
- Cloud sessions cannot build this macOS app (it needs AppKit and a Mac). In the cloud, only edit code and commit; do not attempt `swift build`, `swift test` or `./scripts/build.sh`. Building, testing and packaging happen on the local Mac after the changes are merged into `main` on GitHub.
- On the local Mac, validate meaningful changes with `swift test --scratch-path ~/Library/Caches/DockPalette/swift`; package with `./scripts/build.sh` (output in `~/Library/Caches/DockPalette`, overridable with `DOCKPALETTE_BUILD_DIR`) and inspect the native UI for visual/interaction changes. Keep build output out of the synced project folder: File Provider attributes there make codesign fail.
- Do not commit build products or local user configuration.
