import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'db_sync.dart';
import 'lan_transport.dart';

/// Local sync as a person sees it: a switch that is off at first, and a list of devices.
/// While it is off, the app opens no port and sends nothing. While it is on, it talks only to
/// private network addresses, never to the internet.
class LocalSync extends ChangeNotifier with WidgetsBindingObserver {
  LocalSync({
    required this.app,
    required this.tables,
    required this.db,
    required this.directory,
    this.afterApply,
    this.onApplied,
    this.files,
    this.testNetwork = false,
    bool? isPhone,
    int? port,
  })  : isPhone = isPhone ?? (Platform.isAndroid || Platform.isIOS),
        _port = port;

  final LanApp app;
  final List<SyncTable> tables;
  final Future<SyncDb> Function() db;

  /// A folder that only this app uses.
  final Future<Directory> Function() directory;
  final Future<void> Function(SyncDb tx, Set<String> tables)? afterApply;
  final void Function()? onApplied;
  final bool isPhone;

  /// Where files from other devices go, for an app that stores paths from a folder [root] on.
  final ({Directory root, Directory folder})? files;

  /// For tests: only this machine takes part.
  final bool testNetwork;
  final int? _port;

  bool _on = false, _busy = false, _replaced = false, _closed = false;
  int _seq = 0;
  String? _saved, _name;
  DbSync? _data;
  LanSync? _lan;
  Timer? _keep;
  Future<void> _writing = Future.value();

  bool get on => _on;
  bool get busy => _busy;

  /// Sync stopped by itself because an older database, such as a backup, took the place of this one.
  bool get replaced => _replaced;
  List<LanDevice> get devices => _lan?.devices ?? const [];
  List<LanPlace> nearby = const [];

  /// What to type on another device when it can't find this one.
  List<String> addresses = const [];

  /// Another device asks to connect. Only while this device is open for new ones.
  void Function(LanAsk ask)? onAsk;

  String get deviceName => _name ?? _ownName;
  String get _ownName => isPhone ? 'Android phone' : Platform.localHostname;

  Future<File> get _file async => File('${(await directory()).path}${Platform.pathSeparator}local_sync.dat');

  /// Goes on where the person left it. Call it once, when the app starts.
  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      final f = await _file;
      if (!await f.exists()) return;
      final j = jsonDecode(utf8.decode(_Protection.open(await f.readAsBytes()))) as Map<String, dynamic>;
      _seq = j['seq'] as int;
      _saved = j['lan'] as String?;
      _name = j['name'] as String?;
      _replaced = j['replaced'] == true;
      if (j['on'] == true) await _open();
    } catch (e) {
      debugPrint('Local sync did not start: $e');
    }
    notifyListeners();
  }

  Future<void> _store() {
    final text = jsonEncode({'on': _on, 'seq': _seq, 'lan': _saved, 'name': _name, 'replaced': _replaced});
    return _writing = _writing.then((_) async {
      final f = await _file, part = File('${f.path}.part');
      await f.parent.create(recursive: true);
      await part.writeAsBytes(_Protection.close(utf8.encode(text)), flush: true);
      await part.rename(f.path);
    }).catchError((Object e) => debugPrint('Local sync was not saved: $e'));
  }

  Future<void> _open({bool again = false}) async {
    final dir = await directory();
    final data = DbSync(
      db: db,
      tables: tables,
      deviceName: deviceName,
      isPhone: isPhone,
      filesRoot: files?.root,
      filesDir: files?.folder ?? Directory('${dir.path}${Platform.pathSeparator}synced_files'),
      afterApply: afterApply,
      onApplied: onApplied,
    );
    if (!again && _saved != null) {
      final now = await data.readSeq();
      if (now == null || now < _seq) {
        data.close();
        return _wasReplaced();
      }
    }
    await data.prepare();
    data.onReplaced = () => unawaited(_wasReplaced());
    _data = data;
    _seq = data.seq;
    final lan = _lan = LanSync(app, data, (s) {
      _saved = s;
      return _store();
    }, onChange: _changed, port: _port, localOnly: testNetwork);
    lan.onAsk = (a) => onAsk == null ? a.refuse() : onAsk!(a);
    _on = true;
    _replaced = false;
    await lan.open(_saved);
    _keep = Timer.periodic(const Duration(seconds: 20), (_) => _keepSeq());
    await _store();
  }

  void _changed() {
    _keepSeq();
    if (!_closed) notifyListeners();
  }

  void _keepSeq() {
    final now = _data?.seq ?? _seq;
    if (now <= _seq) return;
    _seq = now;
    unawaited(_store());
  }

  void _shut() {
    _keep?.cancel();
    _lan?.close();
    _data?.close();
    _lan = null;
    _data = null;
    nearby = const [];
    addresses = const [];
  }

  Future<void> _wasReplaced() async {
    _shut();
    _on = false;
    _replaced = true;
    await _store();
    if (!_closed) notifyListeners();
  }

  Future<void> setOn(bool on) async {
    if (_busy || on == _on) return;
    _busy = true;
    notifyListeners();
    try {
      if (on) {
        await _open(again: true);
      } else {
        final alone = devices.isEmpty, data = _data;
        _keepSeq();
        _shut();
        _on = false;
        if (alone) {
          // Nothing stays behind when no device is connected.
          await data?.forget();
          _saved = null;
          _seq = 0;
        }
        await _store();
      }
    } catch (_) {
      _shut();
      _on = false;
      rethrow;
    } finally {
      _busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> rename(String name) async {
    final n = name.trim();
    _name = n.isEmpty ? null : n.substring(0, n.length > 40 ? 40 : n.length);
    if (_on) {
      _shut();
      await _open(again: true);
    }
    await _store();
    notifyListeners();
  }

  // New devices

  /// Lets new devices find this one. The settings page does this only while it is open.
  Future<void> setOpen(bool open) async {
    final lan = _lan;
    if (lan == null || isPhone) return;
    try {
      await lan.setFindable(open);
      addresses = open ? [for (final a in await LanSync.localAddresses()) '$a:${lan.boundPort}'] : const [];
    } on SocketException catch (e) {
      debugPrint('Local sync cannot listen: $e');
    }
    if (!_closed) notifyListeners();
  }

  Future<void> look() async {
    final found = await _lan?.nearby() ?? const <LanPlace>[];
    if (_closed || !_on) return;
    nearby = found;
    notifyListeners();
  }

  /// Connects to a PC that was found, after the person compared the numbers.
  Future<LanDevice> connect(LanPlace place, Future<bool> Function(LanAsk ask) show) async {
    final d = await _lan!.ask(place, show);
    nearby = const [];
    _changed();
    return d;
  }

  /// A place from an address that the person typed, or null when it isn't on a local network.
  LanPlace? placeAt(String address) {
    final m = RegExp(r'^\s*(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?\s*$').firstMatch(address);
    final port = int.tryParse(m?[2] ?? '') ?? app.port;
    if (m == null || port < 1 || port > 65535 || !LanSync.isLocalAddress(m[1]!)) return null;
    return (id: '', name: m[1]!, host: m[1]!, port: port);
  }

  Future<void> setOff(LanDevice d, bool off) async => _lan?.setOff(d, off);
  Future<void> remove(LanDevice d) async => _lan?.remove(d);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!isPhone) return;
    if (state == AppLifecycleState.resumed) _lan?.resume();
    if (state == AppLifecycleState.paused) _lan?.pause();
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _shut();
    super.dispose();
  }
}

/// Keeps the keys of the devices readable only for this Windows account. On Android the file is
/// in the app's private folder, which other apps can't read, and it is not in cloud backups.
class _Protection {
  static const _mark = [0x4c, 0x53, 0x44, 0x50]; // LSDP

  static Uint8List close(List<int> plain) =>
      Platform.isWindows ? Uint8List.fromList([..._mark, ..._run('CryptProtectData', plain)]) : Uint8List.fromList(plain);

  static Uint8List open(Uint8List stored) {
    for (var i = 0; i < _mark.length; i++) {
      if (stored.length <= _mark.length || stored[i] != _mark[i]) return stored;
    }
    return _run('CryptUnprotectData', stored.sublist(_mark.length));
  }

  static Uint8List _run(String name, List<int> data) {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final alloc = kernel.lookupFunction<Pointer<Uint8> Function(Uint32, IntPtr), Pointer<Uint8> Function(int, int)>('LocalAlloc');
    final free = kernel.lookupFunction<Pointer<Uint8> Function(Pointer<Uint8>), Pointer<Uint8> Function(Pointer<Uint8>)>('LocalFree');
    final run = DynamicLibrary.open('crypt32.dll').lookupFunction<
        Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>),
        int Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>)>(name);
    final bytes = alloc(0x40, data.length + 1), blobs = alloc(0x40, sizeOf<_Blob>() * 2);
    try {
      bytes.asTypedList(data.length).setAll(0, data);
      final input = blobs.cast<_Blob>(), output = input + 1;
      input.ref
        ..size = data.length
        ..data = bytes;
      const noQuestions = 1;
      if (run(input, nullptr, nullptr, nullptr, nullptr, noQuestions, output) == 0) throw StateError('$name failed');
      final out = Uint8List.fromList(output.ref.data.asTypedList(output.ref.size));
      free(output.ref.data);
      return out;
    } finally {
      bytes.asTypedList(data.length).fillRange(0, data.length, 0);
      free(bytes);
      free(blobs);
    }
  }
}

final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}
