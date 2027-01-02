import 'dart:io';
import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart';

/// A heavy PDF only measures the pages that are shown, so that it opens at once. What needs the
/// text of another page asks for it here; waiting for it alone would never end.
extension ReadyPages on PdfDocument {
  Future<PdfPage> readyPage(int number) async {
    if (!pages[number - 1].isLoaded) {
      await reloadPages(pageNumbersToReload: [number]);
    }
    return pages[number - 1];
  }

  Future<PdfPageText> readText(int number) async =>
      (await readyPage(number)).loadStructuredText();
}

/// Reads many pages of a PDF, one after the other.
///
/// An open PDF keeps every picture that it came across, so reading all of a heavy one would need
/// as much memory as the file is large. With a path the pages are read from the file by a
/// document of its own, which is opened again from time to time.
class PageReader {
  PageReader(this._document, {this._path, this._password});

  static const _most = 64 << 20;

  final PdfDocument _document;
  final String? _path;
  final String? _password;
  PdfDocument? _own;
  var _left = 0;

  Future<PdfPage> page(int number) async {
    final path = _path;
    if (path == null) return _document.readyPage(number);
    if (_left-- <= 0) {
      await close();
      var asked = false;
      _own = await PdfDocument.openFile(
        path,
        useProgressiveLoading: true,
        passwordProvider: () {
          if (asked) return null;
          asked = true;
          return _password;
        },
      );
      final size = math.max(1, File(path).lengthSync());
      _left = math.max(8, _most * _document.pages.length ~/ size) - 1;
    }
    return _own!.readyPage(number);
  }

  Future<PdfPageText> text(int number) async =>
      (await page(number)).loadStructuredText();

  Future<void> close() async {
    final own = _own;
    _own = null;
    _left = 0;
    await own?.dispose();
  }
}
