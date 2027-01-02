import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/language.dart';

enum ShortcutGroup {
  files('Files'),
  pages('Pages'),
  view('View'),
  bookmarks('Bookmarks and notes');

  const ShortcutGroup(this.label);

  final String label;
}

/// Everything that a key can do in Readora.
enum ReaderShortcutAction {
  openFile('Open a PDF or a book', ShortcutGroup.files, allowInLibrary: true),
  save('Save', ShortcutGroup.files),
  saveCopy('Save a copy', ShortcutGroup.files),
  print('Print', ShortcutGroup.files),
  closeTab('Close the tab', ShortcutGroup.files),
  nextTab('Next tab', ShortcutGroup.files),
  previousTab('Previous tab', ShortcutGroup.files),
  toggleExplorer('Mini Explorer', ShortcutGroup.files, allowInLibrary: true),
  openSettings('Settings', ShortcutGroup.files, allowInLibrary: true),
  allTools('All tools', ShortcutGroup.files, allowInLibrary: true),
  backup(
    'Back up or restore settings and places',
    ShortcutGroup.files,
    allowInLibrary: true,
  ),
  reportProblem('Report a problem', ShortcutGroup.files, allowInLibrary: true),
  toolbarButtons('Toolbar buttons', ShortcutGroup.view),
  openShortcuts(
    'Keyboard shortcuts',
    ShortcutGroup.files,
    allowInLibrary: true,
  ),
  searchLibrary(
    'Search inside all PDFs',
    ShortcutGroup.files,
    allowInLibrary: true,
  ),
  lockApp('Lock Readora', ShortcutGroup.files, allowInLibrary: true),
  password('Password of the PDF', ShortcutGroup.files),
  mergePdfs('Merge PDFs', ShortcutGroup.files, allowInLibrary: true),
  splitPdf('Split the PDF', ShortcutGroup.files),
  shrinkPdf('Make the PDF smaller', ShortcutGroup.files),
  tidyPdf('Tidy the PDF', ShortcutGroup.files),
  nextPage('Next page', ShortcutGroup.pages, allowRepeat: true),
  previousPage('Previous page', ShortcutGroup.pages, allowRepeat: true),
  nextScreen('Down by one screen', ShortcutGroup.pages, allowRepeat: true),
  previousScreen('Up by one screen', ShortcutGroup.pages, allowRepeat: true),
  firstPage('First page', ShortcutGroup.pages),
  lastPage('Last page', ShortcutGroup.pages),
  goToPage('Go to page', ShortcutGroup.pages),
  historyBack('Back to where you were', ShortcutGroup.pages),
  historyForward('Forward again', ShortcutGroup.pages),
  showThumbnails('Page thumbnails', ShortcutGroup.pages),
  organizePages('Organize pages', ShortcutGroup.pages),
  readAloud('Read aloud', ShortcutGroup.pages),
  focusReading('One paragraph or word at a time', ShortcutGroup.pages),
  skimPages('Skim through the pages', ShortcutGroup.pages),
  nextPicture('Next picture', ShortcutGroup.pages),
  previousPicture('Previous picture', ShortcutGroup.pages),
  nextFile('Next PDF of the folder', ShortcutGroup.pages),
  openSearch('Search', ShortcutGroup.pages),
  nextMatch('Next search result', ShortcutGroup.pages, allowRepeat: true),
  previousMatch(
    'Previous search result',
    ShortcutGroup.pages,
    allowRepeat: true,
  ),
  zoomIn('Zoom in', ShortcutGroup.view, allowRepeat: true),
  zoomOut('Zoom out', ShortcutGroup.view, allowRepeat: true),
  resetZoom('Reset zoom', ShortcutGroup.view),
  toggleSinglePage('Single page mode', ShortcutGroup.view),
  toggleTwoPages('Two pages side by side', ShortcutGroup.view),
  fitPage('Fit page', ShortcutGroup.view),
  cropMargins('Crop white margins', ShortcutGroup.view),
  toggleAutoScroll('Auto-scroll', ShortcutGroup.view),
  rotateClockwise('Rotate clockwise', ShortcutGroup.view),
  rotateCounterclockwise('Rotate counterclockwise', ShortcutGroup.view),
  sideways('Turn pages from side to side', ShortcutGroup.view),
  columnMode('One column after the other', ShortcutGroup.view),
  textView('Text only', ShortcutGroup.view),
  lockView('Lock zoom and rotation', ShortcutGroup.view),
  timeLeft('Time left in the chapter', ShortcutGroup.view),
  openFilters('Brightness and filters', ShortcutGroup.view),
  nextReadingMode('Next reading mode', ShortcutGroup.view),
  screenBrighter('Brighter screen', ShortcutGroup.view, allowRepeat: true),
  screenDarker('Darker screen', ShortcutGroup.view, allowRepeat: true),
  lowestLight('Lowest brightness and back', ShortcutGroup.view),
  lookSettings('Look and comfort', ShortcutGroup.view, allowInLibrary: true),
  profiles('Profiles', ShortcutGroup.view, allowInLibrary: true),
  nextProfile('Next profile', ShortcutGroup.view, allowInLibrary: true),
  toolbarSet('Toolbar for reading or study', ShortcutGroup.view),
  backgroundSound('Sound while reading', ShortcutGroup.view),
  lockTouch('Lock touches', ShortcutGroup.view),
  oneHanded('For one hand', ShortcutGroup.view, allowInLibrary: true),
  toggleFullScreen('Full screen', ShortcutGroup.view),
  toggleToolbar('Show or hide the toolbar', ShortcutGroup.view),
  scrollbar('Show or hide the scrollbar', ShortcutGroup.view),
  escape('Close or leave', ShortcutGroup.view),
  toggleBookmarkCurrentPage(
    'Add or remove a bookmark here',
    ShortcutGroup.bookmarks,
  ),
  toggleBookmarkPanel('Bookmarks', ShortcutGroup.bookmarks),
  cutBookmark('Cut bookmarks', ShortcutGroup.bookmarks),
  pasteBookmark('Paste bookmarks', ShortcutGroup.bookmarks),
  bookmarkHeadings('Make bookmarks from headings', ShortcutGroup.bookmarks),
  bookmarkContents(
    'Make bookmarks from the contents page',
    ShortcutGroup.bookmarks,
  ),
  checkBookmarks('Check the bookmarks', ShortcutGroup.bookmarks),
  importBookmarks('Import bookmarks', ShortcutGroup.bookmarks),
  exportBookmarks('Export bookmarks', ShortcutGroup.bookmarks),
  highlightColor('Highlight color', ShortcutGroup.bookmarks),
  embedDrawings('Put the drawings into the PDF', ShortcutGroup.bookmarks),
  eraser('Eraser', ShortcutGroup.bookmarks),
  exportMarks('Export highlights and notes', ShortcutGroup.bookmarks),
  fillForm('Fill in the form', ShortcutGroup.bookmarks),
  pen('Pen', ShortcutGroup.bookmarks),
  highlight('Highlight the selected text', ShortcutGroup.bookmarks),
  underline('Underline the selected text', ShortcutGroup.bookmarks),
  addNote('Add a note here', ShortcutGroup.bookmarks),
  showMarks('Highlights and notes', ShortcutGroup.bookmarks),
  toggleMarkup('Markup tools', ShortcutGroup.bookmarks),
  undoMarkup('Undo', ShortcutGroup.bookmarks),
  redoMarkup('Redo', ShortcutGroup.bookmarks),
  deleteSelectedMarkup('Delete the selected shape', ShortcutGroup.bookmarks);

  const ReaderShortcutAction(
    this.label,
    this.group, {
    this.allowInLibrary = false,
    this.allowRepeat = false,
  });

  final String label;
  final ShortcutGroup group;
  final bool allowInLibrary;
  final bool allowRepeat;
}

/// A key with the keys that are held down with it.
@immutable
class KeyCombo {
  const KeyCombo(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
  });

  /// [key] with what is held down now.
  factory KeyCombo.pressed(LogicalKeyboardKey key) {
    final keyboard = HardwareKeyboard.instance;
    return KeyCombo(
      key,
      control: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
    );
  }

  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;

  static final Map<LogicalKeyboardKey, String> _names = {
    LogicalKeyboardKey.arrowLeft: '←',
    LogicalKeyboardKey.arrowRight: '→',
    LogicalKeyboardKey.arrowUp: '↑',
    LogicalKeyboardKey.arrowDown: '↓',
    LogicalKeyboardKey.space: 'Space',
    LogicalKeyboardKey.escape: 'Esc',
    LogicalKeyboardKey.equal: '+',
    LogicalKeyboardKey.add: '+',
    LogicalKeyboardKey.minus: '-',
  };

  /// Such as `Ctrl+Shift+S`.
  String get label {
    final name = _names[key] ?? key.keyLabel;
    return [
      if (control) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      name.isEmpty ? 'Key ${key.keyId.toRadixString(16)}' : name,
    ].join('+');
  }

  static bool isModifier(LogicalKeyboardKey key) =>
      _modifiers.contains(key) || key.synonyms.any(_modifiers.contains);

  static final Set<LogicalKeyboardKey> _modifiers = {
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.altGraph,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.numLock,
    LogicalKeyboardKey.fn,
  };

  /// Why this can't be used for a shortcut, or null when it can.
  String? get problem {
    if (key == LogicalKeyboardKey.escape) return 'Esc always closes things.';
    if (!control && !alt) {
      if (key == LogicalKeyboardKey.tab || key == LogicalKeyboardKey.enter) {
        return '$label is needed to move between buttons and press them.';
      }
    }
    if (control &&
        !shift &&
        !alt &&
        (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyA)) {
      return '$label is needed to select and copy text.';
    }
    return null;
  }

  List<int> _encode() => [
    key.keyId,
    (control ? 1 : 0) | (shift ? 2 : 0) | (alt ? 4 : 0),
  ];

  static KeyCombo? _decode(Object? raw) {
    if (raw case [final int id, final int held]) {
      return KeyCombo(
        LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
        control: held & 1 != 0,
        shift: held & 2 != 0,
        alt: held & 4 != 0,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key == key &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt;

  @override
  int get hashCode => Object.hash(key, control, shift, alt);
}

/// The keys of all actions, with the changes that the user made.
abstract final class ReaderShortcuts {
  static final Map<ReaderShortcutAction, List<KeyCombo>> defaults = {
    ReaderShortcutAction.openFile: [
      KeyCombo(LogicalKeyboardKey.keyO, control: true),
    ],
    ReaderShortcutAction.save: [
      KeyCombo(LogicalKeyboardKey.keyS, control: true),
    ],
    ReaderShortcutAction.saveCopy: [
      KeyCombo(LogicalKeyboardKey.keyS, control: true, shift: true),
    ],
    ReaderShortcutAction.print: [
      KeyCombo(LogicalKeyboardKey.keyP, control: true),
    ],
    ReaderShortcutAction.closeTab: [
      KeyCombo(LogicalKeyboardKey.keyW, control: true),
    ],
    ReaderShortcutAction.nextTab: [
      KeyCombo(LogicalKeyboardKey.tab, control: true),
    ],
    ReaderShortcutAction.previousTab: [
      KeyCombo(LogicalKeyboardKey.tab, control: true, shift: true),
    ],
    ReaderShortcutAction.toggleExplorer: [
      KeyCombo(LogicalKeyboardKey.keyE, control: true),
    ],
    ReaderShortcutAction.openSettings: [
      KeyCombo(LogicalKeyboardKey.comma, control: true),
    ],
    ReaderShortcutAction.allTools: [
      KeyCombo(LogicalKeyboardKey.keyK, control: true),
    ],
    ReaderShortcutAction.openShortcuts: [KeyCombo(LogicalKeyboardKey.f1)],
    ReaderShortcutAction.searchLibrary: [
      KeyCombo(LogicalKeyboardKey.keyF, control: true, shift: true),
    ],
    ReaderShortcutAction.lockApp: [
      KeyCombo(LogicalKeyboardKey.keyL, control: true),
    ],
    // These have no key until the user gives them one.
    for (final action in const [
      ReaderShortcutAction.backup,
      ReaderShortcutAction.reportProblem,
      ReaderShortcutAction.toolbarButtons,
      ReaderShortcutAction.password,
      ReaderShortcutAction.mergePdfs,
      ReaderShortcutAction.splitPdf,
      ReaderShortcutAction.shrinkPdf,
      ReaderShortcutAction.tidyPdf,
      ReaderShortcutAction.checkBookmarks,
      ReaderShortcutAction.timeLeft,
      ReaderShortcutAction.bookmarkHeadings,
      ReaderShortcutAction.bookmarkContents,
      ReaderShortcutAction.importBookmarks,
      ReaderShortcutAction.exportBookmarks,
      ReaderShortcutAction.highlightColor,
      ReaderShortcutAction.embedDrawings,
      ReaderShortcutAction.eraser,
      ReaderShortcutAction.exportMarks,
      ReaderShortcutAction.fillForm,
      ReaderShortcutAction.focusReading,
      ReaderShortcutAction.skimPages,
      ReaderShortcutAction.columnMode,
      ReaderShortcutAction.nextPicture,
      ReaderShortcutAction.previousPicture,
      ReaderShortcutAction.sideways,
      ReaderShortcutAction.nextFile,
      ReaderShortcutAction.lockTouch,
      ReaderShortcutAction.oneHanded,
      ReaderShortcutAction.profiles,
      ReaderShortcutAction.backgroundSound,
      ReaderShortcutAction.lookSettings,
      ReaderShortcutAction.toolbarSet,
    ])
      action: [],
    ReaderShortcutAction.organizePages: [
      KeyCombo(LogicalKeyboardKey.keyO, control: true, shift: true),
    ],
    ReaderShortcutAction.readAloud: [
      KeyCombo(LogicalKeyboardKey.keyR, control: true, shift: true),
    ],
    ReaderShortcutAction.textView: [
      KeyCombo(LogicalKeyboardKey.keyT, control: true, shift: true),
    ],
    ReaderShortcutAction.lockView: [
      KeyCombo(LogicalKeyboardKey.keyL, control: true, shift: true),
    ],
    ReaderShortcutAction.pen: [
      KeyCombo(LogicalKeyboardKey.keyP, control: true, shift: true),
    ],
    ReaderShortcutAction.nextPage: [
      KeyCombo(LogicalKeyboardKey.arrowRight),
      KeyCombo(LogicalKeyboardKey.pageDown),
    ],
    ReaderShortcutAction.previousPage: [
      KeyCombo(LogicalKeyboardKey.arrowLeft),
      KeyCombo(LogicalKeyboardKey.pageUp),
    ],
    ReaderShortcutAction.nextScreen: [KeyCombo(LogicalKeyboardKey.space)],
    ReaderShortcutAction.previousScreen: [
      KeyCombo(LogicalKeyboardKey.space, shift: true),
    ],
    ReaderShortcutAction.firstPage: [KeyCombo(LogicalKeyboardKey.home)],
    ReaderShortcutAction.lastPage: [KeyCombo(LogicalKeyboardKey.end)],
    ReaderShortcutAction.goToPage: [
      KeyCombo(LogicalKeyboardKey.keyG, control: true),
    ],
    ReaderShortcutAction.historyBack: [
      KeyCombo(LogicalKeyboardKey.arrowLeft, alt: true),
    ],
    ReaderShortcutAction.historyForward: [
      KeyCombo(LogicalKeyboardKey.arrowRight, alt: true),
    ],
    ReaderShortcutAction.showThumbnails: [
      KeyCombo(LogicalKeyboardKey.keyT, control: true),
    ],
    ReaderShortcutAction.openSearch: [
      KeyCombo(LogicalKeyboardKey.keyF, control: true),
    ],
    ReaderShortcutAction.nextMatch: [KeyCombo(LogicalKeyboardKey.f3)],
    ReaderShortcutAction.previousMatch: [
      KeyCombo(LogicalKeyboardKey.f3, shift: true),
    ],
    ReaderShortcutAction.zoomIn: [
      KeyCombo(LogicalKeyboardKey.equal, control: true),
      KeyCombo(LogicalKeyboardKey.add, control: true),
      KeyCombo(LogicalKeyboardKey.numpadAdd, control: true),
      KeyCombo(LogicalKeyboardKey.equal, control: true, shift: true),
      KeyCombo(LogicalKeyboardKey.add, control: true, shift: true),
    ],
    ReaderShortcutAction.zoomOut: [
      KeyCombo(LogicalKeyboardKey.minus, control: true),
      KeyCombo(LogicalKeyboardKey.numpadSubtract, control: true),
    ],
    ReaderShortcutAction.resetZoom: [
      KeyCombo(LogicalKeyboardKey.digit0, control: true),
      KeyCombo(LogicalKeyboardKey.numpad0, control: true),
    ],
    ReaderShortcutAction.toggleSinglePage: [
      KeyCombo(LogicalKeyboardKey.digit1, control: true),
    ],
    ReaderShortcutAction.toggleTwoPages: [
      KeyCombo(LogicalKeyboardKey.digit2, control: true),
    ],
    ReaderShortcutAction.fitPage: [
      KeyCombo(LogicalKeyboardKey.digit3, control: true),
    ],
    ReaderShortcutAction.cropMargins: [
      KeyCombo(LogicalKeyboardKey.digit4, control: true),
    ],
    ReaderShortcutAction.toggleAutoScroll: [
      KeyCombo(LogicalKeyboardKey.keyA, control: true, shift: true),
    ],
    ReaderShortcutAction.rotateClockwise: [KeyCombo(LogicalKeyboardKey.keyR)],
    ReaderShortcutAction.rotateCounterclockwise: [
      KeyCombo(LogicalKeyboardKey.keyR, shift: true),
    ],
    ReaderShortcutAction.openFilters: [
      KeyCombo(LogicalKeyboardKey.keyD, control: true),
    ],
    ReaderShortcutAction.nextReadingMode: [
      KeyCombo(LogicalKeyboardKey.keyD, control: true, shift: true),
    ],
    ReaderShortcutAction.screenBrighter: [
      KeyCombo(LogicalKeyboardKey.arrowUp, alt: true),
    ],
    ReaderShortcutAction.screenDarker: [
      KeyCombo(LogicalKeyboardKey.arrowDown, alt: true),
    ],
    ReaderShortcutAction.lowestLight: [KeyCombo(LogicalKeyboardKey.f9)],
    ReaderShortcutAction.scrollbar: [
      KeyCombo(LogicalKeyboardKey.keyS, alt: true),
    ],
    ReaderShortcutAction.nextProfile: [
      KeyCombo(LogicalKeyboardKey.keyU, control: true, shift: true),
    ],
    ReaderShortcutAction.toggleFullScreen: [KeyCombo(LogicalKeyboardKey.f11)],
    ReaderShortcutAction.toggleToolbar: [
      KeyCombo(LogicalKeyboardKey.keyT, alt: true),
      KeyCombo(LogicalKeyboardKey.f10),
    ],
    ReaderShortcutAction.escape: [KeyCombo(LogicalKeyboardKey.escape)],
    ReaderShortcutAction.toggleBookmarkCurrentPage: [
      KeyCombo(LogicalKeyboardKey.keyB, control: true),
    ],
    ReaderShortcutAction.toggleBookmarkPanel: [
      KeyCombo(LogicalKeyboardKey.keyB, shift: true),
    ],
    ReaderShortcutAction.cutBookmark: [
      KeyCombo(LogicalKeyboardKey.keyX, control: true),
    ],
    ReaderShortcutAction.pasteBookmark: [
      KeyCombo(LogicalKeyboardKey.keyV, control: true),
    ],
    ReaderShortcutAction.highlight: [
      KeyCombo(LogicalKeyboardKey.keyH, control: true, shift: true),
    ],
    ReaderShortcutAction.underline: [
      KeyCombo(LogicalKeyboardKey.keyU, control: true),
    ],
    ReaderShortcutAction.addNote: [
      KeyCombo(LogicalKeyboardKey.keyM, control: true),
    ],
    ReaderShortcutAction.showMarks: [
      KeyCombo(LogicalKeyboardKey.keyM, control: true, shift: true),
    ],
    ReaderShortcutAction.toggleMarkup: [
      KeyCombo(LogicalKeyboardKey.keyH, control: true),
    ],
    ReaderShortcutAction.undoMarkup: [
      KeyCombo(LogicalKeyboardKey.keyZ, control: true),
    ],
    ReaderShortcutAction.redoMarkup: [
      KeyCombo(LogicalKeyboardKey.keyY, control: true),
      KeyCombo(LogicalKeyboardKey.keyZ, control: true, shift: true),
    ],
    ReaderShortcutAction.deleteSelectedMarkup: [
      KeyCombo(LogicalKeyboardKey.delete),
      KeyCombo(LogicalKeyboardKey.backspace),
    ],
  };

  static const _escape = KeyCombo(LogicalKeyboardKey.escape);
  static final Map<ReaderShortcutAction, List<KeyCombo>> _changed = {};
  static Map<KeyCombo, ReaderShortcutAction>? _byKeys;

  static List<KeyCombo> keysFor(ReaderShortcutAction action) =>
      _changed[action] ?? defaults[action]!;

  static bool isChanged(ReaderShortcutAction action) =>
      _changed.containsKey(action);

  static bool get anyChanged => _changed.isNotEmpty;

  static ReaderShortcutAction? actionFor(KeyCombo keys) {
    // What the user chose wins over a default of a later version.
    final map = _byKeys ??= {
      for (final action in ReaderShortcutAction.values)
        if (!isChanged(action))
          for (final keys in defaults[action]!) keys: action,
      for (final MapEntry(:key, :value) in _changed.entries)
        for (final keys in value) keys: key,
    };
    return map[keys];
  }

  /// Gives [action] the key [keys], or none. An action that had it loses it.
  static void assign(ReaderShortcutAction action, KeyCombo? keys) {
    if (keys?.problem != null) return;
    final other = keys == null ? null : actionFor(keys);
    if (other != null && other != action) {
      _set(other, [
        for (final own in keysFor(other))
          if (own != keys) own,
      ]);
    }
    _set(action, [
      ?keys,
      // There is always a way out.
      if (action == ReaderShortcutAction.escape) _escape,
    ]);
  }

  /// Gives [action] its default keys back, also when another action has them now.
  static void reset(ReaderShortcutAction action) {
    for (final keys in defaults[action]!) {
      final other = actionFor(keys);
      if (other != null && other != action) {
        _set(other, [
          for (final own in keysFor(other))
            if (own != keys) own,
        ]);
      }
    }
    _set(action, defaults[action]!);
  }

  static void resetAll() {
    _changed.clear();
    _byKeys = null;
  }

  static void _set(ReaderShortcutAction action, List<KeyCombo> keys) {
    if (_sameKeys(keys, defaults[action]!)) {
      _changed.remove(action);
    } else {
      _changed[action] = keys;
    }
    _byKeys = null;
  }

  static bool _sameKeys(List<KeyCombo> a, List<KeyCombo> b) =>
      a.length == b.length && a.every(b.contains);

  static String encode() => jsonEncode({
    for (final MapEntry(:key, :value) in _changed.entries)
      key.name: [for (final keys in value) keys._encode()],
  });

  /// Takes what [encode] returned. Anything that isn't understood keeps its default.
  static void restore(String? raw) {
    resetAll();
    if (raw == null || raw.isEmpty) return;
    try {
      final all = jsonDecode(raw);
      if (all is! Map) return;
      for (final action in ReaderShortcutAction.values) {
        final list = all[action.name];
        if (list is! List) continue;
        _changed[action] = [
          for (final item in list)
            if (KeyCombo._decode(item) case final keys?
                when keys.problem == null)
              keys,
          if (action == ReaderShortcutAction.escape) _escape,
        ];
      }
    } on FormatException {
      // The defaults stay.
    }
  }

  /// The first key of [action], such as `Ctrl+B`, or nothing when it has none.
  static String hintFor(ReaderShortcutAction action) =>
      keysFor(action).firstOrNull?.label ?? '';

  /// Formats a button tooltip with its shortcut hint on desktop/Windows
  /// (e.g. `Bookmarks (Shift+B)`), or clean descriptive label on touch.
  static String tooltip(
    String label,
    ReaderShortcutAction action, {
    bool showShortcut = true,
  }) {
    if (!showShortcut) return label;
    final hint = hintFor(action);
    return hint.isEmpty ? tr(label) : '${tr(label)} ($hint)';
  }

  /// Returns true when the currently focused widget is an [EditableText],
  /// preventing single-key or control shortcuts from hijacking text input.
  static bool isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static final Set<LogicalKeyboardKey> _functionKeys = {
    for (var i = 0; i < 12; i++)
      LogicalKeyboardKey(LogicalKeyboardKey.f1.keyId + i),
  };

  /// The action of a key that was pressed, or null when it has none here. While the user
  /// types, only Esc and the function keys do something.
  static ReaderShortcutAction? resolveKey(
    LogicalKeyboardKey key, {
    required bool readerOpen,
    bool repeat = false,
    bool? typing,
  }) {
    final action = actionFor(KeyCombo.pressed(key));
    if (action == null ||
        repeat && !action.allowRepeat ||
        !readerOpen && !action.allowInLibrary) {
      return null;
    }
    if (action != ReaderShortcutAction.escape &&
        !_functionKeys.contains(key) &&
        (typing ?? isTextInputFocused())) {
      return null;
    }
    return action;
  }

  static ReaderShortcutAction? resolve(
    KeyEvent event, {
    required bool readerOpen,
    bool? textInputFocusedOverride,
  }) => event is KeyUpEvent
      ? null
      : resolveKey(
          event.logicalKey,
          readerOpen: readerOpen,
          repeat: event is KeyRepeatEvent,
          typing: textInputFocusedOverride,
        );
}
