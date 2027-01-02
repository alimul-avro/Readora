import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ui/language.dart';

/// How much memory and processor time Readora uses to be quick. The pages are equally sharp in both.
enum Effort {
  light('Light', 'Uses little memory and battery. Best for most devices.'),
  heavy('Heavy', 'Uses more memory to keep more pages and tabs ready.');

  const Effort(this.label, this.description);
  final String label;
  final String description;

  /// Drawn pages that may stay in memory, shared by all tabs.
  int imageBytes({bool? android}) =>
      switch ((this, android ?? Platform.isAndroid)) {
        (Effort.light, true) => 48 << 20,
        (Effort.light, false) => 64 << 20,
        (Effort.heavy, true) => 160 << 20,
        (Effort.heavy, false) => 384 << 20,
      };

  /// How many screens are drawn ahead of the one that is visible.
  double get screensAhead => this == Effort.light ? 1 : 3;

  /// Tabs in the background that keep their PDF open, and for how long.
  int get openTabs => this == Effort.light ? 2 : 8;
  Duration get tabRest => this == Effort.light
      ? const Duration(minutes: 10)
      : const Duration(hours: 2);

  /// The wait before a page is drawn again after scrolling or zooming.
  Duration get settle =>
      this == Effort.light ? const Duration(milliseconds: 60) : Duration.zero;
}

/// The choices for the whole app, kept together in one setting.
class Preferences extends ChangeNotifier {
  Preferences({this._save});

  static final Preferences instance = Preferences();

  static const key = 'preferences';

  Future<void> Function(String key, String value)? _save;
  Map<String, Object?> _values = {};

  /// Reads what was stored, and says where to store changes.
  void attach(
    String? stored,
    Future<void> Function(String key, String value) save,
  ) {
    _save = save;
    try {
      final read = jsonDecode(stored ?? '{}');
      _values = read is Map<String, Object?> ? {...read} : {};
    } on FormatException {
      _values = {};
    }
    Language.choose(language);
    notifyListeners();
  }

  T _get<T>(String name, T normal) => switch (_values[name]) {
    final T value => value,
    _ => normal,
  };

  void _set(String name, Object? value) {
    if (_values[name] == value) return;
    _values[name] = value;
    _stored();
  }

  /// For the choices of `Look`. A whole number also counts where a broken one is expected.
  T read<T extends Object>(String name, T normal) => switch (_values[name]) {
    final T value => value,
    final num value when normal is double => value.toDouble() as T,
    _ => normal,
  };

  Object? raw(String name) => _values[name];

  /// Stores several at once. Null makes one normal again.
  void write(Map<String, Object?> values) {
    var changed = false;
    for (final MapEntry(:key, :value) in values.entries) {
      if (_values[key] == value) continue;
      changed = true;
      value == null ? _values.remove(key) : _values[key] = value;
    }
    if (changed) _stored();
  }

  /// Something that isn't stored has changed, such as the time of day.
  void touch() => notifyListeners();

  void _stored() {
    notifyListeners();
    _save?.call(key, jsonEncode(_values)).catchError((_) {});
  }

  List<String> _list(String name) => [
    for (final item in _get<List<Object?>>(name, const []))
      if (item is String) item,
  ];

  // Speed
  Effort get effort =>
      _get('effort', '') == 'heavy' ? Effort.heavy : Effort.light;
  set effort(Effort value) => _set('effort', value.name);

  // Look
  String get palette => _get('palette', '');
  set palette(String value) => _set('palette', value);
  bool get black => _get('black', false);
  set black(bool value) => _set('black', value);
  bool get contrast => _get('contrast', false);
  set contrast(bool value) => _set('contrast', value);
  bool get calm => _get('calm', false);
  set calm(bool value) => _set('calm', value);

  /// `en`, `bn`, or empty for the language of the system.
  String get language => _get('language', '');
  set language(String value) {
    _set('language', value);
    Language.choose(value);
  }

  /// Shows the bookmarks beside the page instead of above it, where there is room.
  bool get panelBeside => _get('panel_beside', Platform.isAndroid);
  set panelBeside(bool value) => _set('panel_beside', value);

  // Tools
  //
  // There are two toolbars, one for reading and one for study.
  String get _toolbar => _get('toolbar_set', '') == 'study' ? '_study' : '';
  Set<String> get hiddenTools =>
      _toolbar.isNotEmpty && _values['hidden_tools_study'] == null
      ? const {'rotate', 'theme', 'bubble', 'fit', 'screenLight'}
      : _list('hidden_tools$_toolbar').toSet();
  void showTool(String name, bool shown) {
    final next = {...hiddenTools};
    shown ? next.remove(name) : next.add(name);
    _set('hidden_tools$_toolbar', next.toList());
  }

  List<String> get toolOrder => _list('toolbar_order$_toolbar');
  set toolOrder(List<String> names) => _set('toolbar_order$_toolbar', names);

  /// How often each tool was used, for the short menu.
  Map<String, int> get toolUse => {
    for (final entry in _get<Map<String, Object?>>(
      'tool_use',
      const {},
    ).entries)
      if (entry.value case final int count) entry.key: count,
  };
  void countTool(String name) {
    final next = toolUse;
    _values['recent_tools'] = [
      name,
      ..._list('recent_tools').where((other) => other != name),
    ].take(5).toList();
    next[name] = (next[name] ?? 0) + 1;
    // Old habits fade.
    if (next[name]! > 200) next.updateAll((_, count) => count ~/ 2);
    _set('tool_use', next);
  }

  // Saving
  static const saveDelays = [
    Duration(milliseconds: 1200),
    Duration(seconds: 5),
    Duration(seconds: 30),
    Duration(minutes: 2),
  ];
  Duration get saveDelay =>
      Duration(milliseconds: _get('save_delay', 1200).clamp(300, 600000));
  set saveDelay(Duration value) => _set('save_delay', value.inMilliseconds);

  // Privacy
  bool get hideContent => _get('hide_content', false);
  set hideContent(bool value) => _set('hide_content', value);
  bool get askLinks => _get('ask_links', true);
  set askLinks(bool value) => _set('ask_links', value);

  // Search
  bool get wholeWords => _get('whole_words', false);
  set wholeWords(bool value) => _set('whole_words', value);
  bool get plainSearch => _get('plain_search', true);
  set plainSearch(bool value) => _set('plain_search', value);
  List<String> get searches => _list('searches');
  void addSearch(String text) {
    final query = text.trim();
    if (query.isEmpty) return;
    _set(
      'searches',
      [query, ...searches.where((old) => old != query)].take(12).toList(),
    );
  }

  void clearSearches() => _set('searches', const <String>[]);

  // Books that are not PDFs
  static const double normalBookSize = 18;
  double get bookSize =>
      _get<num>('book_size', normalBookSize).toDouble().clamp(12, 40);
  set bookSize(double value) => _set('book_size', value);
  double get bookLines =>
      _get<num>('book_lines', 1.6).toDouble().clamp(1.1, 2.4);
  set bookLines(double value) => _set('book_lines', value);
  double get bookWidth =>
      _get<num>('book_width', 760).toDouble().clamp(360, 1400);
  set bookWidth(double value) => _set('book_width', value);
  bool get bookSerif => _get('book_serif', false);
  set bookSerif(bool value) => _set('book_serif', value);
  int get bookColor => _get('book_color', 0xFFD100);
  set bookColor(int value) => _set('book_color', value);

  // Library
  String get librarySort => _get('library_sort', 'recent');
  set librarySort(String value) => _set('library_sort', value);
  bool get hideMissing => _get('hide_missing', false);
  set hideMissing(bool value) => _set('hide_missing', value);

  // Drawing: tool → [color, width]
  Map<String, Object?> get markupStyles => _get('markup_styles', const {});
  void setMarkupStyle(String tool, int color, double width) =>
      _set('markup_styles', {
        ...markupStyles,
        tool: [color, width],
      });

  // Speed of each version: version → [start, open, times opened]
  Map<String, Object?> get speeds => _get('speeds', const {});
  void addSpeed(String version, {int? start, int? open}) {
    final old = speeds[version];
    final list = old is List && old.length == 3 ? old : const [0, 0, 0];
    final times = (list[2] as num).toInt();
    final next = {
      ...speeds,
      version: [
        start ?? list[0],
        open == null
            ? list[1]
            : (((list[1] as num) * times + open) / (times + 1)).round(),
        // A moving average, so that a slow first day doesn't count for ever.
        open == null ? times : (times + 1).clamp(1, 20),
      ],
    };
    while (next.length > 6) {
      next.remove(next.keys.first);
    }
    _set('speeds', next);
  }
}
