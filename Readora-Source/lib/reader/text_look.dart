import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:path_provider/path_provider.dart';

import '../core/look.dart';
import '../core/preferences.dart';
import '../ui/brand.dart';
import 'reading_filters.dart';

/// The letters of books and of the text view.
abstract final class TextLook {
  static const _ownFamily = 'ReadoraOwn';
  static String _loaded = '';

  /// Fonts that the system has, so that the app stays small.
  static Map<String, String> get fonts => {
    '': 'Usual',
    if (Platform.isWindows) ...{
      'Georgia': 'Georgia',
      'Cambria': 'Cambria',
      'Palatino Linotype': 'Palatino',
      'Times New Roman': 'Times New Roman',
      'Calibri': 'Calibri',
      'Verdana': 'Verdana',
      'Comic Sans MS': 'Comic Sans',
      'Nirmala UI': 'Nirmala',
      'Consolas': 'Consolas',
    } else ...{
      'serif': 'Serif',
      'sans-serif': 'Sans',
      'sans-serif-condensed': 'Narrow',
      'casual': 'Casual',
      'monospace': 'Even widths',
    },
    if (Look.ownFont.value.isNotEmpty) 'own': 'Your own font',
  };

  static TextStyle apply(TextStyle style) {
    final font = Look.font.value;
    return style.copyWith(
      fontFamily: switch (font) {
        '' => null,
        'own' => _ownFamily,
        _ => font,
      },
      letterSpacing: Look.letterGap.value == 0 ? null : Look.letterGap.value,
      wordSpacing: Look.wordGap.value == 0 ? null : Look.wordGap.value,
    );
  }

  static TextAlign get align =>
      Look.justify.value ? TextAlign.justify : TextAlign.start;

  /// Letters that differ clearly, with more space around them.
  static void easier() => Preferences.instance.write({
    Look.font.name: Look.font.value == 'own'
        ? 'own'
        : Platform.isWindows
        ? 'Comic Sans MS'
        : 'casual',
    Look.letterGap.name: 1.2,
    Look.wordGap.name: 4.0,
    Look.justify.name: false,
    'book_lines': 1.9,
  });

  /// Reads the font file that the person chose before.
  static Future<void> loadOwn() async {
    final path = Look.ownFont.value;
    if (path.isEmpty || path == _loaded) return;
    try {
      final bytes = await File(path).readAsBytes();
      await (FontLoader(
        _ownFamily,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      _loaded = path;
      Preferences.instance.touch();
    } catch (_) {
      // The usual letters are shown then.
    }
  }

  /// Asks for a font file and keeps a copy. False when that did not work.
  static Future<bool> chooseOwn() async {
    final chosen = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    final from = chosen?.path;
    if (from == null) return true;
    try {
      final head = await File(from).openRead(0, 4).expand((b) => b).toList();
      final kind = String.fromCharCodes(head);
      if (!const {'\x00\x01\x00\x00', 'OTTO', 'true', 'ttcf'}.contains(kind)) {
        return false;
      }
      final folder = await getApplicationSupportDirectory();
      await folder.create(recursive: true);
      // A new name each time, as a font that was loaded can't be replaced.
      final time = DateTime.now().millisecondsSinceEpoch;
      final kept = '${folder.path}${Platform.pathSeparator}font-$time.ttf';
      await File(from).copy(kept);
      final old = Look.ownFont.value;
      Look.ownFont.value = kept;
      await loadOwn();
      if (_loaded != kept) return false;
      Look.font.value = 'own';
      if (old.isNotEmpty) {
        unawaited(File(old).delete().then<void>((_) {}).catchError((_) {}));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static final _word = RegExp('[A-Za-z\u00C0-\u024F\u0370-\u04FF]+');

  /// 1 for each letter at the start of a word, which is bold then. Scripts whose letters join,
  /// such as Bangla, stay as they are.
  static Uint8List boldStarts(String text) {
    final bold = Uint8List(text.length);
    for (final word in _word.allMatches(text)) {
      final length = word.end - word.start;
      final part = length < 4 ? 1 : (length * .45).ceil();
      bold.fillRange(word.start, word.start + part, 1);
    }
    return bold;
  }

  static List<InlineSpan> spans(String text, {required bool bold}) {
    if (!bold) return [TextSpan(text: text)];
    final marks = boldStarts(text);
    final spans = <InlineSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i < text.length && marks[i] == marks[start]) continue;
      spans.add(
        TextSpan(
          text: text.substring(start, i),
          style: marks[start] == 1
              ? const TextStyle(fontWeight: FontWeight.w700)
              : null,
        ),
      );
      start = i;
    }
    return spans;
  }
}

/// Shows a book with a reading mode, which stands for the colors of the app then.
class BookLook extends StatelessWidget {
  const BookLook({super.key, required this.mode, required this.child});

  final Choice<String> mode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings = ReadingFilterSettings.fromCode(mode.value);
    if (settings == null || settings.isDefault) return child;
    final prefs = Preferences.instance;
    return ReadingFilter(
      settings: settings,
      child: Theme(
        // The modes are made for dark letters on white paper.
        data: Brand.light(
          palette: ReadoraPalette.fromName(prefs.palette),
          contrast: prefs.contrast,
        ),
        child: ColoredBox(color: Colors.white, child: child),
      ),
    );
  }
}

/// Turns whole screens of text with a swipe or a tap at the side, when that is chosen.
class TextPager extends StatelessWidget {
  const TextPager({super.key, required this.onTurn, required this.child});

  final void Function(bool forward) onTurn;
  final Widget child;

  static ScrollPhysics? get physics =>
      Look.textPages.value ? const NeverScrollableScrollPhysics() : null;

  @override
  Widget build(BuildContext context) {
    if (!Look.textPages.value) return child;
    Offset? down;
    var at = Duration.zero;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        down = event.localPosition;
        at = event.timeStamp;
      },
      onPointerUp: (event) {
        final start = down;
        down = null;
        if (start == null) return;
        final way = event.localPosition - start;
        final quick = event.timeStamp - at < const Duration(milliseconds: 400);
        if (!quick) return;
        if (way.dx.abs() > 60 && way.dx.abs() > way.dy.abs() * 2) {
          onTurn(way.dx < 0);
        } else if (way.dy.abs() > 60 && way.dy.abs() > way.dx.abs() * 2) {
          onTurn(way.dy < 0);
        } else if (way.distance < 8) {
          final width = context.size?.width ?? 0;
          final side = math.min(90.0, width * .2);
          if (start.dx < side) onTurn(false);
          if (start.dx > width - side) onTurn(true);
        }
      },
      child: child,
    );
  }
}
