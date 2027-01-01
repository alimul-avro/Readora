import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' as material;
import 'package:material_ui/material_ui.dart' show BuildContext, Widget;

import 'bangla.dart';

/// The language that Readora speaks. English is in the code, and other languages are tables from
/// the English text to theirs.
abstract final class Language {
  /// `en`, `bn`, or empty for the language of the system.
  static String _chosen = '';
  static final Map<String, String> _known = {};

  static bool get isBangla =>
      (_chosen.isEmpty
          ? ui.PlatformDispatcher.instance.locale.languageCode
          : _chosen) ==
      'bn';

  /// Changes the language of everything on the screen.
  static void choose(String language) {
    final before = isBangla;
    _chosen = language;
    if (before == isBangla) return;
    void visit(material.Element element) {
      element
        ..markNeedsBuild()
        ..visitChildren(visit);
    }

    // Not while something is being built.
    material.WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        material.WidgetsBinding.instance.rootElement?.visitChildren(visit);
      })
      ..ensureVisualUpdate();
  }
}

/// Texts with parts that change. Those with more text of their own come first, as `Page {}` also
/// fits what `Page {} of {}` is for.
final List<(RegExp, List<String>, bool)> _patterns = [
  for (final MapEntry(:key, :value)
      in bangla.entries.where((entry) => entry.key.contains('{}')).toList()
        ..sort((a, b) => _own(b.key).compareTo(_own(a.key))))
    (
      RegExp(
        '^${(key.startsWith('~') ? key.substring(1) : key).split('{}').map(RegExp.escape).join('(.*?)')}\$',
        dotAll: true,
      ),
      value.split('{}'),
      key.startsWith('~'),
    ),
];

int _own(String key) => key.replaceAll('{}', '').length;

/// [text] in the language of the app, or as it is when there is no translation.
T tr<T extends String?>(T text) {
  if (text == null || text.isEmpty || !Language.isBangla) return text;
  return (bangla[text] ?? (Language._known[text] ??= _filled(text))) as T;
}

String _filled(String text) {
  if (Language._known.length > 800) Language._known.clear();
  if (text.length > 600) return text;
  for (final (pattern, parts, deep) in _patterns) {
    final match = pattern.firstMatch(text);
    if (match == null) continue;
    final out = StringBuffer(parts.first);
    for (var i = 1; i < parts.length; i++) {
      // A part that only makes an English plural is left out.
      if (i > match.groupCount) break;
      final part = match[i]!;
      out
        ..write(deep ? bangla[part] ?? part : part)
        ..write(parts[i]);
    }
    return '$out';
  }
  return text;
}

/// A text of the app, shown in its language. [Text.own] is for what belongs to the person, such as
/// the name of a file or a bookmark, and is shown as it is.
class Text extends material.Text {
  const Text(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
  }) : _own = false;

  const Text.own(
    super.data, {
    super.key,
    super.style,
    super.textAlign,
    super.softWrap,
    super.overflow,
    super.maxLines,
    super.semanticsLabel,
  }) : _own = true;

  const Text.rich(
    super.textSpan, {
    super.key,
    super.style,
    super.textAlign,
    super.softWrap,
    super.overflow,
    super.maxLines,
    super.semanticsLabel,
  }) : _own = true,
       super.rich();

  final bool _own;

  @override
  Widget build(BuildContext context) {
    if (_own || data == null || !Language.isBangla) return super.build(context);
    return material.Text(
      tr(data!),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: tr(semanticsLabel),
    );
  }
}
