# Liquid Glass UI implementation

This document describes the reading interface added in this release: a
borderless reading canvas, floating glass chrome, a floating native-outline
bookmark panel, and the shared visual system behind them.

Nothing in the PDF engine, database schema, bookmark storage or existing
features was replaced. The outline panel still edits the **embedded PDF
outline** through the existing `OutlineWriter` / `SafePdfSave` / `SafePdfCopy`
path; the database still only stores reading position, history, fit mode,
library state and preferences.

## 1. Files

| File | Responsibility |
|---|---|
| `lib/ui/liquid_glass.dart` | Design tokens, `GlassScope`, `GlassSurface`, `GlassIconButton`, `GlassSeparator`, `GlassPageChip` |
| `lib/reader/immersive.dart` | Platform full-screen entry/exit (Windows borderless, Android immersive sticky) |
| `lib/reader/bookmark_panel.dart` | Floating bookmark panel: header, nesting, current-page highlight, row actions, resize handle, collapsed rail, empty state |
| `lib/main.dart` | Reader composition: full-bleed `PdfViewer`, top and bottom floating chrome, search overlay, panel geometry, shortcuts, persistence |

Existing `WorkspaceLayout` (dock/size/floating position/collapse) is reused
unchanged, including its persisted `panel_preferences` record, so previously
saved workspace settings still load.

## 2. Visual system

- **Surfaces** (`GlassSurface`): a 1 px gradient rim, a dense tinted gradient
  fill (light: white → cool grey at ≈ 95 %; dark: slate at ≈ 92 %), a soft
  drop shadow, and an optional backdrop blur (`sigma` 18).
- **Controls** (`GlassIconButton`): 40 px circular targets (36 px on phones),
  hover/focus tint, selected state filled with the theme primary colour.
- **Geometry**: 22 px panel radius, 20 px toolbar radius, 12 px screen gutter,
  one coherent spacing scale. No nested cards, no competing accents.
- **Motion**: 180 ms ease-out opacity/slide for chrome reveal, 120 ms hover
  tint. No looping, parallax or particle effects.
- **Typography**: the platform's default family, a single weight scale
  (w600/w700 for chrome titles, 13–14 px body, 10.5–11.5 px meta text).

Selective application: glass is used only for floating chrome (top bar, bottom
bar, bookmark panel, search, chrome grip). The library screen, dialogs and
menus keep standard Material surfaces so text contrast never depends on the
document behind them.

### PDF content is never filtered

The `PdfViewer` is a plain child of the reader `Stack`. No `BackdropFilter`,
`ImageFiltered`, opacity or transform is ever applied to it or to its
`pagePaintCallbacks`. Blur exists only inside overlay surfaces over their own
footprint, and every overlay tint stays ≥ 90 % opaque so text on the surface
keeps high contrast regardless of what it covers.

### Fallbacks

- `GlassScope(mode: GlassMode.solid)` swaps every surface to an opaque fill and
  removes all `BackdropFilter`s. It is toggled at runtime from the bottom bar's
  **View options → Reduce transparency** menu and persisted in the `settings`
  table under the key `glass` (`blur` / `solid`), so the choice survives
  restarts. This is the fallback for unsupported/poor-performance devices or
  when the user prefers opaque UI.
- Shadows and blur are single-pass; there are no stacked blurs and no blur on
  scrolling lists. List rows are lightweight `InkWell`s, not per-row blur
  surfaces.
- The bookmark panel renders lazily inside a `ListView`; only expanded
  branches are built, so large outlines do not build hidden subtrees.

### Light and dark

Both themes use the same structure with separate token sets: light surfaces are
soft white/cool grey with dark text; dark surfaces are deep slate with light
text. The reading canvas behind the pages is `#E7EBF1` (light) and `#0B0F14`
(dark), and page drop shadows are softened from pdfrx's default. The PDF page
itself is never tinted.

## 3. Borderless reading

- With a document open, the reader has **no `AppBar`**: the PDF fills the whole
  window/screen and only floating chrome overlays it.
- **Windows**: `windowManager.setFullScreen(true)` for true borderless
  full-screen. The window remains resizable/movable/closable in normal mode
  (native title bar is kept); the minimum window size is 720×520; leaving
  full-screen restores the previous size, position and workspace.
- **Android**: `SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky)`
  on entry and `edgeToEdge` on exit, applied in `ImmersiveMode`. Content stays
  inside `SafeArea` so the top bar, bottom bar, search and panel never sit under
  the notch or gesture bar, including in landscape.
- **Exit paths**: the full-screen button in either bar, `F11`, `Escape`, the
  Android back gesture (handled before anything else), and — when chrome is
  auto-hidden — a visible bottom-centre grip that restores the controls.
- **Chrome auto-hide**: in full-screen the chrome fades/slides away after
  2.8 s of inactivity and returns on mouse movement, hover, pointer down
  (Windows and Android), or the grip. Outside full-screen the chrome stays
  visible.
- **State restoration**: entering full-screen snapshots `WorkspaceLayout`;
  leaving restores and re-persists it, so panel visibility, dock and position
  survive the round trip.

## 4. Floating bookmark panel

- Lives in the reader `Stack` as an overlay; it never squeezes the page.
- **Presentations**: free-floating card (default when opened), anchored
  left/right overlay, collapsed 56 px rail, hidden; and, below 700 px width, a
  compact bottom sheet clamped inside the viewport.
- **Reposition/resize**: drag the grip in the header (clamped to the viewport);
  drag the right-edge handle to resize (260–720 px floating, 220–620 px docked).
  Position, width, dock and collapse state persist through
  `panel_preferences`.
- **Nesting**: parent rows own a chevron that expands/collapses the branch;
  children are indented with a stable hierarchy; branches containing the current
  page start expanded, and the whole tree expands on demand. Parent rows keep
  both "open section" and row actions, so a parent is navigable and its children
  are reachable.
- **Current location**: a bookmark whose destination page equals the visible
  page is drawn with the primary tint, a filled bookmark glyph, and a "Here"
  chip; it is also exposed as `Semantics(selected: true)`.
- **Editing**: per-row menu with Add nested bookmark, Rename, Set to current
  page, Move up, Move down (only when a sibling exists) and Delete, plus an Add
  button for a top-level bookmark at the current page and an empty-state Add
  button.   All commands route to the existing `editOutline` pipeline, which
  verifies the source digest, sends a plain-data request to the isolate-safe
  worker (`lib/bookmarks/outline_edit.dart`), stages the verified new bytes and
  requires Save/Replace/Save As — the original file is untouched until then.
  The panel shows an "Unsaved changes" strip meanwhile.
- **State across edits**: the panel is keyed by document, so the outline
  refresh after a bookmark edit keeps every expanded/collapsed group and the
  panel's geometry; only opening a different PDF starts a fresh tree.
- **Dismissal**: the close button, `Ctrl+B`, the Android back gesture (panel
  closes before the document), or `Escape` outside full-screen hides the panel
  without touching the document or its outline.
- **Accessibility**: every control has a tooltip, rows are keyboard-focusable
  and activate on Enter/Space (Material `InkWell`), focus order follows the
  visual tree, rows expose a descriptive semantic label (including child count)
  and a selected state, and touch targets are ≥ 36–44 px. Icon-only controls
  all carry text tooltips.

## 5. Floating reading controls

**Top bar** (appears over the page, current document title, unsaved indicator):
Back, Forward, Search, Bookmarks, Save menu (when edits are staged),
Full screen, Close document. Back/Forward and the title collapse away on phone
widths to keep the bar to one line.

**Bottom bar**: Previous page, page chip (`12 / 240`, tap to jump by typing a
page number), Next page, zoom out/in, Fit width, Fit page (desktop widths),
Bookmarks, Full screen, and a View options menu containing Single page, Actual
size and Reduce transparency. This consolidates the previous fit-mode popup and
single-page toggle instead of duplicating them.

**Search** is a floating glass field with match count, previous/next match and
close; it replaces the old inline row that pushed the page down.

## 6. Keyboard shortcuts

| Shortcut | Action |
|---|---|
| `Ctrl+O` | Open PDF |
| `Ctrl+F` | Show search |
| `Ctrl+B` | Toggle bookmark panel |
| `F11` | Enter/exit full screen |
| `Escape` | Exit full screen → close search → hide panel (in that order) |
| `Ctrl+S` | Save staged bookmark changes (replace, Windows) |
| `Ctrl+Shift+S` | Save a verified copy |
| `Ctrl+=` / `Ctrl+-` | Zoom in / out |
| `←` `→` `PgUp` `PgDn` `Home` `End` | Page navigation |

## 7. Platform adaptation

- **Windows**: hover states, keyboard focus rings, drag/resize on the panel,
  pointer-move chrome reveal, native title bar in windowed mode, borderless
  full-screen.
- **Android**: no hover dependency (all actions also tap), larger spacing, no
  drag handle on the compact sheet, panel clamped to 62 % of the screen height,
  `SafeArea`/view-insets awareness, back gesture priority, immersive system UI,
  orientation changes handled by the responsive `LayoutBuilder` without losing
  state (position, fit mode and single-page flag are widget state, not layout
  state).

## 8. Verification status

- `flutter analyze`: no issues.
- `flutter test`: all suites pass (see the report for the exact counts).
- `flutter build windows --release`, `flutter build apk --release`,
  `flutter build appbundle --release`: see `FINAL-VERIFICATION-REPORT.md`.
- **Not verified**: visual inspection on a physical Android device (none is
  attached), and Android immersive system-bar behaviour at runtime. Windows
  full-screen entry/exit, chrome auto-hide, panel drag/resize and saving flows
  are exercised only through the automated checks listed in the report unless
  stated otherwise there.
