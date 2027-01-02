import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:window_manager/window_manager.dart';

import 'book/book.dart';
import 'book/book_formats.dart';
import 'book/book_notes.dart';
import 'book/book_screen.dart';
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
import 'core/fold_text.dart';
import 'core/look.dart';
import 'core/natural_order.dart';
import 'core/preference_widgets.dart';
import 'core/preferences.dart';
import 'core/problems.dart';
import 'core/storage_info.dart';
import 'core/services/app_updater.dart';
import 'core/services/update_config.dart';
import 'core/services/update_widgets.dart';
import 'explorer/explorer_service.dart';
import 'explorer/mini_explorer.dart';
import 'library/covers.dart';
import 'library/library_panel.dart';
import 'library/library_search.dart';
import 'markup/mark_handles.dart';
import 'markup/marks_dialog.dart';
import 'markup/markup_controller.dart';
import 'markup/markup_exporter.dart';
import 'markup/markup_models.dart';
import 'markup/markup_overlay.dart';
import 'markup/markup_painter.dart';
import 'markup/text_marks.dart';
import 'navigation/reading_history.dart';
import 'notifications/notification_capsule.dart';
import 'notifications/notification_center.dart';
import 'platform/device.dart';
import 'platform/document_activation.dart';
import 'platform/windows_print.dart';
import 'reader/auto_scroll.dart';
import 'reader/bookmark_check.dart';
import 'reader/bookmark_panel.dart';
import 'reader/all_tools.dart';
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
import 'reader/search_ticks.dart';
import 'reader/text_view.dart';
import 'reader/page_thumbnails.dart';
import 'reader/shortcut_settings.dart';
import 'reader/reader_chrome_state.dart';
import 'reader/reader_shortcuts.dart';
import 'platform/screen_light.dart';
import 'platform/senses.dart';
import 'platform/sounds.dart';
import 'reader/comfort.dart';
import 'reader/focus_reader.dart';
import 'reader/look_settings.dart';
import 'reader/mode_dialog.dart' show ReadingFilterDialog;
import 'reader/page_look.dart';
import 'reader/document_search.dart';
import 'reader/page_scrollbar.dart';
import 'reader/ready_pages.dart';
import 'reader/reader_gestures.dart';
import 'reader/reading_info.dart';
import 'reader/skim_view.dart';
import 'reader/text_look.dart';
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
import 'workspace/work_journal.dart';
import 'workspace/workspace_layout.dart';
import 'ui/language.dart';

part 'reader/reader_tools.dart';
part 'reader/screen/books.dart';
part 'reader/screen/care.dart';
part 'reader/screen/settings.dart';
part 'reader/screen/documents.dart';
part 'reader/screen/navigation.dart';
part 'reader/screen/bookmarks.dart';
part 'reader/screen/saving.dart';
part 'reader/screen/search.dart';
part 'reader/screen/marks.dart';
part 'reader/screen/panels.dart';
part 'reader/screen/view.dart';
part 'reader/screen/look.dart';

/// Done when the first page, or the library, can be seen.
final Completer<void> _settled = Completer<void>();

/// Runs since the app started.
final Stopwatch _sinceStart = Stopwatch();

void main(List<String> args) {
  _sinceStart.start();
  final launch = DocumentActivationParser.parseWindowsArgs(args);
  WidgetsFlutterBinding.ensureInitialized();
  Problems.instance.watch();
  runApp(ReadoraApp(initialLaunch: launch));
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
  Preferences get preferences => Preferences.instance;

  @override
  void initState() {
    super.initState();
    unawaited(lock.load());
    AppUpdater.instance.readyToCheck = _settled.future;
    _loadTheme();
    if (_isFirstWindow) unawaited(_keepOldUpdateChoice());
  }

  Future<void> _loadTheme() async {
    try {
      final stored = await database.setting('theme');
      preferences.attach(
        await database.setting(Preferences.key),
        database.setSetting,
      );
      Problems.instance.attach(
        await database.setting(Problems.key),
        database.setSetting,
      );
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: preferences,
    builder: (context, _) => _app(context),
  );

  Widget _app(BuildContext context) {
    final palette = ReadoraPalette.fromName(preferences.palette);
    return MaterialApp(
      title: 'Readora',
      debugShowCheckedModeBanner: false,
      theme: Brand.light(palette: palette, contrast: preferences.contrast),
      darkTheme: Brand.dark(
        palette: palette,
        black: preferences.black,
        contrast: preferences.contrast,
      ),
      themeMode: Look.nightTheme.value && Look.isNight(DateTime.now())
          ? ThemeMode.dark
          : themeMode,
      home: ReaderScreen(
        database: database,
        themeMode: themeMode,
        onThemeChanged: changeTheme,
        initialLaunch: widget.initialLaunch,
        lock: lock,
      ),
      builder: (context, child) => UpdateGate(
        active: _isFirstWindow,
        bengali: Language.isBangla,
        beforeRestart: database.close,
        child: ComfortLayer(
          child: AppLockGate(
            lock: lock,
            child: preferences.calm
                ? MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: child ?? const SizedBox.shrink(),
                  )
                : child ?? const SizedBox.shrink(),
          ),
        ),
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
  Preferences get _prefs => Preferences.instance;
  ReadingHistory history = ReadingHistory();
  WorkspaceLayout layout = const WorkspaceLayout(dock: PanelDock.hidden);
  List<Map<String, Object?>> libraryRows = const [];
  bool libraryLoading = true;
  String? documentId;
  Timer? _saveTimer;
  bool _restoring = false;
  bool _openingViewer = false;
  bool _restoringTabs = false;

  /// What is seen of the PDF.
  final _pageKey = GlobalKey();

  /// Nobody has looked at the app for a while, so the pages are out of the memory.
  bool _asleep = false;
  Timer? _sleepTimer;

  /// The device has little memory, so fewer pages are kept for some time.
  bool _memoryLow = false;
  Timer? _memoryTimer;
  int get _imageBytes => _prefs.effort.imageBytes() ~/ (_memoryLow ? 4 : 1);

  /// The page at the top, and how far down that is on it. It stays there when the window changes.
  ({int page, double down})? _place;
  Size? _placeSize;

  /// How often each file was written in another way than by adding to it, or left and saved.
  final Map<String, int> _fileRevisions = {};
  final Set<String> _staleFiles = {};

  /// PDFs of other tabs that stay open in heavy mode, those used longest ago first.
  final Map<String, ({VoidCallback release, DateTime used})> _keptDocuments =
      {};
  Timer? _keepTimer;

  /// What was left to do when the PDF was last closed.
  WorkJournal? _work;
  Timer? _workTimer;
  int _saves = 0;
  final ValueNotifier<bool> _savedSign = ValueNotifier<bool>(false);
  Timer? _savedSignTimer;
  Timer? _inUseTimer;
  bool _warnedOfSpace = false;
  bool _lookingForChanges = false;
  late Effort _lastEffort = _prefs.effort;
  bool _contentHidden = false;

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

  /// The exact places that go with [_bookmarkOverrides], for each PDF.
  final Map<String, BookmarkTops> _bookmarkTops = {};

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

  /// What the night mode and the modes that come by themselves go by.
  bool _night = false;
  bool _isScan = false;
  bool _darkAround = false;
  bool _savingPower = false;
  bool? _clockNight;
  String _shownLook = '';
  Timer? _lookTimer;
  Timer? _lightTimer;
  Timer? _viewTimer;

  /// The brightness of the screen for this PDF.
  double? _pdfLight;
  late final KeptPictures _keptPictures = KeptPictures(_drawPagesAgain);

  /// Reading one column after the other, and whether a tap has zoomed into one.
  bool _byColumns = false;
  bool _zoomedIn = false;
  int _pictureRun = 0;
  bool _openingNext = false;
  bool _startedFull = false;
  bool _lookStarted = false;

  /// The page that turns over like paper now.
  (ui.Image, bool, int)? _turning;
  int _turns = 0;
  bool get _paged => singlePage || Look.sideways.value;
  bool _twoPages = false;
  bool _volumeKeys = false;
  (String, String)? _storedView;
  bool _explorerVisible = false;
  String? _explorerLastLocation;
  final ExplorerHistory _explorerHistory = ExplorerHistory();
  ExplorerSortOrder _explorerSortOrder = const ExplorerSortOrder();
  bool _activeReadOnly = false;
  bool _searchCaseSensitive = false;
  bool _resultsShown = false;

  /// The open book that isn't a PDF. It lies above everything else.
  Route<void>? _bookRoute;

  /// The text of the page, for a screen reader.
  String _spokenPage = '';

  /// The highlight that was tapped, with the text of its page.
  ({TextMark mark, PdfPageText text})? _chosenMark;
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
    _chosenMark = null;
    _bookmarkTree = const [];
    _savedTree = null;
    _marks = [];
    _removedMarks = [];
    _autoSaveTimer?.cancel();
    _autoSaveFailed = false;
    _crop = null;
    _autoScrolling = false;
    _workTimer?.cancel();
    _work = null;
    _saves = 0;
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
    ..onShapesChanged = _enqueueImmediateMarkupSave
    ..styleOf = _markupStyle
    ..onStyle = _prefs.setMarkupStyle;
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
    _prefs.addListener(_onPreferences);
    ScreenLight.instance.onChosen = _keepLight;
    Senses.onLight = _onLight;
    Senses.onShake = () {
      if (mounted && hasDocument) _gesture('shake');
    };
    _listenToWindow();
    unawaited(
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
        if (_sinceStart.isRunning) {
          _sinceStart.stop();
          _prefs.addSpeed(kAppVersion, start: _sinceStart.elapsedMilliseconds);
        }
      }),
    );
    unawaited(ImmersiveMode.resetSystemUi());
    unawaited(_initLibraryAndRestore());
  }

  void _onBookmarkAutoHideChanged() {
    if (mounted) setState(() {});
  }

  void _onCleanReadingChanged() {
    if (mounted) setState(() {});
  }

  void _onToolbarVisibilityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void onWindowClose() {
    if (_closing) return;
    _closing = true;
    unawaited(_finishWindowClose());
  }

  @override
  void onWindowFocus() => unawaited(_lookForChanges());

  @override
  void didHaveMemoryPressure() {
    _freeMemory();
    super.didHaveMemoryPressure();
  }

  late final DocumentSearcher searcher = DocumentSearcher(
    controller,
    reader: _pageReader,
  )..addListener(_searchUpdated);
  final searchInput = TextEditingController();
  bool searchVisible = false;

  void _searchUpdated() {
    _viewer = null;
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Time away from the page isn't reading.
    if (state == AppLifecycleState.hidden) {
      _pageWatch.stop();
      _rest();
      unawaited(Sounds.follow(resting: true));
    }
    if (state == AppLifecycleState.resumed) {
      _pageWatch.start();
      _wake();
      unawaited(Sounds.follow(resting: false));
      if (_lookTimer != null) unawaited(_lookAround());
      unawaited(_lookForChanges());
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveTimer?.cancel();
      unawaited(_settleSaves());
      unawaited(_persistState());
      _enqueueImmediateMarkupSave();
      unawaited(_persistLayout());
      unawaited(_writeWork());
      _keepPicture();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    windowManager.removeListener(this);
    unawaited(_activationSub?.cancel());
    unawaited(_activationService.dispose());
    _stopReading();
    _prefs.removeListener(_onPreferences);
    ScreenLight.instance.onChosen = null;
    Senses.onLight = Senses.onShake = null;
    _keptPictures.clear();
    for (final timer in [
      _lookTimer,
      _lightTimer,
      _viewTimer,
      _sleepTimer,
      _memoryTimer,
      _keepTimer,
      _savedSignTimer,
      _inUseTimer,
    ]) {
      timer?.cancel();
    }
    if (_workTimer?.isActive ?? false) unawaited(_writeWork());
    _letGoOfDocuments();
    _savedSign.dispose();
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

  /// Starts the id of a bookmark that was added since the last save.
  static const _newBookmark = 'new:';

  /// The revision of the open PDF that was found to be editable.
  int? _checkedRevision;

  // ---------------------------------------------------------------------------
  // Immersive chrome, rotation, markup export & panel geometry
  // ---------------------------------------------------------------------------

  bool immersive = false;
  int? _markableRevision;
  bool _draggingToolbarFromDock = false;
  GlassMode glassMode = GlassMode.blur;
  WorkspaceLayout? _layoutBeforeImmersive;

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
            mode: _prefs.contrast ? GlassMode.solid : glassMode,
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
                  if (readerOpen)
                    Positioned(
                      right: 14,
                      bottom: safePadding.bottom + 10,
                      child: IgnorePointer(child: _SavedSign(_savedSign)),
                    ),
                  if (!cleanReading.active)
                    Positioned(
                      left: 16,
                      right: 16,
                      top: readerOpen
                          ? safePadding.top +
                                (_toolbarOccupiesTopBand ? 68 + _barExtra : 12)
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

/// Says for a moment that the changes are in the PDF.
class _SavedSign extends StatelessWidget {
  const _SavedSign(this.shown);

  final ValueListenable<bool> shown;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: shown,
    builder: (context, shown, child) => AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : GlassTokens.reveal,
      child: shown ? child : const SizedBox.shrink(),
    ),
    child: GlassSurface(
      tier: GlassTier.ambient,
      borderRadius: 14,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_rounded,
            size: 15,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 5),
          const Text('Saved', style: TextStyle(fontSize: 12)),
        ],
      ),
    ),
  );
}
