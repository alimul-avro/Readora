part of '../../main.dart';

/// Writing changes into the PDF, copies and passwords.
extension _ScreenSaving on _ReaderScreenState {
  void _onMarkupChanged() {
    _viewer = null;
    toolbarVisibility.setPinnedOpen(searchVisible || markupController.active);
    if (mounted) _update(() {});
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
    _workTimer?.cancel();
    _workTimer = Timer(const Duration(milliseconds: 500), _writeWork);
    if (!_savesByItself || !hasPendingBookmarkEdits) return;
    _autoSaveTimer = Timer(_prefs.saveDelay, () {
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
      if (mounted &&
          hasPendingBookmarkEdits &&
          !(_inUseTimer?.isActive ?? false)) {
        _scheduleAutoSave();
      }
    }
  }

  Future<bool> _save(bool quiet) async {
    final id = documentId;
    final tree = _bookmarkTree;
    final pages = Map<String, int>.of(_bookmarkOverrides);
    final tops = BookmarkTops.of(_topsHere);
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
    _update(() {
      if (!quiet) busy = true;
      _activeSession?.saveState = DocumentSaveState.saving;
    });
    final path = localPath!;
    try {
      unawaited(_warnOfSpace(path));
      final digest = await _whenFree(
        () => Platform.isAndroid
            ? _appendOnAndroid(changes)
            : appendToPdf(path, sourceDigest!, changes, password: _password),
        quiet: quiet,
      );
      _staleFiles.add(path);
      if (!mounted || documentId != id) return true;
      _saves++;
      _update(() {
        sourceDigest = digest;
        _autoSaveFailed = false;
        for (final mark in added) {
          mark.stored = true;
        }
        _removedMarks = [
          for (final mark in _removedMarks)
            if (!removed.contains(mark)) mark,
        ];
        if (bookmarks) _bookmarksSaved(tree, pages, tops);
        _activeSession?.saveState = DocumentSaveState.saved;
        if (removed.any((mark) => mark.shown)) _reloadViewer();
      });
      if (bookmarks) await _clearSavedOverrides();
      await _writeWork();
      if (quiet) _showSaved();
      _offerTidy();
      unawaited(_rememberContent());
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
      if (quiet && mounted && documentId == id && _isInUse(text)) {
        notice(
          'Another program is using "$name". Your changes are kept, and Readora tries again in a minute.',
          kind: ReadoraNotificationKind.warning,
        );
        _update(() {
          _activeSession?.saveState = DocumentSaveState.unsaved;
        });
        _inUseTimer?.cancel();
        _inUseTimer = Timer(const Duration(minutes: 1), () {
          if (mounted && documentId == id) {
            unawaited(saveInPlace(quiet: true));
          }
        });
        return false;
      }
      if (mounted && documentId == id) {
        _update(() {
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
      if (mounted && !quiet) _update(() => busy = false);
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
    if (localPath case final path?) _newFileRevision(path);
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
          decoration: InputDecoration(
            labelText: tr('New PDF file name'),
            hintText: tr('document_saved.pdf'),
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
    _update(() => busy = true);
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
      _update(() {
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
      if (mounted) _update(() => busy = false);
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
    _update(() => busy = true);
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
      if (mounted) _update(() => busy = false);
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
      _update(() => busy = true);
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
      if (mounted) _update(() => busy = false);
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
      _update(() => busy = true);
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
      if (mounted) _update(() => busy = false);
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
    _update(() {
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

  Future<void> exportMarkupPdf() async {
    await _settleSaves();
    if (busy || !hasDocument || !markupController.hasShapes) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice('Exporting markup is unavailable for this document provider.');
      return;
    }
    _update(() => busy = true);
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
      if (mounted) _update(() => busy = false);
    }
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
    await _rewrite(
      doing: next.isEmpty ? 'Removing the password…' : 'Protecting "$name"…',
      write: (target) =>
          changePassword(path, target, oldPassword: _password, password: next),
      done: next.isEmpty
          ? 'The password was removed.'
          : 'The PDF opens only with the password now.',
      after: () async {
        if (next.isEmpty) {
          _passwords.remove(id);
        } else {
          _passwords[id] = next;
          await _covers.remove(id);
        }
      },
    );
  }

  /// Writes the open PDF anew with [write], and opens it again at the same place.
  Future<bool> _rewrite({
    required String doing,
    required Future<void> Function(String target) write,
    required String done,
    Future<void> Function()? after,
  }) async {
    final path = localPath;
    if (path == null || busy) return false;
    final place = currentDestination();
    final target = Platform.isAndroid
        ? '${Directory.systemTemp.path}/readora-staged-${DateTime.now().microsecondsSinceEpoch}.pdf'
        : '$path.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final progress = _notifications.notify(
      message: doing,
      kind: ReadoraNotificationKind.progress,
    );
    _update(() => busy = true);
    try {
      await write(target);
      if (!mounted) return false;
      final String? digest;
      if (Platform.isAndroid) {
        digest = await _replaceOnAndroid(target);
      } else {
        if (await fingerprint(path) != sourceDigest) {
          throw StateError('The PDF changed since it was opened.');
        }
        if (documentId case final id?) _letGoOfDocument(id);
        _update(() => _viewerClosed = true);
        digest = await _replaceFile(target, path);
      }
      await after?.call();
      sourceDigest = digest;
      notice(done, kind: ReadoraNotificationKind.success);
      return true;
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
      return false;
    } finally {
      await _deleteStaged(target);
      _notifications.dismissById(progress);
      if (mounted) {
        _update(() {
          busy = false;
          _viewerClosed = false;
          _pendingRestore = place;
          _openingViewer = true;
          for (final mark in _marks) {
            mark.shown = mark.stored;
          }
          _newFileRevision(path);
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
            decoration: InputDecoration(labelText: tr(label), errorText: error),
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
}
