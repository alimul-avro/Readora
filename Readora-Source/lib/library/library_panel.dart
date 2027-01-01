import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../ui/brand_logo.dart';
import '../ui/liquid_glass.dart';
import 'covers.dart';

enum LibrarySort { recent, name }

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
    this.onSearchInside,
    this.covers,
  });

  final List<Map<String, Object?>> documents;
  final Future<void> Function(String id) onOpen;
  final Future<void> Function(String id) onTogglePin;
  final Future<void> Function(String id) onRemove;
  final Future<void> Function(String id) onRelink;
  final VoidCallback onOpenPicker;

  /// Looks for a text inside all PDFs.
  final VoidCallback? onSearchInside;
  final Covers? covers;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  final search = TextEditingController();
  LibrarySort sort = LibrarySort.recent;
  bool grid = false;

  @override
  void dispose() {
    widget.covers?.removeListener(_coversChanged);
    search.dispose();
    super.dispose();
  }

  String nameOf(Map<String, Object?> row) =>
      (row['name'] as String?) ?? 'Document';
  String idOf(Map<String, Object?> row) => (row['id'] as String?) ?? '';
  bool pinned(Map<String, Object?> row) => row['pinned'] == 1;
  bool missing(Map<String, Object?> row) => row['missing'] == 1;

  List<Map<String, Object?>> get visible {
    final query = search.text.trim().toLowerCase();
    final rows = widget.documents
        .where(
          (row) => query.isEmpty || nameOf(row).toLowerCase().contains(query),
        )
        .toList();
    rows.sort((a, b) {
      if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
      if (sort == LibrarySort.name) {
        return nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase());
      }
      return ((b['last_opened'] as int?) ?? 0).compareTo(
        (a['last_opened'] as int?) ?? 0,
      );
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

  @override
  void initState() {
    super.initState();
    widget.covers?.addListener(_coversChanged);
  }

  void _coversChanged() {
    if (mounted) setState(() {});
  }

  /// The first page of the PDF, or a sign as long as there is no picture of it.
  Widget coverFor(Map<String, Object?> row, {required double width}) {
    final scheme = Theme.of(context).colorScheme;
    final color = pinned(row) ? scheme.primary : scheme.onSurfaceVariant;
    final File? cover = missing(row) ? null : widget.covers?.of(idOf(row));
    final sign = Center(
      child: Icon(
        pinned(row) ? Icons.push_pin : Icons.picture_as_pdf_outlined,
        size: 20,
        color: color,
      ),
    );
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

  Widget menuFor(Map<String, Object?> row) => PopupMenuButton<String>(
    tooltip: 'Library actions',
    onSelected: (action) => switch (action) {
      'pin' => widget.onTogglePin(idOf(row)),
      'relink' => widget.onRelink(idOf(row)),
      'remove' => widget.onRemove(idOf(row)),
      _ => null,
    },
    itemBuilder: (context) => [
      PopupMenuItem(value: 'pin', child: Text(pinned(row) ? 'Unpin' : 'Pin')),
      const PopupMenuItem(value: 'relink', child: Text('Relink moved file…')),
      const PopupMenuItem(value: 'remove', child: Text('Remove from library')),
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
                      tooltip: 'Open a PDF',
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
                      hintText: 'Search your library',
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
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
                Row(
                  children: [
                    DropdownButton<LibrarySort>(
                      value: sort,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(14),
                      onChanged: (value) =>
                          setState(() => sort = value ?? sort),
                      items: const [
                        DropdownMenuItem(
                          value: LibrarySort.recent,
                          child: Text('Recent'),
                        ),
                        DropdownMenuItem(
                          value: LibrarySort.name,
                          child: Text('Name'),
                        ),
                      ],
                    ),
                    const Spacer(),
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
                      icon: grid
                          ? Icons.view_list_outlined
                          : Icons.grid_view_outlined,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: GlassSurface(
                      tier: GlassTier.frosted,
                      borderRadius: 24,
                      elevation: 16,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 28,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const LuminaFoldMark(size: 56),
                          const SizedBox(height: 16),
                          Text(
                            widget.documents.isEmpty
                                ? 'No recent documents yet.\nOpen a PDF to add it here.'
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
                              label: const Text('Open PDF'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              : grid
              ? GridView.extent(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  maxCrossAxisExtent: 260,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.38,
                  children: [
                    for (final row in rows)
                      GlassSurface(
                        tier: GlassTier.frosted,
                        borderRadius: GlassTokens.cardRadius,
                        elevation: 12,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            onTap: () => widget.onOpen(idOf(row)),
                            borderRadius: BorderRadius.circular(
                              GlassTokens.cardRadius,
                            ),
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
                                    child: Text(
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
                                    missing(row)
                                        ? 'File missing · relink'
                                        : 'Page ${(row['page'] as int?) ?? 1}',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: missing(row)
                                              ? scheme.error
                                              : scheme.onSurfaceVariant,
                                        ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    return GlassSurface(
                      tier: GlassTier.frosted,
                      borderRadius: 16,
                      elevation: 10,
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: coverFor(row, width: 34),
                          title: Text(
                            nameOf(row),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            missing(row)
                                ? 'File missing · use Relink to locate it'
                                : 'Page ${(row['page'] as int?) ?? 1} · ${openedLabel(row)}',
                            style: missing(row)
                                ? TextStyle(color: scheme.error)
                                : TextStyle(color: scheme.onSurfaceVariant),
                          ),
                          trailing: menuFor(row),
                          onTap: () => widget.onOpen(idOf(row)),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
