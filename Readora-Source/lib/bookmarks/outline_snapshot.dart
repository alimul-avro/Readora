import 'dart:convert';

import 'package:pdf_document/pdf_document.dart';

/// Comparable snapshot of the outline fields Readora understands: title,
/// destination page/fit/parameters, supported style flags and hierarchy.
/// Used after writing a PDF to prove the saved outline matches the candidate.
List<Object?> outlineSnapshot(List<PdfOutlineItem> items) => [
  for (final item in items)
    <Object?>[
      item.title,
      item.destination?.pageIndex,
      item.destination?.fit,
      item.destination?.params,
      item.bold,
      item.italic,
      outlineSnapshot(item.children),
    ],
];

bool sameOutlineSnapshot(List<PdfOutlineItem> a, List<PdfOutlineItem> b) =>
    jsonEncode(outlineSnapshot(a)) == jsonEncode(outlineSnapshot(b));
