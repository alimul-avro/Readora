import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// All centralized keyboard shortcut actions in Readora.
enum ReaderShortcutAction {
  openFile,
  save,
  saveCopy,
  toggleBookmarkCurrentPage,
  toggleBookmarkPanel,
  openSearch,
  toggleMarkup,
  zoomIn,
  zoomOut,
  resetZoom,
  previousPage,
  nextPage,
  firstPage,
  lastPage,
  escape,
  rotateClockwise,
  rotateCounterclockwise,
  toggleFullScreen,
  undoMarkup,
  redoMarkup,
  deleteSelectedMarkup,
  cutBookmark,
  pasteBookmark,
  historyBack,
  historyForward,
  openSettings,
  toggleToolbar,
}

/// Immutable binding definition so shortcuts can be customized in the future.
class ShortcutBinding {
  const ShortcutBinding({
    required this.action,
    required this.keys,
    required this.hint,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.allowInLibrary = false,
    this.allowRepeat = false,
  });

  final ReaderShortcutAction action;
  final Set<LogicalKeyboardKey> keys;
  final String hint;
  final bool control;
  final bool shift;
  final bool alt;
  final bool allowInLibrary;
  final bool allowRepeat;

  bool matches(
    LogicalKeyboardKey key, {
    required bool isControl,
    required bool isShift,
    required bool isAlt,
  }) =>
      keys.contains(key) &&
      control == isControl &&
      shift == isShift &&
      alt == isAlt;
}

/// Centralized keyboard shortcut registry, text-input guard, and tooltip helper.
abstract final class ReaderShortcuts {
  static final List<ShortcutBinding> defaults = <ShortcutBinding>[
    ShortcutBinding(
      action: ReaderShortcutAction.openFile,
      keys: {LogicalKeyboardKey.keyO},
      control: true,
      hint: 'Ctrl+O',
      allowInLibrary: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.save,
      keys: {LogicalKeyboardKey.keyS},
      control: true,
      hint: 'Ctrl+S',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.saveCopy,
      keys: {LogicalKeyboardKey.keyS},
      control: true,
      shift: true,
      hint: 'Ctrl+Shift+S',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleBookmarkCurrentPage,
      keys: {LogicalKeyboardKey.keyB},
      control: true,
      hint: 'Ctrl+B',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleBookmarkPanel,
      keys: {LogicalKeyboardKey.keyB},
      shift: true,
      hint: 'Shift+B',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.openSearch,
      keys: {LogicalKeyboardKey.keyF},
      control: true,
      hint: 'Ctrl+F',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleMarkup,
      keys: {LogicalKeyboardKey.keyH},
      control: true,
      hint: 'Ctrl+H',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.zoomIn,
      keys: {
        LogicalKeyboardKey.equal,
        LogicalKeyboardKey.add,
        LogicalKeyboardKey.numpadAdd,
      },
      control: true,
      hint: 'Ctrl++',
      allowRepeat: true,
    ),
    // Some keyboards emit Shift+'=' when pressing Ctrl+'+'.
    ShortcutBinding(
      action: ReaderShortcutAction.zoomIn,
      keys: {LogicalKeyboardKey.equal, LogicalKeyboardKey.add},
      control: true,
      shift: true,
      hint: 'Ctrl++',
      allowRepeat: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.zoomOut,
      keys: {LogicalKeyboardKey.minus, LogicalKeyboardKey.numpadSubtract},
      control: true,
      hint: 'Ctrl+-',
      allowRepeat: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.resetZoom,
      keys: {LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0},
      control: true,
      hint: 'Ctrl+0',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.previousPage,
      keys: {LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.pageUp},
      hint: '←',
      allowRepeat: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.nextPage,
      keys: {LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.pageDown},
      hint: '→',
      allowRepeat: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.firstPage,
      keys: {LogicalKeyboardKey.home},
      hint: 'Home',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.lastPage,
      keys: {LogicalKeyboardKey.end},
      hint: 'End',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.escape,
      keys: {LogicalKeyboardKey.escape},
      hint: 'Esc',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.rotateClockwise,
      keys: {LogicalKeyboardKey.keyR},
      hint: 'R',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.rotateCounterclockwise,
      keys: {LogicalKeyboardKey.keyR},
      shift: true,
      hint: 'Shift+R',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleFullScreen,
      keys: {LogicalKeyboardKey.f11},
      hint: 'F11',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.undoMarkup,
      keys: {LogicalKeyboardKey.keyZ},
      control: true,
      hint: 'Ctrl+Z',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.redoMarkup,
      keys: {LogicalKeyboardKey.keyY},
      control: true,
      hint: 'Ctrl+Y',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.redoMarkup,
      keys: {LogicalKeyboardKey.keyZ},
      control: true,
      shift: true,
      hint: 'Ctrl+Shift+Z',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.deleteSelectedMarkup,
      keys: {LogicalKeyboardKey.delete, LogicalKeyboardKey.backspace},
      hint: 'Delete',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.cutBookmark,
      keys: {LogicalKeyboardKey.keyX},
      control: true,
      hint: 'Ctrl+X',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.pasteBookmark,
      keys: {LogicalKeyboardKey.keyV},
      control: true,
      hint: 'Ctrl+V',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.historyBack,
      keys: {LogicalKeyboardKey.arrowLeft},
      alt: true,
      hint: 'Alt+←',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.historyForward,
      keys: {LogicalKeyboardKey.arrowRight},
      alt: true,
      hint: 'Alt+→',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.openSettings,
      keys: {LogicalKeyboardKey.comma},
      control: true,
      hint: 'Ctrl+,',
      allowInLibrary: true,
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleToolbar,
      keys: {LogicalKeyboardKey.keyT},
      alt: true,
      hint: 'Alt+T',
    ),
    ShortcutBinding(
      action: ReaderShortcutAction.toggleToolbar,
      keys: {LogicalKeyboardKey.f10},
      hint: 'F10',
    ),
  ];

  /// Returns the display shortcut string for [action] (e.g. `Ctrl+B`).
  static String hintFor(ReaderShortcutAction action) {
    for (final binding in defaults) {
      if (binding.action == action) return binding.hint;
    }
    return '';
  }

  /// Formats a button tooltip with its shortcut hint on desktop/Windows
  /// (e.g. `Bookmarks (Shift+B)`), or clean descriptive label on touch.
  static String tooltip(
    String label,
    ReaderShortcutAction action, {
    bool showShortcut = true,
  }) {
    if (!showShortcut) return label;
    final hint = hintFor(action);
    return hint.isEmpty ? label : '$label ($hint)';
  }

  /// Returns true when the currently focused widget is an [EditableText],
  /// preventing single-key or control shortcuts from hijacking text input.
  static bool isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Resolves [event] to a [ReaderShortcutAction], returning `null` if the
  /// event should be ignored (key-up, unsupported repeat, text field focused,
  /// or no binding matches).
  static ReaderShortcutAction? resolve(
    KeyEvent event, {
    required bool readerOpen,
    bool? textInputFocusedOverride,
  }) {
    final isDown = event is KeyDownEvent;
    final isRepeat = event is KeyRepeatEvent;
    if (!isDown && !isRepeat) return null;

    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final isControl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final isShift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final isAlt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);

    final typing = textInputFocusedOverride ?? isTextInputFocused();

    for (final binding in defaults) {
      if (!binding.matches(
        event.logicalKey,
        isControl: isControl,
        isShift: isShift,
        isAlt: isAlt,
      )) {
        continue;
      }
      if (isRepeat && !binding.allowRepeat) return null;
      if (!readerOpen && !binding.allowInLibrary) return null;
      if (typing && binding.action != ReaderShortcutAction.escape) {
        return null;
      }
      return binding.action;
    }
    return null;
  }
}
