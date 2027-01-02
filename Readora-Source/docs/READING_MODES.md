# Reading Display, Brightness & PDF Filters

Implemented in `lib/reader/reading_filters.dart` and opened via the Reading Toolbar brightness icon or Settings.

## Modes & Controls

- **PDF Brightness**: Slider (`45%–135%`), decrease/increase buttons, and one-tap **Reset** (`100%`). Adjusts only the rendered PDF viewport, never system-wide display brightness.
- **Reading Filters**:
  - **Normal**: Unmodified PDF colors (zero `ColorFiltered` GPU cost).
  - **Smart Dark**: Hue-preserving luminance-inverted dark reading matrix (white pages become deep charcoal while colored ink hues remain readable).
  - **Inverted**: Classic full RGB inversion.
  - **Warm**: Soft amber reading tint reducing blue glare.
  - **Grayscale**: Rec.709 luminance grayscale.
  - **Cream paper, Sepia, Soft gray, green, blue, rose**: white becomes the paper color and black the ink, colors stay.
  - **True black, Midnight blue, Forest night**: the same on a dark paper, with hues kept.
  - **Amber night, Red night**: only two colors.
  - **Strong contrast, Like e-ink**: darker letters, in color or gray.
- The brightness of the screen itself is in `lib/platform/screen_light.dart`.

## Scope & Persistence

- Applied strictly to `_buildViewer(context)` via `ColorFiltered` — toolbars, bookmarks, search, dialogs, and saved PDF files remain untouched.
- Persisted globally in SQLite `settings['reading_brightness']` and `settings['reading_filter']`.

## Own modes and changes by themselves

- `ReadingFilterSettings` also has own colors, strength, contrast, warmth, less blue light and letters without color noise. `code` and `fromCode` turn all of it into a short text for storing and sharing.
- `_shownFilters` in `lib/reader/screen/look.dart` decides what is seen: the night mode, then that of the PDF, its folder, scans, and the usual one.
- `lib/reader/page_look.dart` draws paper, edges and corners, and finds pictures so that they keep their colors.
- All choices are in `lib/core/look.dart`, and `Look.snapshot` is what a profile keeps.
