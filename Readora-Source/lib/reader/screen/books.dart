part of '../../main.dart';

/// Books that are not PDFs. They open above the reader, without a tab.
extension _ScreenBooks on _ReaderScreenState {
  Future<bool> _isBook(String path, String name) async {
    if (extensionOf(name) == 'pdf') return false;
    if (isBook(name) || isBook(path)) return true;
    // Android doesn't always tell the whole name.
    try {
      return await looksLikeBook(path);
    } catch (_) {
      return false;
    }
  }

  void _closeBook() {
    final route = _bookRoute;
    _bookRoute = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  Future<void> _openBook(String path, Uri? uri, String name, int? size) async {
    final id = (uri ?? Uri.file(path)).toString();
    _covers.pause();
    final progress = _notifications.notify(
      message: 'Opening "$name"…',
      kind: ReadoraNotificationKind.progress,
    );
    final Book book;
    try {
      book = await openBook(path, name: isBook(name) ? name : path);
    } on BookProblem catch (problem) {
      notice(problem.message, kind: ReadoraNotificationKind.error);
      return;
    } on FileSystemException {
      notice(
        'The book could not be read. It may have been moved or deleted.',
        kind: ReadoraNotificationKind.error,
      );
      return;
    } finally {
      _notifications.dismissById(progress);
    }
    if (!mounted) return;
    var notes = BookNotes();
    final key = BookNotes.settingKey(id);
    try {
      await database.ensureDocument(id, name);
      await database.setMissing(id, false);
      await database.rememberContent(
        id,
        pages: 100,
        size: size ?? await File(path).length(),
        content: '',
      );
      notes = BookNotes.decode(await database.setting(key), book.blocks.length);
    } catch (_) {
      notice(
        'Reading history could not be loaded.',
        kind: ReadoraNotificationKind.warning,
      );
    }
    if (!mounted) return;
    if (book.cover case final cover?) {
      unawaited(_covers.makeFrom(id, cover).catchError((_) {}));
    }
    _closeBook();
    final route = MaterialPageRoute<void>(
      builder: (context) => GlassScope(
        mode: _prefs.contrast ? GlassMode.solid : glassMode,
        child: BookScreen(
          book: book,
          name: name,
          notes: notes,
          onSave: (notes, percent) async {
            try {
              await database.setSetting(key, notes.encode());
              await database.savePercent(id, percent);
            } catch (_) {
              // The next save tries again.
            }
          },
          onLink: (link) => unawaited(_openLink(link)),
          onLook: () => _showLook('Text of books and “Text only”'),
          onSettings: showSettings,
          readingRate: _readingRate,
          onRate: _setReadingRate,
        ),
      ),
    );
    _bookRoute = route;
    unawaited(
      Navigator.of(context).push(route).then((_) async {
        if (identical(_bookRoute, route)) _bookRoute = null;
        // The place is saved while the book closes.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (mounted) await refreshLibrary();
      }),
    );
  }
}
