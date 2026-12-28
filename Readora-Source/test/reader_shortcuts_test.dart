import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readora/reader/reader_shortcuts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('provides expected tooltip shortcut hints for toolbar buttons', () {
    expect(
      ReaderShortcuts.tooltip(
        'Add bookmark',
        ReaderShortcutAction.toggleBookmarkCurrentPage,
      ),
      'Add bookmark (Ctrl+B)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Bookmarks',
        ReaderShortcutAction.toggleBookmarkPanel,
      ),
      'Bookmarks (Shift+B)',
    );
    expect(
      ReaderShortcuts.tooltip('Search', ReaderShortcutAction.openSearch),
      'Search (Ctrl+F)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Markup tools',
        ReaderShortcutAction.toggleMarkup,
      ),
      'Markup tools (Ctrl+H)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Rotate clockwise',
        ReaderShortcutAction.rotateClockwise,
      ),
      'Rotate clockwise (R)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Rotate counterclockwise',
        ReaderShortcutAction.rotateCounterclockwise,
      ),
      'Rotate counterclockwise (Shift+R)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Full screen',
        ReaderShortcutAction.toggleFullScreen,
      ),
      'Full screen (F11)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Back in reading history',
        ReaderShortcutAction.historyBack,
      ),
      'Back in reading history (Alt+←)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Forward in reading history',
        ReaderShortcutAction.historyForward,
      ),
      'Forward in reading history (Alt+→)',
    );
    expect(
      ReaderShortcuts.tooltip(
        'Bookmarks',
        ReaderShortcutAction.toggleBookmarkPanel,
        showShortcut: false,
      ),
      'Bookmarks',
    );
  });

  test(
    'ignores key-up events and blocks non-Escape shortcuts while typing',
    () {
      final keyUp = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.keyR,
        logicalKey: LogicalKeyboardKey.keyR,
        timeStamp: Duration.zero,
      );
      expect(
        ReaderShortcuts.resolve(
          keyUp,
          readerOpen: true,
          textInputFocusedOverride: false,
        ),
        isNull,
      );

      final keyDownR = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyR,
        logicalKey: LogicalKeyboardKey.keyR,
        timeStamp: Duration.zero,
      );
      expect(
        ReaderShortcuts.resolve(
          keyDownR,
          readerOpen: true,
          textInputFocusedOverride: false,
        ),
        ReaderShortcutAction.rotateClockwise,
      );
      expect(
        ReaderShortcuts.resolve(
          keyDownR,
          readerOpen: true,
          textInputFocusedOverride: true,
        ),
        isNull,
      );

      final keyDownEsc = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.escape,
        logicalKey: LogicalKeyboardKey.escape,
        timeStamp: Duration.zero,
      );
      expect(
        ReaderShortcuts.resolve(
          keyDownEsc,
          readerOpen: true,
          textInputFocusedOverride: true,
        ),
        ReaderShortcutAction.escape,
      );
    },
  );

  test('provides hints for openSettings and toggleToolbar shortcuts', () {
    expect(
      ReaderShortcuts.tooltip('Settings', ReaderShortcutAction.openSettings),
      'Settings (Ctrl+,)',
    );
    expect(
      ReaderShortcuts.hintFor(ReaderShortcutAction.toggleToolbar),
      'Alt+T',
    );
  });
}
