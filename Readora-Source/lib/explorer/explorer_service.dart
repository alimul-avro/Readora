import 'dart:convert';
import 'dart:io';

import '../book/book.dart';

import '../bookmarks/android_documents.dart';

/// Represents a folder or PDF entry displayed in Readora's Mini Explorer.
class ExplorerEntry {
  const ExplorerEntry({
    required this.name,
    required this.pathOrUri,
    required this.isDirectory,
    this.documentId,
    this.sizeBytes,
    this.modifiedAt,
  });

  final String name;
  final String pathOrUri;
  final bool isDirectory;

  /// Android SAF document ID when browsing a SAF folder tree.
  final String? documentId;
  final int? sizeBytes;
  final DateTime? modifiedAt;
}

/// Supported sorting fields in the Mini Explorer.
enum ExplorerSortField { name, dateModified, size }

/// User-selectable sorting order for Mini Explorer listings.
class ExplorerSortOrder {
  const ExplorerSortOrder({
    this.field = ExplorerSortField.name,
    this.ascending = true,
  });

  final ExplorerSortField field;
  final bool ascending;

  ExplorerSortOrder copyWith({ExplorerSortField? field, bool? ascending}) =>
      ExplorerSortOrder(
        field: field ?? this.field,
        ascending: ascending ?? this.ascending,
      );

  String encode() => '${field.name}:${ascending ? 'asc' : 'desc'}';

  static ExplorerSortOrder decode(String? raw) {
    if (raw == null || raw.isEmpty) return const ExplorerSortOrder();
    final parts = raw.split(':');
    final fieldName = parts.first;
    final asc = parts.length < 2 || parts[1] != 'desc';
    final field = ExplorerSortField.values.firstWhere(
      (f) => f.name == fieldName,
      orElse: () => ExplorerSortField.name,
    );
    return ExplorerSortOrder(field: field, ascending: asc);
  }

  void sort(List<ExplorerEntry> entries) {
    entries.sort((a, b) {
      // Directories always precede files.
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      int cmp;
      switch (field) {
        case ExplorerSortField.name:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case ExplorerSortField.dateModified:
          final da = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          cmp = da.compareTo(db);
          if (cmp == 0) {
            cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
        case ExplorerSortField.size:
          final sa = a.sizeBytes ?? 0;
          final sb = b.sizeBytes ?? 0;
          cmp = sa.compareTo(sb);
          if (cmp == 0) {
            cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
      }
      return ascending ? cmp : -cmp;
    });
  }

  @override
  bool operator ==(Object other) =>
      other is ExplorerSortOrder &&
      other.field == field &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(field, ascending);
}

/// Identifies a browsable folder location in the Mini Explorer.
class ExplorerLocation {
  const ExplorerLocation({
    required this.label,
    required this.pathOrUri,
    this.androidTreeUri,
    this.androidDocumentId,
    this.isDriveRoot = false,
  });

  final String label;
  final String pathOrUri;
  final Uri? androidTreeUri;
  final String? androidDocumentId;
  final bool isDriveRoot;

  bool get isAndroidSaf => androidTreeUri != null;

  /// Canonical storage key for scroll position and location matching.
  String get storageKey => isAndroidSaf
      ? '${androidTreeUri ?? ''}#${androidDocumentId ?? ''}'
      : pathOrUri;

  Map<String, Object?> toJson() => {
    'label': label,
    'pathOrUri': pathOrUri,
    'androidTreeUri': androidTreeUri?.toString(),
    'androidDocumentId': androidDocumentId,
    'isDriveRoot': isDriveRoot,
  };

  static ExplorerLocation? fromJson(Map<String, Object?> json) {
    final label = json['label'] as String?;
    final pathOrUri = json['pathOrUri'] as String?;
    if (label == null || pathOrUri == null || pathOrUri.isEmpty) return null;
    final treeStr = json['androidTreeUri'] as String?;
    return ExplorerLocation(
      label: label,
      pathOrUri: pathOrUri,
      androidTreeUri: (treeStr != null && treeStr.isNotEmpty)
          ? Uri.tryParse(treeStr)
          : null,
      androidDocumentId: json['androidDocumentId'] as String?,
      isDriveRoot: json['isDriveRoot'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExplorerLocation &&
      other.pathOrUri == pathOrUri &&
      other.androidTreeUri == androidTreeUri &&
      other.androidDocumentId == androidDocumentId;

  @override
  int get hashCode => Object.hash(pathOrUri, androidTreeUri, androidDocumentId);
}

/// Independent Back/Forward folder navigation history for the Mini Explorer
/// (kept strictly separate from PDF reading history), with scroll-offset memory
/// and JSON persistence across panel close/reopen and app restarts.
class ExplorerHistory {
  final List<ExplorerLocation> _stack = <ExplorerLocation>[];
  int _index = -1;
  final Map<String, double> _scrollOffsets = <String, double>{};

  ExplorerLocation? get current =>
      (_index >= 0 && _index < _stack.length) ? _stack[_index] : null;
  bool get canGoBack => _index > 0;
  bool get canGoForward => _index >= 0 && _index < _stack.length - 1;
  List<ExplorerLocation> get entries =>
      List<ExplorerLocation>.unmodifiable(_stack);
  int get currentIndex => _index;

  void visit(ExplorerLocation location) {
    if (current == location) return;
    if (_index < _stack.length - 1) {
      _stack.removeRange(_index + 1, _stack.length);
    }
    _stack.add(location);
    _index = _stack.length - 1;
  }

  ExplorerLocation? back() {
    if (!canGoBack) return null;
    _index--;
    return _stack[_index];
  }

  ExplorerLocation? forward() {
    if (!canGoForward) return null;
    _index++;
    return _stack[_index];
  }

  double scrollOffsetFor(ExplorerLocation location) =>
      _scrollOffsets[location.storageKey] ?? 0.0;

  void saveScrollOffset(ExplorerLocation location, double offset) {
    if (offset < 0) return;
    _scrollOffsets[location.storageKey] = offset;
  }

  void clear() {
    _stack.clear();
    _index = -1;
    _scrollOffsets.clear();
  }

  String encode() => jsonEncode({
    'index': _index,
    'stack': [for (final loc in _stack) loc.toJson()],
    'scrollOffsets': _scrollOffsets,
  });

  bool restoreFromEncoded(String? raw) {
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final stackRaw = decoded['stack'];
      if (stackRaw is! List) return false;
      final parsed = <ExplorerLocation>[];
      for (final item in stackRaw) {
        if (item is Map) {
          final loc = ExplorerLocation.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (loc != null) parsed.add(loc);
        }
      }
      if (parsed.isEmpty) return false;
      final idxRaw = decoded['index'];
      final idx = (idxRaw is int ? idxRaw : parsed.length - 1).clamp(
        0,
        parsed.length - 1,
      );
      _stack
        ..clear()
        ..addAll(parsed);
      _index = idx;
      final offsetsRaw = decoded['scrollOffsets'];
      if (offsetsRaw is Map) {
        _scrollOffsets.clear();
        for (final entry in offsetsRaw.entries) {
          final val = entry.value;
          if (val is num) {
            _scrollOffsets[entry.key.toString()] = val.toDouble();
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Cross-platform folder listing helper for Windows filesystem and Android SAF.
class ExplorerService {
  const ExplorerService({this.androidDocuments = const AndroidDocuments()});

  final AndroidDocuments androidDocuments;

  /// Returns all currently available Windows drive volumes (`A:` through `Z:`),
  /// supporting internal HDDs/SSDs, external USB drives, removable drives, and
  /// mapped network drives.
  Future<List<ExplorerLocation>> windowsAvailableDrives() async {
    if (!Platform.isWindows) return const [];
    final drives = <ExplorerLocation>[];
    for (var code = 65; code <= 90; code++) {
      final letter = String.fromCharCode(code);
      final drive = '$letter:\\';
      try {
        if (await Directory(drive).exists()) {
          drives.add(
            ExplorerLocation(
              label: '$letter:',
              pathOrUri: drive,
              isDriveRoot: true,
            ),
          );
        }
      } catch (_) {
        // Inaccessible/unmounted removable drives are skipped safely.
      }
    }
    return drives;
  }

  /// Returns quick-access Windows user directories (`Desktop`, `Documents`,
  /// `Downloads`) followed by all currently available drive roots (`A:–Z:`).
  Future<List<ExplorerLocation>> windowsQuickLocations() async {
    if (!Platform.isWindows) return const [];
    final results = <ExplorerLocation>[];
    final profile = Platform.environment['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      for (final folder in ['Desktop', 'Documents', 'Downloads']) {
        final full = '$profile\\$folder';
        try {
          if (await Directory(full).exists()) {
            results.add(ExplorerLocation(label: folder, pathOrUri: full));
          }
        } catch (_) {}
      }
    }
    results.addAll(await windowsAvailableDrives());
    return results;
  }

  /// Resolves the parent directory of a Windows or Android SAF [ExplorerLocation],
  /// or `null` at a Windows drive root or Android SAF authorized tree root.
  ExplorerLocation? parentOf(ExplorerLocation location) {
    if (location.isAndroidSaf) {
      final treeUri = location.androidTreeUri;
      final docId = location.androidDocumentId;
      if (treeUri == null || docId == null || docId.isEmpty) return null;
      final rootDocId = _extractSafTreeDocumentId(treeUri);
      if (rootDocId != null && docId == rootDocId) return null;

      final slashIdx = docId.lastIndexOf('/');
      if (slashIdx <= 0) return null;
      final parentDocId = docId.substring(0, slashIdx);
      if (rootDocId != null &&
          parentDocId.length < rootDocId.length &&
          docId.startsWith(rootDocId)) {
        return null;
      }
      final parentLabel = parentDocId
          .substring(parentDocId.lastIndexOf(':') + 1)
          .split('/')
          .where((s) => s.isNotEmpty)
          .lastOrNull;
      return ExplorerLocation(
        label: (parentLabel == null || parentLabel.isEmpty)
            ? 'Authorized Folder'
            : parentLabel,
        pathOrUri: treeUri.toString(),
        androidTreeUri: treeUri,
        androidDocumentId: parentDocId,
      );
    }

    final dir = Directory(location.pathOrUri);
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    final label = parent.path
        .split(RegExp(r'[/\\]'))
        .where((s) => s.isNotEmpty)
        .lastOrNull;
    final isRoot = RegExp(r'^[A-Za-z]:\\?$').hasMatch(parent.path);
    return ExplorerLocation(
      label: label ?? parent.path,
      pathOrUri: parent.path,
      isDriveRoot: isRoot,
    );
  }

  static String? _extractSafTreeDocumentId(Uri treeUri) {
    final segments = treeUri.pathSegments;
    for (var i = 0; i < segments.length - 1; i++) {
      if (segments[i] == 'tree') {
        return segments[i + 1];
      }
    }
    return null;
  }

  /// Lists subfolders and `.pdf` files in [location], sorted according to
  /// [sortOrder] (folders always first). Never scans subdirectories recursively.
  Future<List<ExplorerEntry>> list(
    ExplorerLocation location, {
    ExplorerSortOrder sortOrder = const ExplorerSortOrder(),
  }) async {
    if (location.isAndroidSaf) {
      final raw = await androidDocuments.listFolderTree(
        tree: location.androidTreeUri!,
        documentId: location.androidDocumentId,
      );
      final entries = raw
          .map(
            (e) => ExplorerEntry(
              name: e.name,
              pathOrUri: e.uri.toString(),
              isDirectory: e.isDirectory,
              documentId: e.documentId,
              sizeBytes: e.size,
              modifiedAt: e.modifiedMs != null
                  ? DateTime.fromMillisecondsSinceEpoch(e.modifiedMs!)
                  : null,
            ),
          )
          .toList();
      sortOrder.sort(entries);
      return entries;
    }

    final dir = Directory(location.pathOrUri);
    if (!await dir.exists()) {
      throw FileSystemException('Folder not found.', location.pathOrUri);
    }

    final entries = <ExplorerEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      try {
        final name = entity.path
            .split(RegExp(r'[/\\]'))
            .where((s) => s.isNotEmpty)
            .lastOrNull;
        if (name == null || name.startsWith('.')) continue;
        if (entity is Directory) {
          final stat = await entity.stat();
          entries.add(
            ExplorerEntry(
              name: name,
              pathOrUri: entity.path,
              isDirectory: true,
              modifiedAt: stat.modified,
            ),
          );
        } else if (entity is File && isReadable(name)) {
          final stat = await entity.stat();
          entries.add(
            ExplorerEntry(
              name: name,
              pathOrUri: entity.path,
              isDirectory: false,
              sizeBytes: stat.size,
              modifiedAt: stat.modified,
            ),
          );
        }
      } catch (_) {
        // Skip system/protected entries that deny stat access.
      }
    }
    sortOrder.sort(entries);
    return entries;
  }

  static String formatBytes(int? bytes) {
    if (bytes == null || bytes < 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
