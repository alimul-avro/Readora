part of '../../main.dart';

/// Searching in the open PDF.
extension _ScreenSearch on _ReaderScreenState {
  SearchPattern _patternOf(String query) => SearchPattern(
    query.trim(),
    matchCase: _searchCaseSensitive,
    wholeWords: _prefs.wholeWords,
    plain: _prefs.plainSearch,
  );

  /// Looks for [query] from the current page on.
  void startSearch(String query) {
    if (!controller.isReady) return;
    if (query.trim().isEmpty) {
      searcher.resetTextSearch();
      return;
    }
    final pattern = _patternOf(query);
    if (pattern == searcher.pattern && searcher.matches.isNotEmpty) {
      unawaited(searchStep(true));
      return;
    }
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    _prefs.addSearch(query);
    _showMatches(query);
    unawaited(_persistState());
  }

  /// Marks what matches [query]. Without [go], the page stays where it is.
  void _showMatches(String query, {bool go = true}) {
    unawaited(controller.document.readyAll(from: page));
    searcher.startTextSearch(
      _patternOf(query),
      goToFirstMatch: go,
      startPageNumber: page,
      searchImmediately: true,
    );
    _activeSession?.search = query;
    _update(() {});
  }

  /// Another tab gets its own search back once its PDF is open.
  void _resumeSearch() {
    final query = _activeSession?.search ?? '';
    if (query.isEmpty || searcher.pattern != null) return;
    searchInput.text = query;
    _showMatches(query, go: false);
  }

  Future<void> searchStep(bool next) async {
    final matches = searcher.matches;
    if (matches.isEmpty) return;
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    if (searcher.currentIndex == null) {
      // Nothing was visited yet, so it goes on from this page.
      final after = matches.indexWhere((match) => match.pageNumber >= page);
      final before = matches.lastIndexWhere(
        (match) => match.pageNumber <= page,
      );
      await searcher.goToMatchOfIndex(
        next ? math.max(0, after) : (before < 0 ? matches.length - 1 : before),
      );
    } else if (next) {
      await searcher.goToNextMatch();
    } else {
      await searcher.goToPrevMatch();
    }
    _arrivedAtMatch();
  }

  Future<void> _goToMatch(int index) async {
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    await searcher.goToMatchOfIndex(index);
    _arrivedAtMatch();
  }

  void _arrivedAtMatch() {
    if (!mounted) return;
    _update(() {
      page = controller.pageNumber ?? page;
      _activeSession?.page = page;
    });
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  void _searchOption(VoidCallback change) {
    _update(change);
    if (searchInput.text.trim().isNotEmpty) _showMatches(searchInput.text);
  }

  String get _searchCount {
    final found = searcher.matches.length;
    final at = searcher.currentIndex;
    return [
      if (at != null && found > 0) '${at + 1}/$found' else '$found',
      if (searcher.isSearching) '…',
    ].join();
  }

  Widget _searchOverlay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassSurface(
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
                  onEditingComplete: () {},
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    hintText: tr('Search this document'),
                  ),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: tr('Search options'),
                icon: Icon(
                  Icons.tune,
                  size: 18,
                  color:
                      _searchCaseSensitive ||
                          _prefs.wholeWords ||
                          !_prefs.plainSearch
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                onSelected: (option) => _searchOption(
                  () => switch (option) {
                    0 => _searchCaseSensitive = !_searchCaseSensitive,
                    1 => _prefs.wholeWords = !_prefs.wholeWords,
                    _ => _prefs.plainSearch = !_prefs.plainSearch,
                  },
                ),
                itemBuilder: (context) => [
                  CheckedPopupMenuItem(
                    value: 0,
                    checked: _searchCaseSensitive,
                    child: const Text('Match capitals'),
                  ),
                  CheckedPopupMenuItem(
                    value: 1,
                    checked: _prefs.wholeWords,
                    child: const Text('Whole words only'),
                  ),
                  CheckedPopupMenuItem(
                    value: 2,
                    checked: _prefs.plainSearch,
                    child: const Text('Ignore accents'),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  _searchCount,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              GlassIconButton(
                icon: Icons.list,
                tooltip: 'List of results',
                size: 34,
                iconSize: 18,
                selected: _resultsShown,
                onPressed: searcher.matches.isEmpty
                    ? null
                    : () => _update(() => _resultsShown = !_resultsShown),
              ),
              GlassIconButton(
                icon: Icons.keyboard_arrow_up,
                tooltip: 'Previous match',
                size: 34,
                iconSize: 18,
                onPressed: searcher.matches.isNotEmpty
                    ? () => searchStep(false)
                    : null,
              ),
              GlassIconButton(
                icon: Icons.keyboard_arrow_down,
                tooltip: 'Next match',
                size: 34,
                iconSize: 18,
                onPressed: searcher.matches.isNotEmpty
                    ? () => searchStep(true)
                    : null,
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
        ),
        if (searcher.isSearching)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: LinearProgressIndicator(
              minHeight: 2,
              value: searcher.searchProgress,
            ),
          ),
        if (_resultsShown && searcher.matches.isNotEmpty)
          _searchResults(context),
        ValueListenableBuilder(
          valueListenable: searchInput,
          builder: (context, value, _) {
            final recent = _prefs.searches;
            if (value.text.isNotEmpty || recent.isEmpty) {
              return const SizedBox.shrink();
            }
            return _searchBox(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final query in recent)
                    ActionChip(
                      label: Text.own(query, overflow: TextOverflow.ellipsis),
                      onPressed: () {
                        searchInput.text = query;
                        startSearch(query);
                      },
                    ),
                  TextButton(
                    onPressed: _prefs.clearSearches,
                    child: const Text('Clear'),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _searchBox({required Widget child}) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: GlassSurface(
      tier: GlassTier.frosted,
      borderRadius: 16,
      padding: const EdgeInsets.all(8),
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );

  Widget _searchResults(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matches = searcher.matches;
    return _searchBox(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .45,
        ),
        child: ListView.builder(
          shrinkWrap: matches.length < 12,
          padding: EdgeInsets.zero,
          itemCount: matches.length,
          itemBuilder: (context, index) {
            final match = matches[index];
            final hit = textAround(
              match.pageText.fullText,
              match.start,
              match.end,
            );
            return ListTile(
              dense: true,
              selected: index == searcher.currentIndex,
              title: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: hit.before),
                    TextSpan(
                      text: hit.match,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                    TextSpan(text: hit.after),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text('${match.pageNumber}'),
              onTap: () => unawaited(_goToMatch(index)),
            );
          },
        ),
      ),
    );
  }

  /// Small marks at the right edge, where the matches are in the whole PDF.
  Widget _searchTicks(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final matches = searcher.matches;
        if (matches.isEmpty || count < 1) return;
        final target =
            details.localPosition.dy / constraints.maxHeight * count + .5;
        var best = 0;
        for (var i = 1; i < matches.length; i++) {
          if ((matches[i].pageNumber - target).abs() <
              (matches[best].pageNumber - target).abs()) {
            best = i;
          }
        }
        unawaited(_goToMatch(best));
      },
      child: CustomPaint(
        painter: SearchTicks(
          pages: {for (final match in searcher.matches) match.pageNumber},
          pageCount: count,
          current: page,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}
