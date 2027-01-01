import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:path_provider/path_provider.dart';

import '../explorer/explorer_service.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

typedef StoragePart = ({String label, int bytes, bool temporary});

/// The size of all files in [folder], except below [without].
Future<int> folderSize(Directory folder, {String? without}) async {
  var total = 0;
  try {
    await for (final entry in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entry is! File) continue;
      if (without != null && entry.path.startsWith(without)) continue;
      try {
        total += await entry.length();
      } on FileSystemException {
        // Deleted meanwhile.
      }
    }
  } on FileSystemException {
    // No such folder.
  }
  return total;
}

/// What Readora keeps on this device. The PDFs themselves aren't part of it.
Future<List<StoragePart>> measureStorage() async {
  final cache = await getApplicationCacheDirectory();
  final covers = '${cache.path}${Platform.pathSeparator}covers';
  final data = await getApplicationDocumentsDirectory();
  var database = 0;
  for (final end in const ['', '-wal', '-shm']) {
    final file = File(
      '${data.path}${Platform.pathSeparator}readora.sqlite$end',
    );
    if (await file.exists()) database += await file.length();
  }
  return [
    (
      label: 'Reading places, notes and settings',
      bytes: database,
      temporary: false,
    ),
    (
      label: 'Pictures of pages',
      bytes: await folderSize(Directory(covers)),
      temporary: true,
    ),
    (
      label: 'Copies of documents and other temporary files',
      bytes: await folderSize(cache, without: covers),
      temporary: true,
    ),
  ];
}

/// Shows how much space Readora uses. [clear] deletes the temporary files.
Future<void> showStorage(
  BuildContext context, {
  required Future<void> Function() clear,
}) async {
  var parts = await measureStorage();
  if (!context.mounted) return;
  var clearing = false;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => GlassDialog(
        title: const Text('Storage'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final part in parts)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(part.label),
                  trailing: Text(ExplorerService.formatBytes(part.bytes)),
                ),
              const Text(
                'Your PDFs are not part of this. Temporary files are made again when they are needed.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed:
                clearing || parts.every((p) => !p.temporary || p.bytes == 0)
                ? null
                : () async {
                    setState(() => clearing = true);
                    await clear();
                    parts = await measureStorage();
                    if (context.mounted) setState(() => clearing = false);
                  },
            child: const Text('Clear temporary files'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );
}
