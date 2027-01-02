part of '../../main.dart';

/// The look: modes that change by themselves, brightness, profiles, gestures, and the ways of
/// reading that go through a page in another order.
extension _ScreenLook on _ReaderScreenState {
  // Modes -------------------------------------------------------------------------

  static ReadingFilterSettings? _modeIn(Choice<String> choice) =>
      ReadingFilterSettings.fromCode(choice.value);

  /// What the pages are shown with now.
  ReadingFilterSettings get _shownFilters {
    if (_night) {
      return _modeIn(Look.nightMode) ??
          const ReadingFilterSettings(filter: PdfReadingFilter.smartDark);
    }
    if (_ownFilters) return _readingFilters;
    return _folderMode ??
        (_isScan ? _modeIn(Look.scanMode) : null) ??
        _readingFilters;
  }

  /// The folder of the PDF, also on Android where it is a part of the address.
  String? get _folder {
    final place = Platform.isWindows ? localPath : sourceUri?.toString();
    if (place == null) return null;
    final at = [
      for (final mark in const ['%2F', '/', r'\']) place.lastIndexOf(mark),
    ].reduce(math.max);
    return at < 1 ? null : place.substring(0, at);
  }

  ReadingFilterSettings? get _folderMode =>
      switch (Look.folderModes.value[_folder]) {
        final String code => ReadingFilterSettings.fromCode(code),
        _ => null,
      };

  void _toggleFolderMode() {
    final folder = _folder;
    if (folder == null) return;
    final modes = {...Look.folderModes.value};
    if (modes.remove(folder) == null) {
      modes[folder] = _shownFilters.code;
      notice(
        'All PDFs in this folder get this mode, unless they have another.',
      );
      // This PDF follows its folder too.
      _ownFilters = false;
    }
    Look.folderModes.value = modes;
    unawaited(_persistView());
  }

  void _nextMode() {
    final starred = Look.starred.value;
    final modes = [
      for (final mode in PdfReadingFilter.values)
        if (starred.isEmpty ||
            mode == PdfReadingFilter.normal ||
            starred.contains(mode.name))
          mode,
    ];
    final now = _shownFilters;
    final next = modes[(modes.indexOf(now.filter) + 1) % modes.length];
    unawaited(_setReadingFilters(now.copyWith(filter: next)));
    notice('Reading mode: ${tr(next.label)}');
  }

  /// Chooses the usual mode, without asking whether it is night.
  void _keepFilters(ReadingFilterSettings next) {
    _update(() {
      _readingFilters = next;
      _lastFilters = next;
      _ownFilters = hasDocument;
    });
    unawaited(_persistView());
    unawaited(_storeFilters(next));
  }

  Future<void> _storeFilters(ReadingFilterSettings next) async {
    try {
      await database.setSetting('reading_look', next.code);
      await database.setSetting('reading_filter', next.filter.name);
      await database.setSetting(
        'reading_brightness',
        next.brightness.toStringAsFixed(2),
      );
    } catch (_) {
      // It is then chosen again the next time.
    }
  }

  void _drawPagesAgain() {
    if (mounted && controller.isReady) controller.invalidate();
  }

  bool _isNight(BuildContext context) =>
      Look.nightByClock.value && Look.isNight(DateTime.now()) ||
      Look.nightByTheme.value &&
          Theme.of(context).brightness == Brightness.dark ||
      Look.nightByLight.value && _darkAround ||
      Look.nightBySaver.value && _savingPower;

  Future<void> _lookForScan() async {
    if (Look.scanMode.value.isEmpty || !controller.isReady) return;
    final document = controller.document;
    try {
      final text = await document.readText(page);
      if (!mounted ||
          !controller.isReady ||
          !identical(document, controller.document)) {
        return;
      }
      final scan = text.fullText.trim().length < 20;
      if (scan != _isScan) _update(() => _isScan = scan);
    } catch (_) {
      // It is then shown like the others.
    }
  }

  /// A small picture of the page, to see what the modes do to it.
  Future<ui.Image?> _pagePreview() async {
    if (!controller.isReady) return null;
    try {
      final target = controller.document.pages[page - 1];
      final image = await target.render(
        fullWidth: 200,
        fullHeight: 200 * target.height / target.width,
        backgroundColor: 0xFFFFFFFF,
      );
      if (image == null) return null;
      try {
        return await image.createImage();
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  // What changes by itself ----------------------------------------------------------

  /// Starts what the choices need, and stops the rest.
  void _planLook() {
    if (!_lookStarted) {
      _lookStarted = true;
      _applyLight();
      if (Look.quiet.value) unawaited(Senses.quiet(true, ask: false));
    }
    unawaited(
      Senses.feel(
        light: Look.nightByLight.value,
        shake: Look.gesture('shake').isNotEmpty,
      ),
    );
    unawaited(Sounds.follow());
    unawaited(TextLook.loadOwn());
    if (Look.leftHanded.value != Look.handApplied.value) _changeHands();
    final needed =
        Look.nightByClock.value ||
        Look.nightBySaver.value ||
        Look.nightTheme.value ||
        Look.dayNightBright.value ||
        Look.warmStart.value ||
        Profile.all.any((profile) => profile.from != null);
    if (!needed) {
      _lookTimer?.cancel();
      _lookTimer = null;
      _savingPower = false;
      return;
    }
    if (_lookTimer != null) return;
    _lookTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_lookAround()),
    );
    unawaited(_lookAround());
  }

  Future<void> _lookAround() async {
    final now = DateTime.now();
    final night = Look.isNight(now);
    if (_clockNight != night) {
      final first = _clockNight == null;
      _clockNight = night;
      if (!first) {
        _prefs.touch();
        _applyLight();
      }
    }
    if (Profile.at(now) case final profile?) {
      final minute = now.hour * 60 + now.minute;
      final since = minute < profile.from!
          ? now.subtract(const Duration(days: 1))
          : now;
      // Once each day, so that another choice after that stays.
      final start = '${profile.name} ${since.year}-${since.month}-${since.day}';
      if (Look.profileStart.value != start) {
        Look.profileStart.value = start;
        _chooseProfile(profile);
      }
    }
    if (Look.nightBySaver.value) {
      final saving = await Device.savingPower();
      if (mounted && saving != _savingPower) {
        _update(() => _savingPower = saving);
      }
    }
  }

  void _onLight() {
    final lux = Senses.lux;
    if (lux == null || !mounted) return;
    // Two borders, so that a shadow doesn't change the mode back and forth.
    final dark = _darkAround ? lux < 30 : lux < 8;
    if (dark != _darkAround) _update(() => _darkAround = dark);
  }

  /// Moves the bubbles and the toolbar to the other side.
  void _changeHands() {
    Look.handApplied.value = Look.leftHanded.value;
    final middle = MediaQuery.sizeOf(context).width / 2;
    double other(double x) => x < middle ? 99999 : 0;
    unawaited(
      _setLayout(
        layout.copyWith(
          toolbarBubbleX: other(layout.toolbarBubbleX),
          bookmarkBubbleX: other(layout.bookmarkBubbleX),
          toolbarDock: switch (layout.toolbarDock) {
            ToolbarDock.left => ToolbarDock.right,
            ToolbarDock.right => ToolbarDock.left,
            final dock => dock,
          },
        ),
      ),
    );
  }

  // Brightness of the screen ----------------------------------------------------------

  bool get _nightLight => _night || Look.isNight(DateTime.now());

  /// Goes to the brightness that was kept for this PDF, for the night, or for Readora.
  void _applyLight() {
    final level = Look.pdfBright.value && _pdfLight != null
        ? _pdfLight!
        : Look.dayNightBright.value && _nightLight
        ? Look.nightLevel.value
        : Look.dayNightBright.value ||
              Look.keepBright.value ||
              Look.pdfBright.value
        ? Look.dayLevel.value
        : -1.0;
    if (level < 0) return;
    unawaited(ScreenLight.instance.set(level, chosen: false));
  }

  void _keepLight(double level) {
    if (Look.pdfBright.value && hasDocument) {
      _pdfLight = level;
      _saveViewSoon();
    } else if (Look.dayNightBright.value && _nightLight) {
      _lightSoon(Look.nightLevel, level);
    } else if (Look.dayNightBright.value ||
        Look.keepBright.value ||
        Look.pdfBright.value) {
      _lightSoon(Look.dayLevel, level);
    }
  }

  void _lightSoon(Choice<double> choice, double level) {
    _lightTimer?.cancel();
    _lightTimer = Timer(const Duration(milliseconds: 500), () {
      choice.value = level;
    });
  }

  void _saveViewSoon() {
    _viewTimer?.cancel();
    _viewTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_persistView());
    });
  }

  // Gestures ------------------------------------------------------------------------

  int? _slide(SlideTarget target, double by) {
    switch (target) {
      case SlideTarget.light:
        final light = ScreenLight.instance;
        final level = light.level;
        if (level == null && !light.unavailable) {
          unawaited(light.refresh());
          return null;
        }
        final dim = Look.dim.value;
        if (level == null ||
            by > 0 && dim > 0 ||
            by < 0 && level <= ScreenLight.least) {
          Look.dim.value = (dim - by).clamp(0.0, Look.mostDim);
          return -(Look.dim.value * 100).round();
        }
        unawaited(light.set(level + by));
        return (light.level! * 100).round();
      case SlideTarget.page:
        final now = _shownFilters;
        final next = now.copyWith(brightness: now.brightness + by);
        unawaited(_setReadingFilters(next));
        return (next.brightness * 100).round();
      case SlideTarget.warmth:
        final now = _shownFilters;
        final next = now.copyWith(warmth: (now.warmth + by * 2).clamp(-1, 1));
        unawaited(_setReadingFilters(next));
        return (next.warmth * 100).round();
    }
  }

  void _gesture(String gesture) {
    final name = Look.gesture(gesture);
    for (final action in gestureActions) {
      if (action.name == name) _perform(action);
    }
  }

  bool _isAtTop() {
    if (!controller.isReady || _openingViewer) return false;
    final pages = controller.layout.pageLayouts;
    if (page > pages.length) return false;
    final top = controller.visibleRect.top;
    return top <= pages.first.top + 4 ||
        Look.sideways.value && top <= pages[page - 1].top + 4;
  }

  // Columns and pictures ---------------------------------------------------------------

  /// The columns of a page, where the viewer has them.
  Future<List<Rect>> _columns(int number) async {
    final text = await controller.document.readText(number);
    final loaded = controller.document.pages[number - 1];
    final rect = controller.layout.pageLayouts[number - 1];
    return [
      for (final box in columnsOf(text, loaded.width, loaded.height))
        _onPage(rect, box),
    ];
  }

  static Rect _onPage(Rect page, Rect part) => Rect.fromLTRB(
    page.left + part.left * page.width,
    page.top + part.top * page.height,
    page.left + part.right * page.width,
    page.top + part.bottom * page.height,
  );

  Future<void> _showBox(Rect box, {double? top}) => controller.goToPosition(
    documentOffset: Offset(box.left - box.width * .03, top ?? box.top - 6),
    zoom: controller.viewSize.width / (box.width * 1.06),
    duration: _calmly(const Duration(milliseconds: 160)),
  );

  /// Zooms into the column at [place], or back when it already fills the screen.
  Future<void> _zoomToColumn(Offset place) async {
    if (!controller.isReady || _saysLocked()) return;
    final pages = controller.layout.pageLayouts;
    final at = pages.indexWhere((rect) => rect.contains(place));
    if (at < 0) return;
    if (_zoomedIn) {
      _zoomedIn = false;
      await controller.goTo(
        controller.calcMatrixFitWidthForPage(pageNumber: at + 1),
      );
      return;
    }
    List<Rect> columns;
    try {
      columns = await _columns(at + 1);
    } catch (_) {
      columns = const [];
    }
    if (!mounted || !controller.isReady) return;
    final column =
        columns
            .where((box) => place.dx >= box.left && place.dx <= box.right)
            .firstOrNull ??
        Rect.fromCenter(
          center: Offset(place.dx, pages[at].center.dy),
          width: pages[at].width / 2,
          height: pages[at].height,
        );
    _zoomedIn = true;
    final height =
        controller.viewSize.height *
        column.width *
        1.06 /
        controller.viewSize.width;
    await _showBox(column, top: math.max(pages[at].top, place.dy - height / 2));
  }

  Future<void> _toggleColumns() async {
    if (!controller.isReady || _saysLocked()) return;
    if (_byColumns) {
      _update(() => _byColumns = false);
      await _resetZoom();
      return;
    }
    if (_paged) await togglePaging();
    _update(() {
      _byColumns = true;
      _crop = null;
      _twoPages = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    await _openColumn(page, last: false);
    notice('Space and the volume keys go down one column, then the next.');
  }

  Future<void> _openColumn(int number, {required bool last}) async {
    if (number < 1 || number > count || !mounted) return;
    try {
      final columns = await _columns(number);
      if (!mounted || !controller.isReady) return;
      if (columns.isEmpty) {
        await goTo(number);
        return;
      }
      final box = last ? columns.last : columns.first;
      await _showBox(
        box,
        top: last ? math.max(box.top, box.bottom - _shownHeight(box)) : null,
      );
    } catch (_) {
      await goTo(number);
    }
  }

  /// How much of the height fits while [box] fills the width.
  double _shownHeight(Rect box) =>
      controller.viewSize.height * box.width * 1.06 / controller.viewSize.width;

  Future<void> _turnColumn(bool forward) async {
    final List<Rect> columns;
    try {
      columns = await _columns(page);
    } catch (_) {
      await _openColumn(page + (forward ? 1 : -1), last: !forward);
      return;
    }
    if (!mounted || !controller.isReady) return;
    final shown = controller.visibleRect;
    var at = columns.indexWhere(
      (box) => shown.center.dx >= box.left && shown.center.dx <= box.right,
    );
    if (at < 0) at = 0;
    if (columns.isEmpty) {
      await _openColumn(page + (forward ? 1 : -1), last: !forward);
      return;
    }
    final box = columns[at];
    final height = _shownHeight(box);
    if (forward && box.bottom - shown.bottom > 12) {
      await _showBox(
        box,
        top: math.min(shown.top + height * .9, box.bottom - height + 12),
      );
    } else if (!forward && shown.top - box.top > 12) {
      await _showBox(box, top: math.max(box.top - 6, shown.top - height * .9));
    } else if (at + (forward ? 1 : -1) case final next
        when next >= 0 && next < columns.length) {
      await _showBox(
        columns[next],
        top: forward
            ? null
            : math.max(columns[next].top, columns[next].bottom - height),
      );
    } else {
      await _openColumn(page + (forward ? 1 : -1), last: !forward);
    }
  }

  /// Goes to the next page with a picture.
  Future<void> _toPicture(bool forward) async {
    if (!controller.isReady) return;
    final document = controller.document;
    final reader = _pageReader(document);
    try {
      await _lookForPicture(document, reader, forward);
    } finally {
      unawaited(reader.close());
    }
  }

  Future<void> _lookForPicture(
    PdfDocument document,
    PageReader reader,
    bool forward,
  ) async {
    final run = ++_pictureRun;
    final by = forward ? 1 : -1;
    final watch = Stopwatch()..start();
    for (var at = page + by; at >= 1 && at <= count; at += by) {
      List<Rect> places;
      try {
        places = await findPictures(await reader.page(at));
      } catch (_) {
        places = const [];
      }
      if (!mounted ||
          run != _pictureRun ||
          !controller.isReady ||
          !identical(document, controller.document)) {
        return;
      }
      if (places.isNotEmpty) {
        await goTo(at);
        if (_paged || !mounted || !controller.isReady) return;
        final rect = controller.layout.pageLayouts[at - 1];
        final height = controller.visibleRect.height;
        final box = _onPage(rect, places.first);
        await controller.goToPosition(
          documentOffset: Offset(
            controller.visibleRect.left,
            math.max(rect.top, box.center.dy - height / 2),
          ),
          zoom: controller.currentZoom,
        );
        return;
      }
      if (watch.elapsed > const Duration(seconds: 2)) {
        watch.reset();
        notice('Looking for pictures… page $at');
      }
    }
    notice('There are no more pictures.');
  }

  // Other ways to read -------------------------------------------------------------------

  Future<void> _showFocusReader() async {
    if (!await _ready() || !mounted) return;
    final document = controller.document;
    final read = await showFocusReader(
      context,
      first: page,
      count: count,
      load: (page) async => paragraphsOf(await document.readText(page)),
    );
    if (read != null && mounted) await goTo(read);
  }

  Future<void> _skim() async {
    if (!await _ready() || !mounted) return;
    final read = await showSkim(context, controller.document, page);
    if (read != null && mounted) await goTo(read);
  }

  /// Opens the file that comes after this one, such as the next chapter.
  Future<void> _openNextFile() async {
    if (busy || _openingNext) return;
    _openingNext = true;
    try {
      final path = localPath;
      if (Platform.isWindows && path != null) {
        final files =
            await File(path).parent
                  .list()
                  .where(
                    (file) =>
                        file is File &&
                        file.path.toLowerCase().endsWith('.pdf'),
                  )
                  .map((file) => file.path)
                  .toList()
              ..sort(naturalOrder);
        final at = files.indexWhere(
          (file) => file.toLowerCase() == path.toLowerCase(),
        );
        if (at >= 0 && at + 1 < files.length) {
          await _openFromExplorer(files[at + 1]);
          return;
        }
      } else {
        // Android shows no folders, but the parts of a book have similar names.
        final parts = [
          for (final row in libraryRows)
            if (row['missing'] != 1)
              if ((row['id'], row['name'])
                  case (final String id, final String other)
                  when nameWithoutNumbers(other) == nameWithoutNumbers(name))
                (id, other),
        ]..sort((a, b) => naturalOrder(a.$2, b.$2));
        final at = parts.indexWhere((part) => part.$1 == documentId);
        if (at >= 0 && at + 1 < parts.length) {
          await openFromLibrary(parts[at + 1].$1);
          return;
        }
      }
      notice('This is the last file.');
    } on FileSystemException {
      notice('The next file could not be found.');
    } finally {
      _openingNext = false;
    }
  }

  /// Lets the page turn like paper. False when it should slide as usual.
  Future<bool> _startPaperTurn(int from, int to) async {
    if (!Look.paperTurn.value ||
        !_paged ||
        (to - from).abs() > (_twoPages ? 2 : 1) ||
        _calmly(GlassTokens.reveal) == Duration.zero) {
      return false;
    }
    final boundary = _pageKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return false;
    try {
      final image = await boundary.toImage(
        pixelRatio: math.min(2, MediaQuery.devicePixelRatioOf(context)),
      );
      if (!mounted) {
        image.dispose();
        return false;
      }
      _update(() => _turning = (image, to > from, ++_turns));
      return true;
    } catch (_) {
      return false;
    }
  }

  // Profiles and settings -----------------------------------------------------------------

  Map<String, Object?> _lookNow() => {
    ...Look.snapshot(),
    '_mode': _readingFilters.code,
    '_theme': widget.themeMode.name,
    if (ScreenLight.instance.changed) '_light': ?ScreenLight.instance.level,
  };

  void _chooseProfile(Profile profile) {
    Look.take(profile.values);
    Look.profile.value = profile.name;
    if (profile.values['_mode'] case final String code) {
      if (ReadingFilterSettings.fromCode(code) case final mode?) {
        _keepFilters(mode);
      }
    }
    for (final mode in ThemeMode.values) {
      if (mode.name == profile.values['_theme'] && mode != widget.themeMode) {
        unawaited(widget.onThemeChanged(mode));
      }
    }
    if (profile.values['_light'] case final num level) {
      unawaited(ScreenLight.instance.set(level.toDouble()));
    }
    unawaited(Senses.quiet(Look.quiet.value, ask: false));
    notice('Profile: ${profile.name}');
  }

  void _nextProfile() {
    final all = Profile.all;
    if (all.isEmpty) {
      unawaited(_showProfiles());
      return;
    }
    final now = all.indexWhere((p) => p.name == Look.profile.value);
    _chooseProfile(all[(now + 1) % all.length]);
  }

  Future<void> _showProfiles() =>
      showProfiles(context, now: _lookNow, onChoose: _chooseProfile);

  Future<void> _showLook([String section = '']) async {
    toolbarVisibility.setDialogOpen(true);
    try {
      await showLookSettings(context, section: section, onReset: _resetLook);
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }

  void _resetLook() {
    Look.reset();
    _night = false;
    _keepFilters(const ReadingFilterSettings());
    unawaited(Senses.quiet(false, ask: false));
    unawaited(
      _setLayout(
        layout.copyWith(
          toolbarDock: ToolbarDock.top,
          toolbarCollapsedToBubble: false,
        ),
      ),
    );
    if (ScreenLight.instance.own) {
      unawaited(ScreenLight.instance.followDevice());
    }
    notice('The look is normal again.');
  }

  Future<void> _toggleSideways() async {
    final at = page;
    final on = !Look.sideways.value;
    Look.sideways.value = on;
    _update(() => _byColumns = false);
    // The pages have other places once the viewer is built again.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !controller.isReady) return;
    await controller.goToPage(pageNumber: at, duration: Duration.zero);
  }

  List<ReaderMenuAction> _recentTools() => [
    for (final name in Look.recentTools.value)
      for (final action in ReaderShortcutAction.values)
        if (action.name == name)
          ReaderMenuAction(action.label, () {
            toolbarVisibility.onToolbarInteraction();
            _perform(action);
          }),
  ];

  void _toggleToolbarSet() {
    final study = Look.toolbarSet.value != 'study';
    Look.toolbarSet.value = study ? 'study' : 'reading';
    notice(study ? 'Toolbar for study' : 'Toolbar for reading');
  }

  void _toggleSound() {
    final on = Look.sound.value.isEmpty;
    Look.sound.value = on ? Look.lastSound.value : '';
    if (on) notice('Sound: ${tr(Sounds.names[Look.lastSound.value] ?? '')}');
  }

  /// The chapter that the page belongs to.
  String get _chapter {
    var best = '', from = 0;
    void look(List<BookmarkNode> nodes) {
      for (final node in nodes) {
        final start = _pageOfBookmark(node);
        if (start != null && start <= page && start >= from) {
          from = start;
          best = node.payload.title;
        }
        look(node.children);
      }
    }

    look(_bookmarkTree);
    return best;
  }

  /// How much higher the toolbar is than usual.
  double get _barExtra => layout.toolbarDock.isVertical
      ? 0
      : (Look.buttonScale.value - 1) * 40 + (Look.buttonNames.value ? 13 : 0);
}
