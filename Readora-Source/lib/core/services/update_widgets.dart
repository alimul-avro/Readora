import 'package:material_ui/material_ui.dart';

import '../app_version.dart';
import 'app_updater.dart';
import 'update_config.dart';

/// The texts of the updater in English and Bengali.
class UpdateTexts {
  const UpdateTexts({this.bengali = false});
  final bool bengali;
  String _t(String en, String bn) => bengali ? bn : en;

  String get title => _t('Updates', 'আপডেট');
  String get internet => _t('Internet access', 'ইন্টারনেট সংযোগ');
  String get internetNote => _t(
    'Off: $kUpdateApp never contacts the internet. On: it contacts only GitHub, for '
        'updates only. Your data is never sent.',
    'বন্ধ: $kUpdateApp কখনো ইন্টারনেটে যোগাযোগ করে না। চালু: শুধু আপডেটের জন্য শুধু GitHub-এ '
        'যোগাযোগ করে। আপনার তথ্য কখনো পাঠানো হয় না।',
  );
  String get question => _t(
    'May $kUpdateApp go online for updates?',
    '$kUpdateApp কি আপডেটের জন্য অনলাইনে যেতে পারে?',
  );
  String get questionNote => _t(
    'It contacts only GitHub and never sends your data. You can change this in '
        'Settings at any time.',
    'এটি শুধু GitHub-এ যোগাযোগ করে এবং আপনার তথ্য কখনো পাঠায় না। সেটিংসে যেকোনো '
        'সময় বদলাতে পারবেন।',
  );
  String get yes => _t('Allow updates', 'আপডেট চালু করুন');
  String get no => _t('Stay offline', 'অফলাইনে থাকুন');
  String get turnOn => _t(
    'Turn on internet access to check for updates.',
    'আপডেট দেখতে ইন্টারনেট সংযোগ চালু করুন।',
  );
  String get whatsNew => _t("What's new", 'নতুন কী আছে');
  String get close => _t('Close', 'বন্ধ করুন');
  String get auto => _t('Update automatically', 'স্বয়ংক্রিয় আপডেট');
  String autoNote({required bool android}) => android
      ? _t(
          'Asks GitHub for a new version once a day, on Wi-Fi only, and '
              "installs it while you aren't using $kUpdateApp.",
          'দিনে একবার শুধু Wi-Fi-তে GitHub-এ নতুন সংস্করণ খোঁজে এবং আপনি '
              '$kUpdateApp ব্যবহার না করলে ইনস্টল করে।',
        )
      : _t(
          'Asks GitHub for a new version once a day and installs it when you '
              'close $kUpdateApp.',
          'দিনে একবার GitHub-এ নতুন সংস্করণ খোঁজে এবং $kUpdateApp বন্ধ করলে '
              'ইনস্টল করে।',
        );
  String get version => _t('Version $kAppVersion', 'সংস্করণ $kAppVersion');
  String get check => _t('Check for updates', 'আপডেট দেখুন');
  String get checking =>
      _t('Looking for a new version', 'নতুন সংস্করণ খোঁজা হচ্ছে');
  String get current =>
      _t('This is the newest version.', 'এটিই সর্বশেষ সংস্করণ।');
  String downloading(String v, int percent) => _t(
    'Downloading version $v, $percent%',
    'সংস্করণ $v ডাউনলোড হচ্ছে, $percent%',
  );
  String ready(String v) => _t('Version $v is ready.', 'সংস্করণ $v প্রস্তুত।');
  String get onClose => _t(
    'It installs when you close $kUpdateApp.',
    '$kUpdateApp বন্ধ করলে ইনস্টল হবে।',
  );
  String get restart => _t('Restart to update', 'রিস্টার্ট করে আপডেট করুন');
  String get install => _t('Install', 'ইনস্টল করুন');
  String get later => _t('Later', 'পরে');
  String get ask => _t(
    'Allow $kUpdateApp to install its updates, then come back.',
    '$kUpdateApp-কে আপডেট ইনস্টল করার অনুমতি দিন, তারপর ফিরে আসুন।',
  );
  String get allow => _t('Allow', 'অনুমতি দিন');
  String get open => _t('Open downloads', 'ডাউনলোড পাতা খুলুন');
  String get byHand => _t(
    'This app stays offline. New versions are on its GitHub page.',
    'এই অ্যাপ অফলাইনে থাকে। নতুন সংস্করণ GitHub পাতায় পাওয়া যায়।',
  );

  String problem(UpdateProblem? p) => switch (p) {
    UpdateProblem.offline || null => _t(
      "The update can't be downloaded now.",
      'এখন আপডেট ডাউনলোড করা যাচ্ছে না।',
    ),
    UpdateProblem.unreadable => _t(
      "GitHub gave an answer that $kUpdateApp can't read.",
      'GitHub-এর উত্তর $kUpdateApp পড়তে পারেনি।',
    ),
    UpdateProblem.incomplete => _t(
      'The new version is not complete yet. Try again later.',
      'নতুন সংস্করণ এখনো সম্পূর্ণ নয়। পরে আবার চেষ্টা করুন।',
    ),
    UpdateProblem.unsigned => _t(
      "The new version isn't signed by the $kUpdateApp project, so it isn't "
          'installed.',
      'নতুন সংস্করণে $kUpdateApp-এর স্বাক্ষর নেই, তাই ইনস্টল করা হয়নি।',
    ),
    UpdateProblem.damaged => _t(
      "The download is damaged, so it isn't installed.",
      'ডাউনলোডটি ত্রুটিপূর্ণ, তাই ইনস্টল করা হয়নি।',
    ),
    UpdateProblem.notSaved => _t(
      "The update can't be saved on this device.",
      'এই ডিভাইসে আপডেট সংরক্ষণ করা যাচ্ছে না।',
    ),
    UpdateProblem.notStarted => _t(
      "The new version didn't start, so the one before it is back.",
      'নতুন সংস্করণ চালু হয়নি, তাই আগেরটি ফিরিয়ে আনা হয়েছে।',
    ),
    UpdateProblem.notInstalled => _t(
      "The update can't be installed here. Download it instead.",
      'এখানে আপডেট ইনস্টল করা যাচ্ছে না। ডাউনলোড করে নিন।',
    ),
  };
}

/// The switch and the button for the settings screen.
class UpdateSettings extends StatelessWidget {
  const UpdateSettings({super.key, this.bengali = false, this.updater});
  final bool bengali;
  final AppUpdater? updater;

  @override
  Widget build(BuildContext context) {
    final u = updater ?? AppUpdater.instance;
    final t = UpdateTexts(bengali: bengali);
    final android = Theme.of(context).platform == TargetPlatform.android;
    if (android && !kUpdateOnAndroid) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t.version),
        subtitle: Text(t.byHand),
      );
    }
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final v = u.version ?? '';
        final (String? note, String name, VoidCallback? run) = switch (u.step) {
          UpdateStep.idle => (null, t.check, u.check),
          UpdateStep.checking => (t.checking, t.check, null),
          UpdateStep.current => (t.current, t.check, u.check),
          UpdateStep.downloading => (
            t.downloading(v, (u.progress * 100).round()),
            t.check,
            null,
          ),
          UpdateStep.ready => (
            t.ready(v),
            android ? t.install : t.restart,
            u.install,
          ),
          UpdateStep.ask => (t.ask, t.allow, u.allow),
          UpdateStep.failed => (t.problem(u.problem), t.check, u.check),
        };
        final failed = u.step == UpdateStep.failed;
        final ready = u.step == UpdateStep.ready;
        // A version that was downloaded before can still be installed offline.
        final blocked = !u.online && !ready && u.step != UpdateStep.ask;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.internet),
              subtitle: Text(t.internetNote),
              value: u.online,
              onChanged: u.setInternet,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.auto),
              subtitle: Text(t.autoNote(android: android)),
              value: u.online && u.auto,
              onChanged: u.online ? u.setAuto : null,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.version),
              subtitle: blocked
                  ? Text(t.turnOn)
                  : note == null
                  ? null
                  : Text(
                      note,
                      style: failed
                          ? TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            )
                          : null,
                    ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: blocked ? null : run,
                  child: Text(name),
                ),
                if (ready && u.notes.isNotEmpty)
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text('${t.whatsNew}: $kUpdateApp $v'),
                        content: SingleChildScrollView(child: Text(u.notes)),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(t.close),
                          ),
                        ],
                      ),
                    ),
                    child: Text(t.whatsNew),
                  ),
                if (failed)
                  TextButton(onPressed: u.openReleases, child: Text(t.open)),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Starts the updater, asks once whether the app may go online, and says once when a
/// new version is ready.
class UpdateGate extends StatefulWidget {
  const UpdateGate({
    super.key,
    required this.child,
    this.bengali = false,
    this.beforeRestart,
    this.active = true,
  });
  final Widget child;

  /// False in a second window of the same app, which leaves the updates to the first.
  final bool active;
  final bool bengali;
  final Future<void> Function()? beforeRestart;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  final _updater = AppUpdater.instance;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _updater.beforeRestart = widget.beforeRestart;
    if (widget.active) _updater.start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _updater,
    child: widget.child,
    builder: (context, child) {
      final step = _updater.step;
      final waits = step == UpdateStep.ready || step == UpdateStep.ask;
      final card = _updater.asksForInternet
          ? _question(context)
          : waits && !_dismissed
          ? _ready(context, asks: step == UpdateStep.ask)
          : null;
      return Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (card != null)
            Positioned(left: 16, right: 16, bottom: 16, child: card),
        ],
      );
    },
  );

  Widget _question(BuildContext context) {
    final t = UpdateTexts(bengali: widget.bengali);
    return _card(context, t.question, t.questionNote, [
      TextButton(
        onPressed: () => _updater.setInternet(false),
        child: Text(t.no),
      ),
      FilledButton(
        onPressed: () => _updater.setInternet(true),
        child: Text(t.yes),
      ),
    ]);
  }

  Widget _ready(BuildContext context, {required bool asks}) {
    final t = UpdateTexts(bengali: widget.bengali);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final name = android ? t.install : t.restart;
    return _card(
      context,
      asks ? t.ask : '$kUpdateApp: ${t.ready(_updater.version ?? '')}',
      !android && _updater.auto ? t.onClose : null,
      [
        TextButton(
          onPressed: () => setState(() => _dismissed = true),
          child: Text(t.later),
        ),
        FilledButton(
          onPressed: asks ? _updater.allow : _updater.install,
          child: Text(asks ? t.allow : name),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context,
    String title,
    String? note,
    List<Widget> buttons,
  ) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            color: theme.colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  if (note != null)
                    Text(note, style: theme.textTheme.bodySmall),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(spacing: 8, children: buttons),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
