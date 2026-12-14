# Database schema

`lib/storage/reader_database.dart` defines a Drift `GeneratedDatabase` with explicit SQL. The database file is `readora` (SQLite via `drift_flutter`). `schemaVersion` is **2**.

## Tables

`documents`

| Column | Type | Notes |
|---|---|---|
| id | TEXT PK | `file:///...` URI on Windows, `content://...` on Android |
| name | TEXT | display name |
| last_opened | INTEGER | epoch milliseconds |
| pinned | INTEGER 0/1 | CHECK constraint |
| page | INTEGER > 0 | last page |
| x, y | REAL | visible-rect top-left in document coordinates |
| zoom | REAL | last zoom |
| history | TEXT | JSON `{back:[],forward:[]}` of destinations |
| fit_mode | TEXT | `fitWidth` / `fitPage` / `actualSize` (v2) |
| single_page | INTEGER 0/1 | paged reading mode (v2) |
| missing | INTEGER 0/1 | file no longer found at `id` (v2) |

`settings` — `key` PK, `value` TEXT (currently `theme`).

`panel_preferences` — `id` PK (`outline`), `value` JSON workspace layout.

Indexes: `documents_recent(last_opened DESC)`, `documents_pinned_recent(pinned DESC, last_opened DESC)`.

## Migrations

`migration.onCreate` creates the full v2 schema. `migration.onUpgrade` adds `fit_mode`, `single_page` and `missing` when upgrading from v1, checks `PRAGMA table_info` first so a rerun is safe, recreates indexes with `IF NOT EXISTS`, and never drops tables or rows. A regression test creates a real v1 file, inserts state and settings, reopens it with the current code and asserts the values survive.

Future changes must increment `schemaVersion`, append an `if (from < N)` block, and add a test that upgrades a file produced by the previous version. Never delete or rewrite user rows during a migration.

## Behaviour notes

- `ensureDocument` upserts the name/time and is called on open.
- `saveState` is debounced (700 ms) and also writes layout preferences; null layout arguments keep stored values.
- `relinkDocument` copies all state to the new URI and deletes the old row in one transaction; it preserves history and sets `missing=0`.
- `removeDocument` deletes only the library record; the PDF is untouched.
- `recentDocuments` also returns `missing`; the UI rechecks local file existence on refresh and updates the flag.
