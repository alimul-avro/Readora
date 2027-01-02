import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../platform/screen_light.dart';
import '../platform/senses.dart';
import '../platform/sounds.dart';
import '../ui/language.dart';
import '../ui/liquid_glass.dart';
import 'mode_dialog.dart';
import 'page_scrollbar.dart';
import 'reader_shortcuts.dart';
import 'reading_filters.dart';
import 'text_look.dart';

/// What a gesture can do besides sliding.
const gestureActions = [
  ReaderShortcutAction.toggleAutoScroll,
  ReaderShortcutAction.undoMarkup,
  ReaderShortcutAction.toggleBookmarkCurrentPage,
  ReaderShortcutAction.nextReadingMode,
  ReaderShortcutAction.lowestLight,
  ReaderShortcutAction.readAloud,
  ReaderShortcutAction.toggleFullScreen,
  ReaderShortcutAction.nextProfile,
  ReaderShortcutAction.lockTouch,
  ReaderShortcutAction.oneHanded,
  ReaderShortcutAction.historyBack,
  ReaderShortcutAction.closeTab,
];

/// All choices of [Look]. [section] is open at first.
Future<void> showLookSettings(
  BuildContext context, {
  String section = '',
  required VoidCallback onReset,
}) => showDialog<void>(
  context: context,
  builder: (context) => GlassDialog(
    maxWidth: 520,
    title: const Text('Look and comfort'),
    content: SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: Preferences.instance,
          builder: (context, _) => ListView(
            children: [
              for (final part in _sections(context))
                ExpansionTile(
                  key: PageStorageKey(part.$1),
                  initiallyExpanded: part.$1 == section,
                  leading: Icon(part.$2, size: 20),
                  tilePadding: const EdgeInsets.symmetric(horizontal: 6),
                  shape: const Border(),
                  title: Text(part.$1),
                  children: part.$3,
                ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.restore_rounded, size: 20),
                title: const Text('Reset only the look'),
                subtitle: const Text(
                  'Your library, bookmarks, profiles and shortcuts stay.',
                  style: TextStyle(fontSize: 11),
                ),
                onTap: () async {
                  final sure = await showDialog<bool>(
                    context: context,
                    builder: (context) => GlassDialog(
                      content: const Text(
                        'Make everything about the look normal again?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  );
                  if (sure ?? false) onReset();
                },
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  ),
);

const _pad = EdgeInsets.symmetric(horizontal: 10);

Widget _on(Choice<bool> choice, String title, [String? note]) => SwitchListTile(
  dense: true,
  contentPadding: _pad,
  title: Text(title),
  subtitle: note == null
      ? null
      : Text(note, style: const TextStyle(fontSize: 11)),
  value: choice.value,
  onChanged: (on) => choice.value = on,
);

Widget _slide(
  Choice<double> choice,
  String title,
  double least,
  double most, {
  int? steps,
}) => Padding(
  padding: _pad,
  child: Row(
    children: [
      SizedBox(
        width: 150,
        child: Text(title, style: const TextStyle(fontSize: 13)),
      ),
      Expanded(
        child: Slider(
          value: choice.value.clamp(least, most),
          min: least,
          max: most,
          divisions: steps,
          label: tr(title),
          onChanged: (value) => choice.value = value,
        ),
      ),
    ],
  ),
);

Widget _pick<T>(
  String title,
  T value,
  Map<T, String> options,
  ValueChanged<T> onChanged,
) => ListTile(
  dense: true,
  contentPadding: _pad,
  title: Text(title),
  trailing: SizedBox(
    width: 180,
    child: DropdownButton<T>(
      value: options.containsKey(value) ? value : options.keys.first,
      isDense: true,
      isExpanded: true,
      underline: const SizedBox.shrink(),
      items: [
        for (final MapEntry(:key, :value) in options.entries)
          DropdownMenuItem(
            value: key,
            child: Text(value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (next) {
        if (next is T) onChanged(next);
      },
    ),
  ),
);

Widget _button(IconData icon, String title, VoidCallback onTap) => ListTile(
  dense: true,
  contentPadding: _pad,
  leading: Icon(icon, size: 18),
  title: Text(title),
  onTap: onTap,
);

Widget _time(BuildContext context, String title, Choice<int> choice) {
  final time = TimeOfDay(
    hour: choice.value ~/ 60 % 24,
    minute: choice.value % 60,
  );
  return ListTile(
    dense: true,
    contentPadding: _pad,
    title: Text(title),
    trailing: TextButton(
      onPressed: () async {
        final next = await showTimePicker(context: context, initialTime: time);
        if (next != null) choice.value = next.hour * 60 + next.minute;
      },
      child: Text.own(time.format(context)),
    ),
  );
}

Map<String, String> get _modes => {
  '': 'No own mode',
  for (final mode in PdfReadingFilter.values.skip(1))
    ReadingFilterSettings(filter: mode).code: mode.label,
  for (final (name, settings) in ReadingFilterDialog.saved) settings.code: name,
};

Widget _mode(String title, Choice<String> choice, {String none = ''}) =>
    _pick(title, choice.value, {
      ..._modes,
      if (none.isNotEmpty) '': none,
      // One that was changed by hand has no name.
      if (!_modes.containsKey(choice.value)) choice.value: 'As you changed it',
    }, (code) => choice.value = code);

const _minutes = {
  0: 'Off',
  1: '1 min',
  2: '2 min',
  5: '5 min',
  10: '10 min',
  20: '20 min',
  30: '30 min',
};

Map<String, String> _gestures({bool slide = false}) => {
  '': 'Off',
  if (slide)
    for (final (name, label) in const [
      ('light', 'Brightness of the screen'),
      ('page', 'Brightness of the page'),
      ('warmth', 'Cool or warm'),
    ])
      name: label
  else
    for (final action in gestureActions) action.name: action.label,
};

List<(String, IconData, List<Widget>)> _sections(BuildContext context) => [
  (
    'Brightness',
    Icons.brightness_6_outlined,
    [
      _pick('Size of the steps', Look.brightStep.value, const {
        2: '2 %',
        5: '5 %',
        10: '10 %',
        20: '20 %',
      }, (step) => Look.brightStep.value = step),
      _slide(Look.dim, 'Even darker', 0, Look.mostDim),
      _on(
        Look.keepBright,
        'Remember the brightness for Readora',
        'Readora goes back to it when it starts.',
      ),
      _on(
        Look.dayNightBright,
        'Another brightness at night',
        'Each keeps what you chose last.',
      ),
      _on(Look.pdfBright, 'Another brightness for each PDF'),
      _pick(
        'Dim when you stop reading',
        Look.idleDim.value,
        _minutes,
        (minutes) => Look.idleDim.value = minutes,
      ),
      if (Platform.isWindows) _on(Look.allMonitors, 'All monitors together'),
      SwitchListTile(
        dense: true,
        contentPadding: _pad,
        title: const Text('Less flicker'),
        subtitle: const Text(
          'For screens that flicker when they are dark. Below half, Readora darkens the picture instead of the screen.',
          style: TextStyle(fontSize: 11),
        ),
        value: Look.lessFlicker.value,
        onChanged: (on) {
          Look.lessFlicker.value = on;
          final level = ScreenLight.instance.level;
          if (level != null) {
            unawaited(ScreenLight.instance.set(level, chosen: false));
          }
        },
      ),
    ],
  ),
  (
    'Night mode by itself',
    Icons.nights_stay_outlined,
    [
      _mode('Mode for the night', Look.nightMode, none: 'Smart Dark'),
      _on(Look.nightByClock, 'By the clock'),
      _time(context, 'Evening', Look.nightFrom),
      _time(context, 'Morning', Look.nightTo),
      _on(Look.nightByTheme, 'When the app is dark'),
      if (Platform.isAndroid) ...[
        _on(Look.nightByLight, 'When it is dark around the phone'),
        _on(Look.nightBySaver, 'When the phone saves power'),
      ],
      _on(Look.nightTheme, 'The app gets dark in the evening too'),
      _on(Look.warmStart, 'Warm colors in the library at night'),
      _mode('Own mode for scans', Look.scanMode),
      _mode('Own mode for comics', Look.comicMode),
      _on(Look.softModes, 'Soft change between modes'),
    ],
  ),
  (
    'The pages',
    Icons.description_outlined,
    [
      _on(Look.paper, 'Paper texture'),
      _on(Look.bookEdges, 'Edges like a real book'),
      _on(Look.pageShadow, 'Shadow around pages'),
      _on(Look.pageLine, 'Thin line between pages'),
      _on(
        Look.joinPages,
        'No borders',
        'One page goes on where the other ends.',
      ),
      _slide(Look.pageGap, 'Space between pages', 0, 60),
      _slide(Look.corners, 'Round corners', 0, 40),
      _slide(Look.darkEdges, 'Darker edges of the screen', 0, 1),
      _button(Icons.format_color_fill, 'Color around the pages…', () async {
        final now = Look.canvas.value;
        final color = await pickColor(
          context,
          'Color around the pages',
          now < 0 ? 0x808080 : now,
        );
        if (color != null) Look.canvas.value = color;
      }),
      if (Look.canvas.value >= 0)
        _button(
          Icons.format_color_reset_outlined,
          'Usual color around the pages',
          () => Look.canvas.value = -1,
        ),
      _button(Icons.image_outlined, 'Picture behind the pages…', () async {
        final path = await chooseBackdrop();
        if (path != null) Look.backdrop.value = path;
      }),
      if (Look.backdrop.value.isNotEmpty)
        _button(
          Icons.hide_image_outlined,
          'No picture behind the pages',
          () => Look.backdrop.value = '',
        ),
    ],
  ),
  (
    'Ways of reading',
    Icons.auto_stories_outlined,
    [
      _on(
        Look.sideways,
        'Turn pages from side to side',
        'Shows one page at a time.',
      ),
      _on(
        Look.paperTurn,
        'Pages turn like paper',
        'With the keys, the buttons and the volume keys, in single page mode.',
      ),
      _on(
        Look.nextFile,
        'Go on in the next PDF',
        'After the last page, the next file of the folder opens, such as chapter 2 after chapter 1.',
      ),
    ],
  ),
  (
    'Text of books and “Text only”',
    Icons.text_fields,
    [
      _pick(
        'Font',
        Look.font.value,
        TextLook.fonts,
        (font) => Look.font.value = font,
      ),
      _button(Icons.font_download_outlined, 'Use a font file…', () async {
        final done = await TextLook.chooseOwn();
        if (!done && context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('This font could not be read.')),
          );
        }
      }),
      _button(Icons.accessibility_new, 'Easier with dyslexia', TextLook.easier),
      _slide(Look.letterGap, 'Between letters', 0, 4),
      _slide(Look.wordGap, 'Between words', 0, 14),
      _slide(Look.marginLeft, 'Left margin', 0, 160),
      _slide(Look.marginRight, 'Right margin', 0, 160),
      _on(Look.justify, 'Both sides straight'),
      _on(Look.boldStarts, 'Bold start of words'),
      _on(
        Look.textPages,
        'Pages instead of scrolling',
        'Swipe, or tap at the side.',
      ),
      _mode('Mode for books', Look.bookMode),
    ],
  ),
  (
    'For your eyes',
    Icons.remove_red_eye_outlined,
    [
      _pick('Help with colors', Look.colorHelp.value, const {
        0: 'Off',
        1: 'Red and green',
        2: 'Blue and yellow',
      }, (kind) => Look.colorHelp.value = kind),
      _slide(Look.boldLetters, 'Thicker letters', 0, 1.2),
      _pick(
        'Remind me to blink',
        Look.blink.value,
        _minutes,
        (minutes) => Look.blink.value = minutes,
      ),
      _pick(
        'Remind me of the distance',
        Look.distance.value,
        _minutes,
        (minutes) => Look.distance.value = minutes,
      ),
      SwitchListTile(
        dense: true,
        contentPadding: _pad,
        title: const Text('Less motion'),
        value: Preferences.instance.calm,
        onChanged: (on) => Preferences.instance.calm = on,
      ),
      if (Platform.isWindows) _on(Look.bigPointer, 'Large pointer over pages'),
    ],
  ),
  (
    'Gestures',
    Icons.touch_app_outlined,
    [
      for (final (name, label) in [
        ('edge', 'Slide along the left edge'),
        ('two', 'Two fingers up or down'),
      ])
        _pick(
          label,
          Look.gesture(name),
          _gestures(slide: true),
          (action) => Look.setGesture(name, action),
        ),
      _pick('Tap twice', Look.gesture('double'), const {
        '': 'As usual',
        'column': 'Zoom into the column',
      }, (action) => Look.setGesture('double', action)),
      for (final (name, label) in [
        ('hold', 'Hold the right edge'),
        ('down', 'Swipe down at the top'),
        if (Platform.isAndroid) ('shake', 'Shake the phone'),
      ])
        _pick(
          label,
          Look.gesture(name),
          _gestures(),
          (action) => Look.setGesture(name, action),
        ),
      _pick('Button of the pen', Look.gesture('pen'), const {
        '': 'Off',
        'eraser': 'Eraser',
      }, (action) => Look.setGesture('pen', action)),
      _on(
        Look.leftHanded,
        'For the left hand',
        'Edges, bubbles and the toolbar change sides.',
      ),
    ],
  ),
  (
    'Toolbar and full screen',
    Icons.space_dashboard_outlined,
    [
      _pick('Scrollbar', Look.scrollbar.value, {
        for (final shown in ScrollbarShown.values) shown.name: shown.label,
      }, (name) => Look.scrollbar.value = name),
      _slide(Look.buttonScale, 'Size of the buttons', .8, 1.5),
      _slide(Look.toolbarOpacity, 'How solid it is', .3, 1),
      _on(Look.buttonNames, 'Names below the buttons'),
      _on(Look.quickRow, 'The last five tools'),
      _on(
        Look.modeByTap,
        'Tap changes the reading mode',
        'The button goes to the next mode. Hold it for all of them.',
      ),
      _on(Look.progressLine, 'Line that shows how far you are'),
      _on(Look.clock, 'Time and battery in full screen'),
      _on(Look.chapterName, 'Chapter in full screen'),
      _on(Look.startFull, 'Start in full screen'),
    ],
  ),
  (
    'Sound and quiet',
    Icons.music_note_outlined,
    [
      _pick('Sound while reading', Look.sound.value, {
        '': 'Off',
        ...Sounds.names,
      }, (sound) => Look.sound.value = sound),
      _slide(Look.soundLevel, 'How loud', .1, 1, steps: 9),
      _on(Look.turnSound, 'Sound when a page turns'),
      if (Platform.isAndroid) ...[
        _on(Look.turnVibration, 'Short vibration when a page turns'),
        SwitchListTile(
          dense: true,
          contentPadding: _pad,
          title: const Text('Keep notifications quiet'),
          subtitle: const Text(
            'While Readora is open. Android asks you to allow this once.',
            style: TextStyle(fontSize: 11),
          ),
          value: Look.quiet.value,
          onChanged: (on) {
            Look.quiet.value = on;
            unawaited(Senses.quiet(on));
          },
        ),
      ],
    ],
  ),
];

Future<String?> chooseBackdrop() async =>
    (await FilePicker.pickFile(type: FileType.image))?.path;

/// The profiles: choosing, keeping, and the time at which one starts.
Future<void> showProfiles(
  BuildContext context, {
  required Map<String, Object?> Function() now,
  required void Function(Profile profile) onChoose,
}) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) {
      final all = Profile.all;
      void change(int index, Profile? next) => Profile.keep([
        for (final (i, profile) in all.indexed)
          if (i != index) profile else ?next,
      ]);
      return GlassDialog(
        title: const Text('Profiles'),
        content: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'A profile keeps the whole look under a name, such as “Night in bed”: brightness, mode, pages, text, gestures and sound.',
                  style: TextStyle(fontSize: 12),
                ),
                for (final (index, profile) in all.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    selected: profile.name == Look.profile.value,
                    title: Text.own(profile.name),
                    subtitle: switch (profile.from) {
                      final from? => Text(
                        'Starts at ${TimeOfDay(hour: from ~/ 60, minute: from % 60).format(context)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      null => null,
                    },
                    onTap: () {
                      Navigator.pop(context);
                      onChoose(profile);
                    },
                    trailing: PopupMenuButton<VoidCallback>(
                      tooltip: tr('More'),
                      onSelected: (action) => action(),
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: () async {
                            final from = profile.from ?? 22 * 60;
                            final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay(
                                hour: from ~/ 60,
                                minute: from % 60,
                              ),
                            );
                            if (time == null) return;
                            change(
                              index,
                              Profile(
                                profile.name,
                                profile.values,
                                from: time.hour * 60 + time.minute,
                              ),
                            );
                          },
                          child: const Text('Start at a time…'),
                        ),
                        if (profile.from != null)
                          PopupMenuItem(
                            value: () => change(
                              index,
                              Profile(profile.name, profile.values),
                            ),
                            child: const Text('Not by itself'),
                          ),
                        PopupMenuItem(
                          value: () => change(
                            index,
                            Profile(profile.name, now(), from: profile.from),
                          ),
                          child: const Text('Keep the look of now in it'),
                        ),
                        PopupMenuItem(
                          value: () => change(index, null),
                          child: const Text('Remove'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final name = await askText(context, 'Name of the profile', '');
              if (name == null || name.trim().isEmpty) return;
              Profile.keep([
                for (final profile in Profile.all)
                  if (profile.name != name.trim()) profile,
                Profile(name.trim(), now()),
              ]);
              Look.profile.value = name.trim();
            },
            child: const Text('Keep the look of now…'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      );
    },
  ),
);
