import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:cryptography/dart.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../bookmarks/android_documents.dart';
import '../ui/brand_logo.dart';
import '../ui/language.dart';

/// Keeps others out of Readora with a PIN. The PIN itself is never stored.
class AppLock extends ChangeNotifier {
  AppLock({required this.read, required this.write});

  static const settingKey = 'app_lock';
  static const minLength = 4;

  /// After this time away, the PIN is needed again.
  static const away = Duration(minutes: 1);

  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;

  ({String salt, String hash, bool fingerprint})? _stored;
  bool _locked = false;
  bool _loaded = false;
  int _wrong = 0;
  DateTime? _waitUntil;

  bool get loaded => _loaded;
  bool get enabled => _stored != null;
  bool get locked => _locked;
  bool get fingerprint => _stored?.fingerprint ?? false;

  /// How long no PIN is taken, after too many wrong ones.
  Duration get wait {
    final left = _waitUntil?.difference(DateTime.now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  Future<void> load() async {
    try {
      final raw = await read(settingKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _stored = (
          salt: map['salt'] as String,
          hash: map['hash'] as String,
          fingerprint: map['fingerprint'] == true,
        );
        _locked = true;
      }
    } catch (_) {
      // Without the setting there is nothing to compare a PIN with.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final stored = _stored;
    await write(
      settingKey,
      stored == null
          ? ''
          : jsonEncode({
              'salt': stored.salt,
              'hash': stored.hash,
              'fingerprint': stored.fingerprint,
            }),
    );
    notifyListeners();
  }

  Future<void> setPin(String pin) async {
    final random = math.Random.secure();
    final salt = base64Encode([
      for (var i = 0; i < 16; i++) random.nextInt(256),
    ]);
    _stored = (
      salt: salt,
      hash: await hashPin(pin, salt),
      fingerprint: fingerprint,
    );
    await _save();
  }

  Future<void> setFingerprint(bool on) async {
    final stored = _stored;
    if (stored == null) return;
    _stored = (salt: stored.salt, hash: stored.hash, fingerprint: on);
    await _save();
  }

  Future<void> remove() async {
    _stored = null;
    _locked = false;
    await _save();
  }

  void lock() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  void unlock() {
    _wrong = 0;
    _waitUntil = null;
    _locked = false;
    notifyListeners();
  }

  Future<bool> check(String pin) async {
    final stored = _stored;
    if (stored == null) return true;
    if (wait > Duration.zero) return false;
    if (await hashPin(pin, stored.salt) == stored.hash) {
      _wrong = 0;
      return true;
    }
    if (++_wrong >= 5) {
      _waitUntil = DateTime.now().add(
        Duration(seconds: math.min(600, 30 << math.min(5, _wrong - 5))),
      );
    }
    return false;
  }

  /// Slow on purpose, so that trying all PINs takes long.
  static Future<String> hashPin(String pin, String salt) => Isolate.run(
    () async => base64Encode(
      await (await DartPbkdf2(
            macAlgorithm: DartHmac.sha256(),
            iterations: 120000,
            bits: 256,
          ).deriveKeyFromPassword(password: pin, nonce: base64Decode(salt)))
          .extractBytes(),
    ),
  );
}

/// Covers [child] while [lock] is locked.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.lock, required this.child});

  final AppLock lock;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  DateTime? _left;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lock.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.lock.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.lock.locked) FocusManager.instance.primaryFocus?.unfocus();
    if (Platform.isAndroid && widget.lock.loaded) {
      unawaited(
        const AndroidDocuments()
            .hideInRecents(widget.lock.enabled)
            .catchError((Object _) {}),
      );
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) {
      _left ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _left;
      _left = null;
      if (left != null && DateTime.now().difference(left) >= AppLock.away) {
        widget.lock.lock();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final covered = widget.lock.locked || !widget.lock.loaded;
    return Stack(
      fit: StackFit.expand,
      children: [
        // It stays as it is, but can't be seen, touched or reached with keys.
        Offstage(
          offstage: covered,
          child: TickerMode(
            enabled: !covered,
            child: ExcludeFocus(excluding: covered, child: widget.child),
          ),
        ),
        if (widget.lock.locked)
          _LockScreen(lock: widget.lock)
        else if (covered)
          ColoredBox(color: Theme.of(context).colorScheme.surface),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.lock});

  final AppLock lock;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    // Text fields need an overlay, and that of the app lies below this screen.
    child: Overlay(
      initialEntries: [OverlayEntry(builder: (_) => _LockForm(lock: lock))],
    ),
  );
}

class _LockForm extends StatefulWidget {
  const _LockForm({required this.lock});

  final AppLock lock;

  @override
  State<_LockForm> createState() => _LockFormState();
}

class _LockFormState extends State<_LockForm> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  bool _checking = false;

  bool get _fingerprint => widget.lock.fingerprint && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    if (_fingerprint) unawaited(_askFingerprint());
  }

  @override
  void dispose() {
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _askFingerprint() async {
    try {
      final known = await const AndroidDocuments().authenticate();
      if (known && mounted) widget.lock.unlock();
    } catch (_) {
      // The PIN always works.
    }
  }

  Future<void> _submit() async {
    if (_checking || _pin.text.isEmpty) return;
    final wait = widget.lock.wait;
    if (wait > Duration.zero) {
      setState(() => _error = 'Wait ${wait.inSeconds + 1} seconds.');
      return;
    }
    setState(() => _checking = true);
    final right = await widget.lock.check(_pin.text);
    if (!mounted) return;
    if (right) {
      widget.lock.unlock();
      return;
    }
    _pin.clear();
    setState(() {
      _checking = false;
      _error = 'This PIN is wrong.';
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LuminaFoldMark(size: 56),
            const SizedBox(height: 20),
            TextField(
              controller: _pin,
              focusNode: _focus,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                hintText: tr('PIN'),
                errorText: _checking ? null : _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _checking ? null : _submit,
              child: Text(_checking ? 'Checking…' : 'Unlock'),
            ),
            if (_fingerprint)
              TextButton(
                onPressed: _askFingerprint,
                child: const Text('Use fingerprint'),
              ),
          ],
        ),
      ),
    ),
  );
}
