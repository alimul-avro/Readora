import 'package:pdfrx/pdfrx.dart';

/// Reading layout chosen by the user. Persisted per document.
enum ReaderViewMode {
  fitWidth('Fit width'),
  fitPage('Fit page'),
  actualSize('Actual size');

  const ReaderViewMode(this.label);
  final String label;

  PdfFitMode get fitMode => switch (this) {
    ReaderViewMode.fitWidth => PdfFitMode.fill,
    ReaderViewMode.fitPage => PdfFitMode.fit,
    ReaderViewMode.actualSize => PdfFitMode.none,
  };

  static ReaderViewMode fromName(String? value) => ReaderViewMode.values
      .firstWhere((mode) => mode.name == value, orElse: () => fitWidth);
}
