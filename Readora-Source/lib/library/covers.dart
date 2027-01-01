import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../book/book.dart';
import '../platform/device.dart';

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
    await _tidy(folder);
    _folder = folder;
    if (!_disposed) notifyListeners();
  }();

  /// Keeps the newest pictures, as long as they take little space.
  Future<void> _tidy(Directory folder) async {
    final files = <(File, FileStat)>[
      await for (final entry in folder.list())
        if (entry is File) (entry, await entry.stat()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var size = 0;
    var places = 0;
    for (final (index, (file, stat)) in files.indexed) {
      size += stat.size;
      if (file.path.endsWith(_place)) places++;
      if (index >= 600 || size > 40 << 20 || places > 30) {
        try {
          await file.delete();
          if (file.path.endsWith(_place)) places--;
          continue;
        } on FileSystemException {
          // In use. It goes next time.
        }
      }
      _known.add(file.path.split(RegExp(r'[/\\]')).last);
    }
  }

  static const _place = '.place.png';

  /// What was last seen of [id], to show it while the PDF opens.
  File? placeOf(String id) {
    final folder = _folder;
    final name = '${_nameOf(id)}$_place';
    return folder != null && _known.contains(name)
        ? File('${folder.path}${Platform.pathSeparator}$name')
        : null;
  }

  /// Keeps [image] as what was last seen of [id], and disposes it.
  Future<void> keepPlace(String id, ui.Image image) async {
    try {
      await _load();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final name = '${_nameOf(id)}$_place';
      final file = File('${_folder!.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      await FileImage(file).evict();
      _known.add(name);
    } finally {
      image.dispose();
    }
  }

  /// Deletes all pictures.
  Future<void> clear() async {
    await _load();
    for (final name in _known.toList()) {
      try {
        await File('${_folder!.path}${Platform.pathSeparator}$name').delete();
      } on FileSystemException {
        continue;
      }
      _known.remove(name);
    }
    _tried.clear();
    if (!_disposed) notifyListeners();
  }

  /// Whether no covers are made, as nobody looks at the app.
  bool get resting => _resting;
  bool _resting = false;
  set resting(bool value) {
    _resting = value;
    if (!value) unawaited(_work());
  }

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
    if (id.startsWith('file:') && !isBook(id) && _tried.add(id)) {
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
    if (_working || _wanted.isEmpty) return;
    _working = true;
    if (await Device.lowBattery()) {
      pause();
    }
    while (_wanted.isNotEmpty && !_disposed && !_resting) {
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

  /// Makes the cover of a book from one of its pictures, unless there is one.
  Future<void> makeFrom(String id, Picture picture) async {
    await _load();
    final name = _nameOf(id);
    if (_known.contains(name)) return;
    final codec = await ui.instantiateImageCodec(
      await picture.load(),
      targetWidth: _width.round(),
    );
    final ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return;
    await File('${_folder!.path}${Platform.pathSeparator}$name').writeAsBytes(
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
      for (final file in [name, '$name$_place']) {
        if (!_known.remove(file)) continue;
        await File('${_folder!.path}${Platform.pathSeparator}$file').delete();
      }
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
