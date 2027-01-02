import 'dart:convert';

import 'crop_margins.dart';
import 'reading_filters.dart';

/// How one PDF is shown, besides its page, zoom, fit and rotation, which the database has.
class DocumentView {
  const DocumentView({
    this.filters,
    this.twoPages = false,
    this.crop,
    this.light,
  });

  /// Null until the user chose some for this PDF.
  final ReadingFilterSettings? filters;
  final bool twoPages;
  final ContentWidth? crop;

  /// The brightness of the screen for this PDF, if it has its own.
  final double? light;

  static String settingKey(String documentId) => 'view:$documentId';

  String encode() => jsonEncode({
    if (filters case final filters?) ...{
      'filter': filters.filter.name,
      'brightness': filters.brightness,
      'look': filters.code,
    },
    'light': ?light,
    if (twoPages) 'twoPages': true,
    if (crop case final crop?) 'crop': [crop.left, crop.right],
  });

  static DocumentView decode(String? raw) {
    if (raw == null) return const DocumentView();
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const DocumentView();
      return DocumentView(
        light: (map['light'] as num?)?.toDouble(),
        filters: switch ((map['filter'], map['brightness'])) {
          _ when map['look'] is String => ReadingFilterSettings.fromCode(
            map['look'] as String,
          ),
          (final String filter, final num brightness) =>
            const ReadingFilterSettings().copyWith(
              filter: PdfReadingFilter.fromName(filter),
              brightness: brightness.toDouble(),
            ),
          _ => null,
        },
        twoPages: map['twoPages'] == true,
        crop: switch (map['crop']) {
          [final num left, final num right] when 0 <= left && left < right => (
            left: left.toDouble(),
            right: right.toDouble(),
          ),
          _ => null,
        },
      );
    } on FormatException {
      return const DocumentView();
    }
  }
}
