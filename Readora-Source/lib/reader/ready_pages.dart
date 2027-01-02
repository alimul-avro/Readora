import 'package:pdfrx/pdfrx.dart';

/// A heavy PDF only measures the pages that are shown, so that it opens at once. What needs the
/// text of another page asks for it here; waiting for it alone would never end.
extension ReadyPages on PdfDocument {
  static final _running = Expando<Future<void>>();

  Future<PdfPage> readyPage(int number) async {
    if (!pages[number - 1].isLoaded) {
      await reloadPages(pageNumbersToReload: [number]);
    }
    return pages[number - 1];
  }

  Future<PdfPageText> readText(int number) async =>
      (await readyPage(number)).loadStructuredText();

  /// Gets all pages ready, from page [from] on, for what reads the whole document.
  Future<void> readyAll({int from = 1}) =>
      _running[this] ??= loadPagesProgressively<void>(startPageNumber: from)
          .whenComplete(() => _running[this] = null);
}
