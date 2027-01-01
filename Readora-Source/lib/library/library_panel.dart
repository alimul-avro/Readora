import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Text;

import '../book/book.dart';
import '../core/fold_text.dart';
import '../core/preferences.dart';
import '../ui/brand_logo.dart';
import '../ui/liquid_glass.dart';
import 'covers.dart';
import '../ui/language.dart';

enum LibrarySort {
  recent('Last opened'),
  name('Name'),
  size('Size'),
  progress('Progress');

  const LibrarySort(this.label);

  final String label;

  static LibrarySort fromName(String name) =>
      values.asNameMap()[name] ?? recent;
}

/// How far a PDF was read, from 0 to 1, or null when its length isn't known yet.
double? progressOf(Map<String, Object?> row) {
  final pages = (row['page_count'] as int?) ?? 0;
  if (pages < 1) return null;
  return (((row['page'] as int?) ?? 1) / pages).clamp(0, 1).toDouble();
}

/// The folder of a PDF, or null when Android doesn't tell it.
String? folderOf(Map<String, Object?> row) {
  final uri = Uri.tryParse((row['id'] as String?) ?? '');
  if (uri == null || uri.scheme != 'file') return null;
  try {
    return File(uri.toFilePath()).parent.path;
  } catch (_) {
    return null;
  }
}

String sizeLabel(int bytes) => bytes >= 1 << 20
    ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).ceil()} KB';

/// Apple Liquid Glass Library screen with search, sorting, list/grid views,
/// pins, relink, and safe removal (removing an entry never deletes the PDF).
class LibraryPanel extends StatefulWidget {
  const LibraryPanel({
    super.key,
    required this.documents,
    required this.onOpen,
    required this.onTogglePin,
    required this.onRemove,
    required this.onRelink,
    required this.onOpenPicker,
    this.onRemoveAll,
    this.onPinAll,
    this.onSearchInside,
    this.covers,
  });

  final List<Map<String, Object?>> documents;
  final Future<void> Function(String id) onOpen;
  final Future<void> Function(String id) onTogglePin;
  final Future<void> Function(String id) onRemove;
  final Future<void> Function(String id) onRelink;
  final VoidCallback onOpenPicker;

  /// For several at once.
  final Future<void> Function(List<String> ids)? onRemoveAll;
  final Future<void> Function(List<String> ids, bool pinned)? onPinAll;

  /// Looks for a text inside all PDFs.
  final VoidCallback? onSearchInside;
  final Covers? covers;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  final search = TextEditingController();
  final Set<String> selected = {};
  bool grid = false;

  Preferences get _prefs => Preferences.instance;
  LibrarySort get sort => LibrarySort.fromName(_prefs.librarySort);

  @override
  void initState() {
    super.initState();
    widget.covers?.addListener(_changed);
    _prefs.addListener(_changed);
  }

  @override
  void didUpdateWidget(LibraryPanel old) {
    super.didUpdateWidget(old);
    if (selected.isEmpty) return;
    final ids = {for (final row in widget.documents) idOf(row)};
    selected.removeWhere((id) => !ids.contains(id));
  }

  @override
  void dispose() {
    widget.covers?.removeListener(_changed);
    _prefs.removeListener(_changed);
    search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  String nameOf(Map<String, Object?> row) =>
      (row['name'] as String?) ?? 'Document';
  String idOf(Map<String, Object?> row) => (row['id'] as String?) ?? '';
  bool pinned(Map<String, Object?> row) => row['pinned'] == 1;
  bool missing(Map<String, Object?> row) => row['missing'] == 1;

  List<Map<String, Object?>> get visible {
    final query = foldText(search.text.trim()).text;
    final rows = [
      for (final row in widget.documents)
        if (!(_prefs.hideMissing && missing(row)))
          if (query.isEmpty || foldText(nameOf(row)).text.contains(query)) row,
    ];
    int number(Map<String, Object?> row, String key) => (row[key] as int?) ?? 0;
    final order = sort;
    final names = {
      if (order == LibrarySort.name)
        for (final row in rows) idOf(row): foldText(nameOf(row)).text,
    };
    rows.sort((a, b) {
      if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
      final first = switch (order) {
        LibrarySort.recent => 0,
        LibrarySort.name => names[idOf(a)]!.compareTo(names[idOf(b)]!),
        LibrarySort.size => number(b, 'size').compareTo(number(a, 'size')),
        LibrarySort.progress => (progressOf(b) ?? -1).compareTo(
          progressOf(a) ?? -1,
        ),
      };
      return first != 0
          ? first
          : number(b, 'last_opened').compareTo(number(a, 'last_opened'));
    });
    return rows;
  }

  String openedLabel(Map<String, Object?> row) {
    final stamp = (row['last_opened'] as int?) ?? 0;
    if (stamp == 0) return 'Not opened yet';
    final date = DateTime.fromMillisecondsSinceEpoch(stamp);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
  }

  String pageLabel(Map<String, Object?> row) {
    final page = (row['page'] as int?) ?? 1;
    if (isBook(nameOf(row))) return '$page % read';
    final pages = (row['page_count'] as int?) ?? 0;
    return pages > 0 ? 'Page $page of $pages' : 'Page $page';
  }

  /// The first page of the PDF, or a sign as long as there is no picture of it.
  Widget coverFor(Map<String, Object?> row, {required double width}) {
    final scheme = Theme.of(context).colorScheme;
    final color = pinned(row) ? scheme.primary : scheme.onSurfaceVariant;
    final File? cover = missing(row) ? null : widget.covers?.of(idOf(row));
    final sign = Center(
      child: Icon(
        pinned(row)
            ? Icons.push_pin
            : isBook(nameOf(row))
            ? Icons.menu_book
            : Icons.picture_as_pdf_outlined,
        size: 20,
        color: color,
      ),
    );
    if (selected.contains(idOf(row))) {
      return SizedBox(
        width: width,
        height: width * 1.3,
        child: Icon(Icons.check_circle, color: scheme.primary),
      );
    }
    return Container(
      width: width,
      height: width * 1.3,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: cover == null
          ? sign
          : Image.file(
              cover,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => sign,
            ),
    );
  }

  Widget progressFor(Map<String, Object?> row) => switch (progressOf(row)) {
    final progress? => Padding(
      padding: const EdgeInsets.only(top: 5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: progress,
          minHeight: 3,
          semanticsLabel: 'Read',
          backgroundColor: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: .1),
        ),
      ),
    ),
    null => const SizedBox(height: 8),
  };

  void _toggle(Map<String, Object?> row) => setState(() {
    final id = idOf(row);
    if (!selected.remove(id)) selected.add(id);
  });

  void _tap(Map<String, Object?> row) =>
      selected.isEmpty ? widget.onOpen(idOf(row)) : _toggle(row);

  Widget menuFor(Map<String, Object?> row) => PopupMenuButton<String>(
    tooltip: tr('Library actions'),
    onSelected: (action) => switch (action) {
      'pin' => widget.onTogglePin(idOf(row)),
      'select' => _toggle(row),
      'relink' => widget.onRelink(idOf(row)),
      'remove' => widget.onRemove(idOf(row)),
      _ => null,
    },
    itemBuilder: (context) => [
      PopupMenuItem(value: 'pin', child: Text(pinned(row) ? 'Unpin' : 'Pin')),
      if (widget.onRemoveAll != null)
        const PopupMenuItem(value: 'select', child: Text('Select several')),
      const PopupMenuItem(value: 'relink', child: Text('Relink moved file…')),
      const PopupMenuItem(value: 'remove', child: Text('Remove from library')),
    ],
  );

  /// What can be done with the selected ones.
  Widget _selectionRow(List<Map<String, Object?>> rows) {
    final chosen = selected.toList();
    Future<void> then(Future<void>? Function() act) async {
      setState(selected.clear);
      await act();
    }

    return Row(
      children: [
        Expanded(child: Text('${chosen.length} selected')),
        GlassIconButton(
          icon: Icons.select_all,
          tooltip: 'Select all',
          size: 34,
          onPressed: () =>
              setState(() => selected.addAll([for (final r in rows) idOf(r)])),
        ),
        GlassIconButton(
          icon: Icons.push_pin_outlined,
          tooltip: 'Pin',
          size: 34,
          onPressed: () => then(() => widget.onPinAll?.call(chosen, true)),
        ),
        GlassIconButton(
          icon: Icons.delete_outline,
          tooltip: 'Remove from library',
          size: 34,
          onPressed: () => then(() => widget.onRemoveAll?.call(chosen)),
        ),
        GlassIconButton(
          icon: Icons.close,
          tooltip: 'Cancel',
          size: 34,
          onPressed: () => setState(selected.clear),
        ),
      ],
    );
  }

  Widget _toolRow() => Row(
    children: [
      DropdownButton<LibrarySort>(
        value: sort,
        isDense: true,
        underline: const SizedBox.shrink(),
        borderRadius: BorderRadius.circular(14),
        onChanged: (value) => _prefs.librarySort = (value ?? sort).name,
        items: [
          for (final sort in LibrarySort.values)
            DropdownMenuItem(value: sort, child: Text(sort.label)),
        ],
      ),
      const Spacer(),
      if (_prefs.hideMissing || widget.documents.any(missing))
        GlassIconButton(
          tooltip: _prefs.hideMissing
              ? 'Show missing files'
              : 'Hide missing files',
          onPressed: () => _prefs.hideMissing = !_prefs.hideMissing,
          selected: _prefs.hideMissing,
          size: 34,
          icon: Icons.link_off,
        ),
      if (widget.onSearchInside case final search?)
        GlassIconButton(
          tooltip: 'Search inside all PDFs',
          onPressed: widget.documents.isEmpty ? null : search,
          size: 34,
          icon: Icons.manage_search,
        ),
      GlassIconButton(
        tooltip: grid ? 'Show list' : 'Show grid',
        onPressed: () => setState(() => grid = !grid),
        size: 34,
        icon: grid ? Icons.view_list_outlined : Icons.grid_view_outlined,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: GlassSurface(
            tier: GlassTier.frosted,
            borderRadius: 20,
            elevation: 14,
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Library',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    GlassIconButton(
                      tooltip: 'Open a PDF or a book',
                      onPressed: widget.onOpenPicker,
                      icon: Icons.add,
                      selected: true,
                      size: 36,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                GlassSurface(
                  tier: GlassTier.ambient,
                  borderRadius: 14,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      prefixIcon: Icon(
                        Icons.search,
                        size: 19,
                        color: scheme.onSurfaceVariant,
                      ),
                      hintText: tr('Search your library'),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Clear search'),
                              onPressed: () {
                                search.clear();
                                setState(() {});
                              },
                              icon: const Icon(Icons.close, size: 18),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                selected.isEmpty ? _toolRow() : _selectionRow(rows),
              ],
            ),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? _empty(scheme)
              : grid
              ? GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 176,
                  ),
                  itemCount: rows.length,
                  itemBuilder: (context, index) => _card(rows[index], scheme),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _tile(rows[index], scheme),
                ),
        ),
      ],
    );
  }

  Widget _empty(ColorScheme scheme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: GlassSurface(
        tier: GlassTier.frosted,
        borderRadius: 24,
        elevation: 16,
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LuminaFoldMark(size: 56),
            const SizedBox(height: 16),
            Text(
              widget.documents.isEmpty
                  ? 'No recent documents yet.\nOpen a PDF or another book to add it here.'
                  : 'No documents match this search.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (widget.documents.isEmpty) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.onOpenPicker,
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('Open a file'),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _card(Map<String, Object?> row, ColorScheme scheme) => GlassSurface(
    tier: GlassTier.frosted,
    borderRadius: GlassTokens.cardRadius,
    elevation: 12,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _tap(row),
        onLongPress: widget.onRemoveAll == null ? null : () => _toggle(row),
        borderRadius: BorderRadius.circular(GlassTokens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  coverFor(row, width: 44),
                  const Spacer(),
                  menuFor(row),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Text.own(
                  nameOf(row),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
              Text(
                missing(row) ? 'File missing · relink' : pageLabel(row),
                maxLines: 1,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: missing(row) ? scheme.error : scheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              progressFor(row),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tile(Map<String, Object?> row, ColorScheme scheme) {
    final size = (row['size'] as int?) ?? 0;
    final quiet = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    return GlassSurface(
      tier: GlassTier.frosted,
      borderRadius: 16,
      elevation: 10,
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          selected: selected.contains(idOf(row)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          leading: coverFor(row, width: 34),
          title: Text.own(
            nameOf(row),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                missing(row)
                    ? 'File missing · use Relink to locate it'
                    : [
                        pageLabel(row),
                        openedLabel(row),
                        if (size > 0) sizeLabel(size),
                      ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: missing(row)
                    ? TextStyle(color: scheme.error, fontSize: 12)
                    : quiet,
              ),
              if (folderOf(row) case final folder?)
                Text.own(
                  folder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: quiet.copyWith(fontSize: 11),
                ),
              progressFor(row),
            ],
          ),
          trailing: menuFor(row),
          onTap: () => _tap(row),
          onLongPress: widget.onRemoveAll == null ? null : () => _toggle(row),
        ),
      ),
    );
  }
}
