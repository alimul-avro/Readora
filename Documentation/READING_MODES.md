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

## Scope & Persistence

- Applied strictly to `_buildViewer(context)` via `ColorFiltered` — toolbars, bookmarks, search, dialogs, and saved PDF files remain untouched.
- Persisted globally in SQLite `settings['reading_brightness']` and `settings['reading_filter']`.
