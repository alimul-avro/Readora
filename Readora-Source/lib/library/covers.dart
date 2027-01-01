import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

/// Small pictures of first pages for the library. They are kept in the cache of the app. PDFs
/// with a password get none, because anyone could look at it there.
class Covers extends ChangeNotifier {
  static const double _width = 200;

  Directory? _folder;
  Future<void>? _loading;
  final Set<String> _known = {};
  final Set<String> _tried = {};
  final List<String> _wanted = [];
  bool _working = false;
  bool _disposed = false;

  static String _nameOf(String id) => '${sha1.convert(utf8.encode(id))}.png';

  Future<void> _load() => _loading ??= () async {
    final cache = await getApplicationCacheDirectory();
    final folder = Directory('${cache.path}${Platform.pathSeparator}covers');
    await folder.create(recursive: true);
    await for (final entry in folder.list()) {
      _known.add(entry.path.split(RegExp(r'[/\\]')).last);
    }
    _folder = folder;
    if (!_disposed) notifyListeners();
  }();

  /// The cover of [id] when there is one. Otherwise it is made later, one after the other, for
  /// PDFs that can simply be read from the disk.
  File? of(String id) {
    final folder = _folder;
    if (folder == null) {
      unawaited(_load().catchError((Object _) {}));
      return null;
    }
    final name = _nameOf(id);
    if (_known.contains(name)) {
      return File('${folder.path}${Platform.pathSeparator}$name');
    }
    if (id.startsWith('file:') && _tried.add(id)) {
      _wanted.add(id);
      unawaited(_work());
    }
    return null;
  }

  /// Leaves the disk and the processor to the PDF that is being opened.
  void pause() {
    _tried.removeAll(_wanted);
    _wanted.clear();
  }

  Future<void> _work() async {
    if (_working) return;
    _working = true;
    while (_wanted.isNotEmpty && !_disposed) {
      // What came into view last is probably still in view.
      final id = _wanted.removeLast();
      PdfDocument? document;
      try {
        document = await PdfDocument.openFile(
          Uri.parse(id).toFilePath(),
          useProgressiveLoading: true,
        );
        await make(id, document);
      } catch (_) {
        // Moved, broken, or with a password.
      } finally {
        await document?.dispose();
      }
    }
    _working = false;
  }

  /// Makes the cover of an open PDF, unless there is one.
  Future<void> make(String id, PdfDocument document) async {
    await _load();
    final folder = _folder;
    final name = _nameOf(id);
    if (folder == null || _known.contains(name) || document.pages.isEmpty) {
      return;
    }
    final page = document.pages.first;
    final picture = await page.render(
      fullWidth: _width,
      fullHeight: _width * page.height / page.width,
      backgroundColor: 0xFFFFFFFF,
    );
    if (picture == null) return;
    final ui.Image image;
    try {
      image = await picture.createImage();
    } finally {
      picture.dispose();
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return;
    await File('${folder.path}${Platform.pathSeparator}$name').writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    _known.add(name);
    if (!_disposed) notifyListeners();
  }

  Future<void> remove(String id) async {
    try {
      await _load();
      final name = _nameOf(id);
      _tried.remove(id);
      if (!_known.remove(name)) return;
      await File('${_folder!.path}${Platform.pathSeparator}$name').delete();
    } catch (_) {
      // Android empties the cache when it needs the space.
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
