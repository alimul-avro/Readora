part of '../../main.dart';

/// Highlights, underlines and notes.
extension _ScreenMarks on _ReaderScreenState {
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
          // Saved just before the app was ended.
          own.removeWhere(
            (mark) => !mark.stored && found.any((other) => other.isSame(mark)),
          );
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
    _update(() {
      change();
      _viewer = null;
    });
    if (controller.isReady) controller.invalidate();
  }

  Future<void> _addMarks(
    List<TextMark> marks, {
    String? message,
    VoidCallback? onUndo,
  }) async {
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
      message ?? '${marks.first.kind.label} added.',
      actionLabel: 'Undo',
      onAction: onUndo ?? () => _removeMarks(marks),
    );
  }

  /// Puts [next] in the place of [old]. Undo brings a copy of [old] back.
  Future<void> _replaceMark(TextMark old, TextMark next, String message) async {
    _removeMarks([old]);
    await _addMarks(
      [next],
      message: message,
      onUndo: () {
        _removeMarks([next]);
        unawaited(_addMarks([old.changed()], message: 'Changed back.'));
      },
    );
  }

  /// Shows the handles and the buttons of [mark].
  Future<void> _chooseMark(TextMark? mark) async {
    if (mark == null) {
      if (_chosenMark != null) _changeMarks(() => _chosenMark = null);
      return;
    }
    final document = controller.document;
    try {
      final text = await document.pages[mark.page - 1].loadStructuredText(
        ensureLoaded: true,
      );
      if (!mounted || !controller.isReady || controller.document != document) {
        return;
      }
      _changeMarks(() => _chosenMark = (mark: mark, text: text));
    } catch (_) {
      // Without the text of the page there is nothing to hold on to.
    }
  }

  /// What lies on a page so that its marks can be moved and changed.
  List<Widget> _markOverlays(Rect pageRect, PdfPage page) {
    if (localPath == null || _activeReadOnly || !controller.isReady) {
      return const [];
    }
    final notes = [
      for (final mark in _marks)
        if (mark.kind == MarkKind.note && mark.page == page.pageNumber) mark,
    ];
    final chosen = _chosenMark;
    return [
      if (notes.isNotEmpty)
        Positioned.fill(
          child: NoteHandles(
            page: page,
            pageRect: pageRect,
            notes: notes,
            onMoved: (note, x, y) => unawaited(
              _replaceMark(
                note,
                note.changed(rects: [(x, y - noteSize, x + noteSize, y)]),
                'Note moved.',
              ),
            ),
          ),
        ),
      if (chosen != null && chosen.mark.page == page.pageNumber)
        Positioned.fill(
          child: MarkHandles(
            key: ValueKey((chosen.mark.name, chosen.mark.object)),
            page: page,
            pageRect: pageRect,
            mark: chosen.mark,
            text: chosen.text,
            onChanged: (rects, text) {
              final next = chosen.mark.changed(rects: rects, text: text);
              unawaited(
                _replaceMark(chosen.mark, next, '${next.kind.label} changed.'),
              );
              _changeMarks(() => _chosenMark = (mark: next, text: chosen.text));
            },
            onColor: () {
              unawaited(_chooseMark(null));
              unawaited(_changeMarkColor(chosen.mark));
            },
            onRemove: () {
              unawaited(_chooseMark(null));
              _removeMarks([chosen.mark]);
            },
            onClose: () => unawaited(_chooseMark(null)),
          ),
        ),
    ];
  }

  (int, double)? _markupStyle(String tool) =>
      switch (_prefs.markupStyles[tool]) {
        [final int color, final num width] => (color, width.toDouble()),
        _ => null,
      };

  /// Puts the drawings into the PDF, where every program shows them.
  Future<void> _embedDrawings() async {
    if (!markupController.hasShapes) {
      notice('There are no drawings. Draw with the markup tools first.');
      return;
    }
    if (!await _readyForFile()) return;
    final shapes = markupController.allShapes;
    final done = await _changeNow(
      MarkupChange([for (final shape in shapes) shape.encode()]),
      doing: 'Putting the drawings into the PDF…',
      done: 'The drawings are in the PDF now. Show all highlights and notes to remove one.',
      onSaved: () => markupController
        ..setActive(false)
        ..takeAll(),
    );
    if (done) await _persistMarkup();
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
        label: tr(label),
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
      if (mark.kind != MarkKind.note && mark.kind != MarkKind.drawing) {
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
    if (text.isEmpty) {
      _removeMarks([note]);
      return;
    }
    await _replaceMark(note, note.changed(text: text), 'Note changed.');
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
          decoration: InputDecoration(hintText: tr('Text of the note')),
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
    final chosen = await showMarksDialog(
      context,
      marks: () => [
        for (final mark in _marks)
          switch (texts[(mark.name, mark.object)]) {
            final text? when text != mark.text => TextMark(
              page: mark.page,
              kind: mark.kind,
              rects: mark.rects,
              text: text,
              color: mark.color,
              name: mark.name,
              object: mark.object,
              stored: mark.stored,
              shown: mark.shown,
            ),
            _ => mark,
          },
      ],
      onRemove: (mark) => _removeMarks([mark]),
    );
    if (chosen == null || !mounted) return;
    await goTo(chosen.page);
    if (!mounted) return;
    final mark = _marks.where(chosen.isSame).firstOrNull;
    if (mark == null) return;
    if (mark.kind == MarkKind.note) {
      await _editNote(mark);
    } else if (mark.kind != MarkKind.drawing) {
      await _chooseMark(mark);
    }
  }
}
