import 'package:material_ui/material_ui.dart' hide Text;

import '../core/fold_text.dart';
import '../ui/liquid_glass.dart';
import 'text_marks.dart';
import '../ui/language.dart';

enum MarkOrder {
  page('By page'),
  newest('Newest first'),
  color('By color');

  const MarkOrder(this.label);

  final String label;
}

/// [marks] of the kinds [kinds] that hold [query], in [order]. An empty set means all kinds.
List<TextMark> chooseMarks(
  Iterable<TextMark> marks, {
  String query = '',
  Set<MarkKind> kinds = const {},
  MarkOrder order = MarkOrder.page,
}) {
  final wanted = foldText(query.trim()).text;
  final result = [
    for (final mark in marks)
      if (kinds.isEmpty || kinds.contains(mark.kind))
        if (wanted.isEmpty || foldText(mark.text).text.contains(wanted)) mark,
  ];
  int byPage(TextMark a, TextMark b) {
    if (a.page != b.page) return a.page.compareTo(b.page);
    if (a.rects.isEmpty || b.rects.isEmpty) return 0;
    return b.rects.first.$4.compareTo(a.rects.first.$4);
  }

  result.sort((a, b) {
    final first = switch (order) {
      MarkOrder.page => 0,
      MarkOrder.newest => b.made.compareTo(a.made),
      MarkOrder.color => a.color.compareTo(b.color),
    };
    return first != 0 ? first : byPage(a, b);
  });
  return result;
}

IconData markIcon(MarkKind kind) => switch (kind) {
  MarkKind.highlight => Icons.border_color_outlined,
  MarkKind.underline => Icons.format_underlined,
  MarkKind.note => Icons.sticky_note_2_outlined,
  MarkKind.drawing => Icons.draw_outlined,
};

/// Shows all marks. Returns the one to go to.
Future<TextMark?> showMarksDialog(
  BuildContext context, {
  required List<TextMark> Function() marks,
  required void Function(TextMark mark) onRemove,
}) => showDialog<TextMark>(
  context: context,
  builder: (context) => _MarksDialog(marks: marks, onRemove: onRemove),
);

class _MarksDialog extends StatefulWidget {
  const _MarksDialog({required this.marks, required this.onRemove});

  final List<TextMark> Function() marks;
  final void Function(TextMark mark) onRemove;

  @override
  State<_MarksDialog> createState() => _MarksDialogState();
}

class _MarksDialogState extends State<_MarksDialog> {
  static MarkOrder _order = MarkOrder.page;
  final _query = TextEditingController();
  final Set<MarkKind> _kinds = {};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.marks();
    final present = {for (final mark in all) mark.kind};
    final shown = chooseMarks(
      all,
      query: _query.text,
      kinds: _kinds.intersection(present),
      order: _order,
    );
    return GlassDialog(
      title: const Text('Highlights and notes'),
      content: all.isEmpty
          ? const Text(
              'Select text to highlight or underline it. Right-click or '
              'long-press a page to add a note.',
            )
          : SizedBox(
              height: MediaQuery.sizeOf(context).height * .6,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _query,
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: const Icon(Icons.search, size: 18),
                              hintText: tr('Search in them'),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        PopupMenuButton<MarkOrder>(
                          tooltip: tr('Order'),
                          icon: const Icon(Icons.sort),
                          onSelected: (order) => setState(() => _order = order),
                          itemBuilder: (context) => [
                            for (final order in MarkOrder.values)
                              CheckedPopupMenuItem(
                                value: order,
                                checked: order == _order,
                                child: Text(order.label),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (present.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final kind in MarkKind.values)
                              if (present.contains(kind))
                                FilterChip(
                                  label: Text(kind.label),
                                  selected: _kinds.contains(kind),
                                  onSelected: (on) => setState(
                                    () => on
                                        ? _kinds.add(kind)
                                        : _kinds.remove(kind),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('Nothing was found.'))
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (context, index) =>
                                  _row(shown[index]),
                            ),
                    ),
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _row(TextMark mark) => ListTile(
    dense: true,
    leading: Icon(
      markIcon(mark.kind),
      size: 19,
      color: Color(0xFF000000 | mark.color),
    ),
    title: Text(
      mark.text.isEmpty ? mark.kind.label : mark.text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text('Page ${mark.page}'),
    trailing: IconButton(
      icon: const Icon(Icons.delete_outline, size: 19),
      tooltip: tr('Remove'),
      onPressed: () {
        widget.onRemove(mark);
        setState(() {});
      },
    ),
    onTap: () => Navigator.pop(context, mark),
  );
}
