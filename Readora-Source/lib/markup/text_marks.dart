import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:pdf_cos/pdf_cos.dart' show CosArray, CosInteger, CosReal;
import 'package:pdf_document/pdf_document.dart' as doc;
import 'package:pdfrx/pdfrx.dart';

import '../bookmarks/mapped_file.dart';
import '../bookmarks/outline_change.dart';
import '../bookmarks/pdf_append.dart';

enum MarkKind {
  highlight('Highlight', 'Highlight', 0xFFD100),
  underline('Underline', 'Underline', 0x10A010),
  note('Note', 'Text', 0xFFD100),
  drawing('Drawing', 'Ink', 0xD02020);

  const MarkKind(this.label, this.subtype, this.color);

  final String label;

  /// Its name in a PDF.
  final String subtype;

  /// Its usual colour.
  final int color;

  static MarkKind? ofSubtype(String? subtype) => switch (subtype) {
    'Square' || 'Circle' || 'Line' || 'PolyLine' || 'Polygon' => drawing,
    _ => values.where((kind) => kind.subtype == subtype).firstOrNull,
  };
}

/// Colours for highlights that leave black text readable.
const highlightColors = {
  0xFFD100: 'Yellow',
  0x8BE36B: 'Green',
  0x7FD4FF: 'Blue',
  0xFFA3C7: 'Pink',
  0xFFB35C: 'Orange',
  0xCDB0FF: 'Purple',
};

/// Left, bottom, right and top in the coordinates of the page.
typedef MarkRect = (double, double, double, double);

/// A highlight, an underline or a note. They are standard PDF annotations once saved.
class TextMark {
  TextMark({
    required this.page,
    required this.kind,
    required this.rects,
    required this.text,
    int? color,
    this.name,
    this.object,
    this.stored = false,
    this.shown = false,
  }) : color = color ?? kind.color;

  /// One-based.
  final int page;
  final MarkKind kind;
  final List<MarkRect> rects;

  /// What a note says, or the text that is marked.
  final String text;
  final int color;

  /// Its name in the PDF. Marks of other programs may have none.
  final String? name;

  /// The number of its object, when it was read from the PDF.
  final int? object;

  /// Whether it is in the PDF.
  bool stored;

  /// Whether the viewer draws it. It doesn't before it has loaded the saved PDF again.
  bool shown;

  bool isSame(TextMark other) =>
      name != null && name == other.name ||
      object != null && object == other.object;

  /// A copy that isn't in the PDF yet.
  TextMark changed({List<MarkRect>? rects, String? text, int? color}) =>
      TextMark(
        page: page,
        kind: kind,
        rects: rects ?? this.rects,
        text: text ?? this.text,
        color: color ?? this.color,
        name: newName(),
      );

  /// When it was made, or 0 when another program made it.
  int get made => switch (name?.split('-')) {
    ['readora', final time, _] => int.tryParse(time) ?? 0,
    _ => 0,
  };

  static int _last = 0;
  static String newName() =>
      'readora-${DateTime.now().microsecondsSinceEpoch}-${_last++}';
}

/// Lists [marks] as text, in the order of the PDF.
String marksToText(String title, Iterable<TextMark> marks) {
  final sorted = marks.toList()
    ..sort((a, b) {
      if (a.page != b.page) return a.page.compareTo(b.page);
      if (a.rects.isEmpty || b.rects.isEmpty) return 0;
      return b.rects.first.$4.compareTo(a.rects.first.$4);
    });
  final lines = [title];
  var page = 0;
  for (final mark in sorted) {
    if (mark.kind == MarkKind.drawing) continue;
    if (mark.page != page) {
      page = mark.page;
      lines.addAll(['', 'Page $page']);
    }
    final text = mark.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    lines.add(
      text.isEmpty ? '- ${mark.kind.label}' : '- ${mark.kind.label}: $text',
    );
  }
  return '${lines.join('\r\n')}\r\n';
}

/// The size of the sign of a note.
const double noteSize = 20;

typedef NewMark = ({
  int page,
  MarkKind kind,
  List<MarkRect> rects,
  String text,
  int color,
  String? name,
});

/// Adds marks to a PDF and removes others.
class MarksChange extends PdfChange {
  MarksChange({
    Iterable<TextMark> add = const [],
    Iterable<TextMark> remove = const [],
  }) : add = [
         for (final mark in add)
           (
             page: mark.page,
             kind: mark.kind,
             rects: mark.rects,
             text: mark.text,
             color: mark.color,
             name: mark.name,
           ),
       ],
       remove = [
         for (final mark in remove)
           (page: mark.page, name: mark.name, object: mark.object),
       ];

  final List<NewMark> add;
  final List<({int page, String? name, int? object})> remove;

  @override
  void apply(
    doc.PdfDocument document,
    doc.PdfEditor editor,
    OutlineSnapshot outline,
  ) {
    for (final number in {for (final mark in remove) mark.page}) {
      if (number < 1 || number > document.pageCount) continue;
      final gone = remove.where((mark) => mark.page == number);
      editor.removeAnnotations(number - 1, [
        for (final annotation in document.page(number - 1).annotations)
          if (gone.any(
            (mark) =>
                mark.name != null && mark.name == annotation.name ||
                mark.object != null &&
                    mark.object ==
                        document.cos.referenceTo(annotation.dict)?.objectNumber,
          ))
            annotation,
      ]);
    }
    for (final mark in add) {
      final page = mark.page - 1;
      if (page < 0 || page >= document.pageCount || mark.rects.isEmpty) {
        throw RangeError('That page is outside this document.');
      }
      // The viewer counts from the corner of what it shows.
      final box = document.page(page).cropBox;
      final rects = [
        for (final (left, bottom, right, top) in mark.rects)
          doc.PdfRect(
            left + box.left,
            bottom + box.bottom,
            right + box.left,
            top + box.bottom,
          ),
      ];
      switch (mark.kind) {
        case MarkKind.highlight:
          editor.addHighlight(page, rects, color: mark.color, name: mark.name);
        case MarkKind.underline:
          editor.addUnderline(page, rects, color: mark.color, name: mark.name);
        case MarkKind.note:
          editor.addNote(
            page,
            rects.first.left,
            rects.first.top,
            mark.text,
            color: mark.color,
            name: mark.name,
          );
        case MarkKind.drawing:
          // MarkupChange adds these.
          throw UnsupportedError('A drawing cannot be added as a mark.');
      }
    }
  }
}

/// The highlights, underlines and notes in the PDF at [path], also those of other programs.
Future<List<TextMark>> readMarks(String path, {String password = ''}) async =>
    (await readContent(path, password: password)).marks;

/// What the viewer doesn't tell: the marks, the colours of the bookmarks as [outlineColors], and
/// whether there is a form.
typedef PdfContent = ({List<TextMark> marks, List<Object?> colors, bool form});

Future<PdfContent> readContent(String path, {String password = ''}) =>
    Isolate.run(
      () => withFileBytes(path, (bytes) {
        final document = doc.PdfDocument.open(bytes, password: password);
        final marks = <TextMark>[];
        for (var i = 0; i < document.pageCount; i++) {
          final page = document.page(i);
          if (!page.dict.containsKey('Annots')) continue;
          for (final annotation in page.annotations) {
            final kind = MarkKind.ofSubtype(annotation.subtype);
            final object = document.cos
                .referenceTo(annotation.dict)
                ?.objectNumber;
            if (kind == null || object == null) continue;
            final box = page.cropBox;
            final lines = kind == MarkKind.note || kind == MarkKind.drawing
                ? const <doc.PdfRect>[]
                : _quads(document, annotation.dict['QuadPoints']);
            marks.add(
              TextMark(
                page: i + 1,
                kind: kind,
                rects: [
                  for (final rect in lines.isEmpty ? [annotation.rect] : lines)
                    (
                      rect.left - box.left,
                      rect.bottom - box.bottom,
                      rect.right - box.left,
                      rect.top - box.bottom,
                    ),
                ],
                text: annotation.contents?.trim() ?? '',
                color: annotation.color,
                name: annotation.name,
                object: object,
                stored: true,
                shown: true,
              ),
            );
          }
        }
        final form = doc.PdfAcroForm.of(document);
        return (
          marks: marks,
          colors: outlineColors(outlineSnapshot(document)),
          form: form != null && form.fields.isNotEmpty,
        );
      }),
    );

/// One rectangle for each line of a mark. Its corners come in any order.
List<doc.PdfRect> _quads(doc.PdfDocument document, dynamic raw) {
  final array = document.cos.resolve(raw);
  if (array is! CosArray) return const [];
  final numbers = [
    for (final item in array.items)
      switch (document.cos.resolve(item)) {
        CosInteger(:final value) => value.toDouble(),
        CosReal(:final value) => value,
        _ => double.nan,
      },
  ];
  if (numbers.any((number) => !number.isFinite)) return const [];
  return [
    for (var i = 0; i + 7 < numbers.length; i += 8)
      doc.PdfRect(
        [for (var k = 0; k < 8; k += 2) numbers[i + k]].reduce(math.min),
        [for (var k = 1; k < 8; k += 2) numbers[i + k]].reduce(math.min),
        [for (var k = 0; k < 8; k += 2) numbers[i + k]].reduce(math.max),
        [for (var k = 1; k < 8; k += 2) numbers[i + k]].reduce(math.max),
      ),
  ];
}

/// One mark for each page of a selection, with one rectangle for each line.
List<TextMark> marksOfSelection(
  List<PdfPageTextRange> ranges,
  MarkKind kind, {
  int? color,
}) => [
  for (final range in ranges)
    if (linesOf(range.pageText.charRects.sublist(range.start, range.end))
        case final rects when rects.isNotEmpty)
      TextMark(
        page: range.pageNumber,
        kind: kind,
        rects: rects,
        text: range.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
        color: color,
        name: TextMark.newName(),
      ),
];

/// Joins the boxes of characters to one box for each line.
List<MarkRect> linesOf(List<PdfRect> characters) {
  final lines = <MarkRect>[];
  for (final c in characters) {
    if (c.isEmpty) continue;
    if (lines.isNotEmpty) {
      final (left, bottom, right, top) = lines.last;
      final shared = math.min(top, c.top) - math.max(bottom, c.bottom);
      // On the same line, and not in the next column.
      if (shared > math.min(top - bottom, c.height) * .4 &&
          c.left < right + (top - bottom) * 3 &&
          c.right > left - (top - bottom) * 3) {
        lines.last = (
          math.min(left, c.left),
          math.min(bottom, c.bottom),
          math.max(right, c.right),
          math.max(top, c.top),
        );
        continue;
      }
    }
    lines.add((c.left, c.bottom, c.right, c.top));
  }
  return lines;
}

/// Draws the marks that the viewer doesn't draw itself.
void paintMarks(
  Canvas canvas,
  Rect pageRect,
  PdfPage page,
  List<TextMark> marks,
) {
  for (final mark in marks) {
    if (mark.shown || mark.page != page.pageNumber) continue;
    final color = Color(0xFF000000 | mark.color);
    for (final (left, bottom, right, top) in mark.rects) {
      final rect = PdfRect(
        left,
        top,
        right,
        bottom,
      ).toRectInDocument(page: page, pageRect: pageRect);
      switch (mark.kind) {
        case MarkKind.drawing:
          break;
        case MarkKind.highlight:
          canvas.drawRect(
            rect,
            Paint()
              ..color = color
              ..blendMode = BlendMode.multiply,
          );
        case MarkKind.underline:
          canvas.drawLine(
            rect.bottomLeft,
            rect.bottomRight,
            Paint()
              ..color = color
              ..strokeWidth = math.max(1, rect.height / 14),
          );
        case MarkKind.note:
          final sign = RRect.fromRectAndRadius(
            rect,
            Radius.circular(rect.width / 6),
          );
          canvas.drawRRect(sign, Paint()..color = color);
          final line = Paint()
            ..color = const Color(0xFF333333)
            ..strokeWidth = rect.height / 14;
          for (final y in [.3, .5, .7]) {
            canvas.drawLine(
              Offset(rect.left + rect.width * .2, rect.top + rect.height * y),
              Offset(rect.right - rect.width * .2, rect.top + rect.height * y),
              line,
            );
          }
      }
    }
  }
}

/// The mark at [point] of a page, or null. Notes lie on top.
TextMark? markAt(Iterable<TextMark> marks, int page, PdfPoint point) {
  TextMark? found;
  for (final mark in marks) {
    if (mark.page != page) continue;
    final note = mark.kind == MarkKind.note;
    if (found != null && !note) continue;
    if (mark.rects.any((rect) => _holds(rect, point, note ? 4 : 1))) {
      found = mark;
    }
  }
  return found;
}

bool _holds(MarkRect rect, PdfPoint point, double margin) {
  final (left, bottom, right, top) = rect;
  return point.x >= left - margin &&
      point.x <= right + margin &&
      point.y >= bottom - margin &&
      point.y <= top + margin;
}
