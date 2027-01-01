import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/liquid_glass.dart';
import 'document_session.dart';
import '../ui/language.dart';

/// Compact Liquid Glass multi-document Tab Bar for Windows & Android Tab Mode.
///
/// Supports switching, drag-to-reorder tabs, unsaved & read-only indicators,
/// close / close others / close all, and opening a new tab.
class DocumentTabBar extends StatelessWidget {
  const DocumentTabBar({
    super.key,
    required this.sessions,
    required this.activeIndex,
    required this.compact,
    required this.onSelect,
    required this.onClose,
    required this.onCloseOthers,
    required this.onCloseAll,
    required this.onReorder,
    required this.onNewTab,
    this.onOpenInNewWindow,
  });

  final List<DocumentSession> sessions;
  final int activeIndex;
  final bool compact;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onClose;
  final ValueChanged<int> onCloseOthers;
  final VoidCallback onCloseAll;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onNewTab;
  final ValueChanged<int>? onOpenInNewWindow;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    if (compact) {
      final active = sessions[activeIndex.clamp(0, sessions.length - 1)];
      return GlassSurface(
        tier: GlassTier.clear,
        borderRadius: 999,
        elevation: 12,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active.hasPendingBookmarkEdits)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Icon(Icons.circle, size: 7, color: scheme.tertiary),
              ),
            if (active.readOnly)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.lock_outline,
                  size: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            Flexible(
              child: InkWell(
                onTap: () => _showMobileTabSwitcher(context),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text.own(
                          active.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${sessions.length}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            GlassIconButton(
              icon: Icons.add,
              tooltip: 'Open another PDF in new tab',
              size: 26,
              iconSize: 16,
              onPressed: onNewTab,
            ),
          ],
        ),
      );
    }

    return GlassSurface(
      tier: GlassTier.ambient,
      borderRadius: 16,
      elevation: 10,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: SizedBox(
        height: 34,
        child: Row(
          children: [
            Expanded(
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                proxyDecorator: (child, _, _) => Material(
                  type: MaterialType.transparency,
                  elevation: 8,
                  child: child,
                ),
                itemCount: sessions.length,
                onReorderItem: onReorder,
                itemBuilder: (context, index) {
                  final session = sessions[index];
                  final active = index == activeIndex;
                  return ReorderableDragStartListener(
                    key: ValueKey('tab-${session.id}'),
                    index: index,
                    child: _DesktopTabChip(
                      session: session,
                      active: active,
                      onSelect: () => onSelect(index),
                      onClose: () => onClose(index),
                      onContextAction: (action) {
                        switch (action) {
                          case 'close':
                            onClose(index);
                          case 'closeOthers':
                            onCloseOthers(index);
                          case 'closeAll':
                            onCloseAll();
                          case 'newWindow':
                            onOpenInNewWindow?.call(index);
                        }
                      },
                      allowNewWindow: onOpenInNewWindow != null,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 4),
            GlassIconButton(
              icon: Icons.add,
              tooltip: 'Open PDF in new tab (Ctrl+O)',
              size: 28,
              iconSize: 16,
              onPressed: onNewTab,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMobileTabSwitcher(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => GlassDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Open Documents')),
          if (sessions.length > 1)
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                onCloseAll();
              },
              child: const Text('Close all'),
            ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < sessions.length; i++)
              ListTile(
                dense: true,
                selected: i == activeIndex,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  sessions[i].hasPendingBookmarkEdits
                      ? Icons.edit_document
                      : Icons.picture_as_pdf_outlined,
                  size: 18,
                ),
                title: Text.own(
                  sessions[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  'Page ${sessions[i].page}${sessions[i].count > 0 ? ' / ${sessions[i].count}' : ''}'
                  '${sessions[i].hasPendingBookmarkEdits ? ' · Unsaved' : ''}'
                  '${sessions[i].readOnly ? ' · Read-only' : ''}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close, size: 17),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    onClose(i);
                  },
                ),
                onTap: () {
                  Navigator.pop(dialogContext);
                  onSelect(i);
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(dialogContext);
            onNewTab();
          },
          child: const Text('Open PDF'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

class _DesktopTabChip extends StatelessWidget {
  const _DesktopTabChip({
    required this.session,
    required this.active,
    required this.onSelect,
    required this.onClose,
    required this.onContextAction,
    required this.allowNewWindow,
  });

  final DocumentSession session;
  final bool active;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final ValueChanged<String> onContextAction;
  final bool allowNewWindow;

  Future<void> _showContextMenu(BuildContext context, Offset pos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        pos & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'close', child: Text('Close tab')),
        const PopupMenuItem(
          value: 'closeOthers',
          child: Text('Close other tabs'),
        ),
        const PopupMenuItem(value: 'closeAll', child: Text('Close all tabs')),
        if (allowNewWindow) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'newWindow',
            child: Text('Open in separate window'),
          ),
        ],
      ],
    );
    if (selected != null) onContextAction(selected);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onSecondaryTapDown: (details) =>
          _showContextMenu(context, details.globalPosition),
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onSelect,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              constraints: const BoxConstraints(minWidth: 110, maxWidth: 220),
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(
                color: active
                    ? scheme.primary.withValues(alpha: 0.17)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: active
                      ? scheme.primary.withValues(alpha: 0.45)
                      : scheme.outlineVariant.withValues(alpha: 0.35),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (session.hasPendingBookmarkEdits)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Tooltip(
                        message: tr('Unsaved changes'),
                        child: Icon(
                          Icons.circle,
                          size: 7,
                          color: scheme.tertiary,
                        ),
                      ),
                    )
                  else if (session.readOnly)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: tr('Read-only document'),
                        child: Icon(
                          Icons.lock_outline,
                          size: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  Flexible(
                    child: Text.own(
                      session.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: onClose,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
