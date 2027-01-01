/// Text made easy to compare: without capitals, accents and the many ways to write the same letter.
class FoldedText {
  const FoldedText(this.text, this._starts, this._ends);

  final String text;
  final List<int> _starts;
  final List<int> _ends;

  /// Where the characters from [start] to [end] are in the original text.
  (int, int) original(int start, int end) => (_starts[start], _ends[end - 1]);
}

const _letters = {
  'a': 'àáâãäåāăąǎạảấầẩẫậắằẳẵặ',
  'c': 'çćĉċč',
  'd': 'ďđð',
  'e': 'èéêëēĕėęěẹẻẽếềểễệ',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįıǐỉị',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľłŀ',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏőơǒọỏốồổỗộớờởỡợ',
  'r': 'ŕŗř',
  's': 'śŝşšșſ',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűųưǔụủứừửữự',
  'w': 'ŵ',
  'y': 'ýÿŷỳỵỷỹ',
  'z': 'źżž',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
  'th': 'þ',
  'е': 'ё',
  'и': 'й',
  'ا': 'أإآٱ',
  'ي': 'ى',
  'ه': 'ة',
};

/// Signs that look alike, and letters that PDFs join to one.
const _alike = {
  'ﬀ': 'ff',
  'ﬁ': 'fi',
  'ﬂ': 'fl',
  'ﬃ': 'ffi',
  'ﬄ': 'ffl',
  'ﬅ': 'st',
  'ﬆ': 'st',
  '‘': "'",
  '’': "'",
  '‚': "'",
  '“': '"',
  '”': '"',
  '„': '"',
  '‐': '-',
  '‑': '-',
  '‒': '-',
  '–': '-',
  '—': '-',
  '−': '-',
};

final Map<int, String> _plain = {
  for (final MapEntry(key: plain, value: letters) in _letters.entries)
    for (final letter in letters.runes) letter: plain,
};
final Map<int, String> _same = {
  for (final MapEntry(:key, :value) in _alike.entries) key.runes.single: value,
};

const _hyphen = 0x2D;

bool _isSpace(int c) =>
    c == 0x20 || c >= 0x09 && c <= 0x0D || c == 0xA0 || c == 0x2028;

/// Signs without a width that only say how letters are joined or where a word may be split.
bool _isHidden(int c) =>
    c == 0xAD || c == 0x200B || c == 0x200C || c == 0x200D || c == 0xFEFF;

bool _isAccent(int c) =>
    c >= 0x300 && c <= 0x36F ||
    c >= 0x1AB0 && c <= 0x1AFF ||
    c >= 0x1DC0 && c <= 0x1DFF ||
    c >= 0x20D0 && c <= 0x20FF ||
    // The vowel points of Arabic and Hebrew.
    c >= 0x64B && c <= 0x652 ||
    c >= 0x591 && c <= 0x5BD;

bool _isBanglaConsonant(int c) =>
    c >= 0x995 && c <= 0x9B9 || c == 0x9CE || c >= 0x9DC && c <= 0x9DF;

/// Two Bangla signs that are also written as one.
int? _joined(int first, int second) => switch ((first, second)) {
  (0x9A1, 0x9BC) => 0x9DC,
  (0x9A2, 0x9BC) => 0x9DD,
  (0x9AF, 0x9BC) => 0x9DF,
  (0x9C7, 0x9BE) => 0x9CB,
  (0x9C7, 0x9D7) => 0x9CC,
  _ => null,
};

/// Folds [text]. Words that are split at the end of a line become whole, and each gap becomes one
/// space. With [plain], accents and Bangla digits don't matter either.
FoldedText foldText(String text, {bool plain = true, bool ignoreCase = true}) {
  final units = <int>[];
  final starts = <int>[];
  final ends = <int>[];
  void add(int unit, int start, int end) {
    units.add(unit);
    starts.add(start);
    ends.add(end);
  }

  // A vowel sign that the PDF has before its letter, as it is drawn.
  (int, int, int)? early;
  final length = text.length;
  for (var i = 0; i < length; i++) {
    var c = text.codeUnitAt(i);
    if (_isHidden(c)) continue;
    if (_isSpace(c)) {
      var next = i, lines = false;
      while (next < length && _isSpace(text.codeUnitAt(next))) {
        final space = text.codeUnitAt(next++);
        lines |= space == 0x0A || space == 0x0D;
      }
      if (lines &&
          units.length > 1 &&
          units.last == _hyphen &&
          !_isSpace(units[units.length - 2]) &&
          next < length) {
        units.removeLast();
        starts.removeLast();
        ends.removeLast();
      } else {
        add(0x20, i, next);
      }
      i = next - 1;
      continue;
    }
    if (plain && _isAccent(c)) {
      if (ends.isNotEmpty) ends.last = i + 1;
      continue;
    }
    if (c >= 0x980 && c <= 0x9FF) {
      if (units.isNotEmpty) {
        final joined = _joined(units.last, c);
        if (joined != null) {
          units.last = joined;
          ends.last = i + 1;
          continue;
        }
      }
      if (plain && c >= 0x9E6 && c <= 0x9EF) c = 0x30 + c - 0x9E6;
      if ((c == 0x9BF || c == 0x9C7 || c == 0x9C8) &&
          (units.isEmpty || units.last < 0x980 || units.last > 0x9FF)) {
        early = (c, i, i + 1);
        continue;
      }
      if (early case (final sign, final start, _)?) {
        early = null;
        if (_isBanglaConsonant(c)) {
          add(c, start, i + 1);
          add(sign, start, i + 1);
          continue;
        }
        add(sign, start, start + 1);
      }
      add(c, i, i + 1);
      continue;
    }
    if (early case (final sign, final start, final end)?) {
      early = null;
      add(sign, start, end);
    }
    if (c < 0x80) {
      add(ignoreCase && c >= 0x41 && c <= 0x5A ? c + 32 : c, i, i + 1);
      continue;
    }
    var shown = text[i];
    if (ignoreCase) shown = shown.toLowerCase();
    shown = _same[c] ?? shown;
    if (plain) {
      final lower = shown.toLowerCase();
      if (_plain[lower.codeUnitAt(0)] case final letter?) {
        shown = lower == shown ? letter : letter.toUpperCase();
      }
    }
    for (final unit in shown.codeUnits) {
      add(unit, i, i + 1);
    }
  }
  if (early case (final sign, final start, final end)?) add(sign, start, end);
  return FoldedText(String.fromCharCodes(units), starts, ends);
}

/// Finds a text the way people look for it. See [foldText].
class SearchPattern implements Pattern {
  SearchPattern(
    this.query, {
    this.matchCase = false,
    this.wholeWords = false,
    this.plain = true,
  }) {
    final folded = foldText(
      query.trim(),
      plain: plain,
      ignoreCase: !matchCase,
    ).text;
    // A hyphen at the end of a line is gone from the text that is searched.
    final pattern = RegExp.escape(folded).replaceAll('-', '-?');
    _expression = folded.isEmpty
        ? null
        : wholeWords
        ? RegExp(
            '(?<![\\p{L}\\p{M}\\p{N}_])$pattern(?![\\p{L}\\p{M}\\p{N}_])',
            unicode: true,
          )
        : RegExp(pattern);
  }

  final String query;
  final bool matchCase;
  final bool wholeWords;
  final bool plain;
  late final RegExp? _expression;

  @override
  Iterable<Match> allMatches(String string, [int start = 0]) {
    final expression = _expression;
    if (expression == null) return const [];
    final folded = foldText(string, plain: plain, ignoreCase: !matchCase);
    return [
      for (final match in expression.allMatches(folded.text))
        if (match.end > match.start)
          if (folded.original(match.start, match.end)
              case (final from, final to) when from >= start)
            _Found(this, string, from, to),
    ];
  }

  @override
  Match? matchAsPrefix(String string, [int start = 0]) =>
      allMatches(string, start).where((m) => m.start == start).firstOrNull;

  @override
  bool operator ==(Object other) =>
      other is SearchPattern &&
      other.query == query &&
      other.matchCase == matchCase &&
      other.wholeWords == wholeWords &&
      other.plain == plain;

  @override
  int get hashCode => Object.hash(query, matchCase, wholeWords, plain);
}

class _Found implements Match {
  const _Found(this.pattern, this.input, this.start, this.end);

  @override
  final Pattern pattern;
  @override
  final String input;
  @override
  final int start;
  @override
  final int end;
  @override
  int get groupCount => 0;
  @override
  String? group(int group) {
    RangeError.checkValueInInterval(group, 0, 0);
    return input.substring(start, end);
  }

  @override
  String? operator [](int group) => this.group(group);
  @override
  List<String?> groups(List<int> groupIndices) => [
    for (final index in groupIndices) group(index),
  ];
}
