# Change log

## Current development cycle (second stabilization pass)

- Android opening now uses a native `ACTION_OPEN_DOCUMENT` picker with persisted read grants; the direct `android_file_picker` dependency was removed (still transitive through `file_picker`). Relinking uses the same picker.
- Save rollback now restores from a **copy** of the backup, so the backup survives a failed replacement; the rename operation is injectable for failure testing.
- Save and Save Copy now compare the reopened PDF's full outline snapshot (title, destination, style flags, hierarchy) against the candidate and refuse mismatches.
- Added tests for outline snapshots, simulated replacement failure, unwritable backup location, non-PDF copies, unavailable destination folders and responsive breakpoint/dock sizing (25 isolated tests on the source PC; 24 in the portable harness).
- Added shared `WorkspaceBreakpoints` used by the app and tests; dock width now reserves 320 px for the page instead of overflowing narrow windows.
- Library marks a content URI as missing when a provider read fails; file checks run in parallel.
- Added Page Up/Down, Home/End and Escape shortcuts.
- Updated build report with a real toolchain/storage audit (C: 30.7 GB, D: 5.9 GB free) and installation guidance. No artifacts were produced.

## Previous cycle

- Unsaved-changes guard, Android Save As, schema v2, fit/paging modes, collapse rail, missing-file library handling.
