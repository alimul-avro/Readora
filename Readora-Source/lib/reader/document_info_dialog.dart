import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

import '../core/preferences.dart';
import '../explorer/explorer_service.dart';
import '../ui/liquid_glass.dart';
import '../workspace/document_session.dart';
import '../ui/language.dart';

/// Actual document metadata extracted from a PDF file without inventing fields.
class PdfDocumentMetadata {
  const PdfDocumentMetadata({
    required this.name,
    required this.location,
    required this.pageCount,
    required this.writable,
    this.fileSizeBytes,
    this.pdfVersion,
    this.title,
    this.author,
    this.creator,
    this.creationDate,
    this.modDate,
  });

  final String name;
  final String location;
  final int pageCount;
  final bool writable;
  final int? fileSizeBytes;
  final String? pdfVersion;
  final String? title;
  final String? author;
  final String? creator;
  final String? creationDate;
  final String? modDate;
}

/// Top-level isolate worker that inspects PDF header & `/Info` dictionary
/// safely for files up to 24 MB (larger files report filesystem metadata only
/// to avoid full-file RAM reads).
Future<Map<String, String?>> inspectPdfInfoInIsolate(String path) =>
    Isolate.run(() => _inspectPdfInfoSync(path));

Map<String, String?> _inspectPdfInfoSync(String path) {
  final file = File(path);
  if (!file.existsSync()) return const {};
  final length = file.lengthSync();
  String? pdfVersion;
  try {
    final raf = file.openSync();
    try {
      final headerBytes = raf.readSync(16);
      final header = String.fromCharCodes(headerBytes);
      final match = RegExp(r'%PDF-(\d+\.\d+)').firstMatch(header);
      pdfVersion = match?.group(1);
    } finally {
      raf.closeSync();
    }
  } catch (_) {}

  // Never allocate >24 MB in RAM just for metadata inspection; inspect up to
  // 256 KB from the header and tail streams for best-effort metadata.
  if (length > 24 * 1024 * 1024) {
    String? tailMatch(String key, String text) {
      final m = RegExp('/$key\\s*\\(([^()]{1,200})\\)').firstMatch(text);
      final v = m?.group(1)?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    try {
      final raf = file.openSync();
      try {
        final tailLen = length < 256 * 1024 ? length : 256 * 1024;
        raf.setPositionSync(length - tailLen);
        final tailText = String.fromCharCodes(raf.readSync(tailLen));
        return {
          'pdfVersion': pdfVersion,
          'title': tailMatch('Title', tailText),
          'author': tailMatch('Author', tailText),
          'creator': tailMatch('Creator', tailText),
        };
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return {'pdfVersion': pdfVersion};
    }
  }
  try {
    final bytes = file.readAsBytesSync();
    final doc = PdfDocument.open(bytes);
    final infoRef = doc.cos.trailer['Info'];
    final info = doc.cos.resolve(infoRef);
    String? readStr(String key) {
      if (info is! CosDictionary) return null;
      final val = doc.cos.resolve(info[key]);
      if (val is CosString) {
        final text = val.text.trim();
        return text.isEmpty ? null : text;
      }
      return null;
    }

    return {
      'pdfVersion': pdfVersion,
      'title': readStr('Title'),
      'author': readStr('Author'),
      'creator': readStr('Creator'),
      'creationDate': readStr('CreationDate'),
      'modDate': readStr('ModDate'),
    };
  } catch (_) {
    return {'pdfVersion': pdfVersion};
  }
}

/// Shows compact real Document Information dialog for [session].
Future<void> showDocumentInfoDialog(
  BuildContext context,
  DocumentSession session,
) async {
  Map<String, String?> extra = const {};
  int? size = session.fileSizeBytes;
  if (session.localPath != null) {
    try {
      final f = File(session.localPath!);
      if (await f.exists()) {
        size ??= await f.length();
        extra = await inspectPdfInfoInIsolate(session.localPath!);
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  final meta = PdfDocumentMetadata(
    name: session.name,
    location: session.sourceUri?.toString() ?? session.localPath ?? 'In memory',
    pageCount: session.count,
    writable: !session.readOnly,
    fileSizeBytes: size,
    pdfVersion: extra['pdfVersion'],
    title: extra['title'],
    author: extra['author'],
    creator: extra['creator'],
    creationDate: extra['creationDate'],
    modDate: extra['modDate'],
  );

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => GlassDialog(
      title: const Text('Document Information'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _infoRow(context, 'File name', meta.name),
              _infoRow(
                context,
                'Pages',
                meta.pageCount > 0 ? '${meta.pageCount}' : 'Loading…',
              ),
              if (meta.fileSizeBytes != null)
                _infoRow(
                  context,
                  'File size',
                  ExplorerService.formatBytes(meta.fileSizeBytes),
                ),
              if (meta.pdfVersion != null)
                _infoRow(context, 'PDF version', 'PDF ${meta.pdfVersion}'),
              _infoRow(
                context,
                'Access',
                meta.writable
                    ? 'Read / Write (in-place save supported)'
                    : 'Read-only (use Save As / Copy)',
              ),
              if (meta.title != null) _infoRow(context, 'Title', meta.title!),
              if (meta.author != null)
                _infoRow(context, 'Author', meta.author!),
              if (meta.creator != null)
                _infoRow(context, 'Creator', meta.creator!),
              if (meta.creationDate != null)
                _infoRow(context, 'Created', meta.creationDate!),
              if (meta.modDate != null)
                _infoRow(context, 'Modified', meta.modDate!),
              _infoRow(context, 'Location', meta.location),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Developer-only Performance Diagnostics dialog (accessed from Settings -> Performance).
Future<void> showPerformanceDiagnosticsDialog(
  BuildContext context, {
  required List<DocumentSession> sessions,
  required DocumentSession? activeSession,
  required int pageImageCacheBytes,
}) {
  final rssBytes = ProcessInfo.currentRss;
  final maxRssBytes = ProcessInfo.maxRss;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => GlassDialog(
      title: const Text('Performance Diagnostics'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _infoRow(context, 'Open document sessions', '${sessions.length}'),
            _infoRow(
              context,
              'Active document',
              activeSession?.name ?? 'None (Library)',
            ),
            if (activeSession != null) ...[
              _infoRow(
                context,
                'Active open duration',
                '${activeSession.openDurationMs} ms',
              ),
              _infoRow(
                context,
                'Active file size',
                activeSession.fileSizeBytes != null
                    ? ExplorerService.formatBytes(activeSession.fileSizeBytes)
                    : 'Unknown',
              ),
              _infoRow(
                context,
                'Active pages / current',
                '${activeSession.page} / ${activeSession.count}',
              ),
            ],
            _infoRow(
              context,
              'Process memory (RSS)',
              ExplorerService.formatBytes(rssBytes),
            ),
            _infoRow(
              context,
              'Peak process memory',
              ExplorerService.formatBytes(maxRssBytes),
            ),
            _infoRow(
              context,
              'PDFium decoded image cache cap',
              ExplorerService.formatBytes(pageImageCacheBytes),
            ),
            for (final MapEntry(key: version, value: speed)
                in Preferences.instance.speeds.entries.toList().reversed)
              if (speed is List && speed.length == 3)
                _infoRow(
                  context,
                  'Version $version',
                  'starts in ${speed[0]} ms, opens a PDF in ${speed[1]} ms',
                ),
            _infoRow(
              context,
              'Inactive tab policy',
              Preferences.instance.effort == Effort.light
                  ? 'Closed, and opened again when chosen'
                  : 'The last ones stay open',
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Widget _infoRow(BuildContext context, String label, String value) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 136,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurface),
          ),
        ),
      ],
    ),
  );
}
