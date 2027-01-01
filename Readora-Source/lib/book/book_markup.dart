import 'book.dart';

typedef Attributes = Map<String, String>;

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': '\u00A0',
  'shy': '\u00AD',
  'ensp': '\u2002',
  'emsp': '\u2003',
  'thinsp': '\u2009',
  'zwnj': '\u200C',
  'zwj': '\u200D',
  'ndash': '–',
  'mdash': '—',
  'lsquo': '‘',
  'rsquo': '’',
  'sbquo': '‚',
  'ldquo': '“',
  'rdquo': '”',
  'bdquo': '„',
  'laquo': '«',
  'raquo': '»',
  'lsaquo': '‹',
  'rsaquo': '›',
  'hellip': '…',
  'bull': '•',
  'middot': '·',
  'dagger': '†',
  'Dagger': '‡',
  'sect': '§',
  'para': '¶',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'deg': '°',
  'plusmn': '±',
  'times': '×',
  'divide': '÷',
  'minus': '−',
  'frac12': '½',
  'frac14': '¼',
  'frac34': '¾',
  'sup1': '¹',
  'sup2': '²',
  'sup3': '³',
  'micro': 'µ',
  'cent': '¢',
  'pound': '£',
  'yen': '¥',
  'euro': '€',
  'iexcl': '¡',
  'iquest': '¿',
  'szlig': 'ß',
  'aelig': 'æ',
  'AElig': 'Æ',
  'oelig': 'œ',
  'OElig': 'Œ',
  'oslash': 'ø',
  'Oslash': 'Ø',
  'aring': 'å',
  'Aring': 'Å',
  'ccedil': 'ç',
  'Ccedil': 'Ç',
  'ntilde': 'ñ',
  'Ntilde': 'Ñ',
  'eth': 'ð',
  'thorn': 'þ',
  'larr': '←',
  'uarr': '↑',
  'rarr': '→',
  'darr': '↓',
  'hearts': '♥',
  'infin': '∞',
  'ne': '≠',
  'le': '≤',
  'ge': '≥',
  'alpha': 'α',
  'beta': 'β',
  'gamma': 'γ',
  'delta': 'δ',
  'pi': 'π',
  'sigma': 'σ',
  'omega': 'ω',
};

/// Letters with an accent are made from the letter and the name of the accent.
const _accents = {
  'grave': 'ÀÈÌÒÙàèìòù',
  'acute': 'ÁÉÍÓÚáéíóú',
  'circ': 'ÂÊÎÔÛâêîôû',
  'uml': 'ÄËÏÖÜäëïöü',
};

final _entity = RegExp(r'&(#[xX]?[0-9a-fA-F]+|\w+);?');

String unescape(String text) => !text.contains('&')
    ? text
    : text.replaceAllMapped(_entity, (match) {
        final name = match[1]!;
        if (name.startsWith('#')) {
          final code = name.startsWith(RegExp('#[xX]'))
              ? int.tryParse(name.substring(2), radix: 16)
              : int.tryParse(name.substring(1));
          return code == null || code <= 0 || code > 0x10FFFF
              ? ''
              : String.fromCharCode(code);
        }
        if (_entities[name] case final known?) return known;
        if (_accents[name.substring(1)] case final letters?) {
          final at = 'AEIOUaeiou'.indexOf(name[0]);
          if (at >= 0) return letters[at];
        }
        return switch (name) {
          'yacute' => 'ý',
          'atilde' => 'ã',
          'otilde' => 'õ',
          'Atilde' => 'Ã',
          'Otilde' => 'Õ',
          _ => match[0]!,
        };
      });

/// Goes through HTML or XML and forgives mistakes in it. Names come in small letters and without
/// what is before a colon.
void readMarkup(
  String source, {
  required void Function(String name, Attributes attributes, bool closed)
  onStart,
  required void Function(String name) onEnd,
  required void Function(String text) onText,
}) {
  final length = source.length;
  var at = 0;
  bool isSpace(int c) => c == 32 || c == 10 || c == 13 || c == 9 || c == 12;
  String nameFrom(int from, int to) {
    final name = source.substring(from, to).toLowerCase();
    return name.substring(name.indexOf(':') + 1);
  }

  while (at < length) {
    final open = source.indexOf('<', at);
    if (open < 0 || open + 1 >= length) {
      onText(unescape(source.substring(at)));
      return;
    }
    if (open > at) onText(unescape(source.substring(at, open)));
    final next = source.codeUnitAt(open + 1);
    if (next == 0x21 || next == 0x3F) {
      if (source.startsWith('<!--', open)) {
        final end = source.indexOf('-->', open + 4);
        at = end < 0 ? length : end + 3;
      } else if (source.startsWith('<![CDATA[', open)) {
        final end = source.indexOf(']]>', open);
        onText(source.substring(open + 9, end < 0 ? length : end));
        at = end < 0 ? length : end + 3;
      } else {
        final end = source.indexOf('>', open);
        at = end < 0 ? length : end + 1;
      }
      continue;
    }
    final closing = next == 0x2F;
    var p = open + (closing ? 2 : 1);
    final first = p < length ? source.codeUnitAt(p) | 0x20 : 0;
    if (first < 0x61 || first > 0x7A) {
      onText('<');
      at = open + 1;
      continue;
    }
    final begin = p;
    while (p < length) {
      final c = source.codeUnitAt(p);
      if (isSpace(c) || c == 0x2F || c == 0x3E) break;
      p++;
    }
    final name = nameFrom(begin, p);
    if (closing) {
      final end = source.indexOf('>', p);
      at = end < 0 ? length : end + 1;
      onEnd(name);
      continue;
    }
    final attributes = <String, String>{};
    var closed = false;
    while (p < length) {
      final c = source.codeUnitAt(p);
      if (c == 0x3E) {
        p++;
        break;
      }
      if (isSpace(c) || c == 0x2F || c == 0x3D) {
        closed = c == 0x2F;
        p++;
        continue;
      }
      closed = false;
      final from = p;
      while (p < length) {
        final c = source.codeUnitAt(p);
        if (isSpace(c) || c == 0x3D || c == 0x3E || c == 0x2F) break;
        p++;
      }
      final key = nameFrom(from, p);
      var value = '';
      var look = p;
      while (look < length && isSpace(source.codeUnitAt(look))) {
        look++;
      }
      if (look < length && source.codeUnitAt(look) == 0x3D) {
        p = look + 1;
        while (p < length && isSpace(source.codeUnitAt(p))) {
          p++;
        }
        if (p < length &&
            (source.codeUnitAt(p) == 0x22 || source.codeUnitAt(p) == 0x27)) {
          final end = source.indexOf(source[p], p + 1);
          value = source.substring(p + 1, end < 0 ? length : end);
          p = end < 0 ? length : end + 1;
        } else {
          final from = p;
          while (p < length) {
            final c = source.codeUnitAt(p);
            if (isSpace(c) || c == 0x3E) break;
            p++;
          }
          value = source.substring(from, p);
        }
      }
      attributes.putIfAbsent(key, () => unescape(value));
    }
    at = p;
    onStart(name, attributes, closed);
    if (!closed && (name == 'script' || name == 'style')) {
      final end = source.toLowerCase().indexOf('</$name', at);
      at = end < 0 ? length : end;
    }
  }
}

/// Collects the blocks of a book.
class BookWriter {
  final List<Block> blocks = [];
  final Map<String, int> anchors = {};

  final _text = StringBuffer();
  final List<Run> _runs = [];
  BlockKind kind = BlockKind.text;
  int level = 0;
  bool centered = false;
  bool _space = false;
  String _before = '';

  bool get isEmpty => _text.isEmpty;

  /// Comes before the text of the next block, such as the dot of a list item.
  set before(String value) => _before = value;

  void add(
    String text, {
    int style = 0,
    String? link,
    bool keepSpaces = false,
  }) {
    var shown = text;
    if (!keepSpaces) {
      shown = text.replaceAll(RegExp(r'[ \t\r\n\f]+'), ' ');
      if (_text.isEmpty || _space) shown = shown.trimLeft();
      if (shown.isEmpty) return;
    }
    if (_text.isEmpty && _before.isNotEmpty) {
      _text.write(_before);
      _before = '';
    }
    final start = _text.length;
    _text.write(shown);
    _space = shown.endsWith(' ') || shown.endsWith('\n');
    if (style == 0 && link == null) return;
    final last = _runs.lastOrNull;
    if (last != null &&
        last.end == start &&
        last.style == style &&
        last.link == link) {
      _runs.last = Run(last.start, _text.length, style, link);
    } else {
      _runs.add(Run(start, _text.length, style, link));
    }
  }

  void breakLine() {
    if (_text.isEmpty) return;
    _text.write('\n');
    _space = true;
  }

  /// Ends the paragraph.
  void end() {
    if (_text.isEmpty) return;
    final text = _text.toString().trimRight();
    if (text.isNotEmpty) {
      blocks.add(
        Block(
          kind,
          text: text,
          runs: [
            for (final run in _runs)
              if (run.start < text.length)
                run.end <= text.length
                    ? run
                    : Run(run.start, text.length, run.style, run.link),
          ],
          level: level,
          centered: centered,
        ),
      );
    }
    _text.clear();
    _runs.clear();
    _space = false;
  }

  void picture(Picture? picture) {
    if (picture == null) return;
    end();
    blocks.add(Block(BlockKind.picture, picture: picture));
  }

  void rule() {
    end();
    if (blocks.isEmpty || blocks.last.kind == BlockKind.rule) return;
    blocks.add(const Block(BlockKind.rule));
  }

  /// A link to [name] goes to what comes next.
  void anchor(String name) => anchors.putIfAbsent(name, () => blocks.length);

  /// The headings as a list of contents, or what looks like a page with one.
  List<ContentsEntry> contents() {
    final headings = [
      for (final (index, block) in blocks.indexed)
        if (block.kind == BlockKind.heading && block.level <= 3)
          ContentsEntry(
            block.text.replaceAll(RegExp(r'\s+'), ' '),
            block.level - 1,
            index,
          ),
    ];
    if (headings.length > 1) return headings;
    final links = <ContentsEntry>[
      for (final block in blocks)
        if (block.runs case [Run(:final link?, :final start, :final end)])
          if (start < 4 && end >= block.text.length - 4)
            if (anchors[link] case final target?)
              ContentsEntry(block.text.trim(), 0, target),
    ]..sort((a, b) => a.block.compareTo(b.block));
    return links.length > 2 ? links : headings;
  }
}

class _Open {
  _Open(this.name, {this.style = 0, this.link, this.hidden = false});

  final String name;
  final int style;
  final String? link;
  final bool hidden;
}

const _blockTags = {
  'p', 'div', 'section', 'article', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', //
  'li', 'blockquote', 'pre', 'tr', 'table', 'ul', 'ol', 'dl', 'dt', 'dd',
  'figure', 'figcaption', 'header', 'footer', 'aside', 'center', 'address',
  'body', 'nav', 'main', 'hr', 'caption', 'pagebreak',
};

/// Puts the HTML [source] into [out]. [resolve] makes the target of a link complete, and
/// [pictureOf] finds the picture for an address. Returns the title in the head.
String writeHtml(
  String source,
  BookWriter out, {
  String Function(String address)? resolve,
  Picture? Function(Attributes attributes)? pictureOf,
}) {
  final open = <_Open>[];
  final lists = <int?>[];
  var inTitle = false;
  final title = StringBuffer();

  int styleNow() => open.fold(0, (sum, tag) => sum | tag.style);
  String? linkNow() => open.reversed
      .where((tag) => tag.link != null)
      .map((tag) => tag.link)
      .firstOrNull;
  bool inside(String name) => open.any((tag) => tag.name == name);

  void shape() {
    out.centered = inside('center');
    out.level = 0;
    for (final tag in open.reversed) {
      if (tag.name.length == 2 &&
          tag.name.startsWith('h') &&
          tag.name != 'hr') {
        out
          ..kind = BlockKind.heading
          ..level = int.parse(tag.name[1]);
        return;
      }
    }
    if (inside('pre')) {
      out.kind = BlockKind.code;
    } else if (lists.isNotEmpty) {
      out
        ..kind = BlockKind.item
        ..level = lists.length - 1;
    } else {
      out.kind = inside('blockquote') ? BlockKind.quote : BlockKind.text;
    }
  }

  void close(String name) {
    final at = open.lastIndexWhere((tag) => tag.name == name);
    if (at >= 0) open.removeRange(at, open.length);
  }

  readMarkup(
    source,
    onStart: (name, attributes, closed) {
      if (name == 'title' && !closed) {
        inTitle = true;
        return;
      }
      if (open.any((tag) => tag.hidden) && name != 'body') return;
      final block = _blockTags.contains(name);
      if (block) out.end();
      for (final key in const ['id', 'name']) {
        if (attributes[key] case final id? when key == 'id' || name == 'a') {
          out.anchor(resolve?.call('#$id') ?? '#$id');
        }
      }
      switch (name) {
        case 'br':
          out.breakLine();
          return;
        case 'hr':
          out.rule();
          return;
        case 'img' || 'image':
          out.picture(pictureOf?.call(attributes));
          return;
        case 'td' || 'th' when !out.isEmpty:
          out.add('   ', keepSpaces: true);
      }
      if (closed) return;
      switch (name) {
        case 'body':
          open.clear();
          return;
        case 'head' || 'script' || 'style' || 'rt' || 'rp':
          open.add(_Open(name, hidden: true));
        case 'b' || 'strong' || 'th' || 'dt':
          open.add(_Open(name, style: RunStyle.bold));
        case 'i' || 'em' || 'cite' || 'dfn' || 'var':
          open.add(_Open(name, style: RunStyle.italic));
        case 'u' || 'ins':
          open.add(_Open(name, style: RunStyle.underline));
        case 'code' || 'tt' || 'kbd' || 'samp':
          open.add(_Open(name, style: RunStyle.code));
        case 'sup':
          open.add(_Open(name, style: RunStyle.above));
        case 'sub':
          open.add(_Open(name, style: RunStyle.below));
        case 'a':
          close('a');
          final position = attributes['filepos'];
          final target = position != null
              ? '#filepos${int.tryParse(position) ?? 0}'
              : attributes['href'];
          open.add(
            _Open(
              'a',
              link: target == null || target.isEmpty
                  ? null
                  : target.contains(RegExp(r'^[a-zA-Z][\w+.-]*:'))
                  ? target
                  : resolve?.call(target) ?? target,
            ),
          );
        case 'ul' || 'ol':
          lists.add(
            name == 'ol' ? int.tryParse(attributes['start'] ?? '') ?? 1 : null,
          );
          open.add(_Open(name));
        case 'li':
          // The one before may not have an end.
          final list = open.lastIndexWhere(
            (tag) => tag.name == 'ul' || tag.name == 'ol',
          );
          final item = open.lastIndexWhere((tag) => tag.name == 'li');
          if (item > list) open.removeRange(item, open.length);
          open.add(_Open(name));
          if (lists.isEmpty) break;
          final number = lists.last;
          out.before = number == null ? '• ' : '$number. ';
          if (number != null) lists.last = number + 1;
        case 'pre' || 'blockquote' || 'center':
        case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
          open.add(_Open(name));
      }
      if (block) shape();
    },
    onEnd: (name) {
      if (name == 'title') inTitle = false;
      if (_blockTags.contains(name)) out.end();
      if ((name == 'ul' || name == 'ol') && lists.isNotEmpty) {
        lists.removeLast();
        out.before = '';
      }
      close(name);
      if (_blockTags.contains(name)) shape();
    },
    onText: (text) {
      if (inTitle) {
        title.write(text);
        return;
      }
      if (open.any((tag) => tag.hidden)) return;
      out.add(
        text,
        style: styleNow(),
        link: linkNow(),
        keepSpaces: inside('pre'),
      );
    },
  );
  out
    ..end()
    ..before = '';
  return title.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
