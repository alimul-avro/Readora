import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:window_manager/window_manager.dart';

import 'bookmarks/android_documents.dart';
import 'bookmarks/bookmark_destinations.dart';
import 'bookmarks/bookmark_move_engine.dart';
import 'bookmarks/outline_edit.dart';
import 'bookmarks/safe_copy.dart';
import 'bookmarks/safe_save.dart';
import 'core/services/github_update_service.dart';
import 'explorer/explorer_service.dart';
import 'explorer/mini_explorer.dart';
import 'library/library_panel.dart';
import 'markup/markup_controller.dart';
import 'markup/markup_exporter.dart';
import 'markup/markup_models.dart';
import 'markup/markup_overlay.dart';
import 'markup/markup_painter.dart';
import 'navigation/reading_history.dart';
import 'notifications/notification_capsule.dart';
import 'notifications/notification_center.dart';
import 'platform/document_activation.dart';
import 'reader/bookmark_panel.dart';
import 'reader/bookmark_tree_state.dart';
import 'reader/document_info_dialog.dart';
import 'reader/immersive.dart';
import 'reader/reader_chrome_state.dart';
import 'reader/reader_shortcuts.dart';
import 'reader/reading_filters.dart';
import 'reader/reading_toolbar.dart';
import 'reader/toolbar_visibility.dart';
import 'reader/view_mode.dart';
import 'storage/reader_database.dart';
import 'ui/brand.dart';
import 'ui/brand_logo.dart';
import 'ui/liquid_glass.dart';
import 'workspace/document_session.dart';
import 'workspace/tab_bar.dart';
import 'workspace/workspace_layout.dart';

/// Version shown in the About dialog and used for update checks. The release
/// workflow sets this from `pubspec.yaml` with `--dart-define=READORA_VERSION`.
const String readoraAppVersion = String.fromEnvironment(
  'READORA_VERSION',
  defaultValue: '1.1.0',
);

Future<Uint8List> _readFileBytesInIsolate(String path) =>
    Isolate.run(() => File(path).readAsBytesSync());

/// Documents above this size skip the in-memory outline cross-check after an
/// Android save; the host already proved the copy byte-identical by streaming
/// SHA-256 while writing it.
const int _inlineInspectionLimit = 24 * 1024 * 1024;

/// Ceiling for PDFium's decoded page-image cache. The pdfrx default is 100 MB,
/// which is more than half of a normal Android heap once page buffers and the
/// document itself are counted.
const int _pageImageCacheBytes = 64 * 1024 * 1024;

void main(List<String> args) {
  final launch = DocumentActivationParser.parseWindowsArgs(args);
  runApp(ProviderScope(child: ReadoraApp(initialLaunch: launch)));
}

class ReadoraApp extends StatefulWidget {
  const ReadoraApp({super.key, this.initialLaunch});

  final ParsedLaunchArgs? initialLaunch;

  @override
  State<ReadoraApp> createState() => _ReadoraAppState();
}

class _ReadoraAppState extends State<ReadoraApp> {
  late final ReaderDatabase database = ReaderDatabase(
    driftDatabase(name: 'readora'),
  );
  ThemeMode themeMode = ThemeMode.system;
  bool _autoUpdateEnabled = true;
  String? _skippedUpdateVersion;

  @override
  void initState() {
    super.initState();
    _loadTheme();
    _loadUpdatePrefs();
  }

  Future<void> _loadTheme() async {
    try {
      final stored = await database.setting('theme');
      if (!mounted) return;
      setState(
        () => themeMode = switch (stored) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        },
      );
    } catch (_) {
      // A missing settings table falls back to the system theme.
    }
  }

  Future<void> _loadUpdatePrefs() async {
    try {
      final enabledRaw = await database.setting('github_auto_update_enabled');
      final skippedRaw = await database.setting('github_skipped_version');
      if (!mounted) return;
      setState(() {
        _autoUpdateEnabled = enabledRaw != 'false';
        _skippedUpdateVersion = (skippedRaw != null && skippedRaw.isNotEmpty)
            ? skippedRaw
            : null;
      });
    } catch (_) {
      // Ignore missing settings.
    }
  }

  Future<void> _setAutoUpdateEnabled(bool enabled) async {
    setState(() => _autoUpdateEnabled = enabled);
    try {
      await database.setSetting(
        'github_auto_update_enabled',
        enabled ? 'true' : 'false',
      );
    } catch (_) {}
  }

  Future<void> _skipUpdateVersion(String tag) async {
    setState(() => _skippedUpdateVersion = tag);
    try {
      await database.setSetting('github_skipped_version', tag);
    } catch (_) {}
  }

  Future<void> changeTheme(ThemeMode mode) async {
    setState(() => themeMode = mode);
    try {
      await database.setSetting('theme', mode.name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The theme preference could not be saved.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    unawaited(database.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Readora',
      debugShowCheckedModeBanner: false,
      theme: Brand.light(),
      darkTheme: Brand.dark(),
      themeMode: themeMode,
      home: ReaderScreen(
        database: database,
        themeMode: themeMode,
        onThemeChanged: changeTheme,
        initialLaunch: widget.initialLaunch,
        autoUpdateEnabled: _autoUpdateEnabled,
        onAutoUpdateChanged: _setAutoUpdateEnabled,
      ),
      builder: (context, child) => AutoUpdateGate(
        repoName: 'Readora',
        currentVersion: readoraAppVersion,
        enabled: _autoUpdateEnabled,
        skippedVersion: _skippedUpdateVersion,
        onSkipVersion: (tag) => unawaited(_skipUpdateVersion(tag)),
        onBeforeRestart: database.close,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.database,
    required this.themeMode,
    required this.onThemeChanged,
    this.initialLaunch,
    this.autoUpdateEnabled = true,
    this.onAutoUpdateChanged,
  });

  final ReaderDatabase database;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode) onThemeChanged;
  final ParsedLaunchArgs? initialLaunch;
  final bool autoUpdateEnabled;
  final Future<void> Function(bool enabled)? onAutoUpdateChanged;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver, WindowListener {
  final controller = PdfViewerController();
  final scaffoldKey = GlobalKey<ScaffoldState>();
  ReaderDatabase get database => widget.database;
  ReadingHistory history = ReadingHistory();
  WorkspaceLayout layout = const WorkspaceLayout(dock: PanelDock.hidden);
  List<Map<String, Object?>> libraryRows = const [];
  bool libraryLoading = true;
  String? documentId;
  Timer? _saveTimer;
  bool _restoring = false;
  bool _openingViewer = false;
  bool _closing = false;
  ReaderViewMode viewMode = ReaderViewMode.fitWidth;
  bool singlePage = false;
  int rotationQuarterTurns = 0;
  int _zoomPercent = 100;

  /// Persisted bookmark destination overrides (`stableBookmarkId -> oneBasedPage`).
  Map<String, int> _bookmarkOverrides = <String, int>{};

  /// Lightweight metadata for destination overrides pending explicit PDF embed.
  final Map<String, ({List<int> path, int page, String title})>
  _pendingDestinationEdits =
      <String, ({List<int> path, int page, String title})>{};

  /// Session-stable hierarchical bookmark tree for drag-and-drop reorganization.
  List<BookmarkMoveNode<PdfOutlineNode>> _bookmarkTree = const [];

  /// Ordered PDF-native move steps pending explicit PDF save/embed.
  final List<OutlineMoveStep> _pendingOutlineMoves = <OutlineMoveStep>[];

  /// Lightweight structural undo/redo stacks for bookmark reorganization.
  final List<_BookmarkHistoryEntry> _bookmarkUndoStack =
      <_BookmarkHistoryEntry>[];
  final List<_BookmarkHistoryEntry> _bookmarkRedoStack =
      <_BookmarkHistoryEntry>[];

  /// Active multi-selection and cut clipboard inside the bookmark panel.
  Set<String> _selectedBookmarkIds = const <String>{};
  List<String> _cutBookmarkIds = const <String>[];

  /// Whether drag-and-drop bookmark reorganization is currently enabled.
  /// Defaults to ON on desktop (Windows) and OFF on Android until toggled ON.
  bool _bookmarkDragEnabled = !Platform.isAndroid;

  /// Multi-document Tab Mode / Window Mode session registry.
  final List<DocumentSession> _sessions = <DocumentSession>[];
  int _activeSessionIndex = -1;
  WorkspaceMode _workspaceMode = WorkspaceMode.tabs;
  ReadingFilterSettings _readingFilters = const ReadingFilterSettings();
  bool _explorerVisible = false;
  String? _explorerLastLocation;
  final ExplorerHistory _explorerHistory = ExplorerHistory();
  ExplorerSortOrder _explorerSortOrder = const ExplorerSortOrder();
  bool _viewerDetachedForSave = false;
  bool _activeReadOnly = false;
  bool _searchCaseSensitive = false;
  Stopwatch? _openStopwatch;
  int _lastOpenDurationMs = 0;

  late final NotificationCenter _notifications = NotificationCenter();
  late final DocumentActivationService _activationService =
      DocumentActivationService();
  StreamSubscription<List<ActivatedDocument>>? _activationSub;

  DocumentSession? get _activeSession =>
      (_activeSessionIndex >= 0 && _activeSessionIndex < _sessions.length)
      ? _sessions[_activeSessionIndex]
      : null;

  bool get hasPendingBookmarkEdits =>
      stagedBytes != null ||
      _pendingDestinationEdits.isNotEmpty ||
      _pendingOutlineMoves.isNotEmpty;

  void _clearPendingOutlineReorg() {
    _bookmarkTree = const [];
    _pendingOutlineMoves.clear();
    _bookmarkUndoStack.clear();
    _bookmarkRedoStack.clear();
    _selectedBookmarkIds = const <String>{};
    _cutBookmarkIds = const <String>[];
  }

  late final ToolbarVisibilityController toolbarVisibility =
      ToolbarVisibilityController()..addListener(_onToolbarVisibilityChanged);
  late final BookmarkAutoHideController bookmarkAutoHide =
      BookmarkAutoHideController(
        onAutoHideTriggered: _collapseBookmarkPanelToBubble,
      )..addListener(_onBookmarkAutoHideChanged);
  late final CleanReadingController cleanReading = CleanReadingController()
    ..addListener(_onCleanReadingChanged);
  late final MarkupController markupController = MarkupController()
    ..addListener(_onMarkupChanged)
    ..onShapesChanged = _enqueueImmediateMarkupSave;
  Future<void> _markupSaveQueue = Future<void>.value();
  BookmarkTreeState? _savedBookmarkTreeState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_onViewportChanged);
    _initDesktopWindow();
    _loadWorkspace();
    _loadGlass();
    _loadToolbarSettings();
    _loadBookmarkAutoHideSettings();
    _loadBookmarkDragSetting();
    _loadReadora2Preferences();
    unawaited(ImmersiveMode.resetSystemUi());
    unawaited(_initLibraryAndRestore());
  }

  Future<void> _loadReadora2Preferences() async {
    try {
      final modeRaw = await database.setting('workspace_mode');
      final filterRaw = await database.setting('reading_filter');
      final brightRaw = await database.setting('reading_brightness');
      final notifRaw = await database.setting('notifications_enabled');
      final explorerRaw = await database.setting('explorer_last_path');
      final explorerHistoryRaw = await database.setting('explorer_history_v2');
      final explorerSortRaw = await database.setting('explorer_sort');
      if (!mounted) return;
      final bright =
          double.tryParse(brightRaw ?? '') ??
          ReadingFilterSettings.defaultBrightness;
      _explorerHistory.restoreFromEncoded(explorerHistoryRaw);
      setState(() {
        _workspaceMode = Platform.isWindows
            ? WorkspaceMode.fromName(modeRaw)
            : WorkspaceMode.tabs;
        _readingFilters = ReadingFilterSettings(
          brightness: bright.clamp(
            ReadingFilterSettings.minBrightness,
            ReadingFilterSettings.maxBrightness,
          ),
          filter: PdfReadingFilter.fromName(filterRaw),
        );
        _explorerLastLocation = explorerRaw;
        _explorerSortOrder = ExplorerSortOrder.decode(explorerSortRaw);
      });
      if (notifRaw != null) {
        _notifications.setEnabled(notifRaw != 'false');
      }
    } catch (_) {
      // Safe defaults apply when settings are absent.
    }
  }

  Future<void> _setWorkspaceMode(WorkspaceMode mode) async {
    final effective = Platform.isWindows ? mode : WorkspaceMode.tabs;
    setState(() => _workspaceMode = effective);
    try {
      await database.setSetting('workspace_mode', effective.name);
    } catch (_) {}
    notice('Workspace mode set to ${effective.label}.');
  }

  Future<void> _setReadingFilters(ReadingFilterSettings next) async {
    setState(() => _readingFilters = next);
    try {
      await database.setSetting('reading_filter', next.filter.name);
      await database.setSetting(
        'reading_brightness',
        next.brightness.toStringAsFixed(2),
      );
    } catch (_) {}
  }

  Future<void> _setNotificationsEnabled(bool enabled) async {
    _notifications.setEnabled(enabled);
    if (mounted) setState(() {});
    try {
      await database.setSetting(
        'notifications_enabled',
        enabled ? 'true' : 'false',
      );
    } catch (_) {}
  }

  Future<void> _syncWindowTitle() async {
    if (!Platform.isWindows) return;
    try {
      if (!hasDocument || name.isEmpty) {
        await windowManager.setTitle('Readora');
      } else {
        final unsavedMark = hasPendingBookmarkEdits ? ' •' : '';
        await windowManager.setTitle('$name$unsavedMark — Readora');
      }
    } catch (_) {
      // Ignore in headless test environments.
    }
  }

  Future<void> _spawnNativeWindowForPath(String filePath) async {
    if (!Platform.isWindows) return;
    try {
      await Process.start(Platform.resolvedExecutable, [
        '--new-window',
        '--open',
        filePath,
      ], mode: ProcessStartMode.detached);
      notice(
        'Opened "${filePath.split(RegExp(r'[/\\]')).last}" in a new window.',
        kind: ReadoraNotificationKind.info,
      );
    } catch (error) {
      notice(
        'Could not launch a new window: $error',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  void _onBookmarkAutoHideChanged() {
    if (mounted) setState(() {});
  }

  void _onCleanReadingChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadBookmarkAutoHideSettings() async {
    try {
      final enabledRaw = await database.setting('bookmark_autohide_enabled');
      final delayRaw = await database.setting('bookmark_autohide_delay_ms');
      if (!mounted) return;
      final enabled = enabledRaw == 'true';
      final delayMs = int.tryParse(delayRaw ?? '');
      bookmarkAutoHide.configure(
        enabled: enabled,
        delay: delayMs != null
            ? Duration(milliseconds: delayMs)
            : BookmarkAutoHideController.defaultDelay,
      );
    } catch (_) {
      // Defaults remain active when settings are absent.
    }
  }

  Future<void> _loadBookmarkDragSetting() async {
    try {
      final raw = await database.setting('bookmark_dnd_enabled');
      if (!mounted || raw == null) return;
      setState(() => _bookmarkDragEnabled = raw == 'true');
    } catch (_) {
      // Platform default remains active when setting is absent.
    }
  }

  Future<void> _setBookmarkDragEnabled(bool enabled) async {
    setState(() => _bookmarkDragEnabled = enabled);
    try {
      await database.setSetting(
        'bookmark_dnd_enabled',
        enabled ? 'true' : 'false',
      );
    } catch (_) {
      // Non-fatal: toggle still applies for current session.
    }
    notice(
      enabled
          ? 'Bookmark drag & drop enabled.'
          : 'Bookmark drag & drop disabled.',
    );
  }

  Future<void> _saveBookmarkAutoHideSettings(
    bool enabled,
    Duration delay,
  ) async {
    bookmarkAutoHide.configure(enabled: enabled, delay: delay);
    try {
      await database.setSetting(
        'bookmark_autohide_enabled',
        enabled ? 'true' : 'false',
      );
      await database.setSetting(
        'bookmark_autohide_delay_ms',
        '${delay.inMilliseconds}',
      );
    } catch (_) {
      notice('Bookmark panel auto-hide preference could not be saved.');
    }
  }

  Future<void> _initLibraryAndRestore() async {
    await refreshLibrary();
    _activationSub ??= _activationService.onDocumentsOpened.listen(
      (docs) => unawaited(_handleActivatedDocuments(docs, warmStart: true)),
    );
    final platformInitial = await _activationService.startAndConsumeInitial();
    final cliInitial = widget.initialLaunch?.documents ?? const [];
    final incoming = <ActivatedDocument>[...cliInitial, ...platformInitial];

    if (incoming.isNotEmpty) {
      await _handleActivatedDocuments(incoming, warmStart: false);
      return;
    }

    // Do not auto-restore all tabs in a secondary explicit --new-window spawn.
    if (widget.initialLaunch?.newWindow == true) return;
    await _restoreWorkspaceTabsOrLastDocument();
  }

  Future<void> _handleActivatedDocuments(
    List<ActivatedDocument> docs, {
    required bool warmStart,
  }) async {
    if (docs.isEmpty || !mounted) return;
    if (warmStart && Platform.isWindows) {
      try {
        await windowManager.show();
        await windowManager.focus();
      } catch (_) {}
    }

    for (final doc in docs) {
      if (!mounted) return;
      // In Window Mode on Windows, route additional PDFs to genuine separate
      // native windows once this window already holds an active document.
      if (Platform.isWindows &&
          !doc.isContentUri &&
          _workspaceMode == WorkspaceMode.windows &&
          hasDocument) {
        final targetId = Uri.file(doc.uriOrPath).toString();
        if (documentId != targetId) {
          await _spawnNativeWindowForPath(doc.uriOrPath);
          continue;
        }
      }

      if (doc.isContentUri) {
        final uri = Uri.tryParse(doc.uriOrPath);
        if (uri == null) continue;
        try {
          setState(() => busy = true);
          await const AndroidDocuments().persistRead(uri);
          final staged = await const AndroidDocuments().materialize(uri);
          await _applyDocument(
            uri: uri,
            path: staged.path,
            knownDigest: staged.digest,
            fileSizeBytes: staged.length,
            readOnly: !staged.writable,
            name: doc.displayName ?? _libraryName(uri.toString()),
          );
        } catch (error) {
          notice(
            'Unable to open incoming PDF: $error',
            kind: ReadoraNotificationKind.error,
          );
        } finally {
          if (mounted) setState(() => busy = false);
        }
      } else {
        final file = File(doc.uriOrPath);
        if (!await file.exists()) {
          notice(
            'PDF not found: ${doc.uriOrPath}',
            kind: ReadoraNotificationKind.error,
          );
          continue;
        }
        await _applyDocument(
          path: file.path,
          name: doc.displayName ?? file.path.split(RegExp(r'[/\\]')).last,
        );
      }
    }
  }

  Future<void> _restoreWorkspaceTabsOrLastDocument() async {
    if (hasDocument || !mounted) return;
    try {
      final savedTabs = await database.loadWorkspaceTabs();
      if (savedTabs.isNotEmpty) {
        int? targetActiveIdx;
        for (final tab in savedTabs) {
          if (!mounted) return;
          final uri = Uri.tryParse(tab.documentId);
          if (uri == null) continue;
          if (uri.scheme == 'file' && !await File(uri.toFilePath()).exists()) {
            continue;
          }
          await openFromLibrary(tab.documentId, silentNotice: true);
          if (tab.isActive) {
            targetActiveIdx = _sessions.length - 1;
          }
        }
        if (targetActiveIdx != null &&
            targetActiveIdx >= 0 &&
            targetActiveIdx < _sessions.length &&
            targetActiveIdx != _activeSessionIndex) {
          await _switchToTab(targetActiveIdx);
        }
        if (hasDocument) return;
      }
    } catch (_) {
      // Fallback to single last-opened document below.
    }
    await _restoreLastOpenedDocument();
  }

  Future<void> _restoreLastOpenedDocument() async {
    if (hasDocument || !mounted) return;
    try {
      final lastId = await database.setting('active_document');
      if (!mounted || lastId == null || lastId.isEmpty) return;
      final uri = Uri.tryParse(lastId);
      if (uri == null) return;
      if (uri.scheme == 'file' && !await File(uri.toFilePath()).exists()) {
        return;
      }
      await openFromLibrary(lastId, silentNotice: true);
    } catch (_) {
      // Falling back to the library screen is safe if the last file moved.
    }
  }

  void _onToolbarVisibilityChanged() {
    if (mounted) setState(() {});
  }

  void _onMarkupChanged() {
    toolbarVisibility.setPinnedOpen(searchVisible || markupController.active);
    if (mounted) setState(() {});
  }

  void _enqueueImmediateMarkupSave() {
    // Serialize atomic SQLite writes immediately upon each committed markup
    // action (drag end, delete, undo, redo) so unexpected termination cannot
    // lose annotations.
    _markupSaveQueue = _markupSaveQueue.then((_) => _persistMarkup());
  }

  Future<void> _persistMarkup() async {
    final id = documentId;
    if (id == null) return;
    try {
      final items = markupController.allShapes
          .map((s) => (id: s.id, page: s.page, data: s.encode()))
          .toList(growable: false);
      await database.replaceDocumentAnnotations(id, items);
    } catch (_) {
      // Best-effort persistence; shapes stay in memory.
    }
  }

  Future<void> _loadToolbarSettings() async {
    try {
      final enabledRaw = await database.setting('toolbar_autohide_enabled');
      final delayRaw = await database.setting('toolbar_autohide_delay_ms');
      if (!mounted) return;
      final enabled = enabledRaw == 'true';
      final delayMs = int.tryParse(delayRaw ?? '');
      toolbarVisibility.configure(
        enabled: enabled,
        delay: delayMs != null
            ? Duration(milliseconds: delayMs)
            : ToolbarVisibilityController.defaultDelay,
      );
    } catch (_) {
      // Defaults remain active when settings are absent.
    }
  }

  Future<void> _saveToolbarSettings(bool enabled, Duration delay) async {
    toolbarVisibility.configure(enabled: enabled, delay: delay);
    try {
      await database.setSetting(
        'toolbar_autohide_enabled',
        enabled ? 'true' : 'false',
      );
      await database.setSetting(
        'toolbar_autohide_delay_ms',
        '${delay.inMilliseconds}',
      );
    } catch (_) {
      notice('Toolbar auto-hide preference could not be saved.');
    }
  }

  String _outlineExpandedKey(String docId) => 'outline_tree:$docId';

  Future<BookmarkTreeState?> _loadBookmarkTreeState(String docId) async {
    try {
      final raw = await database.panelPreference(_outlineExpandedKey(docId));
      if (raw == null || raw.isEmpty) return null;
      return BookmarkTreeState.decode(raw);
    } catch (_) {
      // Ignore corrupt preference and fall back to default expansion.
    }
    return null;
  }

  Future<void> _saveBookmarkTreeState(BookmarkTreeState state) async {
    final id = documentId;
    if (id == null) return;
    _savedBookmarkTreeState = state;
    try {
      await database.setPanelPreference(
        _outlineExpandedKey(id),
        state.encode(),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }

  Future<void> _initDesktopWindow() async {
    if (!Platform.isWindows) return;
    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
      await windowManager.setMinimumSize(const Size(720, 520));
    } catch (_) {
      // Window integration is optional; in-app exits still use the same guard.
    }
  }

  @override
  void onWindowClose() {
    if (_closing) return;
    _closing = true;
    unawaited(_finishWindowClose());
  }

  Future<void> _finishWindowClose() async {
    final proceed = await _resolveUnsavedChanges();
    if (!proceed || !mounted) {
      _closing = false;
      return;
    }
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();
    await _persistLayout();
    try {
      await windowManager.destroy();
    } catch (_) {
      _closing = false;
    }
  }

  Future<void> _loadWorkspace() async {
    try {
      final stored = await database.panelPreference('outline');
      if (!mounted || stored == null) return;
      setState(() => layout = WorkspaceLayout.decode(stored));
    } catch (_) {
      // Keep the default workspace if preferences cannot be read.
    }
  }

  Future<void> _setLayout(WorkspaceLayout next) async {
    setState(() => layout = next);
    try {
      await database.setPanelPreference('outline', next.encode());
    } catch (_) {
      // Workspace persistence is best effort; the UI remains usable.
    }
  }

  Future<void> refreshLibrary() async {
    if (mounted) setState(() => libraryLoading = true);
    try {
      final rows = await database.recentDocuments();
      final checked = await Future.wait(
        rows.map((row) async {
          final id = row['id'] as String? ?? '';
          final uri = Uri.tryParse(id);
          var missing = row['missing'] == 1;
          if (uri != null && uri.scheme == 'file') {
            missing = !await File(uri.toFilePath()).exists();
            if (missing != (row['missing'] == 1)) {
              unawaited(database.setMissing(id, missing));
            }
          }
          return {...row, 'missing': missing ? 1 : 0};
        }),
      );
      if (mounted) {
        setState(() {
          libraryRows = checked;
          libraryLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => libraryLoading = false);
    }
  }

  ReadingDestination currentDestination() {
    if (!controller.isReady) {
      return ReadingDestination(page: page, x: 0, y: 0, zoom: 1);
    }
    try {
      final visible = controller.visibleRect;
      final z = controller.currentZoom;
      return ReadingDestination(
        page: controller.pageNumber ?? page,
        x: visible.left.isFinite ? visible.left : 0,
        y: visible.top.isFinite ? visible.top : 0,
        zoom: (z.isFinite && z > 0) ? z : 1,
      );
    } catch (_) {
      return ReadingDestination(
        page: controller.pageNumber ?? page,
        x: 0,
        y: 0,
        zoom: 1,
      );
    }
  }

  void _onViewportChanged() {
    if (controller.isReady) {
      final nextZoom = (controller.currentZoom * 100).round().clamp(10, 1000);
      if (nextZoom != _zoomPercent && mounted) {
        setState(() => _zoomPercent = nextZoom);
      }
    }
    if (_restoring ||
        _openingViewer ||
        documentId == null ||
        !controller.isReady) {
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), _persistState);
  }

  Future<void> _persistState() async {
    final id = documentId;
    if (id == null || _openingViewer || !controller.isReady) {
      return;
    }
    try {
      await database.saveState(
        id,
        currentDestination(),
        history,
        fitMode: viewMode.name,
        singlePage: singlePage,
        rotation: rotationQuarterTurns,
      );
    } catch (_) {
      notice('Reading position could not be saved.');
    }
  }

  Future<void> restoreDestination(ReadingDestination target) async {
    if (!controller.isReady) return;
    final clampedPage = target.page.clamp(1, controller.pageCount);
    _restoring = true;
    try {
      await controller.goToPage(
        pageNumber: clampedPage,
        duration: Duration.zero,
      );
      if (target.x > 0 || target.y > 0) {
        await controller.goToPosition(
          documentOffset: Offset(target.x, target.y),
          zoom: target.zoom,
          duration: Duration.zero,
        );
        if (controller.pageNumber != null &&
            controller.pageNumber != clampedPage) {
          await controller.goToPage(
            pageNumber: clampedPage,
            duration: Duration.zero,
          );
        }
      }
    } finally {
      _restoring = false;
    }
    final resolvedPage = controller.pageNumber ?? clampedPage;
    final resolvedZoom = (controller.currentZoom * 100).round().clamp(10, 1000);
    if (mounted) {
      setState(() {
        page = resolvedPage;
        _zoomPercent = resolvedZoom;
        _activeSession?.page = resolvedPage;
        _activeSession?.zoomPercent = resolvedZoom;
      });
    }
    _snapshotCurrentIntoSession();
    await _persistState();
  }

  late final PdfTextSearcher searcher = PdfTextSearcher(controller)
    ..addListener(_searchUpdated);
  final searchInput = TextEditingController();
  bool searchVisible = false;

  void _searchUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveTimer?.cancel();
      unawaited(_persistState());
      _enqueueImmediateMarkupSave();
      unawaited(_persistLayout());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    windowManager.removeListener(this);
    unawaited(_activationSub?.cancel());
    unawaited(_activationService.dispose());
    _notifications.dispose();
    for (final session in _sessions) {
      session.dispose(releaseAndroidCache: false);
    }
    searcher.removeListener(_searchUpdated);
    searcher.dispose();
    _saveTimer?.cancel();
    toolbarVisibility.removeListener(_onToolbarVisibilityChanged);
    toolbarVisibility.dispose();
    bookmarkAutoHide.removeListener(_onBookmarkAutoHideChanged);
    bookmarkAutoHide.dispose();
    cleanReading.removeListener(_onCleanReadingChanged);
    cleanReading.dispose();
    markupController.removeListener(_onMarkupChanged);
    markupController.dispose();
    controller.removeListener(_onViewportChanged);
    searchInput.dispose();
    unawaited(_persistState());
    unawaited(_persistMarkup());
    super.dispose();
  }

  Uint8List? bytes;
  Uint8List? stagedBytes;
  String? sourceDigest;
  bool busy = false;
  String? localPath;
  Uri? sourceUri;
  bool get hasDocument => localPath != null || bytes != null;
  String name = '';
  int page = 1;
  int count = 0;
  int revision = 0;
  ReadingDestination? _pendingRestore;
  bool get panelVisible => layout.dock != PanelDock.hidden;
  List<PdfOutlineNode> outline = [];

  Future<void> open() async {
    if (busy) return;
    try {
      if (Platform.isAndroid) {
        final picked = await const AndroidDocuments().openDocument();
        if (picked == null) return;
        final staged = await const AndroidDocuments().materialize(picked.uri);
        await _applyDocument(
          uri: picked.uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: picked.name,
        );
        return;
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final path = file.path;
      if (path == null) {
        throw StateError('The selected document has no local path.');
      }
      if (Platform.isWindows &&
          _workspaceMode == WorkspaceMode.windows &&
          hasDocument) {
        final targetId = Uri.file(path).toString();
        if (documentId != targetId) {
          await _spawnNativeWindowForPath(path);
          return;
        }
      }
      await _applyDocument(path: path, name: file.name);
    } catch (error) {
      notice(
        'Unable to open this PDF: $error',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<void> _openFromExplorer(
    String pathOrUri, {
    String? displayName,
    bool isContentUri = false,
  }) async {
    if (busy) return;
    setState(() => _explorerVisible = false);
    if (Platform.isWindows &&
        !isContentUri &&
        _workspaceMode == WorkspaceMode.windows &&
        hasDocument) {
      final targetId = Uri.file(pathOrUri).toString();
      if (documentId != targetId) {
        await _spawnNativeWindowForPath(pathOrUri);
        return;
      }
    }
    if (isContentUri) {
      final uri = Uri.tryParse(pathOrUri);
      if (uri == null) return;
      setState(() => busy = true);
      try {
        await const AndroidDocuments().persistRead(uri);
        final staged = await const AndroidDocuments().materialize(uri);
        await _applyDocument(
          uri: uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: displayName ?? 'Document.pdf',
        );
      } catch (error) {
        notice(
          'Unable to open PDF: $error',
          kind: ReadoraNotificationKind.error,
        );
      } finally {
        if (mounted) setState(() => busy = false);
      }
    } else {
      await _applyDocument(
        path: pathOrUri,
        name: displayName ?? pathOrUri.split(RegExp(r'[/\\]')).last,
      );
    }
  }

  void _snapshotCurrentIntoSession() {
    final active = _activeSession;
    if (active == null) return;
    active
      ..id = documentId ?? active.id
      ..name = name
      ..localPath = localPath
      ..sourceUri = sourceUri
      ..sourceDigest = sourceDigest
      ..bytes = bytes
      ..stagedBytes = stagedBytes
      ..page = page
      ..count = count
      ..zoomPercent = _zoomPercent
      ..viewMode = viewMode
      ..singlePage = singlePage
      ..rotationQuarterTurns = rotationQuarterTurns
      ..readOnly = _activeReadOnly
      ..openDurationMs = _lastOpenDurationMs
      ..pendingRestore = currentDestination()
      ..outline = List<PdfOutlineNode>.of(outline)
      ..bookmarkTree = _bookmarkTree
      ..savedBookmarkTreeState = _savedBookmarkTreeState
      ..bookmarkOverrides = Map<String, int>.of(_bookmarkOverrides)
      ..selectedBookmarkIds = Set<String>.of(_selectedBookmarkIds)
      ..cutBookmarkIds = List<String>.of(_cutBookmarkIds)
      ..lastActiveAt = DateTime.now();

    active.pendingOutlineMoves
      ..clear()
      ..addAll(_pendingOutlineMoves);
    active.pendingDestinationEdits
      ..clear()
      ..addAll(_pendingDestinationEdits);
    active.bookmarkUndoStack
      ..clear()
      ..addAll(
        _bookmarkUndoStack.map(
          (e) => BookmarkHistoryEntry(
            tree: e.tree,
            pendingMoves: e.pendingMoves,
            pendingDestinationEdits: e.pendingDestinationEdits,
            bookmarkOverrides: e.bookmarkOverrides,
          ),
        ),
      );
    active.bookmarkRedoStack
      ..clear()
      ..addAll(
        _bookmarkRedoStack.map(
          (e) => BookmarkHistoryEntry(
            tree: e.tree,
            pendingMoves: e.pendingMoves,
            pendingDestinationEdits: e.pendingDestinationEdits,
            bookmarkOverrides: e.bookmarkOverrides,
          ),
        ),
      );
    if (!identical(active.history.back, history.back)) {
      final backCopy = List<ReadingDestination>.of(history.back);
      active.history.back
        ..clear()
        ..addAll(backCopy);
    }
    if (!identical(active.history.forward, history.forward)) {
      final forwardCopy = List<ReadingDestination>.of(history.forward);
      active.history.forward
        ..clear()
        ..addAll(forwardCopy);
    }
    active.markupController.loadShapes(markupController.allShapes);
    active.syncSaveState();
  }

  Future<void> _persistOpenTabs() async {
    if (widget.initialLaunch?.newWindow == true) return;
    try {
      await database.saveWorkspaceTabs([
        for (var i = 0; i < _sessions.length; i++)
          (
            documentId: _sessions[i].id,
            name: _sessions[i].name,
            isActive: i == _activeSessionIndex,
          ),
      ]);
    } catch (_) {}
  }

  Future<void> _switchToTab(int nextIndex, {bool force = false}) async {
    if ((!force && busy) ||
        nextIndex < 0 ||
        nextIndex >= _sessions.length ||
        nextIndex == _activeSessionIndex) {
      return;
    }
    _saveTimer?.cancel();
    _snapshotCurrentIntoSession();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    final target = _sessions[nextIndex];
    target.lastActiveAt = DateTime.now();
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.loadShapes(target.markupController.allShapes);
    markupController.setActive(false);
    cleanReading.reset();
    _openStopwatch = Stopwatch()..start();

    setState(() {
      _activeSessionIndex = nextIndex;
      documentId = target.id;
      name = target.name;
      localPath = target.localPath;
      sourceUri = target.sourceUri;
      sourceDigest = target.sourceDigest;
      bytes = target.bytes;
      stagedBytes = target.stagedBytes;
      _activeReadOnly = target.readOnly;
      _lastOpenDurationMs = target.openDurationMs;
      page = target.page;
      count = target.count;
      _zoomPercent = target.zoomPercent;
      viewMode = target.viewMode;
      singlePage = target.singlePage;
      rotationQuarterTurns = target.rotationQuarterTurns;
      history = ReadingHistory(
        back: List<ReadingDestination>.of(target.history.back),
        forward: List<ReadingDestination>.of(target.history.forward),
      );
      outline = List<PdfOutlineNode>.of(target.outline);
      _bookmarkTree = target.bookmarkTree;
      _savedBookmarkTreeState = target.savedBookmarkTreeState;
      _bookmarkOverrides = Map<String, int>.of(target.bookmarkOverrides);
      _selectedBookmarkIds = Set<String>.of(target.selectedBookmarkIds);
      _cutBookmarkIds = List<String>.of(target.cutBookmarkIds);
      _pendingOutlineMoves
        ..clear()
        ..addAll(target.pendingOutlineMoves);
      _pendingDestinationEdits
        ..clear()
        ..addAll(target.pendingDestinationEdits);
      _bookmarkUndoStack
        ..clear()
        ..addAll(
          target.bookmarkUndoStack.map(
            (e) => _BookmarkHistoryEntry(
              tree: e.tree,
              pendingMoves: e.pendingMoves,
              pendingDestinationEdits: e.pendingDestinationEdits,
              bookmarkOverrides: e.bookmarkOverrides,
            ),
          ),
        );
      _bookmarkRedoStack
        ..clear()
        ..addAll(
          target.bookmarkRedoStack.map(
            (e) => _BookmarkHistoryEntry(
              tree: e.tree,
              pendingMoves: e.pendingMoves,
              pendingDestinationEdits: e.pendingDestinationEdits,
              bookmarkOverrides: e.bookmarkOverrides,
            ),
          ),
        );
      _pendingRestore = target.pendingRestore;
      _openingViewer = true;
      revision++;
    });
    try {
      await database.setSetting('active_document', target.id);
    } catch (_) {}
    await _persistOpenTabs();
    await _syncWindowTitle();
  }

  Future<void> _closeTab(int index) async {
    if (busy || index < 0 || index >= _sessions.length) return;
    if (index != _activeSessionIndex) {
      await _switchToTab(index);
    }
    if (!await _resolveUnsavedChanges()) return;
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    final removed = _sessions.removeAt(index);
    removed.dispose();

    if (_sessions.isEmpty) {
      _activeSessionIndex = -1;
      await _clearReaderToLibrary();
      await _persistOpenTabs();
      return;
    }

    final nextIdx = index.clamp(0, _sessions.length - 1);
    _activeSessionIndex = -1;
    await _switchToTab(nextIdx);
  }

  Future<void> _closeOtherTabs(int keepIndex) async {
    if (busy || keepIndex < 0 || keepIndex >= _sessions.length) return;
    final keepId = _sessions[keepIndex].id;
    final others = <int>[
      for (var i = _sessions.length - 1; i >= 0; i--)
        if (_sessions[i].id != keepId) i,
    ];
    for (final _ in others) {
      if (!mounted) return;
      final curIdx = _sessions.indexWhere((s) => s.id != keepId);
      if (curIdx >= 0) {
        final hadPending = curIdx == _activeSessionIndex
            ? hasPendingBookmarkEdits
            : _sessions[curIdx].hasPendingBookmarkEdits;
        await _closeTab(curIdx);
        if (hadPending &&
            _sessions.any((s) => s.id != keepId && curIdx < _sessions.length)) {
          // User cancelled closing an unsaved tab; stop closing remaining tabs.
          break;
        }
      }
    }
  }

  Future<void> _closeAllTabs() async {
    while (_sessions.isNotEmpty && mounted) {
      final beforeCount = _sessions.length;
      await _closeTab(_activeSessionIndex.clamp(0, _sessions.length - 1));
      if (_sessions.length == beforeCount) break; // User cancelled
    }
  }

  void _reorderTabs(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _sessions.length) return;
    newIndex = newIndex.clamp(0, _sessions.length - 1);
    if (oldIndex == newIndex) return;
    final activeId = _activeSession?.id;
    setState(() {
      final moved = _sessions.removeAt(oldIndex);
      _sessions.insert(newIndex, moved);
      if (activeId != null) {
        _activeSessionIndex = _sessions.indexWhere((s) => s.id == activeId);
      }
    });
    unawaited(_persistOpenTabs());
  }

  Future<void> _applyDocument({
    String? path,
    Uri? uri,
    Uint8List? data,
    String? knownDigest,
    int? fileSizeBytes,
    bool readOnly = false,
    bool silentNotice = false,
    required String name,
  }) async {
    final openWatch = Stopwatch()..start();
    _saveTimer?.cancel();
    if (_activeSession != null) {
      _snapshotCurrentIntoSession();
    }
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    final id = uri != null
        ? uri.toString()
        : path != null
        ? Uri.file(path).toString()
        : 'mem://${DateTime.now().microsecondsSinceEpoch}';

    // Tab deduplication: if this exact document is already open in a tab,
    // activate that tab instead of creating a duplicate session.
    final existingIdx = _sessions.indexWhere((s) => s.id == id);
    if (existingIdx >= 0) {
      if (existingIdx != _activeSessionIndex) {
        await _switchToTab(existingIdx, force: true);
      }
      if (!silentNotice) {
        notice('Switched to open tab "$name".');
      }
      return;
    }

    int? resolvedSize = fileSizeBytes;
    bool effectiveReadOnly = readOnly;
    if (path != null && resolvedSize == null) {
      try {
        final f = File(path);
        if (await f.exists()) {
          resolvedSize = await f.length();
        }
      } catch (_) {}
    }

    final digest =
        knownDigest ??
        (path != null
            ? await const SafePdfCopy().digestFile(path)
            : data == null
            ? null
            : sha256.convert(data).toString());

    StoredReaderState? restored;
    BookmarkTreeState? savedTreeState;
    final loadedShapes = <MarkupShape>[];
    final loadedOverrides = <String, int>{};
    try {
      await database.ensureDocument(id, name);
      await database.setMissing(id, false);
      restored = await database.loadState(id);
      savedTreeState = await _loadBookmarkTreeState(id);
      final rawAnnotations = await database.loadAnnotations(id);
      for (final raw in rawAnnotations) {
        final parsed = MarkupShape.decode(raw);
        if (parsed != null) loadedShapes.add(parsed);
      }
      final overrides = await database.loadBookmarkOverrides(id);
      for (final entry in overrides.entries) {
        loadedOverrides[entry.key] = entry.value.page;
      }
      await database.setSetting('active_document', id);
    } catch (_) {
      notice(
        'Reading history could not be loaded.',
        kind: ReadoraNotificationKind.warning,
      );
    }
    if (!mounted) return;
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.loadShapes(loadedShapes);
    markupController.setActive(false);
    cleanReading.reset();
    toolbarVisibility.onDocumentOpened();
    if (panelVisible) {
      bookmarkAutoHide.onPanelOpened();
    } else {
      bookmarkAutoHide.onPanelClosed();
    }

    final session = DocumentSession(
      id: id,
      name: name,
      localPath: path,
      sourceUri: uri,
      sourceDigest: digest,
      bytes: data,
      fileSizeBytes: resolvedSize,
      readOnly: effectiveReadOnly,
      viewMode: ReaderViewMode.fromName(restored?.fitMode),
      singlePage: restored?.singlePage ?? false,
      rotationQuarterTurns: restored?.rotation ?? 0,
      savedBookmarkTreeState: savedTreeState,
      history: ReadingHistory(
        back: List<ReadingDestination>.of(
          restored?.history.back ?? const <ReadingDestination>[],
        ),
        forward: List<ReadingDestination>.of(
          restored?.history.forward ?? const <ReadingDestination>[],
        ),
      ),
      bookmarkOverrides: loadedOverrides,
      pendingRestore: restored?.destination,
    );
    session.markupController.loadShapes(loadedShapes);
    _openStopwatch = openWatch;

    setState(() {
      _sessions.add(session);
      _activeSessionIndex = _sessions.length - 1;
      bytes = data;
      stagedBytes = null;
      _pendingDestinationEdits.clear();
      _clearPendingOutlineReorg();
      _bookmarkOverrides = loadedOverrides;
      sourceDigest = digest;
      sourceUri = uri;
      localPath = path;
      documentId = id;
      _activeReadOnly = effectiveReadOnly;
      history = ReadingHistory(
        back: List<ReadingDestination>.of(
          restored?.history.back ?? const <ReadingDestination>[],
        ),
        forward: List<ReadingDestination>.of(
          restored?.history.forward ?? const <ReadingDestination>[],
        ),
      );
      this.name = name;
      revision++;
      page = 1;
      count = 0;
      _zoomPercent = 100;
      outline = [];
      _savedBookmarkTreeState = savedTreeState;
      viewMode = ReaderViewMode.fromName(restored?.fitMode);
      singlePage = restored?.singlePage ?? false;
      rotationQuarterTurns = restored?.rotation ?? 0;
      _pendingRestore = restored?.destination;
      _openingViewer = true;
    });
    await _persistOpenTabs();
    await _syncWindowTitle();
    await refreshLibrary();
    if (!silentNotice) {
      notice('Opened "$name".', kind: ReadoraNotificationKind.info);
    }
  }

  Future<void> openFromLibrary(String id, {bool silentNotice = false}) async {
    if (busy) return;
    final uri = Uri.tryParse(id);
    if (uri == null) {
      notice(
        'This library entry is not a readable location.',
        kind: ReadoraNotificationKind.warning,
      );
      return;
    }
    if (Platform.isWindows &&
        uri.scheme == 'file' &&
        _workspaceMode == WorkspaceMode.windows &&
        hasDocument &&
        documentId != id) {
      final path = uri.toFilePath();
      if (await File(path).exists()) {
        await _spawnNativeWindowForPath(path);
        return;
      }
    }
    setState(() => busy = true);
    try {
      if (uri.scheme == 'file') {
        final path = uri.toFilePath();
        if (!await File(path).exists()) {
          notice(
            'This PDF has moved. Use Relink to locate it.',
            kind: ReadoraNotificationKind.warning,
          );
          return;
        }
        await _applyDocument(
          path: path,
          name: path.split(RegExp(r'[/\\]')).last,
          silentNotice: silentNotice,
        );
      } else if (uri.scheme == 'content') {
        await const AndroidDocuments().persistRead(uri);
        final staged = await const AndroidDocuments().materialize(uri);
        await _applyDocument(
          uri: uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: _libraryName(id),
          silentNotice: silentNotice,
        );
      } else {
        notice(
          'This library entry cannot be opened on this platform.',
          kind: ReadoraNotificationKind.warning,
        );
      }
    } catch (error) {
      if ((error is PlatformException || error is FileSystemException) &&
          uri.scheme == 'content') {
        try {
          await database.setMissing(id, true);
          await refreshLibrary();
        } catch (_) {}
      }
      notice(
        'Unable to open this PDF: $error',
        kind: ReadoraNotificationKind.error,
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _libraryName(String id) {
    for (final row in libraryRows) {
      if (row['id'] == id) return (row['name'] as String?) ?? 'Document';
    }
    return 'Document';
  }

  Future<void> togglePin(String id) async {
    final row = libraryRows.where((r) => r['id'] == id).firstOrNull;
    try {
      await database.setPinned(id, row?['pinned'] != 1);
      await refreshLibrary();
    } catch (error) {
      notice('The pin could not be updated: $error');
    }
  }

  Future<void> removeFromLibrary(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Remove from library?'),
        content: const Text(
          'Reading progress, bookmarks, and markup metadata for this PDF will be removed from Readora. The PDF file itself is not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await database.removeDocument(id);
      if (documentId == id) setState(() => documentId = null);
      await refreshLibrary();
      notice('Removed from the library. The PDF was not deleted.');
    } catch (error) {
      notice('The library entry could not be removed: $error');
    }
  }

  Future<void> relinkFromLibrary(String id) async {
    try {
      String? newId;
      String? newName;
      if (Platform.isAndroid) {
        final picked = await const AndroidDocuments().openDocument();
        if (picked == null) return;
        newId = picked.uri.toString();
        newName = picked.name;
      } else {
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
        );
        if (files.isEmpty) return;
        final path = files.first.path;
        if (path == null) {
          notice('The selected document has no local path.');
          return;
        }
        newId = Uri.file(path).toString();
        newName = files.first.name;
      }
      await database.relinkDocument(id, newId, newName);
      await refreshLibrary();
      notice('Library entry relinked: $newName');
    } catch (error) {
      notice('The document could not be relinked: $error');
    }
  }

  /// Returns true only when it is safe to leave the current document.
  Future<bool> _resolveUnsavedChanges() async {
    if (!hasPendingBookmarkEdits) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Unsaved bookmark changes'),
        content: Text(
          'Your bookmark edits for "$name" are not saved in the PDF yet. Save them, discard them, or cancel.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text("Don't save"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == 'discard') return true;
    if (choice == 'save') return _savePendingChanges();
    return false;
  }

  Future<bool> _savePendingChanges() async {
    if (Platform.isWindows) return saveInPlace();
    if (Platform.isAndroid) {
      if (!_activeReadOnly) return saveInPlace();
      return saveAndroidAs();
    }
    return false;
  }

  Future<void> closeDocument() async {
    if (busy || !hasDocument) return;
    if (_activeSessionIndex >= 0 && _activeSessionIndex < _sessions.length) {
      await _closeTab(_activeSessionIndex);
      return;
    }
    if (!await _resolveUnsavedChanges()) return;
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();
    await _clearReaderToLibrary();
  }

  Future<void> _clearReaderToLibrary() async {
    try {
      await database.setSetting('active_document', '');
    } catch (_) {}
    if (immersive) {
      await ImmersiveMode.exit();
    }
    if (!mounted) return;
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.clearDocument();
    cleanReading.reset();
    toolbarVisibility.onDocumentClosed();
    bookmarkAutoHide.onPanelClosed();
    setState(() {
      localPath = null;
      bytes = null;
      sourceUri = null;
      stagedBytes = null;
      _pendingDestinationEdits.clear();
      _clearPendingOutlineReorg();
      _bookmarkOverrides = <String, int>{};
      sourceDigest = null;
      documentId = null;
      _activeReadOnly = false;
      _explorerVisible = false;
      name = '';
      page = 1;
      count = 0;
      _zoomPercent = 100;
      outline = [];
      _savedBookmarkTreeState = null;
      history = ReadingHistory();
      rotationQuarterTurns = 0;
      immersive = false;
      searchVisible = false;
      _pendingRestore = null;
      revision++;
    });
    await _syncWindowTitle();
    await refreshLibrary();
  }

  Future<void> setViewMode(ReaderViewMode mode) async {
    if (mode == viewMode) return;
    setState(() => viewMode = mode);
    if (mode == ReaderViewMode.actualSize && controller.isReady) {
      try {
        await controller.goToPosition(
          documentOffset: controller.visibleRect.topLeft,
          zoom: 1,
          duration: Duration.zero,
        );
      } catch (_) {
        // Keep the current viewport if native zoom cannot be applied.
      }
    }
    await _persistState();
  }

  Future<void> togglePaging() async {
    setState(() => singlePage = !singlePage);
    await _persistState();
  }

  Future<void> _toggleLightDarkTheme() async {
    final isCurrentlyDark = Theme.of(context).brightness == Brightness.dark;
    await widget.onThemeChanged(
      isCurrentlyDark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  Future<void> showAboutReadora() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ReadoraWordmark(
              iconSize: 44,
              fontSize: 22,
              showSubtitle: true,
            ),
            const SizedBox(height: 16),
            Text(
              'Version $readoraAppVersion · Liquid Glass Edition',
              style: Theme.of(dialogContext).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Fast, private, cross-platform PDF reader for Windows and Android featuring Concept A — Lumina Fold identity, PDF-native outline editing, lightweight markup, and persistent reading workspaces.',
              style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> showSettings() async {
    toolbarVisibility.setDialogOpen(true);
    try {
      var localAutoUpdate = widget.autoUpdateEnabled;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final scheme = Theme.of(context).colorScheme;
            return GlassDialog(
              title: const Text('Settings'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 440,
                  maxHeight: 520,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Appearance',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final entry in const {
                        ThemeMode.system: 'Follow system theme',
                        ThemeMode.light: 'Light theme',
                        ThemeMode.dark: 'Dark theme',
                      }.entries)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          title: Text(entry.value),
                          trailing: widget.themeMode == entry.key
                              ? Icon(Icons.check_rounded, color: scheme.primary)
                              : null,
                          onTap: () {
                            unawaited(widget.onThemeChanged(entry.key));
                            setDialogState(() {});
                          },
                        ),
                      const Divider(),
                      Text(
                        'Toolbar & Panels',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        title: const Text('Auto-hide reading toolbar'),
                        subtitle: Text(
                          Platform.isAndroid
                              ? 'Hides after inactivity; tap the handle to show.'
                              : 'Hides after inactivity; hover docked edge to show.',
                          style: const TextStyle(fontSize: 11),
                        ),
                        value: toolbarVisibility.autoHideEnabled,
                        onChanged: (v) async {
                          await _saveToolbarSettings(
                            v,
                            toolbarVisibility.autoHideDelay,
                          );
                          if (!v) {
                            toolbarVisibility.reveal();
                          }
                          if (dialogContext.mounted) {
                            setDialogState(() {});
                          }
                        },
                      ),
                      if (toolbarVisibility.autoHideEnabled)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final preset
                                  in ToolbarVisibilityController.delayPresets)
                                ChoiceChip(
                                  label: Text(
                                    preset.inMilliseconds % 1000 == 0
                                        ? '${preset.inSeconds}s'
                                        : '${(preset.inMilliseconds / 1000).toStringAsFixed(1)}s',
                                  ),
                                  selected:
                                      toolbarVisibility.autoHideDelay == preset,
                                  onSelected: (_) async {
                                    await _saveToolbarSettings(true, preset);
                                    if (dialogContext.mounted) {
                                      setDialogState(() {});
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        title: const Text('Auto-hide bookmark panel'),
                        subtitle: const Text(
                          'Collapses the bookmark panel back to its bubble after inactivity.',
                          style: TextStyle(fontSize: 11),
                        ),
                        value: bookmarkAutoHide.autoHideEnabled,
                        onChanged: (v) async {
                          await _saveBookmarkAutoHideSettings(
                            v,
                            bookmarkAutoHide.autoHideDelay,
                          );
                          if (dialogContext.mounted) {
                            setDialogState(() {});
                          }
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.restore_rounded, size: 19),
                        title: const Text('Show toolbar & reset panel layout'),
                        onTap: () async {
                          await _saveToolbarSettings(
                            false,
                            toolbarVisibility.autoHideDelay,
                          );
                          await _setLayout(
                            layout.copyWith(
                              toolbarDock: ToolbarDock.top,
                              toolbarCollapsedToBubble: false,
                            ),
                          );
                          toolbarVisibility.reveal();
                          if (dialogContext.mounted) {
                            setDialogState(() {});
                          }
                          notice(
                            'Toolbar restored to top and auto-hide disabled.',
                          );
                        },
                      ),
                      const Divider(),
                      if (Platform.isWindows) ...[
                        Text(
                          'Workspace Mode',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final mode in WorkspaceMode.values)
                          ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            title: Text(mode.label),
                            subtitle: Text(
                              mode.description,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            trailing: _workspaceMode == mode
                                ? Icon(
                                    Icons.check_rounded,
                                    color: scheme.primary,
                                  )
                                : null,
                            onTap: () {
                              unawaited(_setWorkspaceMode(mode));
                              setDialogState(() {});
                            },
                          ),
                        const Divider(),
                      ],
                      Text(
                        'Reading & Notifications',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        title: const Text('Floating in-app notifications'),
                        subtitle: const Text(
                          'Errors remain visible even when routine alerts are muted.',
                          style: TextStyle(fontSize: 11),
                        ),
                        value: _notifications.enabled,
                        onChanged: (v) {
                          unawaited(_setNotificationsEnabled(v));
                          setDialogState(() {});
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(
                          Icons.brightness_6_outlined,
                          size: 19,
                        ),
                        title: const Text('PDF brightness & reading filters…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_showReadingFiltersDialog());
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(
                          Icons.notifications_outlined,
                          size: 19,
                        ),
                        title: Text(
                          'Notification history (${_notifications.historyCount})',
                        ),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(
                            showNotificationHistoryDialog(
                              this.context,
                              _notifications,
                            ),
                          );
                        },
                      ),
                      const Divider(),
                      Text(
                        'Updates, Performance & Info',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        title: const Text(
                          'Check for GitHub updates automatically',
                        ),
                        value: localAutoUpdate,
                        onChanged: (v) {
                          localAutoUpdate = v;
                          unawaited(widget.onAutoUpdateChanged?.call(v));
                          setDialogState(() {});
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(
                          Icons.system_update_alt_rounded,
                          size: 19,
                        ),
                        title: const Text('Check for updates now…'),
                        subtitle: const Text(
                          'Current version: v$readoraAppVersion',
                          style: TextStyle(fontSize: 11),
                        ),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_checkForUpdatesManually());
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.speed_outlined, size: 19),
                        title: const Text('Performance diagnostics…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _snapshotCurrentIntoSession();
                          unawaited(
                            showPerformanceDiagnosticsDialog(
                              this.context,
                              sessions: _sessions,
                              activeSession: _activeSession,
                              pageImageCacheBytes: _pageImageCacheBytes,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    unawaited(showAboutReadora());
                  },
                  child: const Text('About Readora'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  Future<void> _checkForUpdatesManually() async {
    final progressId = _notifications.notify(
      message: 'Checking GitHub releases…',
      kind: ReadoraNotificationKind.progress,
    );
    final res = await GitHubUpdateService.checkForUpdate(
      owner: 'alimul-avro',
      repo: 'Readora',
      currentVersion: readoraAppVersion,
    );
    _notifications.dismissById(progressId);
    if (!mounted) return;
    if (res.error != null) {
      notice(res.error!, kind: ReadoraNotificationKind.warning);
      return;
    }
    final release = res.release;
    if (release == null) {
      notice(
        'Readora v$readoraAppVersion is up to date.',
        kind: ReadoraNotificationKind.success,
      );
      return;
    }
    toolbarVisibility.setDialogOpen(true);
    try {
      final install = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => GlassDialog(
          title: Text('Update ${release.tagName} Available'),
          content: Text(
            Platform.isWindows && release.windowsZipUrl != null
                ? 'Download, verify SHA-256 checksum, and install ${release.tagName}?'
                : 'Open release ${release.tagName} to download the updated package?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Update'),
            ),
          ],
        ),
      );
      if (install == true && mounted) {
        final ok = await GitHubUpdateService.applyUpdate(
          release,
          'Readora',
          onBeforeRestart: database.close,
          onError: (msg) => notice(msg, kind: ReadoraNotificationKind.error),
        );
        if (!ok && mounted) {
          notice('Download from: ${release.htmlUrl}');
        }
      }
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  Future<void> _showReadingFiltersDialog() async {
    toolbarVisibility.setDialogOpen(true);
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => ReadingFilterDialog(
            settings: _readingFilters,
            onChanged: (next) {
              unawaited(_setReadingFilters(next));
              setDialogState(() {});
            },
          ),
        ),
      );
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  Future<void> goTo(int target, {bool record = true}) async {
    final currentPage = controller.isReady
        ? (controller.pageNumber ?? page)
        : page;
    if (!controller.isReady ||
        target < 1 ||
        target > (controller.pageCount > 0 ? controller.pageCount : count) ||
        target == currentPage) {
      return;
    }
    if (record) {
      history.record(currentDestination());
      _snapshotCurrentIntoSession();
    }
    setState(() {});
    await controller.goToPage(pageNumber: target);
    final nextPage = controller.pageNumber ?? target;
    if (mounted) {
      setState(() {
        page = nextPage;
        _activeSession?.page = nextPage;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  Future<void> navigateBack() async {
    if (!controller.isReady) return;
    final target = history.goBack(currentDestination());
    if (target != null) {
      await restoreDestination(target);
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> navigateForward() async {
    if (!controller.isReady) return;
    final target = history.goForward(currentDestination());
    if (target != null) {
      await restoreDestination(target);
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> openOutline(
    PdfOutlineNode node,
    List<int> path,
    String stableId,
  ) async {
    if (!controller.isReady) return;
    final pageCount = controller.pageCount;
    final overridePage = _bookmarkOverrides[stableId];
    final effectivePage = BookmarkDestinationMath.resolveEffectivePage(
      overridePage: overridePage,
      pdfDestPage: node.dest?.pageNumber,
      pageCount: pageCount,
    );
    if (effectivePage == null) return;
    final currentPage = controller.pageNumber ?? page;
    if (effectivePage != currentPage) {
      history.record(currentDestination());
      _snapshotCurrentIntoSession();
    }
    setState(() {});
    // When a persisted destination override exists, navigate deterministically
    // to that exact one-based page so it can never fall back to page 1.
    if (overridePage != null || node.dest == null) {
      await controller.goToPage(pageNumber: effectivePage);
      if (mounted) {
        setState(() {
          page = controller.pageNumber ?? effectivePage;
          _activeSession?.page = page;
        });
      }
      _snapshotCurrentIntoSession();
      unawaited(_persistState());
      return;
    }
    final ok = await controller.goToDest(node.dest);
    if (!ok) {
      await controller.goToPage(pageNumber: effectivePage);
    }
    if (mounted) {
      setState(() {
        page = controller.pageNumber ?? effectivePage;
        _activeSession?.page = page;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  /// Instant, zero-freeze destination assignment for both Windows and Android.
  ///
  /// Reads the live visible page directly from [controller], validates bounds,
  /// updates in-memory bookmark overrides without reloading the PDF viewer or
  /// reading the PDF file into memory, and commits atomically to SQLite.
  Future<void> setBookmarkToCurrentPage(
    List<int> path,
    String? title,
    String stableId,
  ) async {
    if (!hasDocument || !controller.isReady) return;
    final totalPages = controller.pageCount > 0 ? controller.pageCount : count;
    final livePage = controller.pageNumber ?? page;
    final int validPage;
    try {
      validPage = BookmarkDestinationMath.validateOneBasedPage(
        livePage,
        totalPages,
      );
    } catch (_) {
      notice(
        'That page is outside this document. The bookmark was not changed.',
      );
      return;
    }
    final label = (title?.trim().isNotEmpty == true)
        ? title!.trim()
        : 'Bookmark';
    setState(() {
      _bookmarkOverrides = {..._bookmarkOverrides, stableId: validPage};
      _pendingDestinationEdits[stableId] = (
        path: List<int>.unmodifiable(path),
        page: validPage,
        title: label,
      );
    });
    final id = documentId;
    if (id != null) {
      try {
        await database.upsertBookmarkOverride(
          documentId: id,
          bookmarkId: stableId,
          page: validPage,
          path: path.join('.'),
          title: label,
        );
      } catch (_) {
        notice(
          'Bookmark "$label" points to page $validPage for this session, '
          'but local persistence failed.',
        );
        return;
      }
    }
    notice('Bookmark "$label" now points to page $validPage.');
  }

  /// Materializes candidate PDF bytes ONLY when the user explicitly saves a
  /// PDF copy/replacement, combining any staged structural edits, pending
  /// drag-and-drop moves, and pending destination overrides inside one
  /// background worker isolate pass.
  Future<Uint8List?> _materializePendingBookmarkBytes() async {
    if (!hasPendingBookmarkEdits) return null;
    if (_pendingDestinationEdits.isEmpty && _pendingOutlineMoves.isEmpty) {
      return stagedBytes;
    }

    Uint8List base;
    if (stagedBytes != null) {
      base = stagedBytes!;
    } else if (localPath != null) {
      if (await const SafePdfCopy().digestFile(localPath!) != sourceDigest) {
        throw StateError('The original changed. Reopen it before saving.');
      }
      base = await _readFileBytesInIsolate(localPath!);
    } else if (bytes != null) {
      base = bytes!;
    } else {
      return null;
    }

    final totalPages = controller.isReady ? controller.pageCount : count;
    final currentPaths = BookmarkMoveEngine.indexPaths(_bookmarkTree);
    final edits = <({List<int> path, int pageIndex})>[
      for (final entry in _pendingDestinationEdits.entries)
        (
          path: currentPaths[entry.key] ?? entry.value.path,
          pageIndex: BookmarkDestinationMath.toPdfZeroBasedPageIndex(
            entry.value.page,
            totalPages,
          ),
        ),
    ];
    return persistOutlineChangesInIsolate(
      BatchOutlinePersistRequest(
        bytes: base,
        moves: List<OutlineMoveStep>.unmodifiable(_pendingOutlineMoves),
        destinationEdits: edits,
      ),
    );
  }

  List<BookmarkMoveNode<PdfOutlineNode>> _buildBookmarkTree(
    List<PdfOutlineNode> nodes,
  ) {
    List<OutlineNodeIdentity> toIdentity(List<PdfOutlineNode> items) => [
      for (final item in items)
        OutlineNodeIdentity(
          title: item.title,
          pageNumber: item.dest?.pageNumber,
          children: toIdentity(item.children),
        ),
    ];
    final ids = BookmarkTreeState.buildStableIds(toIdentity(nodes));
    List<BookmarkMoveNode<PdfOutlineNode>> buildNodes(
      List<PdfOutlineNode> items,
      List<int> prefix,
    ) => [
      for (var i = 0; i < items.length; i++)
        BookmarkMoveNode<PdfOutlineNode>(
          id: ids[[...prefix, i].join('.')] ?? [...prefix, i].join('.'),
          title: items[i].title,
          payload: items[i],
          children: buildNodes(items[i].children, [...prefix, i]),
        ),
    ];
    return buildNodes(nodes, const []);
  }

  List<PdfOutlineNode> _toPdfOutlineNodes(
    List<BookmarkMoveNode<PdfOutlineNode>> nodes,
  ) => [
    for (final node in nodes)
      PdfOutlineNode(
        title: node.payload.title,
        dest: node.payload.dest,
        children: _toPdfOutlineNodes(node.children),
      ),
  ];

  void _commitBookmarkMoveResult(
    BookmarkMoveResult<PdfOutlineNode> result, {
    String? noticeMessage,
  }) {
    if (!result.changed) return;
    _bookmarkUndoStack.add(
      _BookmarkHistoryEntry(
        tree: _bookmarkTree,
        pendingMoves: List<OutlineMoveStep>.of(_pendingOutlineMoves),
        pendingDestinationEdits: Map.of(_pendingDestinationEdits),
        bookmarkOverrides: Map<String, int>.of(_bookmarkOverrides),
      ),
    );
    if (_bookmarkUndoStack.length > 50) {
      _bookmarkUndoStack.removeAt(0);
    }
    _bookmarkRedoStack.clear();

    // Update pending destination edit paths to match post-move locations while
    // preserving every bookmark's stable ID and target page.
    for (final entry in _pendingDestinationEdits.entries.toList()) {
      final updatedPath = result.pathsById[entry.key];
      if (updatedPath != null) {
        _pendingDestinationEdits[entry.key] = (
          path: updatedPath,
          page: entry.value.page,
          title: entry.value.title,
        );
      }
    }

    BookmarkTreeState? expandedTreeState;
    if (result.autoExpandParentId != null) {
      final nextState = BookmarkTreeState(
        expanded: _savedBookmarkTreeState?.expanded,
        collapsed: _savedBookmarkTreeState?.collapsed,
      )..setExpanded(result.autoExpandParentId!, true);
      expandedTreeState = nextState;
    }

    setState(() {
      _bookmarkTree = result.roots;
      outline = _toPdfOutlineNodes(result.roots);
      _pendingOutlineMoves.addAll(result.steps);
      if (expandedTreeState != null) {
        _savedBookmarkTreeState = expandedTreeState;
      }
    });
    if (expandedTreeState != null) {
      unawaited(_saveBookmarkTreeState(expandedTreeState));
    }
    if (noticeMessage != null) {
      notice(noticeMessage);
    }
    unawaited(_syncWindowTitle());
  }

  Future<void> _moveBookmarks(
    List<String> sourceIds,
    String targetId,
    BookmarkDropPosition position,
  ) async {
    if (busy || !hasDocument || _bookmarkTree.isEmpty) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice(
        'Bookmark reorganization is unavailable until safe saving is supported for this document provider.',
      );
      return;
    }
    final validation = BookmarkMoveEngine.validateMultiMove(
      _bookmarkTree,
      sourceIds,
      targetId,
      position,
    );
    if (!validation.isValid) {
      notice(validation.reason ?? 'That bookmark move is not valid.');
      return;
    }
    if (validation.isNoOp) return;
    try {
      final result = BookmarkMoveEngine.moveMultiple(
        _bookmarkTree,
        sourceIds,
        targetId,
        position,
      );
      _commitBookmarkMoveResult(result);
    } on StateError catch (error) {
      notice('Bookmark was not moved: ${error.message}');
    } catch (_) {
      notice('Bookmark was not moved. The outline is unchanged.');
    }
  }

  Future<void> _applyStructuralBookmarkAction(
    String action,
    String sourceId,
  ) async {
    if (busy || !hasDocument || _bookmarkTree.isEmpty) return;
    try {
      final result = switch (action) {
        'up' => BookmarkMoveEngine.moveUp(_bookmarkTree, sourceId),
        'down' => BookmarkMoveEngine.moveDown(_bookmarkTree, sourceId),
        'indent' => BookmarkMoveEngine.indent(_bookmarkTree, sourceId),
        'outdent' => BookmarkMoveEngine.outdent(_bookmarkTree, sourceId),
        'moveToRoot' => BookmarkMoveEngine.moveToTopLevel(
          _bookmarkTree,
          sourceId,
        ),
        _ => throw StateError('Unknown bookmark reorganization action.'),
      };
      _commitBookmarkMoveResult(result);
    } on StateError catch (error) {
      notice(error.message);
    } catch (_) {
      notice('Bookmark could not be moved.');
    }
  }

  void _undoBookmarkMove() {
    if (_bookmarkUndoStack.isEmpty) return;
    final previous = _bookmarkUndoStack.removeLast();
    _bookmarkRedoStack.add(
      _BookmarkHistoryEntry(
        tree: _bookmarkTree,
        pendingMoves: List<OutlineMoveStep>.of(_pendingOutlineMoves),
        pendingDestinationEdits: Map.of(_pendingDestinationEdits),
        bookmarkOverrides: Map<String, int>.of(_bookmarkOverrides),
      ),
    );
    setState(() {
      _bookmarkTree = previous.tree;
      outline = _toPdfOutlineNodes(previous.tree);
      _pendingOutlineMoves
        ..clear()
        ..addAll(previous.pendingMoves);
      _pendingDestinationEdits
        ..clear()
        ..addAll(previous.pendingDestinationEdits);
      _bookmarkOverrides = Map<String, int>.of(previous.bookmarkOverrides);
    });
  }

  void _redoBookmarkMove() {
    if (_bookmarkRedoStack.isEmpty) return;
    final next = _bookmarkRedoStack.removeLast();
    _bookmarkUndoStack.add(
      _BookmarkHistoryEntry(
        tree: _bookmarkTree,
        pendingMoves: List<OutlineMoveStep>.of(_pendingOutlineMoves),
        pendingDestinationEdits: Map.of(_pendingDestinationEdits),
        bookmarkOverrides: Map<String, int>.of(_bookmarkOverrides),
      ),
    );
    setState(() {
      _bookmarkTree = next.tree;
      outline = _toPdfOutlineNodes(next.tree);
      _pendingOutlineMoves
        ..clear()
        ..addAll(next.pendingMoves);
      _pendingDestinationEdits
        ..clear()
        ..addAll(next.pendingDestinationEdits);
      _bookmarkOverrides = Map<String, int>.of(next.bookmarkOverrides);
    });
  }

  void _cutSelectedBookmarks() {
    if (_selectedBookmarkIds.isEmpty || _bookmarkTree.isEmpty) return;
    final normalized = BookmarkMoveEngine.normalizeSelection(
      _bookmarkTree,
      _selectedBookmarkIds,
    );
    if (normalized.isEmpty) return;
    setState(() => _cutBookmarkIds = normalized);
    notice(
      normalized.length == 1
          ? 'Bookmark cut. Select a target and press Ctrl+V to paste.'
          : '${normalized.length} bookmarks cut. Select a target and press Ctrl+V to paste.',
    );
  }

  Future<void> _pasteCutBookmarks() async {
    if (_cutBookmarkIds.isEmpty || _bookmarkTree.isEmpty) return;
    final targetId = _selectedBookmarkIds.isNotEmpty
        ? _selectedBookmarkIds.first
        : _bookmarkTree.last.id;
    final toPaste = List<String>.of(_cutBookmarkIds);
    await _moveBookmarks(toPaste, targetId, BookmarkDropPosition.after);
    if (mounted) {
      setState(() => _cutBookmarkIds = const <String>[]);
    }
  }

  void startSearch(String query) {
    if (!controller.isReady) return;
    if (query.trim().isEmpty) {
      searcher.resetTextSearch();
      return;
    }
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    searcher.startTextSearch(
      query.trim(),
      caseInsensitive: !_searchCaseSensitive,
    );
    setState(() {});
    unawaited(_persistState());
  }

  Future<void> searchStep(bool next) async {
    if (!searcher.hasMatches) return;
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    if (next) {
      await searcher.goToNextMatch();
    } else {
      await searcher.goToPrevMatch();
    }
    if (mounted) {
      setState(() {
        page = controller.pageNumber ?? page;
        _activeSession?.page = page;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  List<Object?> outlineShape(List<PdfOutlineNode> nodes) =>
      nodes.map((n) => <Object?>[n.title, outlineShape(n.children)]).toList();

  Future<String?> askText(String title, {String initial = ''}) async {
    final field = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Title'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    field.dispose();
    return result?.trim().isEmpty == true ? null : result?.trim();
  }

  void notice(
    String message, {
    ReadoraNotificationKind kind = ReadoraNotificationKind.info,
    String? title,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    _notifications.notify(
      message: message,
      title: title,
      kind: kind,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  Future<void> editOutline(
    String action, {
    List<int>? path,
    String? initial,
    String? stableId,
  }) async {
    if (action == 'destination' && path != null && stableId != null) {
      await setBookmarkToCurrentPage(path, initial, stableId);
      return;
    }
    if (busy || !hasDocument || !controller.isReady) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice(
        'Bookmark editing is unavailable until safe saving is supported for this document provider.',
      );
      return;
    }
    final livePage = controller.pageNumber ?? page;
    String? title;
    if (action == 'add' || action == 'rename') {
      title = await askText(
        action == 'add' ? 'Add bookmark at page $livePage' : 'Rename bookmark',
        initial: initial ?? '',
      );
      if (title == null || !mounted) return;
    }
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: const Text('Delete bookmark?'),
          content: const Text(
            'This also removes its nested bookmarks from the pending copy.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      Uint8List input;
      if (stagedBytes != null) {
        input = stagedBytes!;
      } else if (localPath != null) {
        if (await const SafePdfCopy().digestFile(localPath!) != sourceDigest) {
          throw StateError('The original changed. Reopen it before editing.');
        }
        input = await _readFileBytesInIsolate(localPath!);
        if (await const SafePdfCopy().digestFile(localPath!) != sourceDigest) {
          throw StateError('The original changed while it was being read.');
        }
      } else {
        input = bytes!;
      }
      if (_pendingOutlineMoves.isNotEmpty) {
        input = await persistOutlineChangesInIsolate(
          BatchOutlinePersistRequest(
            bytes: input,
            moves: List<OutlineMoveStep>.unmodifiable(_pendingOutlineMoves),
            destinationEdits: const [],
          ),
        );
      }
      // Only plain data crosses the isolate boundary. The worker entry point is
      // a top-level function, so the closure it sends cannot capture this
      // State, its Timer, a BuildContext or any callback.
      final totalPages = controller.pageCount > 0
          ? controller.pageCount
          : count;
      final request = OutlineEditRequest(
        action: action,
        bytes: input,
        path: path == null ? null : List<int>.unmodifiable(path),
        title: title,
        pageIndex: BookmarkDestinationMath.toPdfZeroBasedPageIndex(
          livePage.clamp(1, math.max(1, totalPages)),
          math.max(1, totalPages),
        ),
        siblingCount: path == null ? 0 : _siblingsAt(path).length,
        expectedShape: outlineShape(outline),
      );
      final result = await runOutlineEditInIsolate(request);
      if (!mounted) return;
      searcher.resetTextSearch();
      final previousPosition = currentDestination();
      setState(() {
        _pendingRestore = previousPosition;
        _openingViewer = true;
        stagedBytes = result.bytes;
        _clearPendingOutlineReorg();
        revision++;
        outline = [];
      });
      if (action == 'destination' && result.destinationPageIndex != null) {
        notice(
          'Bookmark "${result.title}" now points to page '
          '${result.destinationPageIndex! + 1}. Save to embed the change.',
        );
      } else {
        notice('Bookmark change is pending. Save a copy to embed it.');
      }
    } on RangeError {
      notice(
        'That bookmark or page is no longer available. Reopen the document and try again. Nothing was changed.',
      );
    } on ArgumentError {
      notice(
        'That bookmark change is not valid for this PDF. Nothing was changed.',
      );
    } on UnsupportedError catch (error) {
      notice(
        '${error.message ?? 'This PDF cannot be edited.'} Nothing was changed.',
      );
    } on StateError catch (error) {
      notice('Bookmark was not changed: ${error.message}');
    } on RemoteError catch (error) {
      notice('Bookmark was not changed: ${_workerMessage(error)}');
    } catch (_) {
      notice('Bookmark was not changed. The PDF is unchanged.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// One clean sentence from a worker failure, without a Dart stack trace.
  String _workerMessage(RemoteError error) {
    final lines = error
        .toString()
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final cleaned = (lines.isEmpty ? '' : lines.first)
        .replaceFirst('Unhandled exception:', '')
        .replaceFirst(
          RegExp(
            r'^(StateError|ArgumentError|RangeError|UnsupportedError|Error):\s*',
          ),
          '',
        )
        .trim();
    return cleaned.isEmpty ? 'the PDF engine rejected the change.' : cleaned;
  }

  List<PdfOutlineNode> _siblingsAt(List<int> path) {
    var items = outline;
    for (final index in path.take(path.length - 1)) {
      items = items[index].children;
    }
    return items;
  }

  Future<bool> saveInPlace() async {
    if (busy || !hasPendingBookmarkEdits) return false;
    if (Platform.isAndroid && sourceUri != null && sourceDigest != null) {
      return _saveAndroidInPlace();
    }
    if (!Platform.isWindows || localPath == null || sourceDigest == null) {
      notice(
        'In-place saving is unavailable for this document provider. Use Save Copy.',
        kind: ReadoraNotificationKind.warning,
        actionLabel: 'Save Copy',
        onAction: () => unawaited(saveCopy()),
      );
      return false;
    }

    final position = currentDestination();
    final progressId = _notifications.notify(
      message: 'Saving changes to "$name"…',
      kind: ReadoraNotificationKind.progress,
    );
    setState(() {
      busy = true;
      _activeSession?.saveState = DocumentSaveState.saving;
    });
    try {
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;

      // Detach PdfViewer momentarily so Windows PDFium releases its OS file
      // handle on localPath before SafePdfSave performs the verified replace.
      if (mounted) {
        setState(() => _viewerDetachedForSave = true);
      }
      await Future<void>.delayed(const Duration(milliseconds: 180));

      final source = File(localPath!);
      final result = await const SafePdfSave().replace(
        path: localPath!,
        expectedSourceDigest: sourceDigest!,
        candidate: candidate,
        backupDirectory:
            '${source.parent.path}${Platform.pathSeparator}Readora Backups',
      );
      final id = documentId;
      if (id != null) {
        await database.clearBookmarkOverrides(id);
      }
      if (!mounted) return false;
      setState(() {
        _viewerDetachedForSave = false;
        _pendingRestore = position;
        _openingViewer = true;
        sourceDigest = result.digest;
        stagedBytes = null;
        _pendingDestinationEdits.clear();
        _clearPendingOutlineReorg();
        _bookmarkOverrides = <String, int>{};
        bytes = null;
        revision++;
        outline = [];
        _activeSession?.saveState = DocumentSaveState.saved;
      });
      await _persistState();
      await _syncWindowTitle();
      await refreshLibrary();
      _notifications.dismissById(progressId);
      notice(
        'Saved and verified "$name". Backup kept in Readora Backups.',
        kind: ReadoraNotificationKind.success,
      );
      return true;
    } catch (error) {
      _notifications.dismissById(progressId);
      if (mounted) {
        setState(() {
          _viewerDetachedForSave = false;
          _activeSession?.saveState = DocumentSaveState.failed;
          _activeSession?.lastSaveError = '$error';
        });
      }
      notice(
        'Could not save in place (pending edits preserved): $error',
        kind: ReadoraNotificationKind.error,
        actionLabel: 'Save Copy',
        onAction: () => unawaited(saveCopy()),
      );
      return false;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          _viewerDetachedForSave = false;
        });
      }
    }
  }

  Future<bool> _saveAndroidInPlace() async {
    if (sourceUri == null || sourceDigest == null) return false;
    final progressId = _notifications.notify(
      message: 'Saving changes to "$name"…',
      kind: ReadoraNotificationKind.progress,
    );
    setState(() {
      busy = true;
      _activeSession?.saveState = DocumentSaveState.saving;
    });
    File? tempFile;
    try {
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;
      final dir = Directory.systemTemp;
      tempFile = File(
        '${dir.path}${Platform.pathSeparator}readora-save-${DateTime.now().microsecondsSinceEpoch}.pdf',
      );
      await tempFile.writeAsBytes(candidate, flush: true);

      final saved = await const AndroidDocuments().saveInPlace(
        source: sourceUri!,
        sourceDigest: sourceDigest!,
        name: name,
        path: tempFile.path,
      );
      final staged = await const AndroidDocuments().materialize(saved.uri);
      final id = documentId;
      if (id != null) {
        await database.clearBookmarkOverrides(id);
      }
      final position = currentDestination();
      if (!mounted) return false;
      setState(() {
        _pendingRestore = position;
        _openingViewer = true;
        localPath = staged.path;
        sourceDigest = staged.digest;
        _activeReadOnly = !staged.writable;
        stagedBytes = null;
        _pendingDestinationEdits.clear();
        _clearPendingOutlineReorg();
        _bookmarkOverrides = <String, int>{};
        bytes = null;
        revision++;
        outline = [];
        _activeSession?.saveState = DocumentSaveState.saved;
      });
      await _persistState();
      await refreshLibrary();
      _notifications.dismissById(progressId);
      notice(
        'Saved and verified "$name".',
        kind: ReadoraNotificationKind.success,
      );
      return true;
    } catch (error) {
      _notifications.dismissById(progressId);
      final msg = '$error';
      final isReadOnly = msg.contains('READ_ONLY_PROVIDER');
      if (mounted) {
        setState(() {
          if (isReadOnly) _activeReadOnly = true;
          _activeSession?.saveState = isReadOnly
              ? DocumentSaveState.readOnly
              : DocumentSaveState.failed;
        });
      }
      notice(
        isReadOnly
            ? 'This document provider is read-only. Your edits are kept — use Save As.'
            : 'Could not save in place (edits preserved): $msg',
        kind: isReadOnly
            ? ReadoraNotificationKind.warning
            : ReadoraNotificationKind.error,
        actionLabel: 'Save As…',
        onAction: () => unawaited(saveAndroidAs()),
      );
      return false;
    } finally {
      if (tempFile != null && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> saveWindowsAs() async {
    if (busy || !hasPendingBookmarkEdits) return false;
    if (!Platform.isWindows || localPath == null || sourceDigest == null) {
      return false;
    }
    final defaultBase = name
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')
        .trim();
    final nameCtrl = TextEditingController(
      text: '${defaultBase.isEmpty ? 'document' : defaultBase}_saved.pdf',
    );
    final chosenName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        title: const Text('Save As…'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New PDF file name',
            hintText: 'document_saved.pdf',
          ),
          onSubmitted: (v) => Navigator.pop(dialogContext, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, nameCtrl.text.trim()),
            child: const Text('Choose Folder…'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (chosenName == null || chosenName.isEmpty || !mounted) return false;

    Uri? folderUri;
    try {
      folderUri = await FilePicker.pickDirectory(
        dialogTitle: 'Choose destination folder for Save As',
      );
    } catch (error) {
      notice('Could not select a destination: $error');
      return false;
    }
    if (folderUri == null || !mounted || folderUri.scheme != 'file') {
      return false;
    }
    final folder = folderUri.toFilePath();
    setState(() => busy = true);
    try {
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;
      final saved = await const SafePdfCopy().write(
        sourcePath: localPath!,
        expectedSourceDigest: sourceDigest!,
        directory: folder,
        candidate: candidate,
        customFileName: chosenName,
      );
      final digest = await const SafePdfCopy().digestFile(saved.path);
      final savedId = Uri.file(saved.path).toString();
      final savedName = saved.path.split(RegExp(r'[/\\]')).last;
      try {
        await database.ensureDocument(savedId, savedName);
        await database.saveState(
          savedId,
          currentDestination(),
          history,
          fitMode: viewMode.name,
          singlePage: singlePage,
          rotation: rotationQuarterTurns,
        );
      } catch (_) {}
      if (!mounted) return true;
      setState(() {
        _pendingRestore = currentDestination();
        _openingViewer = true;
        documentId = savedId;
        localPath = saved.path;
        sourceUri = null;
        sourceDigest = digest;
        name = savedName;
        stagedBytes = null;
        _pendingDestinationEdits.clear();
        _clearPendingOutlineReorg();
        _bookmarkOverrides = <String, int>{};
        bytes = null;
        revision++;
        outline = [];
      });
      await _syncWindowTitle();
      await refreshLibrary();
      notice('Saved as "$savedName".', kind: ReadoraNotificationKind.success);
      return true;
    } catch (e) {
      notice('Save As failed: $e', kind: ReadoraNotificationKind.error);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> saveCopy() async {
    if (busy || !hasPendingBookmarkEdits) return false;
    if (Platform.isAndroid && sourceUri != null && sourceDigest != null) {
      return saveAndroidCopy();
    }
    if (!Platform.isWindows || localPath == null || sourceDigest == null) {
      notice(
        'Saving through this document provider is not supported yet. The changes are unsaved.',
      );
      return false;
    }
    Uri? folderUri;
    try {
      folderUri = await FilePicker.pickDirectory(
        dialogTitle: 'Choose a folder for a new PDF copy',
      );
    } catch (error) {
      notice('Could not select a destination: $error');
      return false;
    }
    if (folderUri == null || !mounted) return false;
    if (folderUri.scheme != 'file') {
      notice('This destination cannot be verified as a local folder.');
      return false;
    }
    final folder = folderUri.toFilePath();
    setState(() => busy = true);
    try {
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;
      final saved = await const SafePdfCopy().write(
        sourcePath: localPath!,
        expectedSourceDigest: sourceDigest!,
        directory: folder,
        candidate: candidate,
      );
      final savedId = Uri.file(saved.path).toString();
      try {
        await database.ensureDocument(
          savedId,
          saved.path.split(RegExp(r'[/\\]')).last,
        );
        await database.saveState(
          savedId,
          currentDestination(),
          history,
          fitMode: viewMode.name,
          singlePage: singlePage,
          rotation: rotationQuarterTurns,
        );
      } catch (_) {
        notice(
          'The copy was saved, but its reading state could not be stored.',
        );
      }
      if (!mounted) return true;
      await refreshLibrary();
      notice('Verified PDF copy saved: ${saved.path}');
      return true;
    } catch (e) {
      notice('Copy was not saved: $e');
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Saves through the selected document tree. If the provider cannot create
  /// a verified document there, offers the single-file Save As picker instead.
  Future<bool> saveAndroidCopy() async {
    var saved = false;
    var offerPicker = false;
    try {
      final tree = await FilePicker.pickDirectory(
        dialogTitle: 'Choose a folder for a new PDF copy',
      );
      if (tree == null || !mounted) return false;
      setState(() => busy = true);
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;
      final stagedPath = await _stageCandidate(candidate);
      final result = await const AndroidDocuments().saveCopy(
        source: sourceUri!,
        tree: tree,
        sourceDigest: sourceDigest!,
        name: name,
        path: stagedPath,
      );
      saved = await _acceptAndroidSave(result);
    } catch (e) {
      notice('Folder save did not complete: $e');
      offerPicker = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (offerPicker && mounted) {
      final useAs = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: const Text('Choose a file instead?'),
          content: const Text(
            'The selected folder could not create a verified copy. Your source PDF is unchanged. You can instead pick one destination file.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save As…'),
            ),
          ],
        ),
      );
      if (useAs == true) return saveAndroidAs();
    }
    return saved;
  }

  /// Saves through Android's create-document picker (ACTION_CREATE_DOCUMENT).
  /// The provider may not overwrite an existing document.
  Future<bool> saveAndroidAs() async {
    if (busy ||
        !hasPendingBookmarkEdits ||
        sourceUri == null ||
        sourceDigest == null) {
      return false;
    }
    try {
      setState(() => busy = true);
      final candidate = await _materializePendingBookmarkBytes();
      if (candidate == null) return false;
      final stagedPath = await _stageCandidate(candidate);
      final result = await const AndroidDocuments().saveAs(
        source: sourceUri!,
        sourceDigest: sourceDigest!,
        name: name,
        path: stagedPath,
      );
      if (result == null) {
        notice('Save As was cancelled. Your changes are still unsaved.');
        return false;
      }
      return await _acceptAndroidSave(result);
    } catch (e) {
      notice('Save As failed; the source was not modified: $e');
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Writes the pending edit to a cache file so the provider write can stream
  /// from disk instead of receiving a whole-document channel payload.
  Future<String> _stageCandidate(Uint8List candidate) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}readora-staged-$stamp.pdf',
    );
    await file.writeAsBytes(candidate, flush: true);
    return file.path;
  }

  Future<bool> _acceptAndroidSave(
    ({Uri uri, String name, bool persisted, String? digest}) result,
  ) async {
    // Re-stage the saved document through the bounded stream and compare the
    // fingerprint the host computed while writing it.
    final staged = await const AndroidDocuments().materialize(result.uri);
    if (result.digest != null && result.digest != staged.digest) {
      throw StateError('Saved PDF verification failed.');
    }
    if (staged.length <= _inlineInspectionLimit) {
      await inspectPdfBytesInIsolate(
        await _readFileBytesInIsolate(staged.path),
      );
    }
    final savedId = result.uri.toString();
    try {
      await database.ensureDocument(savedId, result.name);
      await database.saveState(
        savedId,
        currentDestination(),
        history,
        fitMode: viewMode.name,
        singlePage: singlePage,
        rotation: rotationQuarterTurns,
      );
    } catch (_) {
      notice('The copy was saved, but its reading state could not be stored.');
    }
    if (!mounted) return false;
    setState(() {
      _pendingRestore = currentDestination();
      _openingViewer = true;
      documentId = savedId;
      sourceUri = result.uri;
      sourceDigest = staged.digest;
      name = result.name;
      bytes = null;
      localPath = staged.path;
      stagedBytes = null;
      _pendingDestinationEdits.clear();
      _clearPendingOutlineReorg();
      _bookmarkOverrides = <String, int>{};
      revision++;
      outline = [];
    });
    await refreshLibrary();
    notice(
      result.persisted ? 'Verified PDF copy saved.' : 'Verified PDF copy saved; permission may not persist after restart.',
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Immersive chrome, rotation, markup export & panel geometry
  // ---------------------------------------------------------------------------

  bool immersive = false;
  GlassMode glassMode = GlassMode.blur;
  WorkspaceLayout? _layoutBeforeImmersive;

  Future<void> _loadGlass() async {
    try {
      final stored = await database.setting('glass');
      if (!mounted) return;
      setState(
        () => glassMode = stored == 'solid' ? GlassMode.solid : GlassMode.blur,
      );
    } catch (_) {
      // Settings are optional; blur stays the default.
    }
  }

  Future<void> _setGlass(GlassMode mode) async {
    setState(() => glassMode = mode);
    try {
      await database.setSetting('glass', mode.name);
    } catch (_) {
      notice('The display preference could not be saved.');
    }
  }

  Future<void> _applyRotation(int nextQuarterTurns) async {
    if (!hasDocument) return;
    final normalized = ((nextQuarterTurns % 4) + 4) % 4;
    if (normalized == rotationQuarterTurns) return;
    final preserved = currentDestination();
    setState(() => rotationQuarterTurns = normalized);
    // Preserve current page & zoom after RotatedBox swaps layout constraints.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.isReady) {
        unawaited(
          controller.goToPage(
            pageNumber: preserved.page.clamp(1, controller.pageCount),
            duration: Duration.zero,
          ),
        );
      }
    });
    await _persistState();
  }

  Future<void> rotateClockwise() => _applyRotation(rotationQuarterTurns + 1);

  Future<void> rotateCounterclockwise() =>
      _applyRotation(rotationQuarterTurns + 3);

  Future<void> resetRotation() => _applyRotation(0);

  List<int>? _findOutlinePathForPage(
    List<PdfOutlineNode> nodes,
    int targetPage, [
    List<int> prefix = const [],
  ]) {
    for (var i = 0; i < nodes.length; i++) {
      final path = [...prefix, i];
      if (nodes[i].dest?.pageNumber == targetPage) return path;
      final childHit = _findOutlinePathForPage(
        nodes[i].children,
        targetPage,
        path,
      );
      if (childHit != null) return childHit;
    }
    return null;
  }

  Future<void> _toggleBookmarkCurrentPage() async {
    if (!hasDocument || busy) return;
    final existingPath = _findOutlinePathForPage(outline, page);
    if (existingPath != null) {
      await editOutline('delete', path: existingPath);
    } else {
      await editOutline('add');
    }
  }

  Future<void> _resetZoom() async {
    if (!controller.isReady) return;
    await setViewMode(ReaderViewMode.fitWidth);
    try {
      await controller.goToPage(pageNumber: page, duration: Duration.zero);
    } catch (_) {
      // Keep viewport if controller cannot jump.
    }
    if (mounted) setState(() {});
  }

  Future<void> exportMarkupPdf() async {
    if (busy || !hasDocument || !markupController.hasShapes) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice('Exporting markup is unavailable for this document provider.');
      return;
    }
    setState(() => busy = true);
    try {
      final Uint8List sourceBytes;
      if (stagedBytes != null) {
        sourceBytes = stagedBytes!;
      } else if (localPath != null) {
        sourceBytes = await _readFileBytesInIsolate(localPath!);
      } else {
        sourceBytes = bytes!;
      }
      final encodedShapes = markupController.allShapes
          .map((s) => s.encode())
          .toList(growable: false);
      final exported = await exportMarkupToPdfInIsolate(
        MarkupExportRequest(
          pdfBytes: sourceBytes,
          encodedShapes: encodedShapes,
        ),
      );
      if (!mounted) return;
      if (Platform.isWindows) {
        final folderUri = await FilePicker.pickDirectory(
          dialogTitle: 'Choose a folder to export PDF with markup',
        );
        if (folderUri == null || !mounted) return;
        if (folderUri.scheme != 'file') {
          notice('This destination cannot be verified as a local folder.');
          return;
        }
        final saved = await const SafePdfCopy().write(
          sourcePath: localPath!,
          expectedSourceDigest: sourceDigest!,
          directory: folderUri.toFilePath(),
          candidate: exported,
        );
        notice('Exported PDF with markup: ${saved.path}');
      } else if (Platform.isAndroid) {
        final stagedPath = await _stageCandidate(exported);
        final exportName = name.toLowerCase().endsWith('.pdf')
            ? '${name.substring(0, name.length - 4)}-annotated.pdf'
            : '$name-annotated.pdf';
        final result = await const AndroidDocuments().saveAs(
          source: sourceUri!,
          sourceDigest: sourceDigest!,
          name: exportName,
          path: stagedPath,
        );
        if (result == null) {
          notice('Markup export was cancelled.');
        } else {
          notice('Exported PDF with markup: ${result.name}');
        }
      }
    } catch (error) {
      notice('Could not export PDF with markup: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _showAutoHideSettingsDialog() async {
    toolbarVisibility.setDialogOpen(true);
    try {
      var enabled = toolbarVisibility.autoHideEnabled;
      var delay = toolbarVisibility.autoHideDelay;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => GlassDialog(
            title: const Text('Toolbar auto-hide'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-hide reading toolbar'),
                  subtitle: Text(
                    Platform.isAndroid
                        ? 'Hides after inactivity; tap the edge handle to reveal.'
                        : 'Hides after inactivity; move mouse to the docked edge to reveal.',
                  ),
                  value: enabled,
                  onChanged: (v) async {
                    setDialogState(() => enabled = v);
                    await _saveToolbarSettings(v, delay);
                    if (!v) toolbarVisibility.reveal();
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Inactivity delay',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset
                        in ToolbarVisibilityController.delayPresets)
                      ChoiceChip(
                        label: Text(
                          preset.inMilliseconds % 1000 == 0
                              ? '${preset.inSeconds}s'
                              : '${(preset.inMilliseconds / 1000).toStringAsFixed(1)}s',
                        ),
                        selected: delay == preset,
                        onSelected: enabled
                            ? (_) async {
                                setDialogState(() => delay = preset);
                                await _saveToolbarSettings(enabled, preset);
                              }
                            : null,
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  unawaited(showSettings());
                },
                child: const Text('All Settings…'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      );
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  Future<void> _showBookmarkAutoHideSettingsDialog() async {
    toolbarVisibility.setDialogOpen(true);
    try {
      var enabled = bookmarkAutoHide.autoHideEnabled;
      var delay = bookmarkAutoHide.autoHideDelay;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => GlassDialog(
            title: const Text('Bookmark panel auto-hide'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-collapse to bookmark bubble'),
                  subtitle: const Text(
                    'Independent from toolbar auto-hide. Collapses the panel back to its bubble after inactivity.',
                  ),
                  value: enabled,
                  onChanged: (v) async {
                    setDialogState(() => enabled = v);
                    await _saveBookmarkAutoHideSettings(v, delay);
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Inactivity delay',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset
                        in BookmarkAutoHideController.delayPresets)
                      ChoiceChip(
                        label: Text('${preset.inSeconds}s'),
                        selected: delay == preset,
                        onSelected: enabled
                            ? (_) async {
                                setDialogState(() => delay = preset);
                                await _saveBookmarkAutoHideSettings(
                                  enabled,
                                  preset,
                                );
                              }
                            : null,
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      );
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  void _collapseBookmarkPanelToBubble() {
    if (!panelVisible) return;
    bookmarkAutoHide.onPanelClosed();
    unawaited(_setLayout(layout.copyWith(dock: PanelDock.hidden)));
  }

  void _openBookmarkPanelFromBubble() {
    if (panelVisible) return;
    unawaited(
      _setLayout(layout.copyWith(dock: PanelDock.floating, collapsed: false)),
    );
    bookmarkAutoHide.onPanelOpened();
  }

  Future<void> _handleAndroidCanvasTap() async {
    if (!Platform.isAndroid || !hasDocument || markupController.active) return;

    if (!cleanReading.active) {
      final snapshot = CleanReadingSnapshot(
        toolbarVisible: toolbarVisibility.visible,
        toolbarCollapsedToBubble: layout.toolbarCollapsedToBubble,
        bookmarkPanelOpen: panelVisible,
        searchVisible: searchVisible,
        markupActive: markupController.active,
        wasImmersive: immersive,
      );
      cleanReading.enter(snapshot);
      toolbarVisibility.setPinnedOpen(false);
      bookmarkAutoHide.setPaused(true);
      await ImmersiveMode.enter();
      return;
    }

    await _exitCleanReading();
  }

  Future<void> _exitCleanReading() async {
    final restored = cleanReading.exit();
    if (restored == null) return;
    bookmarkAutoHide.setPaused(false);
    if (!restored.wasImmersive) {
      await ImmersiveMode.exit();
    }
    if (!mounted) return;
    // Restore exact prior UI configuration without altering saved preferences.
    if (restored.toolbarVisible) {
      toolbarVisibility.reveal();
    } else {
      toolbarVisibility.hide();
    }
    setState(() {
      searchVisible = restored.searchVisible;
    });
    if (restored.bookmarkPanelOpen) {
      bookmarkAutoHide.onPanelOpened();
    }
  }

  Future<void> toggleImmersive() async {
    if (!hasDocument) return;
    final next = !immersive;
    if (next) {
      _layoutBeforeImmersive = layout;
    }
    setState(() => immersive = next);
    if (next) {
      await ImmersiveMode.enter();
      return;
    }
    await ImmersiveMode.exit();
    final restore = _layoutBeforeImmersive;
    _layoutBeforeImmersive = null;
    if (restore != null && restore.encode() != layout.encode()) {
      await _setLayout(restore);
    }
  }

  void _setSearchVisible(bool visible) {
    setState(() => searchVisible = visible);
    toolbarVisibility.setPinnedOpen(visible || markupController.active);
  }

  void _onEscape() {
    if (cleanReading.active) {
      unawaited(_exitCleanReading());
      return;
    }
    if (_explorerVisible) {
      setState(() => _explorerVisible = false);
      return;
    }
    if (searchVisible) {
      _setSearchVisible(false);
      return;
    }
    if (markupController.active) {
      if (markupController.selectedId != null) {
        markupController.clearSelection();
      } else {
        markupController.setActive(false);
      }
      return;
    }
    if (immersive) {
      unawaited(toggleImmersive());
      return;
    }
    if (panelVisible) {
      _collapseBookmarkPanelToBubble();
    }
  }

  Future<void> togglePanel() async {
    if (!hasDocument) return;
    if (panelVisible) {
      _collapseBookmarkPanelToBubble();
    } else {
      _openBookmarkPanelFromBubble();
    }
  }

  Future<void> _persistLayout() async {
    try {
      await database.setPanelPreference('outline', layout.encode());
    } catch (_) {
      // Workspace persistence is best effort.
    }
  }

  void _dragPanel(
    Offset delta,
    Size viewport,
    double width,
    double height,
    EdgeInsets safePadding,
  ) {
    const margin = GlassTokens.margin;
    final minLeft = margin;
    final maxLeft = math.max(minLeft, viewport.width - width - margin);
    final minTop = safePadding.top + margin;
    final maxTop = math.max(
      minTop,
      viewport.height - safePadding.bottom - height - margin,
    );
    setState(() {
      layout = layout.copyWith(
        dock: PanelDock.floating,
        floatingX: (layout.floatingX + delta.dx).clamp(minLeft, maxLeft),
        floatingY: (layout.floatingY + delta.dy).clamp(minTop, maxTop),
      );
    });
  }

  void _dragBookmarkBubble(
    Offset delta,
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final current = FloatingGeometry.clampBubble(
      x: layout.bookmarkBubbleX,
      y: layout.bookmarkBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    final next = FloatingGeometry.clampBubble(
      x: current.x + delta.dx,
      y: current.y + delta.dy,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    setState(() {
      layout = layout.copyWith(
        bookmarkBubbleX: next.x,
        bookmarkBubbleY: next.y,
      );
    });
  }

  void _endBookmarkBubbleDrag(
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final snapped = FloatingGeometry.snapBubbleToEdge(
      x: layout.bookmarkBubbleX,
      y: layout.bookmarkBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    unawaited(
      _setLayout(
        layout.copyWith(bookmarkBubbleX: snapped.x, bookmarkBubbleY: snapped.y),
      ),
    );
  }

  void _dragToolbarBubble(
    Offset delta,
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final current = FloatingGeometry.clampBubble(
      x: layout.toolbarBubbleX,
      y: layout.toolbarBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    final next = FloatingGeometry.clampBubble(
      x: current.x + delta.dx,
      y: current.y + delta.dy,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    setState(() {
      layout = layout.copyWith(toolbarBubbleX: next.x, toolbarBubbleY: next.y);
    });
  }

  void _endToolbarBubbleDrag(
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final snapped = FloatingGeometry.snapBubbleToEdge(
      x: layout.toolbarBubbleX,
      y: layout.toolbarBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    unawaited(
      _setLayout(
        layout.copyWith(toolbarBubbleX: snapped.x, toolbarBubbleY: snapped.y),
      ),
    );
  }

  bool _draggingToolbarFromDock = false;

  void _startToolbarDrag(Size viewport, EdgeInsets safePadding) {
    toolbarVisibility.onToolbarInteraction();
    _draggingToolbarFromDock = layout.toolbarDock != ToolbarDock.floating;
    if (_draggingToolbarFromDock) {
      // Seed floating origin from the toolbar's current docked side so dragging
      // never jumps abruptly.
      final seedX = switch (layout.toolbarDock) {
        ToolbarDock.left => GlassTokens.margin,
        ToolbarDock.right => math.max(GlassTokens.margin, viewport.width - 76),
        _ => math.max(GlassTokens.margin, viewport.width * 0.15),
      };
      final seedY = switch (layout.toolbarDock) {
        ToolbarDock.bottom => math.max(
          safePadding.top + GlassTokens.margin,
          viewport.height - safePadding.bottom - 72,
        ),
        ToolbarDock.left || ToolbarDock.right => math.max(
          safePadding.top + GlassTokens.margin,
          viewport.height * 0.16,
        ),
        _ => safePadding.top + 10,
      };
      setState(() {
        layout = layout.copyWith(
          toolbarDock: ToolbarDock.floating,
          toolbarFloatingX: seedX,
          toolbarFloatingY: seedY,
        );
      });
    }
  }

  void _dragToolbar(Offset delta, Size viewport, EdgeInsets safePadding) {
    const margin = GlassTokens.margin;
    final maxX = math.max(margin, viewport.width - 140);
    final minY = safePadding.top + margin;
    final maxY = math.max(minY, viewport.height - safePadding.bottom - 64);
    setState(() {
      layout = layout.copyWith(
        toolbarDock: ToolbarDock.floating,
        toolbarFloatingX: (layout.toolbarFloatingX + delta.dx).clamp(
          margin,
          maxX,
        ),
        toolbarFloatingY: (layout.toolbarFloatingY + delta.dy).clamp(
          minY,
          maxY,
        ),
      );
    });
  }

  void _endToolbarDrag(Size viewport, EdgeInsets safePadding) {
    // Gently snap to the nearest viewport edge if released near one, while
    // allowing free floating when released in the interior.
    final snapped = FloatingGeometry.detectNearestEdge(
      centerX: layout.toolbarFloatingX + 80,
      centerY: layout.toolbarFloatingY + 24,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      threshold: 54,
    );
    if (snapped != null && _draggingToolbarFromDock) {
      unawaited(_setLayout(layout.copyWith(toolbarDock: snapped)));
    } else if (snapped != null &&
        (layout.toolbarFloatingY <= safePadding.top + 28 ||
            layout.toolbarFloatingY >=
                viewport.height - safePadding.bottom - 88 ||
            layout.toolbarFloatingX <= 28 ||
            layout.toolbarFloatingX >= viewport.width - 170)) {
      unawaited(_setLayout(layout.copyWith(toolbarDock: snapped)));
    } else {
      unawaited(_persistLayout());
    }
    _draggingToolbarFromDock = false;
  }

  void _resizePanelEdge(
    PanelResizeEdge edge,
    Offset delta,
    Size viewport,
    EdgeInsets safePadding,
    _PanelBox currentBox,
  ) {
    const margin = GlassTokens.margin;
    if (layout.dock != PanelDock.floating) {
      final sign = layout.dock == PanelDock.right ? -1.0 : 1.0;
      setState(() {
        layout = layout.copyWith(width: layout.width + delta.dx * sign);
      });
      return;
    }

    final minLeft = margin;
    final maxRight = viewport.width - margin;
    final minTop = safePadding.top + margin;
    final maxBottom = viewport.height - safePadding.bottom - margin;

    const minW = WorkspaceBreakpoints.minFloatingWidth;
    final maxW = math.max(
      minW,
      math.min(WorkspaceBreakpoints.maxFloatingWidth, maxRight - minLeft),
    );
    const minH = WorkspaceBreakpoints.minFloatingHeight;
    final maxH = math.max(minH, maxBottom - minTop);

    var left = currentBox.left;
    var top = currentBox.top;
    var right = currentBox.left + currentBox.width;
    var bottom = currentBox.top + currentBox.height;

    final resizesLeft =
        edge == PanelResizeEdge.left ||
        edge == PanelResizeEdge.topLeft ||
        edge == PanelResizeEdge.bottomLeft;
    final resizesRight =
        edge == PanelResizeEdge.right ||
        edge == PanelResizeEdge.topRight ||
        edge == PanelResizeEdge.bottomRight;
    final resizesTop =
        edge == PanelResizeEdge.top ||
        edge == PanelResizeEdge.topLeft ||
        edge == PanelResizeEdge.topRight;
    final resizesBottom =
        edge == PanelResizeEdge.bottom ||
        edge == PanelResizeEdge.bottomLeft ||
        edge == PanelResizeEdge.bottomRight;

    if (resizesLeft) {
      left = (left + delta.dx).clamp(
        math.max(minLeft, right - maxW),
        right - minW,
      );
    }
    if (resizesRight) {
      right = (right + delta.dx).clamp(
        left + minW,
        math.min(maxRight, left + maxW),
      );
    }
    if (resizesTop) {
      top = (top + delta.dy).clamp(
        math.max(minTop, bottom - maxH),
        bottom - minH,
      );
    }
    if (resizesBottom) {
      bottom = (bottom + delta.dy).clamp(
        top + minH,
        math.min(maxBottom, top + maxH),
      );
    }

    setState(() {
      layout = layout.copyWith(
        dock: PanelDock.floating,
        floatingX: left,
        floatingY: top,
        floatingWidth: right - left,
        floatingHeight: bottom - top,
      );
    });
  }

  Future<void> _zoom(bool zoomIn) async {
    if (!controller.isReady) return;
    if (zoomIn) {
      await controller.zoomUp();
    } else {
      await controller.zoomDown();
    }
    if (mounted) setState(() {});
  }

  Future<void> jumpToPage() async {
    if (!controller.isReady || count < 1) return;
    final field = TextEditingController(text: '$page');
    void submit(BuildContext dialogContext) {
      final value = int.tryParse(field.text.trim());
      if (value != null) Navigator.pop(dialogContext, value);
    }

    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        title: const Text('Go to page'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Page (1-$count)'),
          onSubmitted: (_) => submit(dialogContext),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => submit(dialogContext),
            child: const Text('Go'),
          ),
        ],
      ),
    );
    field.dispose();
    if (result != null) await goTo(result.clamp(1, count));
  }

  Color _canvasColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Brand.darkBackground
      : Brand.lightBackground;

  // ---------------------------------------------------------------------------
  // Reader composition
  // ---------------------------------------------------------------------------

  Widget _buildViewer(BuildContext context) {
    if (_viewerDetachedForSave) {
      return Center(
        child: GlassSurface(
          tier: GlassTier.frosted,
          borderRadius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 14),
              Text('Saving PDF safely…', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
      );
    }

    final viewer = RepaintBoundary(
      child: PdfViewer(
        stagedBytes != null
            ? PdfDocumentRefData(
                stagedBytes!,
                sourceName: '$name-staged-$revision',
              )
            : localPath != null
            ? PdfDocumentRefFile(localPath!)
            : PdfDocumentRefData(bytes!, sourceName: '$name-$revision'),
        key: ValueKey('${documentId ?? name}-$revision'),
        initialPageNumber: page,
        controller: controller,
        params: PdfViewerParams(
          backgroundColor: _canvasColor(context),
          pageDropShadow: BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: 18,
            spreadRadius: 2,
            offset: const Offset(0, 6),
          ),
          layoutStrategy: SequentialPagesLayout(fitMode: viewMode.fitMode),
          paging: singlePage ? const PdfPaging() : null,
          panEnabled: !markupController.isDrawingToolActive,
          scaleEnabled: !markupController.isDrawingToolActive,
          limitRenderingCache: true,
          maxImageBytesCachedOnMemory: _pageImageCacheBytes,
          linkHandlerParams: PdfLinkHandlerParams(
            onLinkTap: (link) {
              if (!controller.isReady) return;
              final dest = link.dest;
              if (dest != null) {
                final targetPage = dest.pageNumber;
                final currentPage = controller.pageNumber ?? page;
                if (targetPage != currentPage) {
                  history.record(currentDestination());
                  _snapshotCurrentIntoSession();
                }
                unawaited(
                  controller.goToDest(dest).then((_) {
                    if (mounted) {
                      setState(() {
                        page = controller.pageNumber ?? targetPage;
                        _activeSession?.page = page;
                      });
                    }
                    _snapshotCurrentIntoSession();
                    unawaited(_persistState());
                  }),
                );
              }
            },
          ),
          onGeneralTap: (context, controller, details) {
            if (!Platform.isAndroid) return false;
            if (details.type != PdfViewerGeneralTapType.tap) return false;
            if (details.tapOn == PdfViewerPart.selectedText) return false;
            if (markupController.active) return false;
            unawaited(_handleAndroidCanvasTap());
            return true;
          },
          pagePaintCallbacks: [
            searcher.pageTextMatchPaintCallback,
            (canvas, pageRect, pdfPage) =>
                paintPageMarkup(canvas, pageRect, pdfPage, markupController),
          ],
          pageOverlaysBuilder: (context, pageRect, pdfPage) {
            if (!markupController.active) return const [];
            return [
              Positioned.fill(
                child: MarkupPageOverlay(
                  page: pdfPage,
                  pageRect: pageRect,
                  controller: markupController,
                ),
              ),
            ];
          },
          onViewerReady: (document, controller) async {
            if (!mounted || document != controller.document) {
              return;
            }
            try {
              final loaded = await document.loadOutline();
              if (!mounted || document != controller.document) {
                return;
              }
              final elapsed = _openStopwatch?.elapsedMilliseconds ?? 0;
              _openStopwatch?.stop();
              _openStopwatch = null;
              setState(() {
                count = controller.pageCount;
                _lastOpenDurationMs = elapsed;
                _activeSession?.count = controller.pageCount;
                _activeSession?.openDurationMs = elapsed;
                if (_pendingOutlineMoves.isEmpty) {
                  outline = loaded;
                  _bookmarkTree = _buildBookmarkTree(loaded);
                }
              });
              final restore = _pendingRestore;
              _pendingRestore = null;
              if (restore != null) {
                await restoreDestination(restore);
              }
            } finally {
              _openingViewer = false;
            }
            await _persistState();
          },
          onPageChanged: (value) {
            if (mounted && value != null) {
              setState(() {
                page = value;
                _activeSession?.page = value;
              });
            }
          },
        ),
      ),
    );

    final colorFilter = _readingFilters.buildColorFilter();
    if (colorFilter == null) return viewer;
    return ColorFiltered(colorFilter: colorFilter, child: viewer);
  }

  Widget _searchOverlay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassSurface(
      tier: GlassTier.clear,
      borderRadius: 20,
      padding: const EdgeInsets.fromLTRB(12, 5, 5, 5),
      child: Row(
        children: [
          Icon(Icons.search, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: searchInput,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: startSearch,
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                hintText: 'Search this document',
              ),
            ),
          ),
          Tooltip(
            message: _searchCaseSensitive
                ? 'Case-sensitive search (On)'
                : 'Case-sensitive search (Off)',
            child: InkWell(
              onTap: () {
                setState(() => _searchCaseSensitive = !_searchCaseSensitive);
                if (searchInput.text.trim().isNotEmpty) {
                  startSearch(searchInput.text);
                }
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: _searchCaseSensitive
                      ? scheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Aa',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _searchCaseSensitive
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              searcher.isSearching ? '…' : '${searcher.matches.length}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          GlassIconButton(
            icon: Icons.keyboard_arrow_up,
            tooltip: 'Previous match',
            size: 34,
            iconSize: 18,
            onPressed: searcher.hasMatches ? () => searchStep(false) : null,
          ),
          GlassIconButton(
            icon: Icons.keyboard_arrow_down,
            tooltip: 'Next match',
            size: 34,
            iconSize: 18,
            onPressed: searcher.hasMatches ? () => searchStep(true) : null,
          ),
          GlassIconButton(
            icon: Icons.close,
            tooltip: 'Close search (Esc)',
            size: 34,
            iconSize: 18,
            onPressed: () => _setSearchVisible(false),
          ),
        ],
      ),
    );
  }

  bool get _toolbarOccupiesTopBand =>
      !cleanReading.active &&
      toolbarVisibility.visible &&
      !layout.toolbarCollapsedToBubble &&
      (layout.toolbarDock == ToolbarDock.top ||
          (layout.toolbarDock == ToolbarDock.floating &&
              layout.toolbarFloatingY < 96));

  _PanelBox? _panelBox(BoxConstraints c, bool wide, EdgeInsets safePadding) {
    const margin = GlassTokens.margin;
    final topToolbarClearance = _toolbarOccupiesTopBand ? 64.0 : 0.0;
    final topFloor = safePadding.top + margin + topToolbarClearance;
    final bottomCeiling = c.maxHeight - safePadding.bottom - margin;
    final availHeight = math.max(
      WorkspaceBreakpoints.minFloatingHeight,
      bottomCeiling - topFloor,
    );

    if (!wide) {
      final maxW = math.max(
        WorkspaceBreakpoints.minFloatingWidth,
        c.maxWidth - margin * 2,
      );
      final width = layout.floatingWidth.clamp(
        WorkspaceBreakpoints.minFloatingWidth,
        maxW,
      );
      final maxH = math.max(
        WorkspaceBreakpoints.minFloatingHeight,
        math.min(availHeight, c.maxHeight * 0.78),
      );
      final height = layout.floatingHeight.clamp(
        WorkspaceBreakpoints.minFloatingHeight,
        maxH,
      );
      final left = layout.floatingX
          .clamp(margin, math.max(margin, c.maxWidth - width - margin))
          .toDouble();
      final top = layout.floatingY
          .clamp(topFloor, math.max(topFloor, bottomCeiling - height))
          .toDouble();
      return _PanelBox(left: left, top: top, width: width, height: height);
    }

    if (layout.collapsed) {
      final height = math.min(300.0, availHeight);
      return _PanelBox(
        left: layout.dock == PanelDock.right
            ? c.maxWidth - 56 - margin
            : margin,
        top: topFloor,
        width: 56,
        height: math.max(160.0, height),
      );
    }

    final maxW = math.max(
      WorkspaceBreakpoints.minFloatingWidth,
      math.min(WorkspaceBreakpoints.maxFloatingWidth, c.maxWidth - margin * 2),
    );
    final width = layout.floatingWidth.clamp(
      WorkspaceBreakpoints.minFloatingWidth,
      maxW,
    );
    final height = layout.floatingHeight.clamp(
      WorkspaceBreakpoints.minFloatingHeight,
      availHeight,
    );

    final left = layout.floatingX
        .clamp(margin, math.max(margin, c.maxWidth - width - margin))
        .toDouble();
    final top = layout.floatingY
        .clamp(topFloor, math.max(topFloor, bottomCeiling - height))
        .toDouble();
    return _PanelBox(left: left, top: top, width: width, height: height);
  }

  Widget _bookmarkPanel(
    _PanelBox box,
    BoxConstraints constraints,
    EdgeInsets safePadding,
  ) {
    final compact = !WorkspaceBreakpoints.isWide(constraints.maxWidth);
    return BookmarkPanel(
      key: ValueKey('outline-${documentId ?? name}'),
      outline: outline,
      bookmarkTree: _bookmarkTree,
      currentPage: page,
      pageCount: count,
      busy: busy,
      dirty: hasPendingBookmarkEdits,
      floating: box.width > 60,
      compact: compact,
      width: box.width,
      dock: PanelDock.floating,
      collapsed: layout.collapsed,
      fontScale: layout.bookmarkFontScale,
      destinationOverrides: _bookmarkOverrides,
      initialScrollOffset: layout.bookmarkScrollOffset,
      onScrollOffsetChanged: (offset) {
        layout = layout.copyWith(bookmarkScrollOffset: offset);
        unawaited(_persistLayout());
      },
      initialTreeState: _savedBookmarkTreeState,
      onTreeStateChanged: (state) => unawaited(_saveBookmarkTreeState(state)),
      onFontScaleChanged: (next) =>
          unawaited(_setLayout(layout.copyWith(bookmarkFontScale: next))),
      onPointerEnter: bookmarkAutoHide.onPointerEnter,
      onPointerExit: bookmarkAutoHide.onPointerExit,
      onInteraction: bookmarkAutoHide.onPanelInteraction,
      onMoveBookmarks: _moveBookmarks,
      onStructuralAction: _applyStructuralBookmarkAction,
      dragAndDropEnabled: _bookmarkDragEnabled,
      onToggleDragAndDrop: (next) => unawaited(_setBookmarkDragEnabled(next)),
      canUndoMove: _bookmarkUndoStack.isNotEmpty,
      canRedoMove: _bookmarkRedoStack.isNotEmpty,
      onUndoMove: _undoBookmarkMove,
      onRedoMove: _redoBookmarkMove,
      selectedIds: _selectedBookmarkIds,
      onSelectionChanged: (next) => setState(() => _selectedBookmarkIds = next),
      cutIds: _cutBookmarkIds,
      onCutIdsChanged: (next) => setState(() => _cutBookmarkIds = next),
      onInvalidMoveFeedback: notice,
      onNavigate: openOutline,
      onCommand: (action, path, title, stableId) =>
          editOutline(action, path: path, initial: title, stableId: stableId),
      onAdd: () => editOutline('add'),
      onClose: () async => _collapseBookmarkPanelToBubble(),
      onDock: (dock) => _setLayout(layout.copyWith(dock: dock)),
      onToggleCollapse: () =>
          _setLayout(layout.copyWith(collapsed: !layout.collapsed)),
      onMove: (delta) => _dragPanel(
        delta,
        constraints.biggest,
        box.width,
        box.height,
        safePadding,
      ),
      onMoveEnd: () => unawaited(_persistLayout()),
      onResizeEdge: (edge, delta) =>
          _resizePanelEdge(edge, delta, constraints.biggest, safePadding, box),
      onResizeEnd: () => unawaited(_persistLayout()),
    );
  }

  Widget _readerBody(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = WorkspaceBreakpoints.isWide(constraints.maxWidth);
        final bubbleSize = wide
            ? GlassTokens.bubbleSize
            : GlassTokens.touchBubbleSize;
        final box = _panelBox(constraints, wide, safePadding);
        final inCleanReading = cleanReading.active;
        final toolbarVisible = !inCleanReading && toolbarVisibility.visible;
        final toolbarExpanded =
            toolbarVisible &&
            !layout.toolbarCollapsedToBubble &&
            !searchVisible;
        final toolbarBubbleVisible =
            toolbarVisible && layout.toolbarCollapsedToBubble && !searchVisible;
        final bookmarkOpen = !inCleanReading && panelVisible && box != null;
        final bookmarkBubbleVisible = !inCleanReading && !panelVisible;

        final currentPageBookmarked =
            _findOutlinePathForPage(outline, page) != null ||
            _bookmarkOverrides.values.contains(page);

        final toolbarWidget = UnifiedReadingToolbar(
          wide: wide,
          dock: layout.toolbarDock,
          documentName: name,
          page: page,
          pageCount: count,
          zoomPercent: _zoomPercent,
          canGoBack: history.back.isNotEmpty,
          canGoForward: history.forward.isNotEmpty,
          hasStagedBookmarkEdits: hasPendingBookmarkEdits,
          currentPageBookmarked: currentPageBookmarked,
          panelVisible: panelVisible,
          searchVisible: searchVisible,
          markupActive: markupController.active,
          hasMarkupShapes: markupController.hasShapes,
          immersive: immersive,
          busy: busy,
          viewMode: viewMode,
          singlePage: singlePage,
          rotationQuarterTurns: rotationQuarterTurns,
          glassMode: glassMode,
          isDarkTheme: isDarkTheme,
          toolbarAutoHideEnabled: toolbarVisibility.autoHideEnabled,
          bookmarkAutoHideEnabled: bookmarkAutoHide.autoHideEnabled,
          onBack: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(navigateBack());
          },
          onForward: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(navigateForward());
          },
          onPreviousPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(goTo(page - 1));
          },
          onNextPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(goTo(page + 1));
          },
          onJumpToPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(jumpToPage());
          },
          onZoomOut: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_zoom(false));
          },
          onZoomIn: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_zoom(true));
          },
          onResetZoom: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_resetZoom());
          },
          onSetViewMode: (mode) {
            toolbarVisibility.onToolbarInteraction();
            unawaited(setViewMode(mode));
          },
          onToggleSinglePage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(togglePaging());
          },
          onRotateCw: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(rotateClockwise());
          },
          onRotateCcw: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(rotateCounterclockwise());
          },
          onResetRotation: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(resetRotation());
          },
          onToggleBookmarkCurrentPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_toggleBookmarkCurrentPage());
          },
          onToggleBookmarkPanel: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(togglePanel());
          },
          onToggleSearch: () {
            toolbarVisibility.onToolbarInteraction();
            _setSearchVisible(!searchVisible);
          },
          onToggleMarkup: () {
            toolbarVisibility.onToolbarInteraction();
            markupController.toggleActive();
          },
          onExportMarkupPdf: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(exportMarkupPdf());
          },
          onSaveAction: (value) async {
            toolbarVisibility.onToolbarInteraction();
            switch (value) {
              case 'save':
                await saveInPlace();
              case 'saveAs':
                if (Platform.isAndroid) {
                  await saveAndroidAs();
                } else {
                  await saveWindowsAs();
                }
              case 'copy':
                await saveCopy();
            }
          },
          onToggleImmersive: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(toggleImmersive());
          },
          onToggleTheme: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_toggleLightDarkTheme());
          },
          onToggleGlass: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(
              _setGlass(
                glassMode == GlassMode.blur ? GlassMode.solid : GlassMode.blur,
              ),
            );
          },
          onOpenToolbarAutoHideSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showAutoHideSettingsDialog());
          },
          onOpenBookmarkAutoHideSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showBookmarkAutoHideSettingsDialog());
          },
          onSetToolbarDock: (dock) {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_setLayout(layout.copyWith(toolbarDock: dock)));
          },
          onCollapseToBubble: () {
            unawaited(
              _setLayout(layout.copyWith(toolbarCollapsedToBubble: true)),
            );
          },
          onHideToolbar: toolbarVisibility.hide,
          onDragStart: () =>
              _startToolbarDrag(constraints.biggest, safePadding),
          onDragUpdate: (delta) =>
              _dragToolbar(delta, constraints.biggest, safePadding),
          onDragEnd: () => _endToolbarDrag(constraints.biggest, safePadding),
          explorerVisible: _explorerVisible,
          filterActive: !_readingFilters.isDefault,
          readOnly: _activeReadOnly,
          onToggleExplorer: () {
            toolbarVisibility.onToolbarInteraction();
            setState(() => _explorerVisible = !_explorerVisible);
          },
          onOpenReadingFilters: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showReadingFiltersDialog());
          },
          onShowDocumentInfo: () {
            toolbarVisibility.onToolbarInteraction();
            _snapshotCurrentIntoSession();
            final session = _activeSession;
            if (session != null) {
              unawaited(showDocumentInfoDialog(context, session));
            }
          },
          onOpenNotificationHistory: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showNotificationHistoryDialog(context, _notifications));
          },
          onOpenSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showSettings());
          },
          onMenuOpened: () => toolbarVisibility.setMenuOpen(true),
          onMenuClosed: () => toolbarVisibility.setMenuOpen(false),
          onScrollInteraction: toolbarVisibility.onToolbarInteraction,
          onShowAbout: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showAboutReadora());
          },
          onCloseDocument: () => unawaited(closeDocument()),
        );

        Widget positionedToolbar() {
          final maxW = math.max(
            200.0,
            constraints.maxWidth - GlassTokens.margin * 2,
          );
          final maxH = math.max(
            200.0,
            constraints.maxHeight -
                safePadding.top -
                safePadding.bottom -
                GlassTokens.margin * 2,
          );

          Widget wrapped = ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
            child: toolbarWidget,
          );
          if (!Platform.isAndroid) {
            wrapped = MouseRegion(
              opaque: false,
              onEnter: (_) => toolbarVisibility.onEdgeHoverEnter(),
              onExit: (_) => toolbarVisibility.onToolbarMouseExit(),
              child: wrapped,
            );
          }

          final animated = IgnorePointer(
            ignoring: !toolbarExpanded,
            child: AnimatedOpacity(
              opacity: toolbarExpanded ? 1 : 0,
              duration: GlassTokens.reveal,
              curve: Curves.easeOut,
              child: wrapped,
            ),
          );

          switch (layout.toolbarDock) {
            case ToolbarDock.top:
              return Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: safePadding.top + 8,
                child: Center(child: animated),
              );
            case ToolbarDock.bottom:
              return Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                bottom: safePadding.bottom + 10,
                child: Center(child: animated),
              );
            case ToolbarDock.left:
              return Positioned(
                left: GlassTokens.margin,
                top: safePadding.top + GlassTokens.margin,
                bottom: safePadding.bottom + GlassTokens.margin,
                child: Center(child: animated),
              );
            case ToolbarDock.right:
              return Positioned(
                right: GlassTokens.margin,
                top: safePadding.top + GlassTokens.margin,
                bottom: safePadding.bottom + GlassTokens.margin,
                child: Center(child: animated),
              );
            case ToolbarDock.floating:
              final top = layout.toolbarFloatingY
                  .clamp(
                    safePadding.top + GlassTokens.margin,
                    math.max(
                      safePadding.top + GlassTokens.margin,
                      constraints.maxHeight - safePadding.bottom - 64,
                    ),
                  )
                  .toDouble();
              if (!wide) {
                return Positioned(
                  left: GlassTokens.margin,
                  right: GlassTokens.margin,
                  top: top,
                  child: Center(child: animated),
                );
              }
              final minRightSpace = math.min(280.0, maxW * 0.45);
              final left = layout.toolbarFloatingX
                  .clamp(
                    GlassTokens.margin,
                    math.max(
                      GlassTokens.margin,
                      constraints.maxWidth - minRightSpace,
                    ),
                  )
                  .toDouble();
              return Positioned(
                left: left,
                right: GlassTokens.margin,
                top: top,
                child: Align(alignment: Alignment.topLeft, child: animated),
              );
          }
        }

        Widget buildWindowsEdgeHoverReveal() {
          void enter(_) => toolbarVisibility.onEdgeHoverEnter();
          switch (layout.toolbarDock) {
            case ToolbarDock.bottom:
              return Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.left:
              return Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.right:
              return Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.top:
            case ToolbarDock.floating:
              return Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
          }
        }

        Widget buildRevealTarget() {
          final handle = TopToolbarRevealTarget(
            autoHideEnabled: toolbarVisibility.autoHideEnabled,
            verticalBar: layout.toolbarDock.isVertical,
            onTap: () {
              if (layout.toolbarCollapsedToBubble &&
                  !toolbarVisibility.visible) {
                toolbarVisibility.reveal();
              } else {
                toolbarVisibility.toggleManualVisibility();
              }
            },
            onDisableAutoHide: () {
              unawaited(
                _saveToolbarSettings(false, toolbarVisibility.autoHideDelay),
              );
              toolbarVisibility.reveal();
              notice('Toolbar auto-hide turned off.');
            },
            onOpenSettings: () {
              toolbarVisibility.reveal();
              unawaited(showSettings());
            },
          );
          switch (layout.toolbarDock) {
            case ToolbarDock.bottom:
              return Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: handle,
                  ),
                ),
              );
            case ToolbarDock.left:
              return Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: SafeArea(
                  right: false,
                  child: Align(alignment: Alignment.centerLeft, child: handle),
                ),
              );
            case ToolbarDock.right:
              return Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: SafeArea(
                  left: false,
                  child: Align(alignment: Alignment.centerRight, child: handle),
                ),
              );
            case ToolbarDock.top:
            case ToolbarDock.floating:
              return Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Align(alignment: Alignment.topCenter, child: handle),
                ),
              );
          }
        }

        // Compute clamped independent bubble coordinates + visual collision avoidance.
        final toolbarBubblePos = FloatingGeometry.clampBubble(
          x: layout.toolbarBubbleX,
          y: layout.toolbarBubbleY,
          viewportWidth: constraints.maxWidth,
          viewportHeight: constraints.maxHeight,
          bubbleSize: bubbleSize,
          safeTop: safePadding.top,
          safeBottom: safePadding.bottom,
        );
        final rawBookmarkBubblePos = FloatingGeometry.clampBubble(
          x: layout.bookmarkBubbleX,
          y: layout.bookmarkBubbleY,
          viewportWidth: constraints.maxWidth,
          viewportHeight: constraints.maxHeight,
          bubbleSize: bubbleSize,
          safeTop: safePadding.top,
          safeBottom: safePadding.bottom,
        );
        final bookmarkBubblePos = toolbarBubbleVisible
            ? FloatingGeometry.avoidBubbleOverlap(
                primary: toolbarBubblePos,
                secondary: rawBookmarkBubblePos,
                viewportHeight: constraints.maxHeight,
                bubbleSize: bubbleSize,
                safeTop: safePadding.top,
                safeBottom: safePadding.bottom,
              )
            : rawBookmarkBubblePos;

        return Stack(
          children: [
            // Rotates ONLY the PDF display; application chrome stays upright.
            Positioned.fill(
              child: RotatedBox(
                quarterTurns: rotationQuarterTurns,
                child: _buildViewer(context),
              ),
            ),

            // Outside-click dismissal barrier when floating bookmark panel is open.
            if (bookmarkOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _collapseBookmarkPanelToBubble,
                ),
              ),

            // Floating resizable bookmark panel.
            if (bookmarkOpen)
              Positioned(
                left: box.left,
                top: box.top,
                width: box.width,
                height: box.height,
                child: _bookmarkPanel(box, constraints, safePadding),
              ),

            // Independent floating Bookmark Bubble (when panel is collapsed/closed).
            if (bookmarkBubbleVisible)
              Positioned(
                left: bookmarkBubblePos.x,
                top: bookmarkBubblePos.y,
                child: GestureDetector(
                  onPanUpdate: (details) => _dragBookmarkBubble(
                    details.delta,
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  onPanEnd: (_) => _endBookmarkBubbleDrag(
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  child: GlassBubble(
                    icon: Icons.bookmarks_outlined,
                    tooltip: Platform.isAndroid
                        ? 'Open bookmarks · Drag to move'
                        : 'Open bookmarks (Shift+B) · Drag to move',
                    size: bubbleSize,
                    showIndicatorDot: outline.isNotEmpty,
                    onTap: _openBookmarkPanelFromBubble,
                  ),
                ),
              ),

            // Windows dock-edge hover reveal zone when toolbar is auto-hidden.
            if (!Platform.isAndroid &&
                !inCleanReading &&
                !toolbarVisibility.visible &&
                !searchVisible)
              buildWindowsEdgeHoverReveal(),

            // Single movable, dockable, floating reading toolbar.
            positionedToolbar(),

            // Multi-document Tab Bar / Android Switcher Pill (Tab Mode).
            if (!inCleanReading &&
                _sessions.isNotEmpty &&
                (_sessions.length > 1 ||
                    (Platform.isWindows &&
                        _workspaceMode == WorkspaceMode.tabs)))
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                bottom:
                    safePadding.bottom +
                    (layout.toolbarDock == ToolbarDock.bottom ? 66 : 10),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(
                        constraints.maxWidth - GlassTokens.margin * 2,
                        wide ? 860 : 340,
                      ),
                    ),
                    child: DocumentTabBar(
                      sessions: _sessions,
                      activeIndex: _activeSessionIndex,
                      compact: !wide,
                      onSelect: (idx) => unawaited(_switchToTab(idx)),
                      onClose: (idx) => unawaited(_closeTab(idx)),
                      onCloseOthers: (idx) => unawaited(_closeOtherTabs(idx)),
                      onCloseAll: () => unawaited(_closeAllTabs()),
                      onReorder: _reorderTabs,
                      onNewTab: () => unawaited(open()),
                      onOpenInNewWindow: Platform.isWindows
                          ? (idx) {
                              final p = _sessions[idx].localPath;
                              if (p != null) {
                                unawaited(_spawnNativeWindowForPath(p));
                              }
                            }
                          : null,
                    ),
                  ),
                ),
              ),

            // Floating Mini File Explorer overlay.
            if (!inCleanReading && _explorerVisible) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => setState(() => _explorerVisible = false),
                ),
              ),
              Positioned(
                right: GlassTokens.margin,
                top: safePadding.top + (_toolbarOccupiesTopBand ? 70 : 14),
                width: math.min(
                  360,
                  constraints.maxWidth - GlassTokens.margin * 2,
                ),
                height: math.min(
                  520,
                  constraints.maxHeight -
                      safePadding.top -
                      safePadding.bottom -
                      100,
                ),
                child: MiniExplorerPanel(
                  compact: !wide,
                  initialPathOrTree: _explorerLastLocation,
                  history: _explorerHistory,
                  onHistoryChanged: (encoded) => unawaited(
                    database.setSetting('explorer_history_v2', encoded),
                  ),
                  initialSortOrder: _explorerSortOrder,
                  onSortOrderChanged: (next) {
                    _explorerSortOrder = next;
                    unawaited(
                      database.setSetting('explorer_sort', next.encode()),
                    );
                  },
                  onOpenInNewWindow: Platform.isWindows
                      ? (p) => unawaited(_spawnNativeWindowForPath(p))
                      : null,
                  onLocationChanged: (loc) {
                    _explorerLastLocation = loc;
                    unawaited(database.setSetting('explorer_last_path', loc));
                  },
                  onOpenPdf: _openFromExplorer,
                  onClose: () => setState(() => _explorerVisible = false),
                ),
              ),
            ],

            // Compact Markup Sub-Bar (attached cleanly near top/bottom when active).
            if (!inCleanReading && markupController.active && !searchVisible)
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: _toolbarOccupiesTopBand
                    ? safePadding.top + 62
                    : safePadding.top + 10,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(
                        200,
                        constraints.maxWidth - GlassTokens.margin * 2,
                      ),
                    ),
                    child: MarkupToolBar(
                      controller: markupController,
                      busy: busy,
                      onExportPdf: () => unawaited(exportMarkupPdf()),
                      onExit: () => markupController.setActive(false),
                    ),
                  ),
                ),
              ),

            // Independent floating Toolbar Bubble (when toolbar collapsed to bubble).
            if (toolbarBubbleVisible)
              Positioned(
                left: toolbarBubblePos.x,
                top: toolbarBubblePos.y,
                child: GestureDetector(
                  onPanUpdate: (details) => _dragToolbarBubble(
                    details.delta,
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  onPanEnd: (_) => _endToolbarBubbleDrag(
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  child: GlassBubble(
                    icon: Icons.tune_rounded,
                    tooltip: 'Expand reading toolbar · Drag to move',
                    size: bubbleSize,
                    active: markupController.active || hasPendingBookmarkEdits,
                    onTap: () {
                      toolbarVisibility.onToolbarInteraction();
                      unawaited(
                        _setLayout(
                          layout.copyWith(toolbarCollapsedToBubble: false),
                        ),
                      );
                    },
                  ),
                ),
              ),

            // Dedicated edge-aware reveal target when toolbar is hidden
            // (NOT shown in Android clean-reading mode).
            if (!inCleanReading && !toolbarVisibility.visible && !searchVisible)
              buildRevealTarget(),

            // Floating Liquid Glass search pill overlay.
            if (!inCleanReading && searchVisible)
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: _searchOverlay(context),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _handleSystemBack(bool didPop, Object? result) async {
    if (didPop) return;
    if (cleanReading.active) {
      await _exitCleanReading();
      return;
    }
    if (_explorerVisible) {
      setState(() => _explorerVisible = false);
      return;
    }
    if (searchVisible) {
      _setSearchVisible(false);
      return;
    }
    if (markupController.active) {
      markupController.setActive(false);
      return;
    }
    if (immersive) {
      await toggleImmersive();
      return;
    }
    if (panelVisible && hasDocument) {
      _collapseBookmarkPanelToBubble();
      return;
    }
    if (stagedBytes == null && _pendingOutlineMoves.isEmpty) return;
    if (!await _resolveUnsavedChanges() || !mounted) return;
    if (mounted) {
      final previousPosition = currentDestination();
      setState(() {
        _pendingRestore = previousPosition;
        _openingViewer = true;
        stagedBytes = null;
        _clearPendingOutlineReorg();
        revision++;
        outline = [];
      });
      notice('Unsaved bookmark changes discarded.');
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final action = ReaderShortcuts.resolve(event, readerOpen: hasDocument);
    if (action == null) return KeyEventResult.ignored;

    switch (action) {
      case ReaderShortcutAction.openFile:
        unawaited(open());
      case ReaderShortcutAction.save:
        if (hasPendingBookmarkEdits) unawaited(saveInPlace());
      case ReaderShortcutAction.saveCopy:
        if (hasPendingBookmarkEdits) {
          unawaited(Platform.isWindows ? saveWindowsAs() : saveCopy());
        }
      case ReaderShortcutAction.toggleBookmarkCurrentPage:
        unawaited(_toggleBookmarkCurrentPage());
      case ReaderShortcutAction.toggleBookmarkPanel:
        unawaited(togglePanel());
      case ReaderShortcutAction.openSearch:
        _setSearchVisible(true);
      case ReaderShortcutAction.toggleMarkup:
        markupController.toggleActive();
      case ReaderShortcutAction.zoomIn:
        unawaited(_zoom(true));
      case ReaderShortcutAction.zoomOut:
        unawaited(_zoom(false));
      case ReaderShortcutAction.resetZoom:
        unawaited(_resetZoom());
      case ReaderShortcutAction.previousPage:
        if (page > 1) unawaited(goTo(page - 1));
      case ReaderShortcutAction.nextPage:
        if (page < count) unawaited(goTo(page + 1));
      case ReaderShortcutAction.firstPage:
        if (count > 0) unawaited(goTo(1));
      case ReaderShortcutAction.lastPage:
        if (count > 0) unawaited(goTo(count));
      case ReaderShortcutAction.escape:
        _onEscape();
      case ReaderShortcutAction.rotateClockwise:
        unawaited(rotateClockwise());
      case ReaderShortcutAction.rotateCounterclockwise:
        unawaited(rotateCounterclockwise());
      case ReaderShortcutAction.toggleFullScreen:
        unawaited(toggleImmersive());
      case ReaderShortcutAction.undoMarkup:
        if (markupController.active && markupController.canUndo) {
          markupController.undo();
        } else if (panelVisible && _bookmarkUndoStack.isNotEmpty) {
          _undoBookmarkMove();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.redoMarkup:
        if (markupController.active && markupController.canRedo) {
          markupController.redo();
        } else if (panelVisible && _bookmarkRedoStack.isNotEmpty) {
          _redoBookmarkMove();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.deleteSelectedMarkup:
        if (markupController.active && markupController.selectedId != null) {
          markupController.deleteSelected();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.cutBookmark:
        if (panelVisible && _selectedBookmarkIds.isNotEmpty) {
          _cutSelectedBookmarks();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.pasteBookmark:
        if (panelVisible && _cutBookmarkIds.isNotEmpty) {
          unawaited(_pasteCutBookmarks());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.historyBack:
        if (history.canGoBack) {
          unawaited(navigateBack());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.historyForward:
        if (history.canGoForward) {
          unawaited(navigateForward());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.openSettings:
        unawaited(showSettings());
      case ReaderShortcutAction.toggleToolbar:
        if (!hasDocument) return KeyEventResult.ignored;
        if (layout.toolbarCollapsedToBubble) {
          unawaited(
            _setLayout(layout.copyWith(toolbarCollapsedToBubble: false)),
          );
          toolbarVisibility.reveal();
        } else {
          toolbarVisibility.toggleManualVisibility();
        }
    }
    return KeyEventResult.handled;
  }

  PreferredSizeWidget _libraryAppBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppBar(
      title: const ReadoraWordmark(
        iconSize: 28,
        fontSize: 18,
        showSubtitle: true,
      ),
      actions: [
        GlassIconButton(
          tooltip: 'Mini Explorer (browse folders)',
          selected: _explorerVisible,
          onPressed: () => setState(() => _explorerVisible = !_explorerVisible),
          icon: Icons.folder_outlined,
        ),
        GlassIconButton(
          tooltip: 'Notifications',
          onPressed: () =>
              unawaited(showNotificationHistoryDialog(context, _notifications)),
          icon: Icons.notifications_outlined,
        ),
        GlassIconButton(
          tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          onPressed: () => unawaited(_toggleLightDarkTheme()),
          icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        ),
        GlassIconButton(
          tooltip: 'Settings',
          onPressed: showSettings,
          icon: Icons.tune,
        ),
        GlassIconButton(
          tooltip: 'Open PDF',
          onPressed: open,
          icon: Icons.folder_open_outlined,
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _libraryBody(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        libraryLoading
            ? const Center(child: CircularProgressIndicator())
            : LibraryPanel(
                documents: libraryRows,
                onOpen: openFromLibrary,
                onTogglePin: togglePin,
                onRemove: removeFromLibrary,
                onRelink: relinkFromLibrary,
                onOpenPicker: open,
              ),
        if (_explorerVisible) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _explorerVisible = false),
            ),
          ),
          Positioned(
            right: 12,
            top: 8,
            bottom: 12,
            width: math.min(360, MediaQuery.sizeOf(context).width - 24),
            child: MiniExplorerPanel(
              compact: !WorkspaceBreakpoints.isWide(
                MediaQuery.sizeOf(context).width,
              ),
              initialPathOrTree: _explorerLastLocation,
              history: _explorerHistory,
              onHistoryChanged: (encoded) => unawaited(
                database.setSetting('explorer_history_v2', encoded),
              ),
              initialSortOrder: _explorerSortOrder,
              onSortOrderChanged: (next) {
                _explorerSortOrder = next;
                unawaited(database.setSetting('explorer_sort', next.encode()));
              },
              onOpenInNewWindow: Platform.isWindows
                  ? (p) => unawaited(_spawnNativeWindowForPath(p))
                  : null,
              onLocationChanged: (loc) {
                _explorerLastLocation = loc;
                unawaited(database.setSetting('explorer_last_path', loc));
              },
              onOpenPdf: _openFromExplorer,
              onClose: () => setState(() => _explorerVisible = false),
            ),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final readerOpen = hasDocument;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safePadding = MediaQuery.paddingOf(context);
    final overlayStyle =
        (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Focus(
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: PopScope<Object?>(
          canPop:
              !hasPendingBookmarkEdits &&
              !_explorerVisible &&
              !cleanReading.active &&
              !searchVisible &&
              !markupController.active &&
              !immersive &&
              (!hasDocument || !panelVisible),
          onPopInvokedWithResult: _handleSystemBack,
          child: GlassScope(
            mode: glassMode,
            child: Scaffold(
              key: scaffoldKey,
              backgroundColor: _canvasColor(context),
              appBar: readerOpen ? null : _libraryAppBar(context),
              body: Stack(
                children: [
                  Positioned.fill(
                    child: readerOpen
                        ? _readerBody(context)
                        : _libraryBody(context),
                  ),
                  if (!cleanReading.active)
                    Positioned(
                      left: 16,
                      right: 16,
                      top: readerOpen
                          ? safePadding.top +
                                (_toolbarOccupiesTopBand ? 68 : 12)
                          : safePadding.top + 58,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ReadoraNotificationCapsule(
                          center: _notifications,
                          onOpenHistory: () => unawaited(
                            showNotificationHistoryDialog(
                              context,
                              _notifications,
                            ),
                          ),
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

class _PanelBox {
  const _PanelBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;
}

class _BookmarkHistoryEntry {
  const _BookmarkHistoryEntry({
    required this.tree,
    required this.pendingMoves,
    required this.pendingDestinationEdits,
    required this.bookmarkOverrides,
  });

  final List<BookmarkMoveNode<PdfOutlineNode>> tree;
  final List<OutlineMoveStep> pendingMoves;
  final Map<String, ({List<int> path, int page, String title})>
  pendingDestinationEdits;
  final Map<String, int> bookmarkOverrides;
}
