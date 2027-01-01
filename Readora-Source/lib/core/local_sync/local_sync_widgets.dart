import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'lan_transport.dart';
import 'local_sync.dart';

/// The texts of local sync in English and Bengali.
class LocalSyncTexts {
  const LocalSyncTexts(this.app, {this.bengali = false});
  final String app;
  final bool bengali;
  String _t(String en, String bn) => bengali ? bn : en;

  String get title => _t('Local sync', 'লোকাল সিঙ্ক');
  String get note => _t(
        'Keeps your own devices equal over your Wi-Fi or network, encrypted. Nothing goes through the internet.',
        'আপনার নিজের ডিভাইসগুলো একই Wi-Fi বা নেটওয়ার্কে এনক্রিপ্ট করে একরকম রাখে। কিছুই ইন্টারনেট দিয়ে যায় না।',
      );
  String get replaced => _t(
        'Sync stopped because an older copy of your data was restored. If you turn it on again, newer changes from your '
            'other devices come back.',
        'আপনার ডেটার পুরোনো কপি ফিরিয়ে আনায় সিঙ্ক বন্ধ হয়েছে। আবার চালু করলে অন্য ডিভাইসের নতুন পরিবর্তনগুলো ফিরে আসবে।',
      );
  String get thisDevice => _t('This device', 'এই ডিভাইস');
  String get rename => _t('Rename', 'নাম বদলান');
  String get devices => _t('Your devices', 'আপনার ডিভাইস');
  String get found => _t('Found on this network', 'এই নেটওয়ার্কে পাওয়া গেছে');
  String get searching => _t(
        'Looking for PCs. Open this page on the PC too, and use the same network.',
        'পিসি খোঁজা হচ্ছে। পিসিতেও এই পাতা খুলুন এবং একই নেটওয়ার্ক ব্যবহার করুন।',
      );
  String get firewall => _t(
        'If Windows asks about the firewall, choose Allow.',
        'Windows ফায়ারওয়াল সম্পর্কে জিজ্ঞেস করলে Allow বেছে নিন।',
      );
  String address(String a) => _t('Address of this PC: $a', 'এই পিসির ঠিকানা: $a');
  String get byAddress => _t('Enter an address', 'ঠিকানা লিখুন');
  String get addressNote => _t('The PC shows its address on this page.', 'পিসি এই পাতায় তার ঠিকানা দেখায়।');
  String get notLocal => _t('This is not an address on a local network.', 'এটি লোকাল নেটওয়ার্কের ঠিকানা নয়।');
  String get connect => _t('Connect', 'সংযোগ করুন');
  String get disconnect => _t('Disconnect', 'বিচ্ছিন্ন করুন');
  String get remove => _t('Remove', 'সরান');
  String get cancel => _t('Cancel', 'বাতিল');
  String get save => _t('Save', 'সংরক্ষণ');
  String get allow => _t('Allow', 'অনুমতি দিন');
  String get refuse => _t("Don't allow", 'অনুমতি দেবেন না');
  String askTitle(String n) => _t('Connect $n?', '$n সংযোগ করবেন?');
  String askNote(String n) => _t(
        'Choose Allow on both devices, but only if $n shows this same number.',
        'দুই ডিভাইসেই অনুমতি দিন, তবে শুধু যদি $n একই সংখ্যা দেখায়।',
      );
  String askOther(String n) => _t('Now choose Allow on $n too.', 'এখন $n-এও অনুমতি দিন।');
  String get shared => _t(
        'Both devices get all $app data of each other. Shared settings come from the PC.',
        'দুই ডিভাইস একে অপরের সব $app ডেটা পাবে। সাধারণ সেটিংস পিসি থেকে আসবে।',
      );
  String connected(String n) => _t('Connected to $n', '$n সংযুক্ত হয়েছে');
  String removeTitle(String n) => _t('Remove $n?', '$n সরাবেন?');
  String get removeNote => _t(
        'It gets no more changes. What it already has stays on it.',
        'এটি আর নতুন পরিবর্তন পাবে না। যা আগে পেয়েছে তা তার কাছে থাকবে।',
      );
  String get failed => _t("Local sync can't start. Try again.", 'লোকাল সিঙ্ক চালু করা যাচ্ছে না। আবার চেষ্টা করুন।');

  String state(LanDevice d) => d.otherVersion
      ? _t('Update $app on both devices', 'দুই ডিভাইসেই $app আপডেট করুন')
      : d.rejected
          ? _t('Removed on that device', 'ওই ডিভাইসে সরানো হয়েছে')
          : d.off
              ? _t('Disconnected', 'বিচ্ছিন্ন')
              : d.offThere
                  ? _t('Disconnected on that device', 'ওই ডিভাইসে বিচ্ছিন্ন করা হয়েছে')
                  : d.connected
                      ? _t('Connected', 'সংযুক্ত')
                      : _t('Not on this network now', 'এখন এই নেটওয়ার্কে নেই');
}

/// The section for the settings page. New devices can find this one only while it is shown.
class LocalSyncSettings extends StatefulWidget {
  const LocalSyncSettings(this.sync, {super.key, this.bengali = false, this.extra});
  final LocalSync sync;

  /// What a person must also know before two devices of this app connect.
  final String? extra;
  final bool bengali;
  @override
  State<LocalSyncSettings> createState() => _LocalSyncSettingsState();
}

class _LocalSyncSettingsState extends State<LocalSyncSettings> {
  Timer? _timer;
  bool _wasOn = false;
  LocalSync get _sync => widget.sync;
  LocalSyncTexts get _t => LocalSyncTexts(_sync.app.name, bengali: widget.bengali);

  @override
  void initState() {
    super.initState();
    _sync.onAsk = _asked;
    _sync.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  void _follow() {
    if (!mounted || _sync.on == _wasOn) return;
    _wasOn = _sync.on;
    _timer?.cancel();
    if (!_wasOn) return;
    unawaited(_sync.setOpen(true));
    unawaited(_sync.look());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_sync.look()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sync.removeListener(_follow);
    _sync.onAsk = null;
    // Not in this frame, because others may still listen.
    scheduleMicrotask(() => unawaited(_sync.setOpen(false)));
    super.dispose();
  }

  void _say(String text) {
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _try(Future<void> Function() work) async {
    try {
      await work();
    } on SyncError catch (e) {
      _say(e.message);
    } catch (e) {
      debugPrint('Local sync: $e');
      _say(_t.failed);
    }
  }

  Future<bool> _question(LanAsk ask) {
    final answer = Completer<bool>();
    if (!mounted) return Future.value(false);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AskDialog(ask, _t, widget.extra, (yes) => answer.isCompleted ? null : answer.complete(yes)),
    );
    return answer.future;
  }

  Future<void> _asked(LanAsk ask) async => await _question(ask) ? ask.allow() : ask.refuse();

  Future<void> _connect(LanPlace place) => _try(() async {
        final d = await _sync.connect(place, _question);
        _say(_t.connected(d.name));
      });

  Future<String?> _text(String title, {String value = '', String? note, String? ok}) async {
    final c = TextEditingController(text: value);
    final r = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(helperText: note, helperMaxLines: 3),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(_t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: Text(ok ?? _t.save)),
        ],
      ),
    );
    // The closing dialog still shows the field for a moment.
    Future<void>.delayed(const Duration(seconds: 1), c.dispose);
    return r;
  }

  Future<void> _byAddress() async {
    final a = await _text(_t.byAddress, note: _t.addressNote, ok: _t.connect);
    if (a == null || a.trim().isEmpty) return;
    final place = _sync.placeAt(a);
    place == null ? _say(_t.notLocal) : await _connect(place);
  }

  Future<void> _rename() async {
    final n = await _text(_t.rename, value: _sync.deviceName);
    if (n == null) return;
    await _try(() => _sync.rename(n));
    await _sync.setOpen(true);
  }

  Future<void> _remove(LanDevice d) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t.removeTitle(d.name)),
        content: Text(_t.removeNote),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(_t.remove)),
        ],
      ),
    );
    if (yes == true) await _try(() => _sync.remove(d));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _sync,
        builder: (context, _) {
          final t = _t, small = Theme.of(context).textTheme.bodySmall;
          Widget head(String s) => Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(s, style: Theme.of(context).textTheme.labelLarge),
              );
          Widget row(IconData icon, String title, String? note, List<Widget> buttons) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (note != null) Text(note, style: small),
                    ]),
                  ),
                  Flexible(child: Wrap(alignment: WrapAlignment.end, children: buttons)),
                ]),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.title),
                subtitle: Text(t.note),
                value: _sync.on,
                onChanged: _sync.busy ? null : (v) => _try(() => _sync.setOn(v)),
              ),
              if (_sync.replaced && !_sync.on) Text(t.replaced, style: small?.copyWith(color: Theme.of(context).colorScheme.error)),
              if (_sync.on) ...[
                row(_sync.isPhone ? Icons.smartphone : Icons.computer, _sync.deviceName, t.thisDevice,
                    [TextButton(onPressed: _rename, child: Text(t.rename))]),
                if (_sync.devices.isNotEmpty) head(t.devices),
                for (final d in _sync.devices)
                  row(d.isPhone ? Icons.smartphone : Icons.computer, d.name, t.state(d), [
                    if (!d.rejected)
                      TextButton(onPressed: () => _try(() => _sync.setOff(d, !d.off)), child: Text(d.off ? t.connect : t.disconnect)),
                    TextButton(onPressed: () => _remove(d), child: Text(t.remove)),
                  ]),
                head(t.found),
                for (final p in _sync.nearby)
                  row(Icons.computer, p.name, p.host, [FilledButton.tonal(onPressed: () => _connect(p), child: Text(t.connect))]),
                if (_sync.nearby.isEmpty) Text(t.searching, style: small),
                if (!_sync.isPhone) Text(t.firewall, style: small),
                for (final a in _sync.addresses.take(2)) SelectableText(t.address(a), style: small),
                TextButton(onPressed: _byAddress, child: Text(t.byAddress)),
              ],
            ],
          );
        },
      );
}

/// Shows the number of a first connection. It closes by itself when the other side is done.
class _AskDialog extends StatefulWidget {
  const _AskDialog(this.ask, this.texts, this.extra, this.onAnswer);
  final String? extra;
  final LanAsk ask;
  final LocalSyncTexts texts;
  final void Function(bool yes) onAnswer;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  bool _allowed = false;

  @override
  void initState() {
    super.initState();
    widget.ask.over.then((_) {
      widget.onAnswer(false); // Does nothing after an answer.
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.texts, name = widget.ask.name;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(t.askTitle(name)),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_allowed ? t.askOther(name) : t.askNote(name)),
          const SizedBox(height: 16),
          Text(widget.ask.number, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (_allowed) const LinearProgressIndicator() else Text([t.shared, if (widget.extra != null) widget.extra!].join('\n\n')),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              widget.onAnswer(false);
              Navigator.pop(context);
            },
            child: Text(_allowed ? t.cancel : t.refuse),
          ),
          if (!_allowed)
            FilledButton(
              onPressed: () {
                setState(() => _allowed = true);
                widget.onAnswer(true);
              },
              child: Text(t.allow),
            ),
        ],
      ),
    );
  }
}
