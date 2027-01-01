import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/liquid_glass.dart';
import 'notification_center.dart';
import '../ui/language.dart';

/// Original Readora floating Liquid Glass notification capsule inspired by
/// compact top-of-screen dynamic status pills.
///
/// Supports immediate dismissal, swipe-up dismissal, action triggers, and a
/// history viewer without covering PDF content or blocking reader interaction.
class ReadoraNotificationCapsule extends StatelessWidget {
  const ReadoraNotificationCapsule({
    super.key,
    required this.center,
    this.onOpenHistory,
  });

  final NotificationCenter center;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: center,
    builder: (context, _) {
      final item = center.active;
      return AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.35),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: item == null
            ? const SizedBox.shrink(key: ValueKey('no-notification'))
            : _CapsuleBody(
                key: ValueKey(item.id),
                item: item,
                onDismiss: center.dismissActive,
                onOpenHistory: onOpenHistory,
              ),
      );
    },
  );
}

class _CapsuleBody extends StatelessWidget {
  const _CapsuleBody({
    super.key,
    required this.item,
    required this.onDismiss,
    this.onOpenHistory,
  });

  final ReadoraNotification item;
  final VoidCallback onDismiss;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = switch (item.kind) {
      ReadoraNotificationKind.success => const Color(0xFF16A34A),
      ReadoraNotificationKind.warning => const Color(0xFFD97706),
      ReadoraNotificationKind.error => scheme.error,
      ReadoraNotificationKind.progress => scheme.primary,
      ReadoraNotificationKind.info => scheme.primary,
    };
    final icon = switch (item.kind) {
      ReadoraNotificationKind.success => Icons.check_circle_rounded,
      ReadoraNotificationKind.warning => Icons.warning_amber_rounded,
      ReadoraNotificationKind.error => Icons.error_outline_rounded,
      ReadoraNotificationKind.progress => Icons.sync_rounded,
      ReadoraNotificationKind.info => Icons.info_outline_rounded,
    };

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -120) {
          onDismiss();
        }
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: GlassSurface(
          tier: GlassTier.clear,
          borderRadius: 999,
          elevation: 22,
          padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.kind == ReadoraNotificationKind.progress)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                )
              else
                Icon(icon, size: 17, color: accent),
              const SizedBox(width: 9),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.title != null && item.title!.isNotEmpty)
                      Text(
                        item.title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    Text(
                      item.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.actionLabel != null && item.onAction != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    final action = item.onAction!;
                    onDismiss();
                    action();
                  },
                  child: Text(
                    item.actionLabel!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              InkWell(
                onTap: onDismiss,
                borderRadius: BorderRadius.circular(999),
                child: Tooltip(
                  message: tr('Dismiss notification'),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the persistent in-app notification history sheet with per-item and
/// clear-all controls.
Future<void> showNotificationHistoryDialog(
  BuildContext context,
  NotificationCenter center,
) => showDialog<void>(
  context: context,
  builder: (dialogContext) => ListenableBuilder(
    listenable: center,
    builder: (context, _) {
      final items = center.history;
      final scheme = Theme.of(context).colorScheme;
      return GlassDialog(
        title: Row(
          children: [
            Icon(Icons.notifications_outlined, size: 20, color: scheme.primary),
            const SizedBox(width: 8),
            const Expanded(child: Text('Notifications')),
            if (items.isNotEmpty)
              TextButton(
                onPressed: center.clearHistory,
                child: const Text('Clear all'),
              ),
          ],
        ),
        content: SizedBox(
          width: 380,
          height: items.isEmpty ? 120 : 320,
          child: items.isEmpty
              ? Center(
                  child: Text(
                    'No recent notifications.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final timeStr =
                        '${item.timestamp.hour.toString().padLeft(2, '0')}:'
                        '${item.timestamp.minute.toString().padLeft(2, '0')}';
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: Icon(
                        switch (item.kind) {
                          ReadoraNotificationKind.success =>
                            Icons.check_circle_outline,
                          ReadoraNotificationKind.warning =>
                            Icons.warning_amber_rounded,
                          ReadoraNotificationKind.error =>
                            Icons.error_outline_rounded,
                          _ => Icons.info_outline_rounded,
                        },
                        size: 18,
                        color: item.kind == ReadoraNotificationKind.error
                            ? scheme.error
                            : scheme.primary,
                      ),
                      title: Text(
                        item.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        timeStr,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: tr('Remove'),
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => center.removeHistoryItem(item.id),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      );
    },
  ),
);
