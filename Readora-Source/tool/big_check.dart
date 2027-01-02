// Goes through the functions of the running app with the PDF it was opened with, in release mode,
// and writes what happened to a file. The library is only in memory, so nothing of it stays.
//
//   flutter build windows --release -t tool/big_check.dart
//   Readora.exe big.pdf
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member, deprecated_member_use
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:readora/core/app_lock.dart';
import 'package:readora/core/preferences.dart';
import 'package:readora/main.dart';
import 'package:readora/platform/document_activation.dart';
import 'package:readora/reader/comfort.dart';
import 'package:readora/reader/reader_shortcuts.dart';
import 'package:readora/storage/reader_database.dart';

final watch = Stopwatch()..start();
final errors = <String>[];
final frames = <(double, double)>[];
late final IOSink out;
late final LiveWidgetController app;

void log(String line) {
  out.writeln('${(watch.elapsedMilliseconds / 1000).toStringAsFixed(2)} $line');
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final folder = Platform.isAndroid
      ? (await getExternalStorageDirectory())!
      : Directory.systemTemp;
  out = File('${folder.path}/readora-check.txt').openWrite();
  FlutterError.onError = (details) =>
      errors.add('${details.exceptionAsString()} @ ${_place(details.stack)}');
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    errors.add('$error @ ${_place(stack)}');
    return true;
  };
  WidgetsBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      frames.add((
        t.buildDuration.inMicroseconds / 1000,
        t.rasterDuration.inMicroseconds / 1000,
      ));
    }
  });
  app = LiveWidgetController(WidgetsBinding.instance);
  final database = ReaderDatabase(NativeDatabase.memory());
  final lock = AppLock(read: database.setting, write: database.setSetting);
  await lock.load();
  Preferences.instance.attach(null, (_, _) async {});
  // The window may be behind others, where Flutter would stop drawing.
  SystemChannels.lifecycle.setMessageHandler((_) async => null);
  _stayInFront();
  final glass = Platform.environment['CHECK_GLASS'] ?? '';
  if (glass.isNotEmpty) await database.setSetting('glass', glass);
  runApp(
    MaterialApp(
      home: ReaderScreen(
        database: database,
        themeMode: ThemeMode.dark,
        onThemeChanged: (_) async {},
        initialLaunch: DocumentActivationParser.parseWindowsArgs(args),
        lock: lock,
      ),
      builder: (context, child) => ComfortLayer(child: child!),
    ),
  );
  try {
    await _check();
  } catch (error, stack) {
    log('STOPPED $error ${'$stack'.split('\n').take(6).join(' | ')}');
  }
  log('END rss ${ProcessInfo.currentRss >> 20} max ${ProcessInfo.maxRss >> 20}');
  await out.flush();
  await out.close();
  if (Platform.isWindows) exit(0);
}

String _place(StackTrace? stack) =>
    '$stack'.split('\n').where((l) => l.contains('readora')).take(3).join(' | ');

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Set<String> texts() => {
  for (final element in find.byType(RichText).evaluate())
    if ((element.widget as RichText).text.toPlainText().trim() case final t
        when t.length > 1)
      t.length > 70 ? t.substring(0, 70) : t,
};

bool shows(String text) => texts().any((t) => t.contains(text));

Future<bool> until(bool Function() done, int seconds) async {
  final end = watch.elapsed + Duration(seconds: seconds);
  while (watch.elapsed < end) {
    if (done()) return true;
    await wait(40);
  }
  return false;
}

/// What tells that the window is not in front would take the keys away.
void _stayInFront() =>
    ui.PlatformDispatcher.instance.onViewFocusChange = (_) {};

final _keys = {
  LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
  LogicalKeyboardKey.keyK: PhysicalKeyboardKey.keyK,
  LogicalKeyboardKey.controlLeft: PhysicalKeyboardKey.controlLeft,
};

void _key(LogicalKeyboardKey key, bool down) =>
    ServicesBinding.instance.keyEventManager.handleKeyData(
      ui.KeyData(
        timeStamp: watch.elapsed,
        type: down ? ui.KeyEventType.down : ui.KeyEventType.up,
        physical: _keys[key]!.usbHidUsage,
        logical: key.keyId,
        character: null,
        synthesized: false,
      ),
    );

/// The keys only reach the app with a raw message after them.
Future<void> _send(LogicalKeyboardKey key, bool down) async {
  _key(key, down);
  final data = Platform.isWindows
      ? {
          'keymap': 'windows',
          'keyCode': switch (key) {
            LogicalKeyboardKey.keyK => 75,
            LogicalKeyboardKey.escape => 27,
            _ => 162,
          },
          'scanCode': 0,
          'characterCodePoint': 0,
          'modifiers': 0,
        }
      : {
          'keymap': 'android',
          'keyCode': switch (key) {
            LogicalKeyboardKey.keyK => 39,
            LogicalKeyboardKey.escape => 111,
            _ => 113,
          },
          'scanCode': 0,
          'metaState': 0,
        };
  await ServicesBinding.instance.keyEventManager.handleRawKeyMessage({
    'type': down ? 'keydown' : 'keyup',
    ...data,
  });
}

void type(String text, {bool done = true}) {
  final field = app.stateList<EditableTextState>(find.byType(EditableText)).last;
  field.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );
  if (done) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => field.performAction(TextInputAction.done),
    );
    WidgetsBinding.instance.scheduleFrame();
  }
}

Future<void> tool(ReaderShortcutAction action) async {
  final before = find.byType(EditableText).evaluate().length;
  await _send(LogicalKeyboardKey.controlLeft, true);
  await _send(LogicalKeyboardKey.keyK, true);
  await _send(LogicalKeyboardKey.keyK, false);
  await _send(LogicalKeyboardKey.controlLeft, false);
  if (!await until(
    () => find.byType(EditableText).evaluate().length > before,
    3,
  )) {
    throw StateError('The list of tools did not open.');
  }
  await wait(250);
  type(action.label);
  await wait(150);
}

NavigatorState get navigator =>
    app.stateList<NavigatorState>(find.byType(Navigator)).first;

Future<void> leave() async {
  for (var i = 0; i < 4 && navigator.canPop(); i++) {
    navigator.pop();
    await wait(300);
  }
}

String slow(int from) {
  final part = frames.skip(from).toList();
  if (part.isEmpty) return 'no frames';
  double most(double Function((double, double)) of) =>
      part.map(of).reduce((a, b) => a > b ? a : b);
  final late = part.where((f) => f.$1 > 16.7 || f.$2 > 16.7).length;
  return '${part.length} frames, $late late, middle '
      '${(part.map((f) => f.$2).toList()..sort())[part.length ~/ 2].toStringAsFixed(1)} ms, worst '
      '${most((f) => f.$1).round()}/${most((f) => f.$2).round()} ms';
}

Future<void> step(String name, Future<Object?> Function() run) async {
  errors.clear();
  final from = frames.length;
  final old = texts();
  final clock = Stopwatch()..start();
  Object? result;
  try {
    result = await run();
  } catch (error) {
    result = 'FAILED $error';
  }
  await wait(300);
  final fresh = texts().difference(old).take(7).join(' ¦ ');
  log(
    '${errors.isEmpty ? 'ok ' : 'ERR'} $name [${clock.elapsedMilliseconds} ms; ${slow(from)}] '
    '${result ?? ''} → ${fresh.replaceAll('\n', ' ')}',
  );
  for (final error in errors.toSet().take(3)) {
    log('    ! ${error.replaceAll('\n', ' ')}');
  }
  await out.flush();
}

/// These open a window of the system, leave the app, or are tried on their own.
const _left = {
  ReaderShortcutAction.openFile,
  ReaderShortcutAction.saveCopy,
  ReaderShortcutAction.print,
  ReaderShortcutAction.closeTab,
  ReaderShortcutAction.mergePdfs,
  ReaderShortcutAction.splitPdf,
  ReaderShortcutAction.shrinkPdf,
  ReaderShortcutAction.tidyPdf,
  ReaderShortcutAction.importBookmarks,
  ReaderShortcutAction.exportBookmarks,
  ReaderShortcutAction.exportMarks,
  ReaderShortcutAction.lockTouch,
  ReaderShortcutAction.lockApp,
  ReaderShortcutAction.allTools,
  ReaderShortcutAction.escape,
  ReaderShortcutAction.openSearch,
  ReaderShortcutAction.nextFile,
  ReaderShortcutAction.toggleBookmarkCurrentPage,
};

/// These stay on, so they are used twice.
const _twice = {
  ReaderShortcutAction.toggleExplorer,
  ReaderShortcutAction.readAloud,
  ReaderShortcutAction.toggleSinglePage,
  ReaderShortcutAction.toggleTwoPages,
  ReaderShortcutAction.cropMargins,
  ReaderShortcutAction.toggleAutoScroll,
  ReaderShortcutAction.sideways,
  ReaderShortcutAction.columnMode,
  ReaderShortcutAction.lockView,
  ReaderShortcutAction.timeLeft,
  ReaderShortcutAction.lowestLight,
  ReaderShortcutAction.scrollbar,
  ReaderShortcutAction.toolbarSet,
  ReaderShortcutAction.backgroundSound,
  ReaderShortcutAction.oneHanded,
  ReaderShortcutAction.toggleFullScreen,
  ReaderShortcutAction.toggleToolbar,
  ReaderShortcutAction.toggleBookmarkPanel,
  ReaderShortcutAction.toggleMarkup,
  ReaderShortcutAction.pen,
  ReaderShortcutAction.eraser,
  ReaderShortcutAction.showThumbnails,
};

Future<void> _check() async {
  await WidgetsBinding.instance.endOfFrame;
  log('START');
  await until(() => find.byType(Navigator).evaluate().isNotEmpty, 20);
  if (!await until(() => shows('1 / 1100'), 120)) {
    log('The PDF did not open: ${texts()}');
    return;
  }
  log('OPEN first page after ${watch.elapsedMilliseconds} ms, rss ${ProcessInfo.currentRss >> 20}');
  await wait(3000);
  final middle = app.getCenter(find.byType(Scaffold).first);
  await step('scroll 12 flings', () async {
    for (var i = 0; i < 12; i++) {
      await app.flingFrom(middle, const Offset(0, -350), 3000);
      await wait(350);
    }
    return 'rss ${ProcessInfo.currentRss >> 20}';
  });
  if (Platform.environment['CHECK_ONLY'] == 'scroll') return;
  await step('last page', () async {
    await tool(ReaderShortcutAction.lastPage);
    return 'there: ${await until(() => shows('1100 / 1100'), 20)}';
  });
  await step('back to the first page', () async {
    await tool(ReaderShortcutAction.firstPage);
    return 'there: ${await until(() => shows('1 / 1100'), 20)}';
  });
  await step('search for text on page 950', () async {
    await tool(ReaderShortcutAction.openSearch);
    await wait(500);
    type('Page 950 line 3');
    final found = await until(
      () => shows('1/1'),
      120,
    );
    return 'found: $found, rss ${ProcessInfo.currentRss >> 20}, ${texts().take(8)}';
  });
  await step('close the search', () async {
    await _send(LogicalKeyboardKey.escape, true);
    await _send(LogicalKeyboardKey.escape, false);
    return null;
  });
  if (Platform.environment['CHECK_ONLY'] == 'search') return;
  await step('add a bookmark, saved by itself', () async {
    await tool(ReaderShortcutAction.toggleBookmarkCurrentPage);
    await wait(1200);
    if (navigator.canPop()) {
      type('Check bookmark');
      await wait(800);
    }
    await wait(6000);
    return null;
  });
  for (final action in ReaderShortcutAction.values) {
    if (_left.contains(action)) continue;
    await step(action.name, () async {
      await tool(action);
      await wait(900);
      return null;
    });
    await leave();
    if (_twice.contains(action)) {
      await step('${action.name} again', () async {
        await tool(action);
        await wait(500);
        return null;
      });
      await leave();
    }
  }
  await step('last state', () async {
    await wait(4000);
    return texts().take(12).join(' ¦ ');
  });
}
