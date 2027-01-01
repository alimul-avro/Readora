import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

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
import 'bookmarks/bookmark_text.dart';
import 'bookmarks/contents_finder.dart';
import 'bookmarks/heading_finder.dart';
import 'bookmarks/outline_change.dart';
import 'bookmarks/outline_diff.dart';
import 'bookmarks/pdf_append.dart';
import 'bookmarks/pdf_form.dart';
import 'bookmarks/pdf_pages.dart';
import 'bookmarks/pdf_password.dart';
import 'bookmarks/safe_copy.dart';
import 'core/app_lock.dart';
import 'core/app_lock_settings.dart';
import 'core/app_version.dart';
import 'core/services/app_updater.dart';
import 'core/services/update_widgets.dart';
import 'explorer/explorer_service.dart';
import 'explorer/mini_explorer.dart';
import 'library/covers.dart';
import 'library/library_panel.dart';
import 'library/library_search.dart';
import 'markup/markup_controller.dart';
import 'markup/markup_exporter.dart';
import 'markup/markup_models.dart';
import 'markup/markup_overlay.dart';
import 'markup/markup_painter.dart';
import 'markup/text_marks.dart';
import 'navigation/reading_history.dart';
import 'notifications/notification_capsule.dart';
import 'notifications/notification_center.dart';
import 'platform/document_activation.dart';
import 'platform/windows_print.dart';
import 'reader/auto_scroll.dart';
import 'reader/bookmark_panel.dart';
import 'reader/bookmark_tree_state.dart';
import 'reader/crop_margins.dart';
import 'reader/document_info_dialog.dart';
import 'reader/immersive.dart';
import 'reader/document_view.dart';
import 'reader/form_dialog.dart';
import 'reader/merge_dialog.dart';
import 'reader/organize_pages.dart';
import 'reader/page_reading.dart';
import 'reader/read_aloud.dart';
import 'reader/text_view.dart';
import 'reader/page_thumbnails.dart';
import 'reader/shortcut_settings.dart';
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

part 'reader/reader_tools.dart';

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
  late final AppLock lock = AppLock(
    read: database.setting,
    write: database.setSetting,
  );
  ThemeMode themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    unawaited(lock.load());
    _loadTheme();
    if (_isFirstWindow) unawaited(_keepOldUpdateChoice());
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

  bool get _isFirstWindow => !(widget.initialLaunch?.newWindow ?? false);

  /// Versions before 1.2 kept the update switch in the database.
  Future<void> _keepOldUpdateChoice() async {
    const key = 'github_auto_update_enabled';
    try {
      if (await database.setting(key) != 'false') return;
      await AppUpdater.instance.setAuto(false);
      await database.setSetting(key, '');
    } catch (_) {
      // The switch is then on, but nothing goes online without an answer.
    }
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
    lock.dispose();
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
        lock: lock,
      ),
      builder: (context, child) => UpdateGate(
        active: _isFirstWindow,
        beforeRestart: database.close,
        child: AppLockGate(lock: lock, child: child ?? const SizedBox.shrink()),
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
    this.lock,
  });

  final AppLock? lock;
  final ReaderDatabase database;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode) onThemeChanged;
  final ParsedLaunchArgs? initialLaunch;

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
  bool _restoringTabs = false;

  /// The titles and the nesting of the bookmarks in the saved PDF, as the viewer reads them.
  List<Object?>? _savedShape;

  /// The bookmarks in the PDF, with the ids of those on screen. Null until they are loaded.
  List<BookmarkNode>? _savedTree;

  /// Highlights, underlines and notes, and those that the next save removes from the PDF.
  List<TextMark> _marks = [];
  List<TextMark> _removedMarks = [];

  /// Changes go into the PDF by themselves, unless that is switched off or failed for this PDF.
  bool _autoSave = true;
  bool _autoSaveFailed = false;
  Timer? _autoSaveTimer;
  Future<bool>? _saving;

  /// Passwords of PDFs that are open or were open. Only in memory.
  final Map<String, String> _passwords = <String, String>{};
  String get _password => _passwords[documentId ?? name] ?? '';

  /// The viewer is gone for a moment, so that Windows lets the PDF be replaced.
  bool _viewerClosed = false;

  /// What part of the pages is shown, while margins are cropped.
  ContentWidth? _crop;
  bool _autoScrolling = false;
  double _autoScrollSpeed = AutoScrollBar.defaultSpeed;
  bool _keepScreenOn = false;

  /// The voice, while it reads.
  ReadAloud? _readAloud;
  double _readingRate = 1;
  double _textSize = TextView.defaultSize;
  int _highlightColor = MarkKind.highlight.color;

  /// The fields of the form in this PDF.
  List<FormEntry> _form = const [];
  bool _viewLocked = false;
  bool _showTimeLeft = true;
  final ReadingPace _pace = ReadingPace();
  final Stopwatch _pageWatch = Stopwatch();
  final Covers _covers = Covers();
  bool _screenKeptOn = false;

  /// The viewer as built last, and what it was built for. While that stays the same, a rebuild of
  /// the screen leaves the PDF alone.
  Widget? _viewer;
  Object? _viewerFor;
  bool _closing = false;
  ReaderViewMode viewMode = ReaderViewMode.fitWidth;
  bool singlePage = false;
  int rotationQuarterTurns = 0;
  final ValueNotifier<int> _shownZoom = ValueNotifier<int>(100);
  int get _zoomPercent => _shownZoom.value;
  set _zoomPercent(int value) => _shownZoom.value = value;

  /// Persisted bookmark destination overrides (`stableBookmarkId -> oneBasedPage`).
  Map<String, int> _bookmarkOverrides = <String, int>{};

  /// Lightweight metadata for destination overrides pending explicit PDF embed.
  final Map<String, ({List<int> path, int page, String title})>
  _pendingDestinationEdits =
      <String, ({List<int> path, int page, String title})>{};

  /// Session-stable hierarchical bookmark tree for drag-and-drop reorganization.
  List<BookmarkMoveNode<PdfOutlineNode>> _bookmarkTree = const [];

  /// Bookmark changes that the next save writes into the PDF, in order.
  final List<OutlineStep> _pendingOutlineSteps = <OutlineStep>[];

  /// Lightweight structural undo/redo stacks for bookmark reorganization.
  final List<BookmarkHistoryEntry> _bookmarkUndoStack =
      <BookmarkHistoryEntry>[];
  final List<BookmarkHistoryEntry> _bookmarkRedoStack =
      <BookmarkHistoryEntry>[];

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

  /// The filters that were chosen last, for PDFs that have none of their own.
  ReadingFilterSettings _lastFilters = const ReadingFilterSettings();
  bool _ownFilters = false;
  bool _twoPages = false;
  bool _volumeKeys = false;
  (String, String)? _storedView;
  bool _explorerVisible = false;
  String? _explorerLastLocation;
  final ExplorerHistory _explorerHistory = ExplorerHistory();
  ExplorerSortOrder _explorerSortOrder = const ExplorerSortOrder();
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

  bool get _bookmarksPending =>
      _pendingDestinationEdits.isNotEmpty || _pendingOutlineSteps.isNotEmpty;

  bool get _marksPending =>
      _removedMarks.isNotEmpty || _marks.any((mark) => !mark.stored);

  /// Changes of bookmarks or marks that the PDF doesn't have yet.
  bool get hasPendingBookmarkEdits => _bookmarksPending || _marksPending;

  bool get _savesByItself =>
      _autoSave &&
      !_autoSaveFailed &&
      !_activeReadOnly &&
      localPath != null &&
      sourceDigest != null;

  /// Whether the user has to save. While Readora does that itself, it isn't worth a button.
  bool get _needsSaving => hasPendingBookmarkEdits && !_savesByItself;

  /// For the tools in another file, which can't call [setState].
  void _update(VoidCallback change) => setState(change);

  void _clearPendingOutlineReorg() {
    _stopReading();
    _form = const [];
    _bookmarkTree = const [];
    _savedTree = null;
    _marks = [];
    _removedMarks = [];
    _autoSaveTimer?.cancel();
    _autoSaveFailed = false;
    _crop = null;
    _autoScrolling = false;
    _pendingOutlineSteps.clear();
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
      final autoSaveRaw = await database.setting('auto_save');
      final screenRaw = await database.setting('keep_screen_on');
      final volumeRaw = await database.setting('volume_keys');
      final textSize = double.tryParse(
        await database.setting('text_view_size') ?? '',
      );
      final readingRate = double.tryParse(
        await database.setting('read_aloud_rate') ?? '',
      );
      final highlightColor = int.tryParse(
        await database.setting('highlight_color') ?? '',
      );
      final pace = double.tryParse(
        await database.setting('reading_pace') ?? '',
      );
      final timeLeftRaw = await database.setting('time_left');
      ReaderShortcuts.restore(await database.setting('shortcuts'));
      final speed = double.tryParse(
        await database.setting('auto_scroll_speed') ?? '',
      );
      if (!mounted) return;
      final bright =
          double.tryParse(brightRaw ?? '') ??
          ReadingFilterSettings.defaultBrightness;
      _explorerHistory.restoreFromEncoded(explorerHistoryRaw);
      setState(() {
        _workspaceMode = Platform.isWindows
            ? WorkspaceMode.fromName(modeRaw)
            : WorkspaceMode.tabs;
        _lastFilters = ReadingFilterSettings(
          brightness: bright.clamp(
            ReadingFilterSettings.minBrightness,
            ReadingFilterSettings.maxBrightness,
          ),
          filter: PdfReadingFilter.fromName(filterRaw),
        );
        if (!_ownFilters) _readingFilters = _lastFilters;
        _volumeKeys = volumeRaw == 'true';
        _explorerLastLocation = explorerRaw;
        _explorerSortOrder = ExplorerSortOrder.decode(explorerSortRaw);
        _autoSave = autoSaveRaw != 'false';
        _keepScreenOn = screenRaw == 'true';
        _showTimeLeft = timeLeftRaw != 'false';
        _pace.seconds ??= pace;
        if (highlightColors.containsKey(highlightColor)) {
          _highlightColor = highlightColor!;
        }
        if (textSize != null) {
          _textSize = textSize.clamp(TextView.minSize, TextView.maxSize);
        }
        if (readingRate != null) {
          _readingRate = readingRate.clamp(
            ReadAloud.minRate,
            ReadAloud.maxRate,
          );
        }
        if (speed != null) {
          _autoScrollSpeed = speed.clamp(
            AutoScrollBar.minSpeed,
            AutoScrollBar.maxSpeed,
          );
        }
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
    setState(() {
      _readingFilters = next;
      _lastFilters = next;
      _ownFilters = hasDocument;
    });
    unawaited(_persistView());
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
    // Only the tab in front is loaded, not each tab on the way to it.
    _restoringTabs = true;
    try {
      await _restoreWorkspaceTabs();
    } finally {
      _restoringTabs = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _restoreWorkspaceTabs() async {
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
    _viewer = null;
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
    await _settleSaves();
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
    if (!controller.isReady || _openingViewer) {
      return _pendingRestore ??
          ReadingDestination(page: page, x: 0, y: 0, zoom: 1);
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
      _zoomPercent = nextZoom;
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

  DocumentView get _view => DocumentView(
    filters: _ownFilters ? _readingFilters : null,
    twoPages: _twoPages,
    crop: _crop,
  );

  void _showView(DocumentView view) {
    _ownFilters = view.filters != null;
    _readingFilters = view.filters ?? _lastFilters;
    _twoPages = view.twoPages;
    _crop = view.crop;
  }

  Future<void> _persistView() async {
    final id = documentId;
    if (id == null) return;
    final view = (id, _view.encode());
    if (view == _storedView) return;
    _storedView = view;
    try {
      await database.setSetting(DocumentView.settingKey(id), view.$2);
    } catch (_) {
      _storedView = null;
    }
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
      await _persistView();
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
    _viewer = null;
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Time away from the page isn't reading.
    if (state == AppLifecycleState.hidden) _pageWatch.stop();
    if (state == AppLifecycleState.resumed) _pageWatch.start();
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveTimer?.cancel();
      unawaited(_settleSaves());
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
    _stopReading();
    _covers.dispose();
    _notifications.dispose();
    for (final session in _sessions) {
      session.dispose(releaseAndroidCache: false);
    }
    searcher.removeListener(_searchUpdated);
    searcher.dispose();
    _saveTimer?.cancel();
    _autoSaveTimer?.cancel();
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
    _shownZoom.dispose();
    unawaited(_persistState());
    unawaited(_persistMarkup());
    super.dispose();
  }

  Uint8List? bytes;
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
      ..page = page
      ..count = count
      ..zoomPercent = _zoomPercent
      ..viewMode = viewMode
      ..singlePage = singlePage
      ..view = _view
      ..rotationQuarterTurns = rotationQuarterTurns
      ..readOnly = _activeReadOnly
      ..openDurationMs = _lastOpenDurationMs
      ..pendingRestore = currentDestination()
      ..outline = List<PdfOutlineNode>.of(outline)
      ..bookmarkTree = _bookmarkTree
      ..savedTree = _savedTree
      ..marks = _marks
      ..removedMarks = _removedMarks
      ..savedBookmarkTreeState = _savedBookmarkTreeState
      ..bookmarkOverrides = Map<String, int>.of(_bookmarkOverrides)
      ..selectedBookmarkIds = Set<String>.of(_selectedBookmarkIds)
      ..cutBookmarkIds = List<String>.of(_cutBookmarkIds)
      ..lastActiveAt = DateTime.now();

    active.pendingOutlineSteps
      ..clear()
      ..addAll(_pendingOutlineSteps);
    active.pendingDestinationEdits
      ..clear()
      ..addAll(_pendingDestinationEdits);
    active.bookmarkUndoStack
      ..clear()
      ..addAll(
        _bookmarkUndoStack.map(
          (e) => BookmarkHistoryEntry(
            tree: e.tree,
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
    await _settleSaves();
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
      _savedTree = target.savedTree;
      _marks = target.marks;
      _removedMarks = target.removedMarks;
      for (final mark in _marks) {
        mark.shown = mark.stored;
      }
      _autoSaveTimer?.cancel();
      _autoSaveFailed = false;
      _stopReading();
      _form = const [];
      _showView(target.view);
      _storedView = null;
      _autoScrolling = false;
      _savedBookmarkTreeState = target.savedBookmarkTreeState;
      _bookmarkOverrides = Map<String, int>.of(target.bookmarkOverrides);
      _selectedBookmarkIds = Set<String>.of(target.selectedBookmarkIds);
      _cutBookmarkIds = List<String>.of(target.cutBookmarkIds);
      _pendingOutlineSteps
        ..clear()
        ..addAll(target.pendingOutlineSteps);
      _pendingDestinationEdits
        ..clear()
        ..addAll(target.pendingDestinationEdits);
      _bookmarkUndoStack
        ..clear()
        ..addAll(
          target.bookmarkUndoStack.map(
            (e) => BookmarkHistoryEntry(
              tree: e.tree,
              bookmarkOverrides: e.bookmarkOverrides,
            ),
          ),
        );
      _bookmarkRedoStack
        ..clear()
        ..addAll(
          target.bookmarkRedoStack.map(
            (e) => BookmarkHistoryEntry(
              tree: e.tree,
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
    await _settleSaves();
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
    _covers.pause();
    await _settleSaves();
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

    // A quick look at the size, the time and both ends of the file. Hashing all of it took seconds.
    final digest =
        knownDigest ?? (path != null ? await fingerprint(path) : null);

    StoredReaderState? restored;
    BookmarkTreeState? savedTreeState;
    var view = const DocumentView();
    final loadedShapes = <MarkupShape>[];
    final loadedOverrides = <String, int>{};
    try {
      await database.ensureDocument(id, name);
      await database.setMissing(id, false);
      restored = await database.loadState(id);
      savedTreeState = await _loadBookmarkTreeState(id);
      view = DocumentView.decode(
        await database.setting(DocumentView.settingKey(id)),
      );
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
    session.view = view;
    _openStopwatch = openWatch;

    setState(() {
      _sessions.add(session);
      _activeSessionIndex = _sessions.length - 1;
      bytes = data;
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
      _showView(view);
      _storedView = (id, view.encode());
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
      await _covers.remove(id);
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
        title: const Text('Unsaved changes'),
        content: Text(
          'Your changes for "$name" are not saved in the PDF yet. Save them, discard them, or cancel.',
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
    await _settleSaves();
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
    _setViewLock(false);
    setState(() {
      localPath = null;
      bytes = null;
      sourceUri = null;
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
      _showView(const DocumentView());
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
    if (_saysLocked()) return;
    _crop = null;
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

  Future<void> _toggleTwoPages() async {
    if (!hasDocument) return;
    final current = page;
    setState(() {
      _twoPages = !_twoPages;
      _crop = null;
    });
    await _persistView();
    // The pages have other places once the viewer is built again.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !controller.isReady) return;
    await controller.goToPage(pageNumber: current, duration: Duration.zero);
  }

  /// Goes one page on or back, or two when two are side by side.
  Future<void> _turnPage(bool forward) async {
    if (count < 1) return;
    var target = forward ? page + 1 : page - 1;
    if (_twoPages) {
      // The first page is alone, then an even page is on the left.
      final left = page.isOdd && page > 1 ? page - 1 : page;
      target = forward ? (left == 1 ? 2 : left + 2) : math.max(1, left - 2);
    }
    if (target < 1 || target > count || target == page) return;
    await goTo(target);
  }

  /// Shows what is below or above on the page, and turns the page at its end.
  Future<void> _turnScreen(bool forward) async {
    if (!controller.isReady) return;
    final pages = controller.layout.pageLayouts;
    if (page < 1 || page > pages.length) return;
    final rect = pages[page - 1];
    final shown = controller.visibleRect;
    final left = forward ? rect.bottom - shown.bottom : shown.top - rect.top;
    if (left <= 12) {
      await _turnPage(forward);
      return;
    }
    final step = math.min(left, shown.height * .9);
    await controller.goToPosition(
      documentOffset: Offset(shown.left, shown.top + (forward ? step : -step)),
      zoom: controller.currentZoom,
      duration: const Duration(milliseconds: 120),
    );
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
              'Version $kAppVersion · Liquid Glass Edition',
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
                        'Saving',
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
                        title: const Text('Save changes automatically'),
                        subtitle: Text(
                          _autoSave
                              ? 'Bookmarks, highlights and notes go into the PDF by themselves while you read.'
                              : 'Bookmarks, highlights and notes go into the PDF when you press Save.',
                          style: const TextStyle(fontSize: 11),
                        ),
                        value: _autoSave,
                        onChanged: (v) {
                          unawaited(_setAutoSave(v));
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
                      if (Platform.isAndroid)
                        SwitchListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          title: const Text('Keep the screen on'),
                          subtitle: const Text(
                            'While a PDF is open. This uses more battery.',
                            style: TextStyle(fontSize: 11),
                          ),
                          value: _keepScreenOn,
                          onChanged: (v) {
                            unawaited(_setKeepScreenOn(v));
                            setDialogState(() {});
                          },
                        ),
                      if (Platform.isAndroid)
                        SwitchListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          title: const Text('Turn pages with the volume keys'),
                          subtitle: const Text(
                            'While a PDF is open. Volume down goes on.',
                            style: TextStyle(fontSize: 11),
                          ),
                          value: _volumeKeys,
                          onChanged: (v) {
                            _volumeKeys = v;
                            unawaited(
                              database
                                  .setSetting('volume_keys', '$v')
                                  .catchError((_) {}),
                            );
                            setDialogState(() {});
                          },
                        ),
                      if (widget.lock case final lock?)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          leading: const Icon(Icons.lock_outline, size: 19),
                          title: Text(
                            lock.enabled
                                ? 'Lock with a PIN (on)…'
                                : 'Lock with a PIN…',
                          ),
                          onTap: () {
                            Navigator.pop(dialogContext);
                            unawaited(_showLockSettings());
                          },
                        ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.keyboard_outlined, size: 19),
                        title: const Text('Keyboard shortcuts…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_showShortcuts());
                        },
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
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: UpdateSettings(),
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

  Future<void> _showShortcuts() => showShortcutSettings(
    context,
    onChanged: () {
      // The tooltips show the new keys.
      if (mounted) setState(() {});
      unawaited(
        database
            .setSetting('shortcuts', ReaderShortcuts.encode())
            .catchError((_) {}),
      );
    },
  );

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
    if (_viewLocked) {
      await _goToPageLocked(target);
    } else {
      await controller.goToPage(pageNumber: target);
      await _applyCrop(target);
    }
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
      await _applyCrop(effectivePage);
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
    await _applyCrop(effectivePage);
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
    _scheduleAutoSave();
    final id = documentId;
    if (id != null && !stableId.startsWith(_newBookmark)) {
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

  /// Starts the id of a bookmark that was added since the last save.
  static const _newBookmark = 'new:';

  /// All bookmark changes that the PDF doesn't have yet, also pages that were set in an earlier
  /// session and never saved.
  PdfChange _pendingBookmarkChange() {
    final paths = BookmarkMoveEngine.indexPaths(_bookmarkTree);
    return OutlineChange(List<OutlineStep>.of(_pendingOutlineSteps), [
      for (final MapEntry(key: id, value: target) in _bookmarkOverrides.entries)
        if (paths[id] != null && target >= 1 && target <= count)
          (path: paths[id]!, pageIndex: target - 1),
    ], _savedShape);
  }

  /// Shows [tree] with the pages [pages], and finds what the PDF needs for that.
  void _showBookmarks(List<BookmarkNode> tree, Map<String, int> pages) {
    final diff = diffOutline(_savedTree ?? const [], tree, pages);
    final paths = BookmarkMoveEngine.indexPaths(diff.tree);
    _bookmarkTree = diff.tree;
    outline = _toPdfOutlineNodes(diff.tree);
    _pendingOutlineSteps
      ..clear()
      ..addAll(diff.steps);
    _bookmarkOverrides = Map<String, int>.of(diff.pages);
    _pendingDestinationEdits
      ..clear()
      ..addAll({
        for (final MapEntry(key: id, value: page) in diff.pages.entries)
          id: (path: paths[id]!, page: page, title: ''),
      });
  }

  /// The PDF has the bookmarks [tree] now. Nothing has to be loaded again. Changes that were made
  /// during the save are still to be saved.
  void _bookmarksSaved(List<BookmarkNode> tree, Map<String, int> pages) {
    _savedTree = withPages(tree, pages);
    _savedShape = outlineShape(_toPdfOutlineNodes(_savedTree!));
    _showBookmarks(_bookmarkTree, _bookmarkOverrides);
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

  BookmarkHistoryEntry _bookmarksNow() => BookmarkHistoryEntry(
    tree: _bookmarkTree,
    bookmarkOverrides: Map<String, int>.of(_bookmarkOverrides),
  );

  void _recordBookmarkUndo() {
    _bookmarkUndoStack.add(_bookmarksNow());
    if (_bookmarkUndoStack.length > 50) {
      _bookmarkUndoStack.removeAt(0);
    }
    _bookmarkRedoStack.clear();
  }

  void _commitBookmarkMoveResult(
    BookmarkMoveResult<PdfOutlineNode> result, {
    String? noticeMessage,
  }) {
    if (!result.changed) return;
    _recordBookmarkUndo();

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
      _pendingOutlineSteps.addAll(result.steps);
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
    _scheduleAutoSave();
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
    if (action == 'color') return _colorBookmarks(sourceId);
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

  void _undoBookmarkMove() =>
      _stepBookmarkHistory(_bookmarkUndoStack, _bookmarkRedoStack);

  void _redoBookmarkMove() =>
      _stepBookmarkHistory(_bookmarkRedoStack, _bookmarkUndoStack);

  void _stepBookmarkHistory(
    List<BookmarkHistoryEntry> from,
    List<BookmarkHistoryEntry> to,
  ) {
    if (from.isEmpty) return;
    final entry = from.removeLast();
    to.add(_bookmarksNow());
    setState(() => _showBookmarks(entry.tree, entry.bookmarkOverrides));
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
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
    _disposeLater(field);
    return result?.trim().isEmpty == true ? null : result?.trim();
  }

  /// A dialog still shows its text field while it fades out.
  void _disposeLater(TextEditingController field) =>
      Timer(const Duration(seconds: 1), field.dispose);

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
    bool quick = false,
    int? onPage,
  }) async {
    if (action == 'destination' && path != null && stableId != null) {
      await setBookmarkToCurrentPage(path, initial, stableId);
      return;
    }
    if (busy || !hasDocument || !controller.isReady || _savedTree == null) {
      return;
    }
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice(
        'Bookmark editing is unavailable until safe saving is supported for this document provider.',
      );
      return;
    }
    final livePage = onPage ?? controller.pageNumber ?? page;
    String? title;
    String? added;
    if (quick && action == 'add') {
      title = initial;
    } else if (action == 'add' || action == 'rename') {
      title = await askText(
        action == 'add' ? 'Add bookmark at page $livePage' : 'Rename bookmark',
        initial: initial ?? '',
      );
      if (title == null || !mounted) return;
    }
    if (action == 'delete' && !(quick && _bookmarkAt(path!).children.isEmpty)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: const Text('Delete bookmark?'),
          content: Text(
            'This also deletes the bookmarks inside it.'
            '${_savesByItself ? '' : ' The PDF changes when you save.'}',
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
      await _ensureEditable();
      if (!mounted) return;
      final List<BookmarkMoveNode<PdfOutlineNode>> tree;
      final OutlineStep step;
      switch (action) {
        case 'add':
          final parent = path ?? const <int>[];
          step = OutlineAddStep(parent, title!, livePage - 1);
          tree = BookmarkMoveEngine.add(
            _bookmarkTree,
            parent,
            BookmarkMoveNode<PdfOutlineNode>(
              id: added =
                  '$_newBookmark${DateTime.now().microsecondsSinceEpoch}',
              title: title,
              payload: PdfOutlineNode(
                title: title,
                dest: PdfDest(livePage, PdfDestCommand.fit, null),
                children: const [],
              ),
              children: const [],
            ),
          );
        case 'rename':
          step = OutlineRenameStep(List<int>.of(path!), title!);
          tree = BookmarkMoveEngine.update(
            _bookmarkTree,
            path,
            (node) => BookmarkMoveNode<PdfOutlineNode>(
              id: node.id,
              title: title!,
              color: node.color,
              payload: PdfOutlineNode(
                title: title,
                dest: node.payload.dest,
                children: node.payload.children,
              ),
              children: node.children,
            ),
          );
        case 'delete':
          step = OutlineDeleteStep(List<int>.of(path!));
          tree = BookmarkMoveEngine.remove(_bookmarkTree, path);
        default:
          throw StateError('Unknown bookmark action.');
      }
      _recordBookmarkUndo();
      setState(() {
        _bookmarkTree = tree;
        outline = _toPdfOutlineNodes(tree);
        _pendingOutlineSteps.add(step);
      });
      _scheduleAutoSave();
      unawaited(_syncWindowTitle());
      notice(
        switch (action) {
          'add' when quick => 'Bookmarked as "$title".',
          'add' => 'Bookmark added at page $livePage.',
          'rename' => 'Bookmark renamed.',
          _ => 'Bookmark deleted.',
        },
        actionLabel: quick
            ? (added != null ? 'Rename' : 'Undo')
            : _savesByItself
            ? null
            : 'Save to PDF',
        onAction: quick
            ? () {
                if (added == null) {
                  // Only while that deletion is the last change.
                  if (identical(_bookmarkTree, tree)) _undoBookmarkMove();
                  return;
                }
                final path = BookmarkMoveEngine.indexPaths(
                  _bookmarkTree,
                )[added];
                if (path != null) {
                  unawaited(editOutline('rename', path: path, initial: title));
                }
              }
            : _savesByItself
            ? null
            : () => unawaited(_savePendingChanges()),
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

  /// The revision of the open PDF that was found to be editable.
  int? _checkedRevision;

  Future<void> _ensureEditable() async {
    final file = localPath;
    final shape = _savedShape;
    final checking = revision;
    if (file == null || shape == null || _checkedRevision == checking) return;
    await checkEditable(file, shape: shape, password: _password);
    _checkedRevision = checking;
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

  Future<void> _clearSavedOverrides() async {
    final id = documentId;
    if (id == null) return;
    try {
      await database.clearBookmarkOverrides(id);
    } catch (_) {
      // They say the same as the PDF now.
    }
  }

  /// Saves a moment after the last change, so that a few changes become one save.
  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    if (!_savesByItself || !hasPendingBookmarkEdits) return;
    _autoSaveTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) unawaited(saveInPlace(quiet: true));
    });
  }

  /// Saves now what would be saved in a moment, and waits for a save that is running.
  Future<void> _settleSaves() async {
    _autoSaveTimer?.cancel();
    if (_savesByItself && hasPendingBookmarkEdits) {
      await saveInPlace(quiet: true);
    } else {
      await _saving;
    }
  }

  Future<void> _setAutoSave(bool on) async {
    setState(() {
      _autoSave = on;
      _autoSaveFailed = false;
    });
    _scheduleAutoSave();
    try {
      await database.setSetting('auto_save', '$on');
    } catch (_) {
      notice('The setting could not be saved.');
    }
  }

  /// Adds all changes to the end of the PDF. The work is done beside the app, so reading goes on
  /// meanwhile. A [quiet] save only speaks up when it fails.
  Future<bool> saveInPlace({bool quiet = false}) async {
    _autoSaveTimer?.cancel();
    while (_saving != null) {
      await _saving;
    }
    if (busy) {
      if (quiet) _scheduleAutoSave();
      return false;
    }
    if (!hasPendingBookmarkEdits) return true;
    if (!(Platform.isWindows || Platform.isAndroid && sourceUri != null) ||
        localPath == null ||
        sourceDigest == null) {
      notice(
        'In-place saving is unavailable for this document provider. Use Save Copy.',
        kind: ReadoraNotificationKind.warning,
        actionLabel: 'Save Copy',
        onAction: () => unawaited(saveCopy()),
      );
      return false;
    }
    final save = _save(quiet);
    _saving = save;
    try {
      return await save;
    } finally {
      _saving = null;
      if (mounted && hasPendingBookmarkEdits) _scheduleAutoSave();
    }
  }

  Future<bool> _save(bool quiet) async {
    final id = documentId;
    final tree = _bookmarkTree;
    final pages = Map<String, int>.of(_bookmarkOverrides);
    final bookmarks = _bookmarksPending;
    final added = [
      for (final mark in _marks)
        if (!mark.stored) mark,
    ];
    final removed = List<TextMark>.of(_removedMarks);
    final changes = _pendingChanges();
    final progressId = quiet
        ? null
        : _notifications.notify(
            message: 'Saving changes to "$name"…',
            kind: ReadoraNotificationKind.progress,
          );
    setState(() {
      if (!quiet) busy = true;
      _activeSession?.saveState = DocumentSaveState.saving;
    });
    try {
      final digest = Platform.isAndroid
          ? await _appendOnAndroid(changes)
          : await appendToPdf(
              localPath!,
              sourceDigest!,
              changes,
              password: _password,
            );
      if (!mounted || documentId != id) return true;
      setState(() {
        sourceDigest = digest;
        _autoSaveFailed = false;
        for (final mark in added) {
          mark.stored = true;
        }
        _removedMarks = [
          for (final mark in _removedMarks)
            if (!removed.contains(mark)) mark,
        ];
        if (bookmarks) _bookmarksSaved(tree, pages);
        _activeSession?.saveState = DocumentSaveState.saved;
        if (removed.any((mark) => mark.shown)) _reloadViewer();
      });
      if (bookmarks) await _clearSavedOverrides();
      await _syncWindowTitle();
      if (!quiet) {
        await _persistState();
        await refreshLibrary();
        notice('Saved in "$name".', kind: ReadoraNotificationKind.success);
      }
      return true;
    } catch (error) {
      final text = error is RemoteError ? _workerMessage(error) : '$error';
      final readOnly = text.contains('READ_ONLY_PROVIDER');
      if (mounted && documentId == id) {
        setState(() {
          _autoSaveFailed = true;
          if (readOnly) _activeReadOnly = true;
          _activeSession?.saveState = readOnly
              ? DocumentSaveState.readOnly
              : DocumentSaveState.failed;
          _activeSession?.lastSaveError = text;
        });
      }
      notice(
        readOnly
            ? 'This document provider is read-only. Your edits are kept — use Save As.'
            : 'The PDF could not be saved. Your changes are kept: $text',
        kind: readOnly
            ? ReadoraNotificationKind.warning
            : ReadoraNotificationKind.error,
        actionLabel: readOnly
            ? 'Save As…'
            : quiet
            ? 'Try again'
            : 'Save Copy',
        onAction: () => unawaited(
          readOnly
              ? saveAndroidAs()
              : quiet
              ? saveInPlace()
              : saveCopy(),
        ),
      );
      return false;
    } finally {
      if (progressId != null) _notifications.dismissById(progressId);
      if (mounted && !quiet) setState(() => busy = false);
    }
  }

  /// The app's own copy gets the change first, and is checked. Then the same few KB are added to
  /// the original.
  Future<String?> _appendOnAndroid(List<PdfChange> changes) async {
    final file = File(localPath!);
    final source = sourceUri!;
    final digest = sourceDigest!;
    final before = await file.length();
    await appendToPdf(
      file.path,
      await fingerprint(file.path),
      changes,
      password: _password,
    );
    try {
      final saved = await const AndroidDocuments().saveInPlace(
        source: source,
        sourceDigest: digest,
        name: name,
        path: file.path,
        from: before,
      );
      return saved.digest;
    } catch (_) {
      final raf = await file.open(mode: FileMode.append);
      try {
        await raf.truncate(before);
      } finally {
        await raf.close();
      }
      rethrow;
    }
  }

  List<PdfChange> _pendingChanges() => [
    _pendingBookmarkChange(),
    if (_marksPending)
      MarksChange(
        add: _marks.where((mark) => !mark.stored),
        remove: _removedMarks,
      ),
  ];

  /// Loads the PDF again at the same place.
  void _reloadViewer() {
    _pendingRestore = currentDestination();
    _openingViewer = true;
    for (final mark in _marks) {
      mark.shown = mark.stored;
    }
    revision++;
  }

  Future<bool> saveWindowsAs() async {
    await _saving;
    if (!mounted) return false;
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
    _disposeLater(nameCtrl);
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
      final saved = await const SafePdfCopy().write(
        sourcePath: localPath!,
        expectedFingerprint: sourceDigest!,
        password: _password,
        directory: folder,
        changes: _pendingChanges(),
        customFileName: chosenName,
      );
      final digest = await fingerprint(saved.path);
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
        if (_password.isNotEmpty) _passwords[savedId] = _password;
        documentId = savedId;
        localPath = saved.path;
        sourceUri = null;
        sourceDigest = digest;
        name = savedName;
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
    await _saving;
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
      final saved = await const SafePdfCopy().write(
        sourcePath: localPath!,
        expectedFingerprint: sourceDigest!,
        password: _password,
        directory: folder,
        changes: _pendingChanges(),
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
    String? stagedPath;
    try {
      final tree = await FilePicker.pickDirectory(
        dialogTitle: 'Choose a folder for a new PDF copy',
      );
      if (tree == null || !mounted) return false;
      setState(() => busy = true);
      stagedPath = await _stageCopy(_pendingChanges());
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
      await _deleteStaged(stagedPath);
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
    await _saving;
    if (busy ||
        !hasPendingBookmarkEdits ||
        sourceUri == null ||
        sourceDigest == null) {
      return false;
    }
    String? stagedPath;
    try {
      setState(() => busy = true);
      stagedPath = await _stageCopy(_pendingChanges());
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
      await _deleteStaged(stagedPath);
      if (mounted) setState(() => busy = false);
    }
  }

  /// Writes the PDF with [changes] to a cache file, which Android then streams to its new place.
  Future<String> _stageCopy(List<PdfChange> changes) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}readora-staged-$stamp.pdf';
    await copyPdf(localPath!, path, changes, password: _password);
    return path;
  }

  Future<void> _deleteStaged(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      // The app removes leftovers when it starts.
    }
  }

  Future<bool> _acceptAndroidSave(
    ({Uri uri, String name, bool persisted, String? digest}) result,
  ) async {
    // Android has compared the new file with what was sent.
    final staged = await const AndroidDocuments().materialize(result.uri);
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
      if (_password.isNotEmpty) _passwords[savedId] = _password;
      documentId = savedId;
      sourceUri = result.uri;
      sourceDigest = staged.digest;
      name = result.name;
      bytes = null;
      localPath = staged.path;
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
    if (!hasDocument || _saysLocked()) return;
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

  BookmarkNode _bookmarkAt(List<int> path) {
    var node = _bookmarkTree[path.first];
    for (final index in path.skip(1)) {
      node = node.children[index];
    }
    return node;
  }

  Future<void> _toggleBookmarkCurrentPage() async {
    if (!hasDocument || busy) return;
    final existingPath = _findOutlinePathForPage(outline, page);
    if (existingPath != null) {
      await editOutline('delete', path: existingPath, quick: true);
      return;
    }
    // The heading of the page is the name, so nothing has to be typed.
    String? title;
    final opened = revision, current = page;
    try {
      final text = await controller.document.pages[current - 1]
          .loadStructuredText(ensureLoaded: true)
          .timeout(const Duration(milliseconds: 800));
      title = headingOfPage(linesOfPage(text));
    } catch (_) {
      // A page without text has no heading.
    }
    if (!mounted || opened != revision) return;
    await editOutline(
      'add',
      initial: title ?? 'Page $current',
      quick: true,
      onPage: current,
    );
  }

  Future<void> _resetZoom() async {
    if (!controller.isReady || _saysLocked()) return;
    await setViewMode(ReaderViewMode.fitWidth);
    try {
      await controller.goToPage(pageNumber: page, duration: Duration.zero);
    } catch (_) {
      // Keep viewport if controller cannot jump.
    }
    if (mounted) setState(() {});
  }

  Future<void> exportMarkupPdf() async {
    await _settleSaves();
    if (busy || !hasDocument || !markupController.hasShapes) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice('Exporting markup is unavailable for this document provider.');
      return;
    }
    setState(() => busy = true);
    String? stagedPath;
    try {
      final changes = [
        ..._pendingChanges(),
        MarkupChange([for (final s in markupController.allShapes) s.encode()]),
      ];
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
          expectedFingerprint: sourceDigest!,
          password: _password,
          directory: folderUri.toFilePath(),
          changes: changes,
        );
        notice('Exported PDF with markup: ${saved.path}');
      } else if (Platform.isAndroid) {
        stagedPath = await _stageCopy(changes);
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
      await _deleteStaged(stagedPath);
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
    if (!controller.isReady || _saysLocked()) return;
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
    _disposeLater(field);
    if (result != null) await goTo(result.clamp(1, count));
  }

  Color _canvasColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Brand.darkBackground
      : Brand.lightBackground;

  // ---------------------------------------------------------------------------
  // Reader composition
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Passwords
  // ---------------------------------------------------------------------------

  PdfPasswordProvider _passwordProvider() {
    final id = documentId ?? name;
    var tries = 0;
    return () async {
      final known = _passwords[id];
      if (tries++ == 0 && known != null) return known;
      if (!mounted) return null;
      final typed = await _askPassword(wrong: tries > 1);
      if (typed == null) {
        _passwords.remove(id);
      } else {
        _passwords[id] = typed;
      }
      return typed;
    };
  }

  Future<String?> _askPassword({required bool wrong}) async {
    final field = TextEditingController();
    final typed = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('This PDF has a password'),
        content: TextField(
          controller: field,
          autofocus: true,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Password',
            errorText: wrong ? 'That password is not right.' : null,
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    _disposeLater(field);
    return typed;
  }

  /// Sets, changes or removes the password of the open PDF.
  Future<void> _changePassword() async {
    final path = localPath;
    if (!controller.isReady || path == null || sourceDigest == null || busy) {
      return;
    }
    if (_activeReadOnly || !(Platform.isWindows || sourceUri != null)) {
      notice('This PDF cannot be changed where it is.');
      return;
    }
    final next = await _askNewPassword(replace: _password.isNotEmpty);
    if (next == null || !mounted) return;
    await _settleSaves();
    if (!mounted || busy) return;
    if (hasPendingBookmarkEdits) {
      notice('Save your changes first.');
      return;
    }
    final id = documentId ?? name;
    final place = currentDestination();
    final target = Platform.isAndroid
        ? '${Directory.systemTemp.path}/readora-staged-${DateTime.now().microsecondsSinceEpoch}.pdf'
        : '$path.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final progress = _notifications.notify(
      message: next.isEmpty ? 'Removing the password…' : 'Protecting "$name"…',
      kind: ReadoraNotificationKind.progress,
    );
    setState(() => busy = true);
    try {
      await changePassword(
        path,
        target,
        oldPassword: _password,
        password: next,
      );
      if (!mounted) return;
      final String? digest;
      if (Platform.isAndroid) {
        digest = await _replaceOnAndroid(target);
      } else {
        if (await fingerprint(path) != sourceDigest) {
          throw StateError('The PDF changed since it was opened.');
        }
        setState(() => _viewerClosed = true);
        digest = await _replaceFile(target, path);
      }
      if (next.isEmpty) {
        _passwords.remove(id);
      } else {
        _passwords[id] = next;
        await _covers.remove(id);
      }
      sourceDigest = digest;
      notice(
        next.isEmpty
            ? 'The password was removed.'
            : 'The PDF opens only with the password now.',
        kind: ReadoraNotificationKind.success,
      );
    } catch (error) {
      notice(
        'The PDF was not changed: ${switch (error) {
          RemoteError() => _workerMessage(error),
          UnsupportedError(:final message?) => message,
          StateError(:final message) => message,
          _ => '$error',
        }}',
        kind: ReadoraNotificationKind.error,
      );
    } finally {
      await _deleteStaged(target);
      _notifications.dismissById(progress);
      if (mounted) {
        setState(() {
          busy = false;
          _viewerClosed = false;
          _pendingRestore = place;
          _openingViewer = true;
          for (final mark in _marks) {
            mark.shown = mark.stored;
          }
          revision++;
        });
      }
    }
  }

  /// Puts [source] in the place of [target], once the viewer has let go of that.
  Future<String> _replaceFile(String source, String target) async {
    for (var tries = 0; ; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        await File(source).rename(target);
        return await fingerprint(target);
      } on FileSystemException {
        if (tries < 50) continue;
        throw StateError('Another program is using it.');
      }
    }
  }

  /// Writes [changed] into the document. When that fails, the document gets its old content back
  /// from the app's own copy.
  Future<String?> _replaceOnAndroid(String changed) async {
    Future<String?> write(String path, String digest) async {
      final saved = await const AndroidDocuments().saveInPlace(
        source: sourceUri!,
        sourceDigest: digest,
        name: name,
        path: path,
        from: 0,
      );
      return saved.digest;
    }

    final String? digest;
    try {
      digest = await write(changed, sourceDigest!);
    } catch (_) {
      final now = await const AndroidDocuments().fingerprint(sourceUri!);
      if (now != sourceDigest) sourceDigest = await write(localPath!, now);
      rethrow;
    }
    await File(changed).rename(localPath!);
    return digest;
  }

  /// Null when it was cancelled, and empty to remove the password.
  Future<String?> _askNewPassword({required bool replace}) async {
    final first = TextEditingController();
    final second = TextEditingController();
    String? error;
    final typed = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final text = first.text;
            if (text.isEmpty) {
              setDialogState(() => error = 'Type a password.');
            } else if (text != second.text) {
              setDialogState(() => error = 'The two passwords differ.');
            } else {
              Navigator.pop(context, text);
            }
          }

          TextField field(
            TextEditingController controller,
            String label, {
            String? error,
          }) => TextField(
            controller: controller,
            autofocus: controller == first,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: label, errorText: error),
            onSubmitted: (_) => submit(),
          );

          return GlassDialog(
            title: Text(replace ? 'Change the password' : 'Set a password'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'The PDF is encrypted and opens only with this password, in every reader. '
                  'Nobody can open it when the password is forgotten. Copies that you made '
                  'before stay without it.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                field(first, 'New password'),
                field(second, 'The same again', error: error),
              ],
            ),
            actions: [
              if (replace)
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('Remove password'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Protect')),
            ],
          );
        },
      ),
    );
    _disposeLater(first);
    _disposeLater(second);
    return typed;
  }

  Widget _viewerError(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
    PdfDocumentRef documentRef,
  ) {
    final locked = error is PdfPasswordException;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(locked ? Icons.lock_outline : Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            Text(
              locked
                  ? 'This PDF opens with its password.'
                  : 'This PDF could not be opened.\n$error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() => revision++),
              child: Text(locked ? 'Enter password' : 'Try again'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Highlights, underlines and notes
  // ---------------------------------------------------------------------------

  /// The marks that are in the PDF, also those of other programs.
  Future<void> _loadMarks() async {
    final path = localPath;
    final loading = revision;
    if (path == null) return;
    try {
      while (true) {
        final digest = sourceDigest;
        final content = await readContent(path, password: _password);
        final found = content.marks;
        if (!mounted || loading != revision) return;
        // Saved meanwhile.
        if (digest != sourceDigest) continue;
        _changeMarks(() {
          final own = _marks.where((mark) => !mark.shown).toList();
          _marks = [
            for (final mark in found)
              if (!own.any(mark.isSame) && !_removedMarks.any(mark.isSame))
                mark,
            ...own,
          ];
          _fillBookmarkColors(content.colors);
        });
        if (!content.form) return;
        final form = await readForm(path, password: _password);
        if (mounted && loading == revision) _form = form;
        return;
      }
    } catch (_) {
      // The viewer shows them all the same. They just can't be listed or removed.
    }
  }

  void _changeMarks(VoidCallback change) {
    setState(() {
      change();
      _viewer = null;
    });
    if (controller.isReady) controller.invalidate();
  }

  int? _markableRevision;

  Future<void> _addMarks(List<TextMark> marks) async {
    final path = localPath;
    if (marks.isEmpty || path == null) return;
    final adding = revision;
    try {
      if (_markableRevision != revision) {
        await checkEditable(path, password: _password);
      }
    } catch (error) {
      notice(
        error is UnsupportedError
            ? '${error.message} Nothing was changed.'
            : 'This PDF cannot be changed.',
        kind: ReadoraNotificationKind.warning,
      );
      return;
    }
    if (!mounted || adding != revision) return;
    _markableRevision = revision;
    _changeMarks(() => _marks = [..._marks, ...marks]);
    _scheduleAutoSave();
    notice(
      '${marks.first.kind.label} added.',
      actionLabel: 'Undo',
      onAction: () => _removeMarks(marks),
    );
  }

  void _removeMarks(List<TextMark> marks) {
    final here = _marks.where((mark) => marks.any(mark.isSame)).toList();
    if (here.isEmpty) return;
    _changeMarks(() {
      _marks = [
        for (final mark in _marks)
          if (!here.contains(mark)) mark,
      ];
      // One that is being saved right now counts as saved too, see _save.
      _removedMarks = [
        ..._removedMarks,
        for (final mark in here)
          if (mark.stored || _saving != null) mark,
      ];
    });
    _scheduleAutoSave();
  }

  void _addMarkActions(
    PdfViewerContextMenuBuilderParams params,
    List<ContextMenuButtonItem> items,
  ) {
    final selection = params.textSelectionDelegate;
    if (localPath == null) return;
    void add(String label, VoidCallback action) => items.add(
      ContextMenuButtonItem(
        label: label,
        onPressed: () {
          params.dismissContextMenu();
          action();
        },
      ),
    );
    if (params.isTextSelectionEnabled && selection.hasSelectedText) {
      for (final kind in const [MarkKind.highlight, MarkKind.underline]) {
        add(kind.label, () => unawaited(_markSelection(kind)));
      }
    }
    final position = controller.localToDocument(params.anchorA);
    final mark = _markAtPosition(position);
    if (mark != null) {
      add(
        'Remove ${mark.kind.label.toLowerCase()}',
        () => _removeMarks([mark]),
      );
      if (mark.kind != MarkKind.note) {
        add('Change color', () => unawaited(_changeMarkColor(mark)));
      }
    }
    add('Add note', () => unawaited(_addNote(position)));
  }

  Future<void> _markSelection(MarkKind kind) async {
    if (localPath == null || !controller.isReady) return;
    final selection = controller.textSelectionDelegate;
    if (!selection.hasSelectedText) {
      notice('Select text first.');
      return;
    }
    final ranges = await selection.getSelectedTextRanges();
    await selection.clearTextSelection();
    await _addMarks(
      marksOfSelection(
        ranges,
        kind,
        color: kind == MarkKind.highlight ? _highlightColor : null,
      ),
    );
  }

  Future<void> _exportMarks() async {
    if (_marks.isEmpty) {
      notice('This PDF has no highlights or notes.');
      return;
    }
    final base = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save the highlights and notes as text',
        fileName: '$base notes.txt',
        mimeType: 'text/plain',
        bytes: utf8.encode(marksToText(base, await _marksWithText())),
      );
      if (saved == null) return;
      notice(
        'Highlights and notes exported.',
        kind: ReadoraNotificationKind.success,
      );
    } catch (_) {
      notice(
        'The highlights and notes could not be exported.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  PdfPageHitTestResult? _pageAt(Offset position) => controller
      .getPdfPageHitTestResult(position, useDocumentLayoutCoordinates: true);

  TextMark? _markAtPosition(Offset position) {
    final hit = _pageAt(position);
    if (hit == null) return null;
    return markAt(_marks, hit.page.pageNumber, hit.offset);
  }

  /// Adds a note at [position] of the document, or in the middle of what is on screen.
  Future<void> _addNote([Offset? position]) async {
    if (!controller.isReady) return;
    final hit = _pageAt(position ?? controller.visibleRect.center);
    if (hit == null) {
      notice('Choose a place on a page for the note.');
      return;
    }
    final text = await _askNote('');
    if (text == null || text.isEmpty) return;
    await _addMarks([
      _note(hit.page.pageNumber, hit.offset.x, hit.offset.y, text),
    ]);
  }

  TextMark _note(int page, double x, double y, String text) => TextMark(
    page: page,
    kind: MarkKind.note,
    rects: [(x, y - noteSize, x + noteSize, y)],
    text: text,
    name: TextMark.newName(),
  );

  Future<void> _editNote(TextMark note) async {
    final text = await _askNote(note.text, existing: true);
    if (text == null || text == note.text || !mounted) return;
    _removeMarks([note]);
    if (text.isEmpty) return;
    final (left, _, _, top) = note.rects.first;
    await _addMarks([_note(note.page, left, top, text)]);
  }

  /// Null when it was cancelled, and empty when the note is to be deleted.
  Future<String?> _askNote(String initial, {bool existing = false}) async {
    final field = TextEditingController(text: initial);
    final text = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text(existing ? 'Note' : 'New note'),
        content: TextField(
          controller: field,
          autofocus: !existing,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(hintText: 'Text of the note'),
        ),
        actions: [
          if (existing)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Delete'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    _disposeLater(field);
    return text;
  }

  Future<void> _showMarks() async {
    if (!controller.isReady) return;
    final texts = {
      for (final mark in await _marksWithText())
        (mark.name, mark.object): mark.text,
    };
    if (!mounted) return;
    final chosen = await showDialog<TextMark>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final marks = List<TextMark>.of(_marks)
            ..sort((a, b) => a.page.compareTo(b.page));
          return GlassDialog(
            title: const Text('Highlights and notes'),
            content: marks.isEmpty
                ? const Text(
                    'Select text to highlight or underline it. Right-click or '
                    'long-press a page to add a note.',
                  )
                : SizedBox(
                    height: MediaQuery.sizeOf(context).height * .6,
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListView.builder(
                        itemCount: marks.length,
                        itemBuilder: (context, index) {
                          final mark = marks[index];
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              switch (mark.kind) {
                                MarkKind.highlight =>
                                  Icons.border_color_outlined,
                                MarkKind.underline => Icons.format_underlined,
                                MarkKind.note => Icons.sticky_note_2_outlined,
                              },
                              size: 19,
                              color: Color(0xFF000000 | mark.color),
                            ),
                            title: Text(
                              switch (texts[(mark.name, mark.object)] ??
                                  mark.text) {
                                '' => mark.kind.label,
                                final text => text,
                              },
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('Page ${mark.page}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 19),
                              tooltip: 'Remove',
                              onPressed: () {
                                _removeMarks([mark]);
                                setDialogState(() {});
                              },
                            ),
                            onTap: () => Navigator.pop(context, mark),
                          );
                        },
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
        },
      ),
    );
    if (chosen == null || !mounted) return;
    await goTo(chosen.page);
    if (mounted && chosen.kind == MarkKind.note) await _editNote(chosen);
  }

  // ---------------------------------------------------------------------------
  // Many bookmarks at once
  // ---------------------------------------------------------------------------

  /// Asks whether to add [entries] to the bookmarks or to replace them.
  Future<void> _offerBookmarks(List<BookmarkEntry> entries) async {
    final number = countEntries(entries);
    final tree = _bookmarkTree;
    if (_savedTree == null) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text('Add $number bookmark${number == 1 ? '' : 's'}?'),
        content: Text(
          '${entries.take(5).map((e) => '${e.title}  (page ${e.page})').join('\n')}'
          '${number > 5 ? '\n…' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (tree.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, 'replace'),
              child: const Text('Replace all'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'add'),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      await _ensureEditable();
    } on UnsupportedError catch (error) {
      notice('${error.message} Nothing was changed.');
      return;
    } catch (_) {
      notice('The bookmarks of this PDF cannot be changed safely.');
      return;
    }
    if (!mounted) return;
    var next = 0;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    List<BookmarkNode> nodes(List<BookmarkEntry> entries) => [
      for (final entry in entries)
        BookmarkNode(
          id: '$_newBookmark$stamp-${next++}',
          title: entry.title,
          payload: PdfOutlineNode(
            title: entry.title,
            dest: PdfDest(entry.page, PdfDestCommand.fit, null),
            children: const [],
          ),
          children: nodes(entry.children),
        ),
    ];
    _recordBookmarkUndo();
    setState(
      () => _showBookmarks([
        if (choice == 'add') ..._bookmarkTree,
        ...nodes(entries),
      ], _bookmarkOverrides),
    );
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
    notice(
      '$number bookmark${number == 1 ? '' : 's'} added.',
      actionLabel: 'Undo',
      onAction: _undoBookmarkMove,
    );
  }

  Future<void> _importBookmarks() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a text file with bookmarks',
        type: FileType.custom,
        allowedExtensions: const ['txt'],
      );
      if (file == null || !mounted) return;
      final entries = bookmarksFromText(
        utf8.decode(await file.readAsBytes(), allowMalformed: true),
        count,
      );
      if (!mounted) return;
      if (entries.isEmpty) {
        notice('That file has no bookmarks.');
        return;
      }
      await _offerBookmarks(entries);
    } on FormatException catch (error) {
      notice(
        'Nothing was added. ${error.message}',
        kind: ReadoraNotificationKind.warning,
      );
    } catch (_) {
      notice(
        'The file could not be read.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<void> _exportBookmarks() async {
    if (_bookmarkTree.isEmpty) {
      notice('This PDF has no bookmarks.');
      return;
    }
    List<BookmarkEntry> entries(List<BookmarkNode> nodes) => [
      for (final node in nodes)
        BookmarkEntry(
          node.title,
          _bookmarkOverrides[node.id] ?? node.payload.dest?.pageNumber ?? 1,
          entries(node.children),
        ),
    ];
    final base = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save the bookmarks as text',
        fileName: '$base bookmarks.txt',
        mimeType: 'text/plain',
        bytes: utf8.encode(bookmarksToText(entries(_bookmarkTree))),
      );
      if (saved == null) return;
      notice('Bookmarks exported.', kind: ReadoraNotificationKind.success);
    } catch (_) {
      notice(
        'The bookmarks could not be exported.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  /// Reads the text of all pages and offers the headings as bookmarks.
  Future<void> _bookmarkHeadings() async {
    if (!controller.isReady || busy) return;
    final document = controller.document;
    final reading = revision;
    var cancelled = false;
    final progress = _notifications.notify(
      message: 'Looking for headings…',
      kind: ReadoraNotificationKind.progress,
      actionLabel: 'Cancel',
      onAction: () => cancelled = true,
    );
    final pages = <List<TextLine>>[];
    try {
      for (final page in document.pages.toList()) {
        pages.add(
          linesOfPage(await page.loadStructuredText(ensureLoaded: true)),
        );
        if (cancelled || !mounted || reading != revision) return;
      }
    } catch (_) {
      notice('The text of this PDF could not be read.');
      return;
    } finally {
      _notifications.dismissById(progress);
    }
    final entries = await Isolate.run(() => findHeadings(pages));
    if (!mounted || reading != revision) return;
    if (entries.isEmpty) {
      notice(
        pages.every((lines) => lines.isEmpty)
            ? 'This PDF has no text, only pictures of it.'
            : 'No headings were found.',
      );
      return;
    }
    await _offerBookmarks(entries);
  }

  // ---------------------------------------------------------------------------
  // Pages, margins, auto-scroll, printing and the screen
  // ---------------------------------------------------------------------------

  Future<void> _showThumbnails() async {
    if (!controller.isReady) return;
    final chosen = await showPageThumbnails(
      context,
      controller.document,
      controller.pageNumber ?? page,
    );
    if (chosen != null && mounted) await goTo(chosen);
  }

  Future<void> _toggleCrop() async {
    if (!controller.isReady || _saysLocked()) return;
    final current = controller.pageNumber ?? page;
    if (_crop != null) {
      setState(() => _crop = null);
      await controller.goTo(
        controller.calcMatrixFitWidthForPage(pageNumber: current),
      );
      await _persistView();
      return;
    }
    final measuring = revision;
    final ContentWidth? content;
    try {
      content = await measureContent(controller.document, current);
    } catch (_) {
      notice('The margins could not be measured.');
      return;
    }
    if (!mounted || measuring != revision) return;
    if (content == null) {
      notice('These pages have no wide margins.');
      return;
    }
    setState(() {
      _crop = content;
      _twoPages = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    await _applyCrop();
    await _persistView();
  }

  /// Zooms to the content between the margins, at the top of [target] or where the reader is.
  Future<void> _applyCrop([int? target]) async {
    final crop = _crop;
    if (crop == null || !mounted || !controller.isReady) return;
    final pages = controller.layout.pageLayouts;
    final number = (target ?? controller.pageNumber ?? page).clamp(
      1,
      pages.length,
    );
    final rect = pages[number - 1];
    await controller.goToPosition(
      documentOffset: Offset(
        rect.left + rect.width * crop.left,
        target != null ? rect.top : controller.visibleRect.top,
      ),
      zoom: controller.viewSize.width / (rect.width * (crop.right - crop.left)),
    );
  }

  Future<void> _toggleAutoScroll() async {
    if (_autoScrolling) {
      setState(() => _autoScrolling = false);
      return;
    }
    if (singlePage) {
      notice('Auto-scroll needs single page mode off, so that is off now.');
      await togglePaging();
      if (!mounted) return;
    }
    setState(() => _autoScrolling = true);
  }

  void _setAutoScrollSpeed(double speed) {
    setState(() => _autoScrollSpeed = speed);
    unawaited(
      database
          .setSetting('auto_scroll_speed', speed.toStringAsFixed(1))
          .catchError((_) {}),
    );
  }

  Future<void> _print() async {
    final path = localPath;
    if (!controller.isReady || path == null || busy) return;
    final document = controller.document;
    if (document.permissions?.allowsPrinting == false) {
      notice('This PDF does not allow printing.');
      return;
    }
    await _settleSaves();
    String? progress;
    try {
      if (Platform.isAndroid) {
        if (_password.isNotEmpty) {
          notice('Android cannot print PDFs that have a password.');
          return;
        }
        await const AndroidDocuments().printPdf(path, name);
        return;
      }
      final job = await askPrinter(
        await windowManager.getId(),
        document.pages.length,
      );
      if (job == null) return;
      var cancelled = false;
      progress = _notifications.notify(
        message: 'Printing "$name"…',
        kind: ReadoraNotificationKind.progress,
        actionLabel: 'Cancel',
        onAction: () => cancelled = true,
      );
      await printPages(
        document,
        job,
        name,
        onPage: (_) => !cancelled && mounted,
      );
      notice(cancelled ? 'Printing was cancelled.' : 'Sent to the printer.');
    } catch (error) {
      notice(
        'Printing did not work: ${error is RemoteError ? _workerMessage(error) : error}',
        kind: ReadoraNotificationKind.error,
      );
    } finally {
      if (progress != null) _notifications.dismissById(progress);
    }
  }

  Future<void> _setKeepScreenOn(bool on) async {
    setState(() => _keepScreenOn = on);
    try {
      await database.setSetting('keep_screen_on', '$on');
    } catch (_) {
      notice('The setting could not be saved.');
    }
  }

  /// Tells Android when the screen has to stay on: while a PDF is open, if the reader wants that,
  /// and always while it scrolls by itself.
  void _updateScreen() {
    if (!Platform.isAndroid) return;
    final on = hasDocument && (_keepScreenOn || _autoScrolling);
    if (on == _screenKeptOn) return;
    _screenKeptOn = on;
    unawaited(
      const AndroidDocuments().keepScreenOn(on).catchError((_) {
        // The screen then goes off as usual.
      }),
    );
  }

  Widget _buildViewer(BuildContext context) {
    if (_restoringTabs || _viewerClosed) {
      _viewer = null;
      return const SizedBox.expand();
    }
    final builtFor = (
      documentId,
      revision,
      localPath,
      viewMode,
      singlePage,
      markupController.active,
      markupController.isDrawingToolActive,
      _canvasColor(context),
      _readingFilters,
      _crop != null,
      _twoPages,
      _viewLocked,
    );
    if (_viewer == null || _viewerFor != builtFor) {
      _viewerFor = builtFor;
      _viewer = _createViewer(context);
    }
    return _viewer!;
  }

  Widget _createViewer(BuildContext context) {
    final viewer = RepaintBoundary(
      child: PdfViewer(
        localPath != null
            ? PdfDocumentRefFile(
                localPath!,
                passwordProvider: _passwordProvider(),
                // A saved PDF has to be read again, also while the old viewer still has it.
                key: PdfDocumentRefKey(localPath!, [revision]),
              )
            : PdfDocumentRefData(
                bytes!,
                sourceName: '$name-$revision',
                passwordProvider: _passwordProvider(),
              ),
        key: ValueKey('${documentId ?? name}-$revision'),
        initialPageNumber: page,
        controller: controller,
        params: PdfViewerParams(
          backgroundColor: _canvasColor(context),
          pageDropShadow: BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
          layoutStrategy: _twoPages
              ? FacingPagesLayout(fitMode: viewMode.fitMode)
              : SequentialPagesLayout(fitMode: viewMode.fitMode),
          onKey: _onViewerKey,
          paging: singlePage ? const PdfPaging() : null,
          panAxis: _crop != null || _viewLocked
              ? PanAxis.vertical
              : PanAxis.free,
          errorBannerBuilder: _viewerError,
          customizeContextMenuItems: _addMarkActions,
          panEnabled: !markupController.isDrawingToolActive,
          scaleEnabled: !markupController.isDrawingToolActive && !_viewLocked,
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
            if (details.type == PdfViewerGeneralTapType.tap &&
                !markupController.active) {
              final mark = _markAtPosition(details.documentPosition);
              if (mark?.kind == MarkKind.note) {
                unawaited(_editNote(mark!));
                return true;
              }
              final field = _fieldAt(details.documentPosition);
              if (field != null) {
                unawaited(_fillForm(field.name));
                return true;
              }
            }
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
                paintMarks(canvas, pageRect, pdfPage, _marks),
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
                _savedShape = outlineShape(loaded);
                // After a tab change the ids stay, so that undo does too.
                if (_savedTree == null || !sameBookmarks(_savedTree!, loaded)) {
                  _savedTree = _buildBookmarkTree(loaded);
                  _bookmarkUndoStack.clear();
                  _bookmarkRedoStack.clear();
                  if (_pendingOutlineSteps.isEmpty) {
                    outline = loaded;
                    _bookmarkTree = _savedTree!;
                  }
                }
              });
              unawaited(_loadMarks());
              if (documentId case final id? when _password.isEmpty) {
                unawaited(_covers.make(id, document).catchError((Object _) {}));
              }
              _pageWatch
                ..reset()
                ..start();
              _scheduleAutoSave();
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
              _pageTurned(page, value);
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
      dirty: _needsSaving,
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
          zoomPercent: _shownZoom,
          canGoBack: history.back.isNotEmpty,
          canGoForward: history.forward.isNotEmpty,
          hasStagedBookmarkEdits: _needsSaving,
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
            unawaited(_turnPage(false));
          },
          onNextPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_turnPage(true));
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
          tools: _tools(),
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

            if (_autoScrolling)
              Positioned(
                left: 0,
                right: 0,
                bottom: safePadding.bottom + 84,
                child: Center(
                  child: AutoScrollBar(
                    controller: controller,
                    speed: _autoScrollSpeed,
                    onSpeed: _setAutoScrollSpeed,
                    onClose: () => setState(() => _autoScrolling = false),
                  ),
                ),
              ),

            if (_readAloud case final reading?)
              Positioned(
                left: 8,
                right: 8,
                bottom: safePadding.bottom + (_autoScrolling ? 136 : 84),
                child: Center(
                  child: ReadAloudBar(
                    reading: reading,
                    onRate: _setReadingRate,
                    onClose: () => setState(_stopReading),
                  ),
                ),
              ),

            if (!inCleanReading && toolbarVisibility.visible)
              if (_timeLeftText case final text?)
                Positioned(
                  left: 12,
                  // Above the tabs.
                  bottom: safePadding.bottom + 60,
                  child: IgnorePointer(
                    child: GlassSurface(
                      tier: GlassTier.clear,
                      borderRadius: 12,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(text, style: const TextStyle(fontSize: 11.5)),
                    ),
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
    if (widget.lock?.locked ?? false) {
      // The reader is behind the lock, so back leaves the app.
      await SystemNavigator.pop();
      return;
    }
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
    await _settleSaves();
    if (!mounted) return;
    if (!hasPendingBookmarkEdits) {
      // Everything is saved now, so this may close the app.
      await SystemNavigator.pop();
      return;
    }
    if (!await _resolveUnsavedChanges() || !mounted) return;
    if (hasPendingBookmarkEdits) {
      final previousPosition = currentDestination();
      setState(() {
        _pendingRestore = previousPosition;
        _openingViewer = true;
        _pendingDestinationEdits.clear();
        _clearPendingOutlineReorg();
        revision++;
        outline = [];
      });
      notice('Unsaved changes discarded.');
    }
  }

  /// Whether [key] turns pages instead of changing the volume.
  bool _isVolumeKey(LogicalKeyboardKey key) =>
      _volumeKeys &&
      hasDocument &&
      (key == LogicalKeyboardKey.audioVolumeDown ||
          key == LogicalKeyboardKey.audioVolumeUp);

  /// The viewer has keys of its own. Those of the user come first.
  bool? _onViewerKey(
    PdfViewerKeyHandlerParams params,
    LogicalKeyboardKey key,
    bool isRealKeyPress,
  ) {
    if (_isVolumeKey(key)) return false;
    final action = ReaderShortcuts.resolveKey(
      key,
      readerOpen: hasDocument,
      repeat: !isRealKeyPress,
    );
    if (action == null) return null;
    final sideways =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (sideways &&
        (action == ReaderShortcutAction.nextPage ||
            action == ReaderShortcutAction.previousPage) &&
        controller.layout.documentSize.width >
            controller.visibleRect.width + 4) {
      // The page is wider than the window, so the arrows move it.
      return null;
    }
    return _perform(action) == KeyEventResult.handled;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_isVolumeKey(event.logicalKey) &&
        !ReaderShortcuts.isTextInputFocused()) {
      if (event is! KeyUpEvent) {
        unawaited(
          _turnScreen(event.logicalKey == LogicalKeyboardKey.audioVolumeDown),
        );
      }
      return KeyEventResult.handled;
    }
    // Space presses the button that has the focus.
    if (event.logicalKey == LogicalKeyboardKey.space && !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final action = ReaderShortcuts.resolve(event, readerOpen: hasDocument);
    return action == null ? KeyEventResult.ignored : _perform(action);
  }

  KeyEventResult _perform(ReaderShortcutAction action) {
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
        unawaited(_turnPage(false));
      case ReaderShortcutAction.nextPage:
        unawaited(_turnPage(true));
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
        } else if (_bookmarkUndoStack.isNotEmpty) {
          _undoBookmarkMove();
          if (!panelVisible) notice('Bookmark change undone.');
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.redoMarkup:
        if (markupController.active && markupController.canRedo) {
          markupController.redo();
        } else if (_bookmarkRedoStack.isNotEmpty) {
          _redoBookmarkMove();
          if (!panelVisible) notice('Bookmark change redone.');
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
      case ReaderShortcutAction.openShortcuts:
        unawaited(_showShortcuts());
      case ReaderShortcutAction.toggleExplorer:
        setState(() => _explorerVisible = !_explorerVisible);
      case ReaderShortcutAction.print:
        unawaited(_print());
      case ReaderShortcutAction.closeTab:
        if (_activeSessionIndex < 0) return KeyEventResult.ignored;
        unawaited(_closeTab(_activeSessionIndex));
      case ReaderShortcutAction.nextTab || ReaderShortcutAction.previousTab:
        final tabs = _sessions.length;
        if (tabs < 2) return KeyEventResult.ignored;
        final by = action == ReaderShortcutAction.nextTab ? 1 : -1;
        unawaited(_switchToTab((_activeSessionIndex + by) % tabs));
      case ReaderShortcutAction.nextScreen:
        unawaited(_turnScreen(true));
      case ReaderShortcutAction.previousScreen:
        unawaited(_turnScreen(false));
      case ReaderShortcutAction.goToPage:
        unawaited(jumpToPage());
      case ReaderShortcutAction.showThumbnails:
        unawaited(_showThumbnails());
      case ReaderShortcutAction.nextMatch:
        unawaited(searchStep(true));
      case ReaderShortcutAction.previousMatch:
        unawaited(searchStep(false));
      case ReaderShortcutAction.toggleSinglePage:
        unawaited(togglePaging());
      case ReaderShortcutAction.toggleTwoPages:
        unawaited(_toggleTwoPages());
      case ReaderShortcutAction.fitPage:
        unawaited(setViewMode(ReaderViewMode.fitPage));
      case ReaderShortcutAction.cropMargins:
        unawaited(_toggleCrop());
      case ReaderShortcutAction.toggleAutoScroll:
        unawaited(_toggleAutoScroll());
      case ReaderShortcutAction.openFilters:
        unawaited(_showReadingFiltersDialog());
      case ReaderShortcutAction.highlight:
        unawaited(_markSelection(MarkKind.highlight));
      case ReaderShortcutAction.underline:
        unawaited(_markSelection(MarkKind.underline));
      case ReaderShortcutAction.addNote:
        unawaited(_addNote());
      case ReaderShortcutAction.showMarks:
        unawaited(_showMarks());
      case ReaderShortcutAction.searchLibrary:
        unawaited(_searchLibrary());
      case ReaderShortcutAction.lockApp:
        _lockApp();
      case ReaderShortcutAction.password:
        unawaited(_changePassword());
      case ReaderShortcutAction.mergePdfs:
        unawaited(_mergePdfs());
      case ReaderShortcutAction.splitPdf:
        unawaited(_splitPdf());
      case ReaderShortcutAction.shrinkPdf:
        unawaited(_shrinkPdf());
      case ReaderShortcutAction.organizePages:
        unawaited(_organizePages());
      case ReaderShortcutAction.readAloud:
        _toggleReadAloud();
      case ReaderShortcutAction.textView:
        unawaited(_showTextView());
      case ReaderShortcutAction.lockView:
        _toggleViewLock();
      case ReaderShortcutAction.timeLeft:
        _toggleTimeLeft();
      case ReaderShortcutAction.bookmarkHeadings:
        unawaited(_bookmarkHeadings());
      case ReaderShortcutAction.bookmarkContents:
        unawaited(_bookmarkContents());
      case ReaderShortcutAction.importBookmarks:
        unawaited(_importBookmarks());
      case ReaderShortcutAction.exportBookmarks:
        unawaited(_exportBookmarks());
      case ReaderShortcutAction.highlightColor:
        unawaited(_chooseHighlightColor());
      case ReaderShortcutAction.exportMarks:
        unawaited(_exportMarks());
      case ReaderShortcutAction.fillForm:
        unawaited(_fillForm());
      case ReaderShortcutAction.pen:
        _takePen();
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
                onSearchInside: () => unawaited(_searchLibrary()),
                covers: _covers,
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
    _updateScreen();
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
