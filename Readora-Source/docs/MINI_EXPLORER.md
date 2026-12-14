# Built-In Mini File Explorer

Implemented in `lib/explorer/explorer_service.dart` and `lib/explorer/mini_explorer.dart`.

## Capabilities

- Accessible from both the Reading Toolbar (`Icons.folder_outlined`) and Library AppBar.
- Compact floating Liquid Glass panel with independent Back/Forward folder history (`ExplorerHistory`), Parent folder (`↑`) navigation on both Windows and Android SAF subfolder trees, Sort menu (`Name A→Z / Z→A`, `Date modified`, `Size`), Refresh, live search filter, real file sizes, and modified dates.
- **Persistent Navigation History & Scroll Position**:
  - `ExplorerHistory` supports full `Folder A → Folder B → Folder C → Folder D` Back/Forward traversal with forward-branch invalidation when visiting a new branch after going back.
  - Preserves per-folder scroll offsets and serializes the history stack, active folder (including Android SAF subfolder `documentId`), and sort order to SQLite (`settings['explorer_history_v2']`, `settings['explorer_last_path']`, `settings['explorer_sort']`) so closing/reopening Mini Explorer or restarting Readora restores the browsing state seamlessly.
- **Windows (`A:–Z:` Dynamic Drive Detection & Desktop Interactions)**:
  - Automatically detects all available Windows volumes (`A:` through `Z:`, including internal HDDs/SSDs, external USB drives, removable media, and mapped drives) plus quick user folders (`Desktop`, `Documents`, `Downloads`).
  - Runs a lightweight 3-second drive availability poll while open on Windows so newly connected or disconnected USB drives appear/disappear dynamically, and automatically falls back to an available drive/folder with an inline notice if the active drive is disconnected.
  - Supports single-click / double-click activation and right-click context menu (`Open folder` / `Open PDF`, `Open in separate window`, `Copy path`).
- **Android**: Uses Android SAF (`ACTION_OPEN_DOCUMENT_TREE` via `AndroidDocuments.openFolderTree` and `listFolderTree`) with persistent folder permissions (`takePersistableUriPermission`), parent-directory (`↑`) traversal up to the authorized tree root, and PDF/folder filtering — never requests broad external storage access.
- **Physical-Device Verification (`M2101K6I`, Android 16 / SDK 36)**: Verified opening Mini Explorer over an active PDF while preserving reader context, authorizing a folder via SAF `ACTION_OPEN_DOCUMENT_TREE`, navigating into subfolders and back/forward, opening a second PDF into a writable tab directly from Mini Explorer, and automatic reload of the authorized SAF folder tree after a full app `force-stop` and restart.
