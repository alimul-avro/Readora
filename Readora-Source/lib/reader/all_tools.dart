import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/fold_text.dart';
import '../core/preferences.dart';
import '../ui/liquid_glass.dart';
import 'reader_shortcuts.dart';
import 'reading_toolbar.dart';
import '../ui/language.dart';

/// The actions that hold all words of [query]. Headings stay only without a query.
List<ReaderMenuAction> findTools(List<ReaderMenuAction> tools, String query) {
  final words = foldText(query).text
      .split(' ')
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return tools;
  final found = <ReaderMenuAction>[];
  var heading = '';
  for (final tool in tools) {
    if (tool.onSelected == null) {
      heading = tool.label;
      continue;
    }
    final text = foldText(
      '${tool.label} ${tool.shortcut?.label ?? ''} $heading '
      '${tr(tool.label)} ${tr(tool.shortcut?.label ?? '')} ${tr(heading)}',
    ).text;
    if (words.every(text.contains)) found.add(tool);
  }
  // Those whose own name begins with it come first.
  final first = words.first;
  return [
    ...found.where((tool) => foldText(tool.label).text.startsWith(first)),
    ...found.where((tool) => !foldText(tool.label).text.startsWith(first)),
  ];
}

/// Everything that Readora can do, with a field to look for it.
Future<void> showAllTools(
  BuildContext context,
  List<ReaderMenuAction> tools, {
  bool keys = true,
}) async {
  final chosen = await showDialog<ReaderMenuAction>(
    context: context,
    builder: (context) => _AllTools(tools: tools, keys: keys),
  );
  chosen?.onSelected?.call();
}

class _AllTools extends StatefulWidget {
  const _AllTools({required this.tools, required this.keys});

  final List<ReaderMenuAction> tools;
  final bool keys;

  @override
  State<_AllTools> createState() => _AllToolsState();
}

class _AllToolsState extends State<_AllTools> {
  late List<ReaderMenuAction> _shown = widget.tools;
  int _at = -1;

  void _move(int by) {
    if (_shown.isEmpty) return;
    var next = _at;
    do {
      next += by;
    } while (next >= 0 &&
        next < _shown.length &&
        _shown[next].onSelected == null);
    if (next < 0 || next >= _shown.length) return;
    setState(() => _at = next);
  }

  void _run() {
    final tool = _at >= 0 && _at < _shown.length
        ? _shown[_at]
        : _shown.where((tool) => tool.onSelected != null).firstOrNull;
    if (tool != null) Navigator.pop(context, tool);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassDialog(
      title: const Text('All tools'),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1),
                },
                child: TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: tr('What do you want to do?'),
                  ),
                  onChanged: (text) => setState(() {
                    _shown = findTools(widget.tools, text);
                    _at = -1;
                  }),
                  onSubmitted: (_) => _run(),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _shown.isEmpty
                    ? const Center(child: Text('Nothing was found.'))
                    : ListView.builder(
                        itemCount: _shown.length,
                        itemBuilder: (context, index) {
                          final tool = _shown[index];
                          if (tool.onSelected == null) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
                              child: Text(
                                tool.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
                                ),
                              ),
                            );
                          }
                          final shortcut = tool.shortcut;
                          return ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                            ),
                            selected: index == _at,
                            title: Text(tool.label),
                            leading: tool.checked == null
                                ? null
                                : Icon(
                                    tool.checked!
                                        ? Icons.check_box_outlined
                                        : Icons.check_box_outline_blank,
                                    size: 18,
                                  ),
                            trailing: shortcut == null || !widget.keys
                                ? null
                                : Text(
                                    ReaderShortcuts.hintFor(shortcut),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                            onTap: () => Navigator.pop(context, tool),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the user choose which buttons the toolbar has.
Future<void> showToolbarButtons(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) => GlassDialog(
      title: const Text('Toolbar buttons'),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(6, 0, 6, 6),
                child: Text(
                  'Everything stays in the menu with the three dots.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              for (final MapEntry(:key, :value) in toolbarButtons.entries)
                CheckboxListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  title: Text(value),
                  value: !Preferences.instance.hiddenTools.contains(key),
                  onChanged: (shown) =>
                      Preferences.instance.showTool(key, shown ?? true),
                ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  ),
);
