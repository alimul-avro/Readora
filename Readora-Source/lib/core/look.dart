import 'dart:io';

import '../platform/screen_light.dart';
import 'preferences.dart';

/// One choice of how Readora looks or behaves. All of them are in the setting of [Preferences].
final class Choice<T extends Object> {
  const Choice(this.name, this.normal);

  final String name;
  final T normal;

  T get value => Preferences.instance.read(name, normal);
  set value(T next) => Preferences.instance.write({name: next});
}

/// The choices for brightness, pages, reading, gestures, the toolbar and sound.
abstract final class Look {
  // Brightness
  static const brightStep = Choice('bright_step', 10);
  static const keepBright = Choice('bright_keep', false);
  static const dayNightBright = Choice('bright_day_night', false);
  static const pdfBright = Choice('bright_pdf', false);
  static const dayLevel = Choice('bright_level', -1.0);
  static const nightLevel = Choice('bright_level_night', -1.0);

  /// How much is laid over the app, for less light than the screen can go down to.
  static const dim = Choice('dim', 0.0);
  static const mostDim = .8;
  static const idleDim = Choice('idle_dim', 0);
  static const allMonitors = Choice('all_monitors', false);
  static const lessFlicker = Choice('less_flicker', false);

  // Reading modes
  static const savedModes = Choice<List<Object?>>('saved_modes', []);
  static const starred = Choice<List<Object?>>('starred_modes', []);
  static const keepPictures = Choice('keep_pictures', false);
  static const keepDarkPages = Choice('keep_dark_pages', false);
  static const softModes = Choice('soft_modes', true);
  static const colorHelp = Choice('color_help', 0);
  static const boldLetters = Choice('bold_letters', 0.0);

  // By itself
  static const nightByClock = Choice('night_clock', false);
  static const nightFrom = Choice('night_from', 18 * 60 + 30);
  static const nightTo = Choice('night_to', 6 * 60 + 30);
  static const nightByTheme = Choice('night_theme', false);
  static const nightByLight = Choice('night_light', false);
  static const nightBySaver = Choice('night_saver', false);
  static const nightTheme = Choice('night_app_theme', false);
  static const nightMode = Choice('night_mode', '');
  static const scanMode = Choice('scan_mode', '');
  static const comicMode = Choice('comic_mode', '');
  static const folderModes = Choice<Map<String, Object?>>('folder_modes', {});
  static const warmStart = Choice('warm_start', false);

  // The pages
  static const paper = Choice('paper_texture', false);
  static const pageShadow = Choice('page_shadow', true);
  static const canvas = Choice('page_canvas', -1);
  static const pageGap = Choice('page_gap', 8.0);
  static const corners = Choice('page_corners', 0.0);
  static const bookEdges = Choice('page_book_edges', false);
  static const pageLine = Choice('page_line', false);
  static const joinPages = Choice('page_join', false);
  static const backdrop = Choice('page_backdrop', '');
  static const darkEdges = Choice('dark_edges', 0.0);

  // Ways of reading
  static const sideways = Choice('sideways', false);
  static const paperTurn = Choice('paper_turn', false);
  static const nextFile = Choice('next_file', false);
  static const wordSpeed = Choice('word_speed', 250);

  // Text
  static const font = Choice('text_font', '');
  static const ownFont = Choice('text_own_font', '');
  static const letterGap = Choice('text_letter_gap', 0.0);
  static const wordGap = Choice('text_word_gap', 0.0);
  static const justify = Choice('text_justify', false);
  static const boldStarts = Choice('text_bold_starts', false);
  static const marginLeft = Choice('text_margin_left', 20.0);
  static const marginRight = Choice('text_margin_right', 20.0);
  static const textPages = Choice('text_pages', false);
  static const bookMode = Choice('book_mode', '');

  // Eyes and hands
  static const blink = Choice('blink_minutes', 0);
  static const distance = Choice('distance_minutes', 0);
  static const bigPointer = Choice('big_pointer', false);
  static const leftHanded = Choice('left_handed', false);
  static const gestures = Choice<Map<String, Object?>>('gestures', {});

  // Toolbar and full screen
  static const toolbarSet = Choice('toolbar_set', 'reading');
  static const buttonScale = Choice('button_scale', 1.0);
  static const toolbarOpacity = Choice('toolbar_opacity', 1.0);
  static const buttonNames = Choice('button_names', false);
  static const quickRow = Choice('quick_row', false);
  static const recentTools = Choice<List<Object?>>('recent_tools', []);
  static const modeByTap = Choice('mode_by_tap', false);
  static const clock = Choice('full_clock', false);
  static const progressLine = Choice('progress_line', false);
  static const scrollbar = Choice('scrollbar', 'auto');
  static const chapterName = Choice('full_chapter', false);
  static const startFull = Choice('start_full', false);

  // Sound
  static const sound = Choice('back_sound', '');
  static const soundLevel = Choice('back_sound_level', .4);
  static const turnSound = Choice('turn_sound', false);
  static const turnVibration = Choice('turn_vibration', false);
  static const quiet = Choice('quiet', false);

  /// The sound that was on before it was switched off.
  static const lastSound = Choice('back_sound_last', 'rain');

  /// The side that the bubbles were moved to, and the start of a profile that is over.
  static const handApplied = Choice('left_handed_applied', false);
  static const profileStart = Choice('profile_start', '');

  // Profiles
  static const profiles = Choice<List<Object?>>('profiles', []);
  static const profile = Choice('profile', '');

  /// What a profile has, and what is normal again after a reset.
  static const List<Choice<Object>> _look = [
    brightStep, keepBright, dayNightBright, pdfBright, dim, idleDim, //
    lessFlicker, keepPictures, keepDarkPages, softModes, colorHelp, boldLetters,
    nightByClock, nightFrom, nightTo, nightByTheme, nightByLight, nightBySaver,
    nightTheme, nightMode, scanMode, comicMode, warmStart, paper, pageShadow,
    canvas, pageGap, corners, bookEdges, pageLine, joinPages, backdrop,
    darkEdges, sideways, paperTurn, font, letterGap, wordGap, justify,
    boldStarts, marginLeft, marginRight, textPages, bookMode, blink, distance,
    bigPointer, leftHanded, gestures, toolbarSet, buttonScale, toolbarOpacity,
    buttonNames,
    quickRow,
    modeByTap,
    clock,
    progressLine,
    scrollbar,
    chapterName,
    sound,
    soundLevel, turnSound, turnVibration, quiet,
  ];

  /// Choices that [Preferences] had before.
  static const _older = {
    'palette', 'black', 'contrast', 'calm', //
    'book_size', 'book_lines', 'book_width', 'book_serif',
  };

  static List<String> get _names => [
    for (final choice in _look) choice.name,
    ..._older,
  ];

  static Map<String, Object?> snapshot() => {
    for (final name in _names) name: ?Preferences.instance.raw(name),
  };

  /// Takes the choices of a [snapshot]. What it doesn't have becomes normal.
  static void take(Map<String, Object?> values) => Preferences.instance.write({
    for (final name in _names) name: values[name],
  });

  static void reset() {
    Preferences.instance.write({
      for (final name in const [
        'hidden_tools', 'hidden_tools_study', //
        'toolbar_order', 'toolbar_order_study', 'profile',
      ])
        name: null,
    });
    take(const {});
  }

  // Gestures --------------------------------------------------------------------

  static Map<String, String> get _usualGestures => {
    'edge': Platform.isAndroid ? 'light' : '',
    'hold': Platform.isAndroid ? 'toggleAutoScroll' : '',
    'double': Platform.isAndroid ? 'column' : '',
    'pen': 'eraser',
  };

  /// What a gesture does, or an empty text when it is off.
  static String gesture(String name) => switch (gestures.value[name]) {
    final String action => action,
    _ => _usualGestures[name] ?? '',
  };

  static void setGesture(String name, String action) =>
      gestures.value = {...gestures.value, name: action};

  // Time ------------------------------------------------------------------------

  static bool isNight(DateTime time) =>
      inSpan(time.hour * 60 + time.minute, nightFrom.value, nightTo.value);

  /// Whether [minute] of the day is between the two, which may lie around midnight.
  static bool inSpan(int minute, int from, int to) => from <= to
      ? minute >= from && minute < to
      : minute >= from || minute < to;

  // Light -----------------------------------------------------------------------

  /// The level that goes to the screen, and how much is laid over the app for the rest.
  static (double, double) split(double level) {
    const steady = .5;
    return lessFlicker.value && level < steady
        ? (steady, 1 - level / steady)
        : (level, 0);
  }

  /// How dark the layer over the app is.
  static double get overlay {
    final light = ScreenLight.instance;
    final level = light.level;
    final flicker = level == null || !light.changed ? 0.0 : split(level).$2;
    return 1 - (1 - dim.value.clamp(0, mostDim)) * (1 - flicker * .9);
  }
}

/// Everything about the look under a name, to choose it again later.
class Profile {
  const Profile(this.name, this.values, {this.from});

  final String name;
  final Map<String, Object?> values;

  /// The minute of the day at which it starts by itself.
  final int? from;

  static List<Profile> get all => [
    for (final raw in Look.profiles.value)
      if (raw case {
        'name': final String name,
        'values': final Map<String, Object?> values,
      })
        Profile(name, values, from: raw['from'] as int?),
  ];

  static void keep(List<Profile> profiles) => Look.profiles.value = [
    for (final profile in profiles)
      {'name': profile.name, 'values': profile.values, 'from': ?profile.from},
  ];

  /// The profile whose time it is, if any has one.
  static Profile? at(DateTime time, [List<Profile>? profiles]) {
    final timed = [
      for (final profile in profiles ?? all)
        if (profile.from != null) profile,
    ]..sort((a, b) => a.from!.compareTo(b.from!));
    if (timed.isEmpty) return null;
    final now = time.hour * 60 + time.minute;
    // Before the first one of the day, the last one of yesterday still counts.
    return timed.lastWhere((p) => p.from! <= now, orElse: () => timed.last);
  }
}
