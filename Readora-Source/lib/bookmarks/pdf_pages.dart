import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'bookmark_move_engine.dart';
import 'mapped_file.dart';
import 'outline_change.dart';
import 'pdf_append.dart';

/// Turns, deletes and reorders pages. Bookmarks go with their pages.
class PagesChange extends PdfChange {
  const PagesChange(this.order, [this.turns = const {}]);

  /// The pages that stay, in their new order, by the zero-based place that they have now.
  final List<int> order;

  /// By how many degrees pages are turned clockwise, by the place that they have now.
  final Map<int, int> turns;

  @override
  int pagesAfter(int count) => order.length;

  @override
  void apply(PdfDocument document, PdfEditor editor, OutlineSnapshot outline) {
    final count = document.pageCount;
    final kept = order.toSet();
    if (order.isEmpty ||
        kept.length != order.length ||
        order.any((page) => page < 0 || page >= count)) {
      throw ArgumentError('These pages are not in this document.');
    }
    _leaveBookmarks(document, editor, outline, kept);
    for (final degrees in {...turns.values}) {
      if (degrees % 360 == 0) continue;
      editor.rotatePages([
        for (final MapEntry(key: page, value: by) in turns.entries)
          if (by == degrees && kept.contains(page)) page,
      ], degrees);
    }
    final stay = [
      for (var page = 0; page < count; page++)
        if (kept.contains(page)) page,
    ];
    if (stay.length < count) {
      editor.removePages([
        for (var page = 0; page < count; page++)
          if (!kept.contains(page)) page,
      ]);
    }
    final place = {for (final (index, page) in stay.indexed) page: index};
    final next = [for (final page in order) place[page]!];
    if (next.indexed.any((entry) => entry.$1 != entry.$2)) {
      editor.reorderPages(next);
    }
    final target = {for (final (index, page) in order.indexed) page: index};
    void count_(OutlineSnapshot items) {
      for (final item in items) {
        if (item[1] case final int page) item[1] = target[page];
        count_(item[8]! as OutlineSnapshot);
      }
    }

    count_(outline);
  }
}

/// Whether a bookmark still leads somewhere when only the pages [kept] are left.
bool _keeps(List<Object?> item, Set<int> kept) {
  final children = item[8]! as OutlineSnapshot;
  if (children.any((child) => _keeps(child, kept))) return true;
  final page = item[1] as int?;
  // One without a page may open a web page.
  return page == null ? children.isEmpty : kept.contains(page);
}

int? _firstPage(List<Object?> item, Set<int> kept) {
  final page = item[1] as int?;
  if (page != null && kept.contains(page)) return page;
  for (final child in item[8]! as OutlineSnapshot) {
    final page = _firstPage(child, kept);
    if (page != null) return page;
  }
  return null;
}

/// Removes the bookmarks of pages that go. One with others below it that stay opens the first
/// of their pages.
void _leaveBookmarks(
  PdfDocument document,
  PdfEditor editor,
  OutlineSnapshot outline,
  Set<int> kept,
) {
  final deletes = <OutlineStep>[];
  void delete(OutlineSnapshot items, List<int> path) {
    for (var i = items.length - 1; i >= 0; i--) {
      if (_keeps(items[i], kept)) {
        delete(items[i][8]! as OutlineSnapshot, [...path, i]);
      } else {
        deletes.add(OutlineDeleteStep([...path, i]));
      }
    }
  }

  delete(outline, const []);
  if (deletes.isNotEmpty) {
    OutlineChange(deletes).apply(document, editor, outline);
  }
  final moved = <DestinationEdit>[];
  void move(OutlineSnapshot items, List<int> path) {
    for (final (i, item) in items.indexed) {
      final page = item[1] as int?;
      if (page != null && !kept.contains(page)) {
        final next = _firstPage(item, kept);
        if (next != null) {
          moved.add((path: [...path, i], pageIndex: next, top: null));
        }
      }
      move(item[8]! as OutlineSnapshot, [...path, i]);
    }
  }

  move(outline, const []);
  if (moved.isNotEmpty) {
    OutlineChange(const [], moved).apply(document, editor, outline);
  }
}

/// Moves the [chosen] pages of [order] by one place to the front, or to the back.
List<int> movePages(List<int> order, Set<int> chosen, {required bool back}) {
  final result = List<int>.of(order);
  void swap(int from, int to) {
    if (to < 0 || to >= result.length) return;
    if (!chosen.contains(result[from]) || chosen.contains(result[to])) return;
    final page = result[from];
    result[from] = result[to];
    result[to] = page;
  }

  if (back) {
    for (var i = result.length - 1; i >= 0; i--) {
      swap(i, i + 1);
    }
  } else {
    for (var i = 0; i < result.length; i++) {
      swap(i, i - 1);
    }
  }
  return result;
}

/// Puts the [chosen] pages together so that the first of them gets the one-based [place].
List<int> placePages(List<int> order, Set<int> chosen, int place) {
  final rest = [
    for (final page in order)
      if (!chosen.contains(page)) page,
  ];
  return rest..insertAll((place - 1).clamp(0, rest.length), [
    for (final page in order)
      if (chosen.contains(page)) page,
  ]);
}

/// A PDF to merge: what its bookmark is called, its path and its password.
typedef MergeSource = ({String title, String path, String password});

/// Writes all pages of [sources] to the new file [target]. Bookmarks, links and forms are kept.
/// A PDF without bookmarks gets one with its name.
Future<void> mergePdfs(List<MergeSource> sources, String target) =>
    Isolate.run(() => mergePdfsSync(sources, target));

void mergePdfsSync(List<MergeSource> sources, String target) {
  final opened = <PdfDocument>[];
  // The content of all files is needed until the end, so each is opened inside the one before.
  void open(int index) {
    if (index == sources.length) {
      _merge(sources, opened, target);
      return;
    }
    final source = sources[index];
    withFileBytes(source.path, (bytes) {
      try {
        opened.add(openChangeable(bytes, source.password));
      } on UnsupportedError catch (error) {
        throw UnsupportedError('${source.title}: ${error.message}');
      } catch (_) {
        throw StateError('${source.title} could not be read.');
      }
      open(index + 1);
    });
  }

  if (sources.length < 2) throw ArgumentError('Choose at least two PDFs.');
  open(0);
}

void _merge(
  List<MergeSource> sources,
  List<PdfDocument> documents,
  String target,
) {
  final first = documents.first;
  final editor = PdfEditor(first);
  var pages = first.pageCount;
  void name(int index, int page) {
    if (PdfOutline.of(documents[index]).isEmpty) {
      editor.addOutlineItem(sources[index].title, pageIndex: page);
    }
  }

  // Looked at before the bookmarks of the others come in.
  name(0, 0);
  for (var i = 1; i < documents.length; i++) {
    final count = documents[i].pageCount;
    editor.appendPagesFrom(documents[i]);
    name(i, pages);
    pages += count;
  }
  final tail = editor.saveTail();
  final file = File(target);
  try {
    File(sources.first.path).copySync(target);
    file.writeAsBytesSync(tail, mode: FileMode.append, flush: true);
    withFileBytes(target, (bytes) {
      final saved = PdfDocument.open(bytes, password: sources.first.password);
      if (saved.pageCount != pages) {
        throw StateError('The merged PDF could not be verified.');
      }
    });
  } catch (_) {
    if (file.existsSync()) file.deleteSync();
    rethrow;
  }
}

/// Writes the zero-based [pages] of the PDF at [source] to the new file [target], with their
/// bookmarks. The new file has no password.
Future<void> extractPdfPages(
  String source,
  String target,
  List<int> pages, {
  String password = '',
}) => Isolate.run(
  () => extractPdfPagesSync(source, target, pages, password: password),
);

void extractPdfPagesSync(
  String source,
  String target,
  List<int> pages, {
  String password = '',
}) => withFileBytes(source, (bytes) {
  final document = openChangeable(bytes, password);
  var output = document.extractPages(pages);
  final outline = outlineSnapshot(document);
  final place = {for (final (index, page) in pages.indexed) page: index};
  final kept = place.keys.toSet();
  final result = PdfDocument.open(output);
  final editor = PdfEditor(result);
  void add(OutlineSnapshot items, dynamic parent) {
    for (final item in items) {
      final page = _firstPage(item, kept);
      if (page == null) continue;
      final title = (item[0]! as String).trim();
      final ref = editor.addOutlineItem(
        title.isEmpty ? 'Page ${place[page]! + 1}' : title,
        pageIndex: place[page],
        parent: parent,
        color: outlineColor(item),
        open: item[4]! as bool,
        bold: item[5]! as bool,
        italic: item[6]! as bool,
      );
      add(item[8]! as OutlineSnapshot, ref);
    }
  }

  add(outline, null);
  if (editor.hasChanges) output = editor.save();
  if (PdfDocument.open(output).pageCount != pages.length) {
    throw StateError('The new PDF could not be verified.');
  }
  File(target).writeAsBytesSync(output, flush: true);
});

/// Reads ranges such as `1-3, 7, 10-12`. Each becomes a list of zero-based pages.
/// Throws a [FormatException] for anything else.
List<List<int>> readPageRanges(String text, int pageCount) => [
  for (final range in PdfSplitter.parseRanges(text, pageCount: pageCount))
    [for (var page = range.start; page <= range.end; page++) page],
];

enum ShrinkLevel {
  lossless('Same quality', 'Only removes what is stored twice or not used.'),
  reading('Good for reading', 'Pictures get 150 dots per inch.', 150, 75),
  small('As small as possible', 'Pictures get 96 dots per inch.', 96, 60);

  const ShrinkLevel(
    this.label,
    this.description, [
    this.dpi,
    this.quality = 85,
  ]);

  final String label;
  final String description;
  final double? dpi;
  final int quality;
}

/// Writes a smaller copy of the PDF at [source] to [target]. Returns both sizes. Nothing is
/// written when it can't get smaller.
Future<({int before, int after})> shrinkPdf(
  String source,
  String target,
  ShrinkLevel level,
) => Isolate.run(() => shrinkPdfSync(source, target, level));

({int before, int after}) shrinkPdfSync(
  String source,
  String target,
  ShrinkLevel level,
) => withFileBytes(source, (bytes) {
  final document = openChangeable(bytes);
  final result = PdfCompressor.optimize(
    document,
    options: PdfCompressionOptions(
      targetDpi: level.dpi,
      jpegQuality: level.quality,
    ),
  );
  if (result.bytesAfter < result.bytesBefore) {
    final saved = PdfDocument.open(result.bytes);
    if (saved.pageCount != document.pageCount ||
        !sameOutlineSnapshot(
          outlineSnapshot(document),
          outlineSnapshot(saved),
        )) {
      throw StateError('The smaller PDF could not be verified.');
    }
    File(target).writeAsBytesSync(result.bytes, flush: true);
  }
  return (before: result.bytesBefore, after: result.bytesAfter);
});

/// Writes the PDF at [source] to [target] without the old parts that earlier saves left in it.
/// Everything that is seen stays exactly as it is.
Future<({int before, int after})> tidyPdf(String source, String target) =>
    Isolate.run(() => tidyPdfSync(source, target));

({int before, int after}) tidyPdfSync(String source, String target) =>
    withFileBytes(source, (bytes) {
      final document = openChangeable(bytes);
      final result = _rewritten(document);
      if (!sameOutlineSnapshot(
        outlineSnapshot(document),
        outlineSnapshot(PdfDocument.open(result)),
      )) {
        throw StateError('The tidy PDF could not be verified.');
      }
      File(target).writeAsBytesSync(result, flush: true);
      return (before: bytes.length, after: result.length);
    });

/// Writes what can be read of the damaged PDF at [source] to [target]. Returns the number of
/// pages.
Future<int> repairPdf(String source, String target) =>
    Isolate.run(() => repairPdfSync(source, target));

int repairPdfSync(String source, String target) =>
    withFileBytes(source, (bytes) {
      final PdfDocument document;
      try {
        document = PdfDocument.open(bytes);
        if (document.pageCount == 0) throw StateError('No pages.');
      } catch (_) {
        throw StateError('Too much of this PDF is missing to repair it.');
      }
      File(target).writeAsBytesSync(_rewritten(document), flush: true);
      return document.pageCount;
    });

Uint8List _rewritten(PdfDocument document) {
  final bytes = PdfCompressor.optimize(
    document,
    options: const PdfCompressionOptions(targetDpi: null),
  ).bytes;
  if (PdfDocument.open(bytes).pageCount != document.pageCount) {
    throw StateError('The new PDF could not be verified.');
  }
  return bytes;
}
