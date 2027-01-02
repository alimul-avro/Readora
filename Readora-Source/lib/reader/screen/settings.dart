part of '../../main.dart';

/// Settings of the reader: loading, saving and the dialogs.
extension _ScreenSettings on _ReaderScreenState {
  Future<void> _loadReadora2Preferences() async {
    try {
      final modeRaw = await database.setting('workspace_mode');
      final filterRaw = await database.setting('reading_filter');
      final brightRaw = await database.setting('reading_brightness');
      final lookRaw = await database.setting('reading_look');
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
      _update(() {
        _workspaceMode = Platform.isWindows
            ? WorkspaceMode.fromName(modeRaw)
            : WorkspaceMode.tabs;
        _lastFilters =
            ReadingFilterSettings.fromCode(lookRaw ?? '') ??
            ReadingFilterSettings(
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
    _update(() => _workspaceMode = effective);
    try {
      await database.setSetting('workspace_mode', effective.name);
    } catch (_) {}
    notice('Workspace mode set to ${effective.label}.');
  }

  /// Changes what is seen now: the night mode at night, and the usual one else.
  Future<void> _setReadingFilters(ReadingFilterSettings next) async {
    if (_night) {
      Look.nightMode.value = next.code;
    } else {
      _keepFilters(next);
    }
  }

  Future<void> _setNotificationsEnabled(bool enabled) async {
    _notifications.setEnabled(enabled);
    if (mounted) _update(() {});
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
      _update(() => _bookmarkDragEnabled = raw == 'true');
    } catch (_) {
      // Platform default remains active when setting is absent.
    }
  }

  Future<void> _setBookmarkDragEnabled(bool enabled) async {
    _update(() => _bookmarkDragEnabled = enabled);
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

  Future<void> _loadWorkspace() async {
    try {
      final stored = await database.panelPreference('outline');
      if (!mounted || stored == null) return;
      _update(() => layout = WorkspaceLayout.decode(stored));
    } catch (_) {
      // Keep the default workspace if preferences cannot be read.
    }
  }

  Future<void> _setLayout(WorkspaceLayout next) async {
    _update(() => layout = next);
    try {
      await database.setPanelPreference('outline', next.encode());
    } catch (_) {
      // Workspace persistence is best effort; the UI remains usable.
    }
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
              'A fast and private reader for PDFs and books on Windows and Android.',
              style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final (icon, text) in const [
                      (Icons.speed, 'Opens PDFs over 1 GB in moments'),
                      (
                        Icons.bookmark_outline,
                        'Bookmarks and highlights saved in the PDF itself',
                      ),
                      (
                        Icons.menu_book_outlined,
                        'EPUB, MOBI, comics, Word and more',
                      ),
                      (
                        Icons.brightness_6_outlined,
                        'Screen brightness, reading modes and themes',
                      ),
                      (
                        Icons.keyboard_outlined,
                        'Shortcuts and toolbars that you can change',
                      ),
                      (
                        Icons.lock_outline,
                        'PDF passwords and app lock, no account, no cloud',
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              icon,
                              size: 18,
                              color: Theme.of(dialogContext)
                                  .colorScheme
                                  .primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(text)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (icon, text, link) in const [
                  (Icons.code, 'GitHub', 'https://github.com/$kUpdateRepo'),
                  (
                    Icons.language,
                    'Website',
                    'https://alimul-avro.github.io/projects/readora/',
                  ),
                ])
                  TextButton.icon(
                    onPressed: () async {
                      if (!await Device.openLink(Uri.parse(link))) {
                        notice('The link could not be opened.');
                      }
                    },
                    icon: Icon(icon, size: 18),
                    label: Text(text),
                  ),
              ],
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
                      const LookSettings(),
                      for (final (icon, label, open) in [
                        (
                          Icons.palette_outlined,
                          'Look and comfort…',
                          _showLook,
                        ),
                        (Icons.person_outline, 'Profiles…', _showProfiles),
                      ])
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          leading: Icon(icon, size: 19),
                          title: Text(label),
                          onTap: () {
                            Navigator.pop(dialogContext);
                            unawaited(open());
                          },
                        ),
                      const Divider(),
                      Text(
                        'Speed and battery',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      const EffortSettings(),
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
                      if (_autoSave) const SaveDelaySettings(),
                      const Divider(),
                      Text(
                        'Toolbar & Panels',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      ListenableBuilder(
                        listenable: _prefs,
                        builder: (context, _) => ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          title: const Text('Scrollbar'),
                          subtitle: const Text(
                            'Comes when the pages move or the pointer is near the edge.',
                            style: TextStyle(fontSize: 11),
                          ),
                          trailing: DropdownButton<ScrollbarShown>(
                            value: ScrollbarShown.fromName(
                              Look.scrollbar.value,
                            ),
                            isDense: true,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final shown in ScrollbarShown.values)
                                DropdownMenuItem(
                                  value: shown,
                                  child: Text(shown.label),
                                ),
                            ],
                            onChanged: (shown) {
                              if (shown != null) {
                                Look.scrollbar.value = shown.name;
                              }
                            },
                          ),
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
                      const PanelSettings(),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.tune, size: 19),
                        title: const Text('Toolbar buttons…'),
                        onTap: () => unawaited(showToolbarButtons(context)),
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
                        'Privacy',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      const PrivacySettings(),
                      const Divider(),
                      Text(
                        'Updates, Performance & Info',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: UpdateSettings(bengali: Language.isBangla),
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.backup_outlined, size: 19),
                        title: const Text('Backup…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_showBackup());
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(Icons.folder_outlined, size: 19),
                        title: const Text('Storage…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_showStorage());
                        },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: const Icon(
                          Icons.bug_report_outlined,
                          size: 19,
                        ),
                        title: const Text('Report a problem…'),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_showReport());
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
                              pageImageCacheBytes: _imageBytes,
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
    onExport: () => _saveText(
      'Readora shortcuts.json',
      ReaderShortcuts.encode(),
      'Shortcuts exported.',
    ),
    onImport: () async {
      final text = await _readText('Choose a file with shortcuts');
      if (text == null) return false;
      try {
        if (jsonDecode(text) is! Map || text.contains('readora_backup')) {
          throw const FormatException();
        }
      } on FormatException {
        notice('That file has no shortcuts.');
        return false;
      }
      ReaderShortcuts.restore(text);
      notice('Shortcuts imported.', kind: ReadoraNotificationKind.success);
      return true;
    },
    onChanged: () {
      // The tooltips show the new keys.
      if (mounted) _update(() {});
      unawaited(
        database
            .setSetting('shortcuts', ReaderShortcuts.encode())
            .catchError((_) {}),
      );
    },
  );

  /// Asks where to put [text], and says when it is there.
  Future<void> _saveText(String fileName, String text, String done) async {
    try {
      final saved = await FilePicker.saveFile(
        fileName: fileName,
        mimeType: 'application/json',
        bytes: utf8.encode(text),
      );
      if (saved != null) notice(done, kind: ReadoraNotificationKind.success);
    } catch (_) {
      notice(
        'The file could not be saved.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<String?> _readText(String title) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: title,
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null) return null;
      return utf8.decode(await file.readAsBytes());
    } catch (_) {
      notice(
        'The file could not be read.',
        kind: ReadoraNotificationKind.error,
      );
      return null;
    }
  }

  Future<void> _showBackup() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Backup'),
        content: const Text(
          'A backup holds your settings, shortcuts, library, reading places and '
          'drawings that are not in a PDF yet. It does not hold PDFs or your PIN. '
          'The file is not encrypted and shows the names of your PDFs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'restore'),
            child: const Text('Restore…'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Back up…'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'save') {
      await _persistState();
      await _saveText(
        'Readora backup.json',
        await database.backup(),
        'Backup saved.',
      );
      return;
    }
    final text = await _readText('Choose a backup of Readora');
    if (text == null || !mounted) return;
    try {
      final books = await database.restoreBackup(text);
      if (!mounted) return;
      _prefs.attach(
        await database.setting(Preferences.key),
        database.setSetting,
      );
      await widget.onThemeChanged(
        ThemeMode.values.asNameMap()[await database.setting('theme')] ??
            ThemeMode.system,
      );
      await _loadReadora2Preferences();
      await _loadGlass();
      await _loadToolbarSettings();
      await _loadBookmarkAutoHideSettings();
      await _loadBookmarkDragSetting();
      await _loadWorkspace();
      await refreshLibrary();
      notice(
        books == 0
            ? 'Settings restored. All reading places here are newer.'
            : 'Settings and $books reading places restored.',
        kind: ReadoraNotificationKind.success,
      );
    } catch (_) {
      notice(
        'That file is not a backup of Readora. Nothing was changed.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<void> _showReadingFiltersDialog() async {
    toolbarVisibility.setDialogOpen(true);
    final preview = await _pagePreview();
    var more = false;
    try {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => ReadingFilterDialog(
            settings: _shownFilters,
            preview: preview,
            folderHasMode: _folderMode != null,
            onFolder: _folder == null
                ? null
                : () {
                    _toggleFolderMode();
                    setDialogState(() {});
                  },
            onMore: () {
              more = true;
              Navigator.pop(dialogContext);
            },
            onChanged: (next) {
              unawaited(_setReadingFilters(next));
              setDialogState(() {});
            },
          ),
        ),
      );
    } finally {
      toolbarVisibility.setDialogOpen(false);
      // The dialog fades out with the picture still in it.
      if (preview != null) {
        Timer(const Duration(seconds: 1), preview.dispose);
      }
    }
    if (more && mounted) await _showLook('Night mode by itself');
  }

  Future<void> _setAutoSave(bool on) async {
    _update(() {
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

  Future<void> _loadGlass() async {
    try {
      final stored = await database.setting('glass');
      if (!mounted) return;
      _update(
        () => glassMode = stored == 'solid' ? GlassMode.solid : GlassMode.blur,
      );
    } catch (_) {
      // Settings are optional; blur stays the default.
    }
  }

  Future<void> _setGlass(GlassMode mode) async {
    _update(() => glassMode = mode);
    try {
      await database.setSetting('glass', mode.name);
    } catch (_) {
      notice('The display preference could not be saved.');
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

  Future<void> _setKeepScreenOn(bool on) async {
    _update(() => _keepScreenOn = on);
    try {
      await database.setSetting('keep_screen_on', '$on');
    } catch (_) {
      notice('The setting could not be saved.');
    }
  }
}
