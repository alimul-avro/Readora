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
}
