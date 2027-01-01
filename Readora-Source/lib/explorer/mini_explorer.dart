import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../book/book.dart';
import '../ui/liquid_glass.dart';
import 'explorer_service.dart';
import '../ui/language.dart';

/// Compact floating Liquid Glass Mini Explorer allowing users to browse folders,
/// all available Windows drives (`A:–Z:`), and Android SAF folder trees with
/// persistent Back/Forward navigation history, scroll restoration, sorting,
/// and desktop context menus without leaving Readora.
class MiniExplorerPanel extends StatefulWidget {
  const MiniExplorerPanel({
    super.key,
    required this.onOpenPdf,
    required this.onClose,
    this.initialPathOrTree,
    this.onLocationChanged,
    this.history,
    this.onHistoryChanged,
    this.initialSortOrder = const ExplorerSortOrder(),
    this.onSortOrderChanged,
    this.onOpenInNewWindow,
    this.compact = false,
    this.service = const ExplorerService(),
  });

  /// Called when the user selects a PDF to open (Windows path or Android SAF URI).
  final Future<void> Function(
    String pathOrUri, {
    String? displayName,
    bool isContentUri,
  })
  onOpenPdf;

  final VoidCallback onClose;
  final String? initialPathOrTree;
  final ValueChanged<String>? onLocationChanged;

  /// Optional persistent history instance shared across panel close/reopen.
  final ExplorerHistory? history;
  final ValueChanged<String>? onHistoryChanged;

  final ExplorerSortOrder initialSortOrder;
  final ValueChanged<ExplorerSortOrder>? onSortOrderChanged;

  /// Windows-only callback to open a PDF directly in a separate native window.
  final void Function(String path)? onOpenInNewWindow;

  final bool compact;
  final ExplorerService service;

  @override
  State<MiniExplorerPanel> createState() => _MiniExplorerPanelState();
}

class _MiniExplorerPanelState extends State<MiniExplorerPanel>
    with WidgetsBindingObserver {
  late final ExplorerHistory _history = widget.history ?? ExplorerHistory();
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _driveWatchTimer;
  bool _appResumed = true;

  List<ExplorerLocation> _quickLocations = const [];
  List<ExplorerEntry> _entries = const [];
  late ExplorerSortOrder _sortOrder = widget.initialSortOrder;
  bool _loading = false;
  String? _error;
  String? _fallbackNotice;
  String _query = '';
  String? _selectedPathOrUri;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollCtrl.addListener(_onScroll);
    unawaited(_init());
    if (Platform.isWindows) {
      _driveWatchTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (_appResumed) {
          unawaited(_pollWindowsDrives());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextResumed = state == AppLifecycleState.resumed;
    if (_appResumed == nextResumed) return;
    _appResumed = nextResumed;
    if (_appResumed && Platform.isWindows) {
      unawaited(_pollWindowsDrives());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driveWatchTimer?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    final current = _history.current;
    if (current != null && _scrollCtrl.hasClients) {
      _history.saveScrollOffset(current, _scrollCtrl.offset);
    }
  }

  Future<void> _pollWindowsDrives() async {
    if (!Platform.isWindows || !mounted) return;
    final quick = await widget.service.windowsQuickLocations();
    if (!mounted) return;
    final changed =
        quick.length != _quickLocations.length ||
        !_sameLocations(quick, _quickLocations);
    if (changed) {
      setState(() => _quickLocations = quick);
    }
    // Check if the currently viewed Windows directory/drive was disconnected.
    final current = _history.current;
    if (current != null && !current.isAndroidSaf && !_loading) {
      try {
        if (!await Directory(current.pathOrUri).exists()) {
          await _recoverFromUnavailableWindowsPath(current.pathOrUri, quick);
        }
      } catch (_) {
        await _recoverFromUnavailableWindowsPath(current.pathOrUri, quick);
      }
    }
  }

  static bool _sameLocations(
    List<ExplorerLocation> a,
    List<ExplorerLocation> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _recoverFromUnavailableWindowsPath(
    String unavailablePath,
    List<ExplorerLocation> quick,
  ) async {
    if (!mounted) return;
    final fallback = quick.firstOrNull;
    if (fallback != null) {
      setState(() {
        _fallbackNotice =
            '"$unavailablePath" is no longer available. Switched to ${fallback.label}.';
      });
      await _navigateTo(fallback);
    } else {
      setState(() {
        _error = 'Folder or drive is unavailable: $unavailablePath';
      });
    }
  }

  Future<void> _init() async {
    if (Platform.isWindows) {
      final quick = await widget.service.windowsQuickLocations();
      if (!mounted) return;
      setState(() => _quickLocations = quick);

      // If history already has an active location (reopening Mini Explorer in
      // the same session or restored from persisted history), reload it
      // without resetting the Back/Forward stack.
      final existing = _history.current;
      if (existing != null && !existing.isAndroidSaf) {
        if (await Directory(existing.pathOrUri).exists()) {
          await _navigateTo(
            existing,
            recordHistory: false,
            restoreScroll: true,
          );
          return;
        }
      }

      ExplorerLocation? start;
      final saved = widget.initialPathOrTree;
      if (saved != null && saved.isNotEmpty) {
        try {
          if (await Directory(saved).exists()) {
            final label = saved
                .split(RegExp(r'[/\\]'))
                .where((s) => s.isNotEmpty)
                .lastOrNull;
            start = ExplorerLocation(
              label: label ?? saved,
              pathOrUri: saved,
              isDriveRoot: RegExp(r'^[A-Za-z]:\\?$').hasMatch(saved),
            );
          } else if (quick.isNotEmpty) {
            setState(() {
              _fallbackNotice =
                  'Previous folder "$saved" is unavailable. Switched to ${quick.first.label}.';
            });
            start = quick.first;
          }
        } catch (_) {
          if (quick.isNotEmpty) start = quick.first;
        }
      } else if (quick.isNotEmpty) {
        start = quick.first;
      }
      if (start != null) {
        await _navigateTo(start, restoreScroll: true);
      }
    } else if (Platform.isAndroid) {
      final existing = _history.current;
      if (existing != null && existing.isAndroidSaf) {
        await _navigateTo(existing, recordHistory: false, restoreScroll: true);
        return;
      }
      final saved = widget.initialPathOrTree;
      if (saved != null && saved.startsWith('content://')) {
        final uri = Uri.tryParse(saved);
        if (uri != null) {
          await _navigateTo(
            ExplorerLocation(
              label: 'Authorized Folder',
              pathOrUri: saved,
              androidTreeUri: uri,
            ),
            restoreScroll: true,
          );
        }
      }
    }
  }

  Future<void> _navigateTo(
    ExplorerLocation location, {
    bool recordHistory = true,
    bool restoreScroll = false,
  }) async {
    final prev = _history.current;
    if (prev != null && _scrollCtrl.hasClients) {
      _history.saveScrollOffset(prev, _scrollCtrl.offset);
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.service.list(location, sortOrder: _sortOrder);
      if (!mounted) return;
      if (recordHistory) {
        _history.visit(location);
      }
      setState(() {
        _entries = list;
        _loading = false;
      });
      widget.onLocationChanged?.call(
        location.androidTreeUri?.toString() ?? location.pathOrUri,
      );
      widget.onHistoryChanged?.call(_history.encode());

      final targetOffset = restoreScroll
          ? _history.scrollOffsetFor(location)
          : 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients) return;
        final max = _scrollCtrl.position.maxScrollExtent;
        _scrollCtrl.jumpTo(targetOffset.clamp(0.0, max));
      });
    } catch (error) {
      if (!mounted) return;
      if (Platform.isWindows && !location.isAndroidSaf) {
        final quick = await widget.service.windowsQuickLocations();
        if (!mounted) return;
        setState(() => _quickLocations = quick);
        if (quick.isNotEmpty && quick.first.pathOrUri != location.pathOrUri) {
          await _recoverFromUnavailableWindowsPath(location.pathOrUri, quick);
          return;
        }
      }
      setState(() {
        _loading = false;
        _error = 'Could not open folder: $error';
      });
    }
  }

  Future<void> _authorizeAndroidFolder() async {
    try {
      final picked = await widget.service.androidDocuments.openFolderTree();
      if (picked == null || !mounted) return;
      await _navigateTo(
        ExplorerLocation(
          label: picked.name,
          pathOrUri: picked.uri.toString(),
          androidTreeUri: picked.uri,
          androidDocumentId: picked.documentId,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Folder access failed: $error');
    }
  }

  Future<void> _goBack() async {
    final prev = _history.back();
    if (prev != null) {
      await _navigateTo(prev, recordHistory: false, restoreScroll: true);
    }
  }

  Future<void> _goForward() async {
    final next = _history.forward();
    if (next != null) {
      await _navigateTo(next, recordHistory: false, restoreScroll: true);
    }
  }

  Future<void> _goUp() async {
    final current = _history.current;
    if (current == null) return;
    final parent = widget.service.parentOf(current);
    if (parent != null) {
      await _navigateTo(parent);
    }
  }

  Future<void> _refresh() async {
    if (Platform.isWindows) {
      final quick = await widget.service.windowsQuickLocations();
      if (mounted) {
        setState(() => _quickLocations = quick);
      }
    }
    final current = _history.current;
    if (current != null) {
      await _navigateTo(current, recordHistory: false, restoreScroll: true);
    }
  }

  void _applySortOrder(ExplorerSortOrder next) {
    setState(() {
      _sortOrder = next;
      final copy = List<ExplorerEntry>.of(_entries);
      _sortOrder.sort(copy);
      _entries = copy;
    });
    widget.onSortOrderChanged?.call(next);
  }

  List<ExplorerEntry> get _filteredEntries {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _entries;
    return _entries
        .where((e) => e.name.toLowerCase().contains(q))
        .toList(growable: false);
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  void _activateEntry(ExplorerEntry entry, ExplorerLocation current) {
    if (entry.isDirectory) {
      unawaited(
        _navigateTo(
          ExplorerLocation(
            label: entry.name,
            pathOrUri: entry.pathOrUri,
            androidTreeUri: current.androidTreeUri,
            androidDocumentId: entry.documentId,
          ),
        ),
      );
    } else {
      unawaited(
        widget.onOpenPdf(
          entry.pathOrUri,
          displayName: entry.name,
          isContentUri: current.isAndroidSaf,
        ),
      );
    }
  }

  Future<void> _showEntryContextMenu(
    BuildContext context,
    Offset globalPosition,
    ExplorerEntry entry,
    ExplorerLocation current,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: 'open',
          child: Text(entry.isDirectory ? 'Open folder' : 'Open'),
        ),
        if (!entry.isDirectory &&
            Platform.isWindows &&
            !current.isAndroidSaf &&
            widget.onOpenInNewWindow != null)
          const PopupMenuItem(
            value: 'newWindow',
            child: Text('Open in separate window'),
          ),
        const PopupMenuItem(value: 'copyPath', child: Text('Copy path')),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'open':
        _activateEntry(entry, current);
      case 'newWindow':
        widget.onOpenInNewWindow?.call(entry.pathOrUri);
      case 'copyPath':
        await Clipboard.setData(ClipboardData(text: entry.pathOrUri));
    }
  }

  Widget _buildSortButton(BuildContext context) =>
      PopupMenuButton<ExplorerSortOrder>(
        tooltip: tr('Sort folders and files'),
        icon: const Icon(Icons.sort_rounded, size: 16),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        onSelected: _applySortOrder,
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.name,
              ascending: true,
            ),
            child: Text('Name (A → Z)'),
          ),
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.name,
              ascending: false,
            ),
            child: Text('Name (Z → A)'),
          ),
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.dateModified,
              ascending: false,
            ),
            child: Text('Date modified (Newest first)'),
          ),
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.dateModified,
              ascending: true,
            ),
            child: Text('Date modified (Oldest first)'),
          ),
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.size,
              ascending: false,
            ),
            child: Text('Size (Largest first)'),
          ),
          const PopupMenuItem(
            value: ExplorerSortOrder(
              field: ExplorerSortField.size,
              ascending: true,
            ),
            child: Text('Size (Smallest first)'),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = _history.current;
    final canUp = current != null && widget.service.parentOf(current) != null;
    final visible = _filteredEntries;

    return GlassSurface(
      tier: GlassTier.frosted,
      borderRadius: widget.compact ? 22 : GlassTokens.panelRadius,
      elevation: 26,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
            child: Row(
              children: [
                Icon(Icons.folder_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Mini Explorer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                GlassIconButton(
                  icon: Icons.arrow_back,
                  tooltip: 'Back in folder history',
                  size: 30,
                  iconSize: 16,
                  onPressed: _history.canGoBack ? _goBack : null,
                ),
                GlassIconButton(
                  icon: Icons.arrow_forward,
                  tooltip: 'Forward in folder history',
                  size: 30,
                  iconSize: 16,
                  onPressed: _history.canGoForward ? _goForward : null,
                ),
                GlassIconButton(
                  icon: Icons.arrow_upward,
                  tooltip: 'Parent folder',
                  size: 30,
                  iconSize: 16,
                  onPressed: canUp ? _goUp : null,
                ),
                _buildSortButton(context),
                GlassIconButton(
                  icon: Icons.refresh,
                  tooltip: 'Refresh folder & drives',
                  size: 30,
                  iconSize: 16,
                  onPressed: current != null || Platform.isWindows
                      ? _refresh
                      : null,
                ),
                GlassIconButton(
                  icon: Icons.close,
                  tooltip: 'Close Mini Explorer',
                  size: 30,
                  iconSize: 16,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),

          // Quick access locations & all detected Windows drives / Android SAF folder bar
          if (Platform.isWindows && _quickLocations.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _quickLocations.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final loc = _quickLocations[index];
                  final selected =
                      current?.pathOrUri == loc.pathOrUri ||
                      (loc.isDriveRoot &&
                          current != null &&
                          current.pathOrUri.toUpperCase().startsWith(
                            loc.pathOrUri.toUpperCase(),
                          ));
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      loc.isDriveRoot
                          ? Icons.storage_rounded
                          : Icons.folder_special_outlined,
                      size: 13.5,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    label: Text(
                      loc.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    backgroundColor: selected
                        ? scheme.primary.withValues(alpha: 0.16)
                        : null,
                    onPressed: () {
                      setState(() => _fallbackNotice = null);
                      unawaited(_navigateTo(loc));
                    },
                  );
                },
              ),
            )
          else if (Platform.isAndroid)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _authorizeAndroidFolder,
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 16,
                    ),
                    label: Text(
                      current == null ? 'Authorize Folder' : 'Change Folder',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),

          if (_fallbackNotice != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
              child: Text(
                _fallbackNotice!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.tertiary),
              ),
            ),

          // Path breadcrumb + search bar
          if (current != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Text(
                current.isAndroidSaf ? current.label : current.pathOrUri,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: tr('Filter folders and files'),
                prefixIcon: const Icon(Icons.search, size: 16),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 15),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),

          // Directory listing
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_off_outlined,
                            size: 28,
                            color: scheme.error,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (Platform.isAndroid) ...[
                            const SizedBox(height: 10),
                            FilledButton.tonal(
                              onPressed: _authorizeAndroidFolder,
                              child: const Text('Re-authorize Folder'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : current == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_open_outlined,
                            size: 32,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            Platform.isAndroid
                                ? 'Authorize a folder via Android SAF to browse its PDFs and books inside Readora.'
                                : 'Select a drive or folder above to browse PDFs and books.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (Platform.isAndroid) ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _authorizeAndroidFolder,
                              icon: const Icon(Icons.folder_open, size: 18),
                              label: const Text('Choose Folder'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : visible.isEmpty
                ? Center(
                    child: Text(
                      _query.isEmpty
                          ? 'No subfolders, PDFs or books in this folder.'
                          : 'No matching folders or files.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final entry = visible[index];
                      final sizeText = ExplorerService.formatBytes(
                        entry.sizeBytes,
                      );
                      final dateText = _formatDate(entry.modifiedAt);
                      final subtitle = [
                        if (entry.isDirectory)
                          'Folder'
                        else
                          extensionOf(entry.name).toUpperCase(),
                        if (sizeText.isNotEmpty) sizeText,
                        if (dateText.isNotEmpty) dateText,
                      ].join(' · ');
                      final isSelected = _selectedPathOrUri == entry.pathOrUri;

                      return GestureDetector(
                        onSecondaryTapDown: (details) => unawaited(
                          _showEntryContextMenu(
                            context,
                            details.globalPosition,
                            entry,
                            current,
                          ),
                        ),
                        onDoubleTap: Platform.isWindows
                            ? () => _activateEntry(entry, current)
                            : null,
                        child: ListTile(
                          dense: true,
                          selected: isSelected,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          leading: Icon(
                            entry.isDirectory
                                ? Icons.folder_rounded
                                : isBook(entry.name)
                                ? Icons.menu_book_rounded
                                : Icons.picture_as_pdf_rounded,
                            size: 20,
                            color: entry.isDirectory
                                ? scheme.primary
                                : scheme.tertiary,
                          ),
                          title: Text.own(
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: subtitle.isEmpty
                              ? null
                              : Text(
                                  subtitle,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                          trailing: entry.isDirectory
                              ? Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                )
                              : null,
                          onLongPress: () => unawaited(
                            _showEntryContextMenu(
                              context,
                              const Offset(180, 320),
                              entry,
                              current,
                            ),
                          ),
                          onTap: () {
                            setState(
                              () => _selectedPathOrUri = entry.pathOrUri,
                            );
                            _activateEntry(entry, current);
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
