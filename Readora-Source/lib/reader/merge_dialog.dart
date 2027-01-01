import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../bookmarks/pdf_pages.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// A PDF to merge. On Android it is a copy of the document [uri] with the fingerprint [digest].
typedef MergeItem = ({
  String name,
  String path,
  String password,
  Uri? uri,
  String? digest,
});

/// Lets the user choose PDFs and their order.
Future<List<MergeItem>?> showMerge(
  BuildContext context, {
  required List<MergeItem> start,
  required Future<List<MergeItem>> Function() pick,
}) => showDialog<List<MergeItem>>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _MergeDialog(start: start, pick: pick),
);

class _MergeDialog extends StatefulWidget {
  const _MergeDialog({required this.start, required this.pick});

  final List<MergeItem> start;
  final Future<List<MergeItem>> Function() pick;

  @override
  State<_MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<_MergeDialog> {
  late final List<(Key, MergeItem)> _items = [
    for (final item in widget.start) (UniqueKey(), item),
  ];
  bool _picking = false;

  Future<void> _add() async {
    setState(() => _picking = true);
    try {
      final more = await widget.pick();
      if (!mounted) return;
      _items.addAll([for (final item in more) (UniqueKey(), item)]);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => GlassDialog(
    maxWidth: 560,
    title: const Text('Merge PDFs'),
    content: SizedBox(
      height: MediaQuery.sizeOf(context).height * .5,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'They are put together in this order in a new PDF. The originals '
              'stay as they are. Drag them to change the order.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ReorderableListView.builder(
                itemCount: _items.length,
                onReorderItem: (from, to) =>
                    setState(() => _items.insert(to, _items.removeAt(from))),
                itemBuilder: (context, index) {
                  final (key, item) = _items[index];
                  return ListTile(
                    key: key,
                    dense: true,
                    contentPadding: const EdgeInsets.only(right: 36),
                    leading: Text('${index + 1}.'),
                    title: Text.own(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: tr('Leave out'),
                      onPressed: () => setState(() => _items.removeAt(index)),
                    ),
                  );
                },
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _picking ? null : _add,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add PDF…'),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _items.length < 2 || _picking
            ? null
            : () => Navigator.pop(context, [
                for (final (_, item) in _items) item,
              ]),
        child: const Text('Merge'),
      ),
    ],
  );
}

/// Asks which pages go into which new PDF. [chapters] are the pages that chapters start at.
Future<List<List<int>>?> showSplit(
  BuildContext context,
  int pageCount,
  List<int> chapters,
) async {
  final field = TextEditingController();
  String? error;
  final result = await showDialog<List<List<int>>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        void fill(List<int> starts) {
          final all = {1, ...starts}.toList()..sort();
          field.text = [
            for (final (index, start) in all.indexed)
              if (index + 1 < all.length)
                '$start-${all[index + 1] - 1}'
              else
                '$start-$pageCount',
          ].join(', ');
          setDialogState(() => error = null);
        }

        void submit() {
          try {
            final ranges = readPageRanges(field.text, pageCount);
            if (ranges.isEmpty) throw const FormatException();
            Navigator.pop(context, ranges);
          } on FormatException {
            setDialogState(
              () => error = 'Write pages from 1 to $pageCount, such as 1-3, 7',
            );
          }
        }

        return GlassDialog(
          title: const Text('Split the PDF'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Each part becomes a new PDF. This one stays as it is.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: field,
                autofocus: true,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d,\-\s]')),
                ],
                decoration: InputDecoration(
                  labelText: tr('Parts'),
                  hintText: tr('1-3, 4-10, 11'),
                  errorText: error,
                ),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 4),
              Wrap(
                children: [
                  if (pageCount > 1)
                    TextButton(
                      onPressed: () => fill([pageCount ~/ 2 + 1]),
                      child: const Text('In half'),
                    ),
                  if (chapters.length > 1)
                    TextButton(
                      onPressed: () => fill(chapters),
                      child: const Text('By chapter'),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Split')),
          ],
        );
      },
    ),
  );
  Future<void>.delayed(const Duration(seconds: 1), field.dispose);
  return result;
}

Future<ShrinkLevel?> showShrink(BuildContext context, String size) =>
    showDialog<ShrinkLevel>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Make the PDF smaller'),
        content: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'It has $size now. The smaller one is a new PDF, and this one '
                'stays as it is.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 6),
              for (final level in ShrinkLevel.values)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  title: Text(level.label),
                  subtitle: Text(level.description),
                  onTap: () => Navigator.pop(context, level),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

/// Lets the user choose one of [colors]. The color is null for the usual one, which is only
/// offered with a name for it in [usual].
Future<({int? color})?> showColorChoice(
  BuildContext context, {
  required String title,
  required Map<int, String> colors,
  int? current,
  String? usual,
}) => showDialog<({int? color})>(
  context: context,
  builder: (context) => GlassDialog(
    title: Text(title),
    content: Material(
      type: MaterialType.transparency,
      child: Wrap(
        children: [
          for (final MapEntry(key: color, value: name) in colors.entries)
            IconButton(
              tooltip: name,
              icon: Icon(
                color == current ? Icons.check_circle : Icons.circle,
                size: 32,
                color: Color(0xFF000000 | color),
              ),
              onPressed: () => Navigator.pop(context, (color: color)),
            ),
        ],
      ),
    ),
    actions: [
      if (usual != null)
        TextButton(
          onPressed: () => Navigator.pop(context, (color: null)),
          child: Text(usual),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  ),
);
