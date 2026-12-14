# Readora — Complete Apple Liquid Glass Redesign & Visual Identity Proposal

> **STATUS: DESIGN EXPLORATION ONLY — AWAITING APPROVAL**  
> No production code, assets, themes, widgets, or user settings have been modified. All visual mockups live in `Design-Proposal/`.

---

## 1. Existing Application Audit

### Current Visual & Architectural Baseline
- **Brand & Logo (`assets/branding/app-icon.png`, `lib/ui/brand.dart`)**:
  - Cobalt-blue rounded square (`#2864E3` → `#194090`) containing a folded-page `"R"` with a small crimson bookmark ribbon (`#FF3830`).
  - Lacks a dedicated wordmark system, monochrome icon variant, and dark-mode adaptive icon contrast (the lower translucent leg of the `"R"` loses definition at small sizes).
- **Partial Liquid Glass Coverage (`lib/ui/liquid_glass.dart`)**:
  - Currently applied only to floating reader chrome (`UnifiedReadingToolbar`, `MarkupToolBar`, `BookmarkPanel`, `_searchOverlay`, `TopToolbarRevealTarget`) using a single flat 92–95% opaque gradient + 1 px rim.
  - **Disconnected surfaces**: `LibraryPanel` (`lib/library/library_panel.dart`), Settings dialogs, `AlertDialog`s, `PopupMenuButton`s, `SnackBar`s, and `Tooltip`s still use standard opaque Material 3 surfaces, creating a jarring visual split between the library/dialogs and the reading canvas.
- **Interaction & Customization Gaps**:
  - Toolbar is fixed to top-center rather than movable or collapsible into an independent floating glass bubble.
  - Bookmark panel collapses to a narrow vertical rail on desktop but does not collapse into an independent floating glass bubble on desktop or Android.
  - Bookmark panel text size is fixed at `13.5 px` with no user-adjustable font scale.

---

## 2. Redesigned Readora Visual Identity (3 Logo Concepts)

Preview board: [`Design-Proposal/01-logo-concepts.jpg`](Design-Proposal/01-logo-concepts.jpg)

![Readora Logo Concepts](Design-Proposal/01-logo-concepts.jpg)

### Concept A — **Lumina Fold** *(Evolutionary Monogram)*
- **Form**: A precision geometric `"R"` built from two overlapping translucent optical glass planes — a deep sapphire vertical stem (`#2563EB`) and a luminous frosted-ice folded page diagonal — accented by a minimal coral-crimson bookmark notch (`#FF453A`).
- **Wordmark**: Clean geometric humanist sans-serif (`Readora`) with refined optical kerning and medium-semibold weight.
- **Strengths**: Preserves instant continuity with Readora's existing `"R" + bookmark` DNA while elevating it to modern Apple optical-glass craft. Recognizable down to `16 px` taskbar/favicon sizes and legible on both white and obsidian squircles.

### Concept B — **Folio Arc** *(Architectural Reading Symbol)*
- **Form**: Two symmetrical curved glass wings meeting at a crisp vertical spine light-beam, forming an abstract open book without cliché page lines or clip-art details.
- **Wordmark**: Balanced horizontal lockup pairing the indigo-to-cobalt open-book mark with dark ink `Readora` typography.
- **Strengths**: Instantly communicates "premium digital reading" across any language or culture; timeless silhouette that scales cleanly in pure monochrome.

### Concept C — **Prism Mark** *(Sculptural Ribbon)*
- **Form**: A single continuous folded-glass ribbon forming both a bookmark silhouette and a turned page corner, rendered with crisp sapphire-to-silver specular highlights.
- **Wordmark**: Modern editorial lockup with strong negative-space clarity.
- **Strengths**: Most distinctive and avant-garde — stands out among standard PDF readers on Windows taskbar and Android home screens, with a sharp geometric silhouette in monochrome.

| Criteria | Concept A (Lumina Fold) | Concept B (Folio Arc) | Concept C (Prism Mark) |
|---|---|---|---|
| Brand continuity with current Readora | Highest | Moderate | Moderate |
| Instant "reading" recognition | High | Highest | High |
| Visual distinctiveness | High | High | Highest |
| `16 px` monochrome legibility | Crisp | Crisp | Crisp |
| Light & Dark squircle harmony | Native | Native | Native |

---

## 3. Complete Apple Liquid Glass Design System

Rather than applying uniform blur everywhere, the redesigned system defines a **4-tier optical material hierarchy** inspired by Apple's Liquid Glass (macOS / iPadOS / visionOS):

### Material Hierarchy

| Tier | Material Name | Blur (`sigma`) | Fill Opacity | Specular Rim | Used For |
|---|---|---|---|---|---|
| **Tier 1** | **Clear Floating Glass** | `24` (single-pass) | Light: `72–78%` white-alabaster<br>Dark: `64–72%` smoked obsidian | Bright 1 px directional top-left specular highlight (`#FFFFFF` 65% light / 26% dark) + inner micro-refraction | Floating top/side/bottom toolbar, Markup sub-bar, Search pill, Independent floating bubbles |
| **Tier 2** | **Frosted Utility Glass** | `20` | Light: `84–88%` cool alabaster<br>Dark: `80–86%` deep slate | 1 px luminous rim + soft diffused elevation shadow (`blur: 28, y: 12`) | Floating bookmark panel, Context menus, Dropdowns, Tooltips, Library floating search/header |
| **Tier 3** | **Elevated Sheet Glass** | `16` | Light: `92%` pearl<br>Dark: `90%` charcoal-slate | Hairline rim + subtle modal scrim (`24%` dark dim) | Settings sheet, Confirmation dialogs, Jump-to-page, Auto-hide config, Export dialogs |
| **Tier 4** | **Solid Accessible Fallback** | `0` (no `BackdropFilter`) | `100%` opaque | Crisp 1 px hairline border | Reduced-transparency mode (`GlassMode.solid`) & low-power fallback |

### Non-Negotiable PDF Sharpness Rule
- **PDF pages are NEVER blurred, tinted, or filtered.** `PdfViewer` remains an unencumbered base layer in the `Stack`. All blur/specular optics exist strictly within each floating control's clipped footprint.

### Color Palette (Light & Dark Themes)

| Token | Light Mode | Dark Mode | Role |
|---|---|---|---|
| **Reading Canvas** | `#E9EEF5` | `#090C12` | Calm neutral surround behind sharp PDF pages |
| **Primary Accent** | `#2563EB` | `#4F8BFF` | Active tool pills, focused outlines, "Here" badge, toggles |
| **Bookmark Accent** | `#FF3B30` | `#FF453A` | Unsaved indicator dot, brand ribbon accent, destructive actions |
| **Glass Fill (Top → Bottom)** | `#CCFFFFFF` → `#B8EEF3FA` | `#B8182230` → `#A80D131D` | Layered luminous glass body |
| **Specular Rim (Top → Bottom)** | `#D9FFFFFF` → `#33FFFFFF` | `#47FFFFFF` → `#0FFFFFFF` | Directional optical edge reflection |
| **Primary Ink** | `#10151C` | `#F4F7FC` | Toolbar icons, panel titles, primary text |
| **Secondary Ink** | `#5A6577` | `#9BA6B8` | Page totals, timestamps, inactive icons, chevrons |
| **Active Glass Pill Fill** | `#242563EB` (14% sapphire) | `#334F8BFF` (20% sapphire) | Selected bookmark row & active segmented control |

---

## 4. Reading Interface & Complete State Matrix

### Light Mode — Windows Desktop
Preview: [`Design-Proposal/02-windows-light-mode.jpg`](Design-Proposal/02-windows-light-mode.jpg)

![Windows Light Mode](Design-Proposal/02-windows-light-mode.jpg)

- **Movable Floating Toolbar**: Single pill-shaped Clear Glass bar draggable to top, left, right, or bottom dock positions (or free-floating), with compact grouped controls, capsule page indicator (`14 / 240`), light/dark toggle, and a one-click **collapse-to-bubble** control.
- **Floating Resizable Bookmark Panel**: Translucent Frosted Glass card with 4-edge/4-corner resize, integrated `A- / A+` bookmark font-size segmented pill, collapse-to-bubble button, nested outline tree, and sapphire active row with `"Here"` capsule badge.
- **Hover Tooltips**: Floating Clear Glass capsules (`Markup tools · Ctrl+H`) with micro-pointer alignment.

### Dark Mode — Windows Desktop (with Markup & Search Active)
Preview: [`Design-Proposal/03-windows-dark-mode.jpg`](Design-Proposal/03-windows-dark-mode.jpg)

![Windows Dark Mode](Design-Proposal/03-windows-dark-mode.jpg)

- **Dark Liquid Glass Chrome**: Smoked obsidian translucent surfaces with icy top specular rims over a `#090C12` reading canvas.
- **Compact Markup Sub-Bar**: Attaches smoothly below the toolbar with Select/Rectangle/Circle/Line tools, luminous color dots, `2.0 pt` stroke pill, light-fill toggle, Undo/Redo, and `Done`.
- **Floating Search Pill**: Independent glass capsule (`refraction · 3 / 12`) with previous/next match arrows.

### All 8 Interface States (Expanded, Bubbles, Hidden & Clean Zen)
Preview: [`Design-Proposal/04-floating-bubbles-and-states.jpg`](Design-Proposal/04-floating-bubbles-and-states.jpg)

![Floating Bubbles and Clean Reading States](Design-Proposal/04-floating-bubbles-and-states.jpg)

| # | State | Visual & Interaction Behavior |
|---|---|---|
| 1 | **Toolbar Expanded** | Movable Liquid Glass pill with all reading controls grouped cleanly |
| 2 | **Toolbar Collapsed to Bubble** | Independent `48 px` circular Clear Glass orb floating near any screen edge (draggable); tap/click expands back to full toolbar |
| 3 | **Bookmark Panel Open** | Freely resizable/movable Frosted Glass panel with nested outline & `A-/A+` text scaling |
| 4 | **Bookmark Panel Collapsed to Bubble** | Independent `48 px` circular Clear Glass orb with bookmark icon + subtle active dot; completely independent of toolbar state |
| 5 | **Both Hidden** | Zero chrome over PDF; Windows reveals via top-edge hover, Android via dedicated top-edge reveal pill only |
| 6 | **Clean Zen Reading Screen** | Uninterrupted full-bleed sharp PDF page with whisper-thin `36 × 4 px` top translucent handle |
| 7 | **Dark Mode Active** | Smoked obsidian glass + icy specular rims + `#090C12` canvas (PDF pages remain unblurred) |
| 8 | **Light Mode Active** | Alabaster crystal glass + bright white specular rims + `#E9EEF5` canvas |

---

## 5. Android Mobile Concept (Light & Dark)

Preview: [`Design-Proposal/05-android-mobile-light-dark.jpg`](Design-Proposal/05-android-mobile-light-dark.jpg)

![Android Mobile Light and Dark Mode](Design-Proposal/05-android-mobile-light-dark.jpg)

- **Safe-Area Native**: Top Liquid Glass pill sits cleanly below the camera cutout/status bar; bottom floating panel and bubbles stay clear of the Android gesture navigation bar.
- **Touch Ergonomics**: `40–44 px` touch targets inside the compact top pill; independent `52 px` circular Liquid Glass **Bookmark Bubble** rests naturally in the thumb zone (draggable along screen edges).
- **Floating Bookmark Panel**: `24 px` rounded Frosted Glass card with top drag pill, `A- / A+` font size toggle, touch-friendly `48 px` minimum row height, and bottom-right corner resize grip.
- **Strict Android Reveal Rule Preserved**: When auto-hide is enabled, tapping the PDF canvas never reveals hidden chrome — only the dedicated top reveal pill or floating bubbles toggle controls.

---

## 6. Typography System & Bookmark Font Customization

### UI & Reading Typography Hierarchy
- **Primary UI Family**: Platform-native humanist sans (`Segoe UI Variable` on Windows, `Roboto` / `SF Pro`-inspired metric scale on Android, with optional user-selectable UI/Reader font presets: *System Sans*, *Inter / Geometric*, *Literata / Editorial Serif*).
- **Type Scale**:
  - Library / Sheet Title: `20 px` · `w700` · `-0.3` tracking
  - Panel Header (`Bookmarks`, `Settings`): `15 px` · `w650` · `-0.1` tracking
  - Primary Control / Page Chip: `13 px` · `w600` · `tabularFigures`
  - Metadata / Badges (`Here`, page numbers, timestamps): `11 px` · `w600`
  - Tooltips: `12 px` · `w500`

### Adjustable Bookmark Panel Text Size (Layout-Safe)
Users can adjust bookmark text scale directly from the panel header (`A- / A+` segmented glass pill) or Settings across **5 discrete steps**:

| Step | Font Size | Line Height | Min Row Height | Indent per Nesting Level |
|---|---|---|---|---|
| **XS (Compact)** | `11.5 px` | `1.25` | `38 px` | `14 px` |
| **S** | `12.5 px` | `1.25` | `40 px` | `15 px` |
| **M (Default)** | `13.5 px` | `1.30` | `44 px` | `16 px` |
| **L** | `15.0 px` | `1.35` | `48 px` | `18 px` |
| **XL (Large)** | `17.0 px` | `1.35` | `52 px` | `18 px` (capped at depth 5) |

- **Layout safety guarantees**:
  - Row height scales smoothly with `minHeight` rather than fixed height, allowing up to 2 wrapped lines with clean ellipsis.
  - Deep nesting indentation caps at `depth * indent <= panelWidth * 0.35` so deeply nested chapters never crush title text even at `XL` font size.
  - Persisted in SQLite `settings` under `bookmark_font_scale`.

---

## 7. Liquid Glass Component Specifications

| Component | Radius | Motion | Surface Tier | Notes |
|---|---|---|---|---|
| **Floating Toolbar Pill** | `24 px` (capsule) | `220 ms` `Curves.easeOutCubic` | Tier 1 (Clear) | Movable/dockable; collapses to `48 px` bubble |
| **Toolbar & Bookmark Bubbles** | `999 px` (circle) | `200 ms` spring-like `easeOutBack` | Tier 1 (Clear) | Independent position persisted per platform; subtle edge magnetic snap |
| **Bookmark Panel** | `22 px` (desktop) / `24 px` (Android) | `220 ms` `easeOutCubic` | Tier 2 (Frosted) | 4-edge + 4-corner resize; `A- / A+` header control |
| **Markup Sub-Bar** | `20 px` | `180 ms` `easeOutCubic` | Tier 1 (Clear) | Glowing active swatch ring; attaches beneath toolbar |
| **Search Overlay** | `20 px` | `180 ms` `easeOutCubic` | Tier 1 (Clear) | Match counter pill + prev/next buttons |
| **Dialogs & Settings Sheets** | `24 px` | `200 ms` fade + `0.96→1.0` scale | Tier 3 (Sheet) | Replaces opaque Material `AlertDialog` & `SimpleDialog` |
| **Context Menus & Popups** | `16 px` | `140 ms` `easeOut` | Tier 2 (Frosted) | Custom glass popup menu route replacing plain Material menus |
| **Tooltips** | `10 px` | `120 ms` fade | Tier 1 (Clear) | Displays action + shortcut (`Ctrl+H`) |
| **Library Cards & Search Bar** | `18 px` / `20 px` | `150 ms` hover lift | Tier 2 (Frosted) | Cohesive glass aesthetic across the entire app, including empty & loading states |

---

## 8. Recommended Flutter Implementation Approach (Non-Destructive Phased Plan)

Once you approve a direction, implementation can proceed cleanly without touching Readora's PDF engine, outline writer, SAF bridge, or database integrity:

1. **Phase A — Design Tokens & Material Engine (`lib/ui/liquid_glass.dart`, `lib/ui/brand.dart`)**:
   - Upgrade `GlassSurface` to support `GlassTier` (`clear`, `frosted`, `sheet`, `solid`), directional specular `CustomPainter` rim highlight, and `GlassBubble`, `GlassDialog`, `GlassPopupMenu`, and `GlassTooltip` primitives.
   - Replace app icons & splash assets with the approved logo concept (generating Windows `.ico`, Android adaptive icons, and `assets/branding/`).
2. **Phase B — Independent Bubbles & Movable Toolbar (`lib/reader/reading_toolbar.dart`, `lib/workspace/workspace_layout.dart`)**:
   - Add `toolbarCollapsedToBubble`, `toolbarDock`/`toolbarX`/`toolbarY`, and `bookmarkCollapsedToBubble` + `bookmarkBubbleX`/`bookmarkBubbleY` to `WorkspaceLayout` (backward-compatible JSON).
   - Add animated morph transitions between expanded bars/panels and independent floating glass bubbles.
3. **Phase C — Bookmark Typography & Full-App Glass Unification (`lib/reader/bookmark_panel.dart`, `lib/library/library_panel.dart`, `lib/main.dart`)**:
   - Add `A- / A+` bookmark text scaling with layout-safe indentation cap and SQLite persistence.
   - Upgrade Library screen, Settings, Dialogs, Context Menus, Empty/Loading states, and SnackBars to Tier 2/3 Liquid Glass surfaces.
4. **Phase D — Verification & Release**:
   - Verify 60fps PDF scrolling with `GlassMode.blur` and `GlassMode.solid` on Windows & Android, run full test suites, rebuild signed releases, and update `export/Release/`.

---

## 9. Decisions Needed Before Implementation (Approval Gate)

Please let me know your selections so I can begin implementation:

1. **Logo Concept**: **Concept A (Lumina Fold)**, **Concept B (Folio Arc)**, or **Concept C (Prism Mark)** — or a blend of two?
2. **Glass Intensity**: Do you prefer the balanced translucent glass shown in the mockups, slightly clearer/more transparent glass, or slightly more frosted/opaque glass?
3. **Typography Preference**: Platform-native sans (`Segoe UI Variable` / `Roboto`) as default, or would you like custom bundled fonts (e.g., Inter / Literata)?
4. **Bubble Behavior**: Should the toolbar and bookmark bubbles snap gently to the nearest screen edge after dragging (like iOS/Android PiP bubbles), or stay anywhere freely?
