import 'package:flutter/services.dart';

/// A provider document streamed into the app cache by [AndroidDocuments].
///
/// The PDF itself never crosses the platform channel: only this small record
/// does. `path` points at a cache file the viewer and the save pipeline stream
/// from, so a 400 MB document costs a bounded buffer instead of a 400 MB
/// `ByteArrayOutputStream` plus a 400 MB channel payload.
class AndroidStagedDocument {
  const AndroidStagedDocument({
    required this.path,
    required this.digest,
    required this.length,
    this.writable = false,
  });

  final String path;
  final String digest;
  final int length;
  final bool writable;
}

/// One folder or PDF entry returned by Android SAF folder listing.
class AndroidTreeEntry {
  const AndroidTreeEntry({
    required this.documentId,
    required this.uri,
    required this.name,
    required this.isDirectory,
    this.size,
    this.modifiedMs,
  });

  final String documentId;
  final Uri uri;
  final String name;
  final bool isDirectory;
  final int? size;
  final int? modifiedMs;
}

/// Android Storage Access Framework bridge. All document URIs are handled by
/// ContentResolver in Kotlin; they are never converted into file paths.
class AndroidDocuments {
  const AndroidDocuments();
  static const _channel = MethodChannel('app.readora/saf');

  /// Streams [uri] into the app cache, unless the copy from last time is still right, and returns
  /// that file, a fingerprint of the document and whether it can be written. Nothing here allocates a whole-document byte array.
  Future<AndroidStagedDocument> materialize(Uri uri) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'materialize',
      {'uri': uri.toString()},
    );
    if (result == null ||
        result['path'] is! String ||
        result['digest'] is! String) {
      throw StateError('The document provider returned no data.');
    }
    return AndroidStagedDocument(
      path: result['path'] as String,
      digest: result['digest'] as String,
      length: (result['length'] as num?)?.toInt() ?? 0,
      writable: result['writable'] == true,
    );
  }

  /// What [materialize] returns as the digest, of the document as it is now.
  Future<String> fingerprint(Uri uri) async =>
      await _channel.invokeMethod<String>('fingerprint', {
        'uri': uri.toString(),
      }) ??
      '';

  /// Keeps the screen on while [on], until the app is closed.
  Future<void> keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', {'on': on});

  /// Opens the print dialog of Android for the cached PDF at [path].
  Future<void> printPdf(String path, String name) =>
      _channel.invokeMethod<void>('print', {'path': path, 'name': name});

  /// Checks whether the SAF provider allows in-place writes to [uri].
  Future<bool> canWrite(Uri uri) async {
    try {
      return await _channel.invokeMethod<bool>('canWrite', {
            'uri': uri.toString(),
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Deletes a staged cache file. Best effort; the cache is also pruned by the
  /// host on the next launch.
  Future<void> release(String path) async {
    try {
      await _channel.invokeMethod<bool>('release', {'path': path});
    } on PlatformException {
      // A missing staging file is not an error.
    }
  }

  /// Opens the system document picker (ACTION_OPEN_DOCUMENT) for a PDF and
  /// persists read/write access where the provider allows it.
  Future<({Uri uri, String name, bool persisted})?> openDocument() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'openDocument',
    );
    if (result != null && result['cancelled'] == true) return null;
    final saved = _saved(result);
    return (uri: saved.uri, name: saved.name, persisted: saved.persisted);
  }

  /// Asks the provider to persist read/write access for a document URI.
  Future<bool> persistRead(Uri uri) async {
    try {
      return await _channel.invokeMethod<bool>('persistRead', {
            'uri': uri.toString(),
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Saves into the document [source] itself. The file at [path] is the document with something
  /// added after the first [from] bytes, and only that part is written. A provider that can't add
  /// to a file gets all of it.
  Future<({Uri uri, String name, bool persisted, String? digest})> saveInPlace({
    required Uri source,
    required String sourceDigest,
    required String name,
    required String path,
    required int from,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'saveInPlace',
      {
        'source': source.toString(),
        'sourceDigest': sourceDigest,
        'name': name,
        'path': path,
        'from': from,
      },
    );
    return _saved(result);
  }

  /// Writes a new copy into a user-selected document tree by streaming the
  /// staged file into the provider.
  Future<({Uri uri, String name, bool persisted, String? digest})> saveCopy({
    required Uri source,
    required Uri tree,
    required String sourceDigest,
    required String name,
    required String path,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>('saveCopy', {
      'source': source.toString(),
      'tree': tree.toString(),
      'sourceDigest': sourceDigest,
      'name': name,
      'path': path,
    });
    return _saved(result);
  }

  /// Opens the system "create document" picker (ACTION_CREATE_DOCUMENT).
  /// Returns null when the user cancels; the source is never overwritten.
  Future<({Uri uri, String name, bool persisted, String? digest})?> saveAs({
    required Uri source,
    required String sourceDigest,
    required String name,
    required String path,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>('saveAs', {
      'source': source.toString(),
      'sourceDigest': sourceDigest,
      'name': name,
      'path': path,
    });
    if (result != null && result['cancelled'] == true) return null;
    return _saved(result);
  }

  /// Opens Android's `ACTION_OPEN_DOCUMENT_TREE` picker for the Mini Explorer.
  Future<({Uri uri, String documentId, String name, bool persisted})?>
  openFolderTree() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'openFolderTree',
    );
    if (result == null || result['cancelled'] == true) return null;
    if (result['uri'] is! String) return null;
    return (
      uri: Uri.parse(result['uri'] as String),
      documentId: (result['documentId'] as String?) ?? '',
      name: (result['name'] as String?) ?? 'Folder',
      persisted: result['persisted'] == true,
    );
  }

  /// Lists subfolders and PDFs inside an authorized SAF tree folder.
  Future<List<AndroidTreeEntry>> listFolderTree({
    required Uri tree,
    String? documentId,
  }) async {
    final raw = await _channel.invokeListMethod<dynamic>('listFolderTree', {
      'tree': tree.toString(),
      'documentId': documentId,
    });
    if (raw == null) return const [];
    final entries = <AndroidTreeEntry>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final uriRaw = item['uri'] as String?;
      final docId = item['documentId'] as String?;
      final name = item['name'] as String?;
      if (uriRaw == null || docId == null || name == null) continue;
      entries.add(
        AndroidTreeEntry(
          documentId: docId,
          uri: Uri.parse(uriRaw),
          name: name,
          isDirectory: item['isDirectory'] == true,
          size: (item['size'] as num?)?.toInt(),
          modifiedMs: (item['modifiedMs'] as num?)?.toInt(),
        ),
      );
    }
    return entries;
  }

  ({Uri uri, String name, bool persisted, String? digest}) _saved(
    Map<String, dynamic>? result,
  ) {
    if (result == null ||
        result['uri'] is! String ||
        result['name'] is! String) {
      throw StateError('The provider did not return a saved document.');
    }
    return (
      uri: Uri.parse(result['uri'] as String),
      name: result['name'] as String,
      persisted: result['persisted'] == true,
      digest: result['digest'] as String?,
    );
  }
}
