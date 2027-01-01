import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../bookmarks/pdf_pages.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// What the user wants done with the pages: a change of this PDF, or some as a new PDF.
typedef PagesChoice = ({PagesChange? change, List<int>? extract});

/// Lets the user turn, move and delete pages. Only those in view are drawn.
Future<PagesChoice?> showOrganizePages(
  BuildContext context,
  PdfDocument document,
  int current,
) => showDialog<PagesChoice>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _OrganizePages(document: document, current: current),
);

class _OrganizePages extends StatefulWidget {
  const _OrganizePages({required this.document, required this.current});

  final PdfDocument document;
  final int current;

  @override
  State<_OrganizePages> createState() => _OrganizePagesState();
}

class _OrganizePagesState extends State<_OrganizePages> {
  late final int _count = widget.document.pages.length;
  late List<int> _order = [for (var i = 0; i < _count; i++) i];
  final Map<int, int> _turns = {};
  final Set<int> _chosen = {};
  int? _last;

  bool get _changed =>
      _order.length != _count ||
      _order.indexed.any((entry) => entry.$1 != entry.$2) ||
      _turns.values.any((degrees) => degrees % 360 != 0);

  void _tap(int index, {required bool range}) => setState(() {
    final page = _order[index];
    final last = _last;
    if (range && last != null && last < _order.length) {
      for (var i = math.min(last, index); i <= math.max(last, index); i++) {
        _chosen.add(_order[i]);
      }
    } else if (!_chosen.remove(page)) {
      _chosen.add(page);
    }
    _last = index;
  });

  void _turn(int degrees) => setState(() {
    for (final page in _chosen) {
      _turns[page] = ((_turns[page] ?? 0) + degrees) % 360;
    }
  });

  void _delete() => setState(() {
    _order = [
      for (final page in _order)
        if (!_chosen.contains(page)) page,
    ];
    _chosen.clear();
    _last = null;
  });

  Future<void> _moveTo() async {
    final field = TextEditingController();
    final typed = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Move to which place?'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(hintText: tr('1 to ${_order.length}')),
          onSubmitted: (text) => Navigator.pop(context, text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Move'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(seconds: 1), field.dispose);
    final place = int.tryParse(typed ?? '');
    if (place == null || !mounted) return;
    setState(() => _order = placePages(_order, _chosen, place));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final any = _chosen.isNotEmpty;
    Widget button(IconData icon, String tooltip, VoidCallback? action) =>
        IconButton(
          icon: Icon(icon, size: 20),
          tooltip: tr(tooltip),
          onPressed: action,
        );
    return GlassDialog(
      maxWidth: 820,
      title: Text(
        any
            ? '${_chosen.length} of ${_order.length} pages chosen'
            : 'Organize pages',
      ),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * .66,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                children: [
                  button(
                    Icons.rotate_left,
                    'Turn left',
                    any ? () => _turn(270) : null,
                  ),
                  button(
                    Icons.rotate_right,
                    'Turn right',
                    any ? () => _turn(90) : null,
                  ),
                  button(
                    Icons.arrow_back,
                    'Move to the front by one',
                    any
                        ? () => setState(
                            () => _order = movePages(
                              _order,
                              _chosen,
                              back: false,
                            ),
                          )
                        : null,
                  ),
                  button(
                    Icons.arrow_forward,
                    'Move to the back by one',
                    any
                        ? () => setState(
                            () =>
                                _order = movePages(_order, _chosen, back: true),
                          )
                        : null,
                  ),
                  button(
                    Icons.low_priority,
                    'Move to a place…',
                    any ? _moveTo : null,
                  ),
                  button(
                    Icons.delete_outline,
                    'Delete',
                    any && _chosen.length < _order.length ? _delete : null,
                  ),
                  button(
                    Icons.file_open_outlined,
                    'Save these pages as a new PDF…',
                    // They are taken from the saved PDF.
                    any && !_changed
                        ? () => Navigator.pop(context, (
                            change: null,
                            extract: [
                              for (final page in _order)
                                if (_chosen.contains(page)) page,
                            ],
                          ))
                        : null,
                  ),
                  button(
                    any ? Icons.deselect : Icons.select_all,
                    any ? 'Choose none' : 'Choose all',
                    () => setState(() {
                      if (any) {
                        _chosen.clear();
                      } else {
                        _chosen.addAll(_order);
                      }
                    }),
                  ),
                ],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = (constraints.maxWidth / 130).floor().clamp(
                      2,
                      6,
                    );
                    final height = constraints.maxWidth / columns * 1.35 + 20;
                    return GridView.builder(
                      controller: _scroll ??= ScrollController(
                        initialScrollOffset:
                            (widget.current - 1) ~/ columns * height,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: height,
                      ),
                      itemCount: _order.length,
                      itemBuilder: (context, index) => _tile(index, scheme),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Tap pages to choose them. Shift or a long press chooses all '
                  'up to there. Deleted pages are gone for readers, but stay '
                  'inside the file until you make it smaller.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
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
          onPressed: _changed
              ? () => Navigator.pop(context, (
                  change: PagesChange(_order, {
                    for (final MapEntry(key: page, value: by) in _turns.entries)
                      if (by != 0) page: by,
                  }),
                  extract: null,
                ))
              : null,
          child: const Text('Save in this PDF'),
        ),
      ],
    );
  }

  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Widget _tile(int index, ColorScheme scheme) {
    final page = _order[index];
    final chosen = _chosen.contains(page);
    return Semantics(
      button: true,
      selected: chosen,
      label: tr('Page ${page + 1}, now at place ${index + 1}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () =>
            _tap(index, range: HardwareKeyboard.instance.isShiftPressed),
        onLongPress: () => _tap(index, range: true),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            children: [
              Expanded(
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    color: chosen
                        ? scheme.primary.withValues(alpha: .18)
                        : null,
                    border: Border.all(
                      color: chosen ? scheme.primary : scheme.outlineVariant,
                      width: chosen ? 2.5 : 1,
                    ),
                  ),
                  child: RotatedBox(
                    quarterTurns: (_turns[page] ?? 0) ~/ 90,
                    child: PdfPageView(
                      key: ValueKey(page),
                      document: widget.document,
                      pageNumber: page + 1,
                      maximumDpi: 72,
                      decoration: const BoxDecoration(color: Colors.white),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 18,
                child: Text(
                  page == index
                      ? '${page + 1}'
                      : '${index + 1} (was ${page + 1})',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
