import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as x;

import 'crypto.dart';

/// A problem to show to the person.
class SyncError implements Exception {
  SyncError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What makes the network messages of one app its own.
class LanApp {
  const LanApp({required this.id, required this.name, required this.port, required this.schema});

  /// Lower-case letters and digits. Part of every key, so two apps can't talk to each other.
  final String id;
  final String name;
  final int port;

  /// Both devices must have the same version of the data.
  final int schema;
}

/// The app's side of sync: its data, and the name of this device.
abstract interface class LanData {
  String get deviceName;
  bool get isPhone;

  /// Fires after the data changed.
  Stream<void> get changes;

  /// Called on a device that just joined another one, before they exchange data.
  Future<void> joined();

  /// Starts an exchange with a connected device. [send] encrypts and keeps the order.
  LanSession session(Future<void> Function(Uint8List message) send);
}

/// One exchange of data. It ends with the connection.
abstract interface class LanSession {
  Future<void> start();
  Future<void> receive(Uint8List message);

  /// Sends what the other device doesn't have yet.
  Future<void> push();
}

/// Sync without a cloud, between any number of PCs and phones on one network. PCs wait for
/// connections, and phones and other PCs connect to them. Every device passes changes on.
///
/// A device that is connected to two others introduces them, so that a person allows each new
/// device once and the rest goes on when any of the PCs is off.
///
/// Devices find each other with a question to the whole network. Before the first connection,
/// both show the same number and the person allows it on both. A code in a QR picture does the
/// same without searching. Either way the new device gets a key of its own, and all traffic is
/// encrypted and checked with keys made for that connection.
class LanSync {
  LanSync(this.app, this.store, this._save, {this.onChange, int? port, this.localOnly = false, List<int>? searchPorts})
      : port = port ?? app.port,
        _searchPorts = searchPorts ?? [port ?? app.port];

  final LanApp app;
  static const _pairFor = Duration(minutes: 5);
  static const _askFor = Duration(seconds: 90);

  final LanData store;
  final Future<void> Function(String json) _save;
  void Function()? onChange;

  /// Another device on the network asks to join. It is allowed when [LanAsk.allow] is called.
  void Function(LanAsk ask)? onAsk;
  final int port;

  /// For tests: only this machine can connect, and it plays several devices.
  final bool localOnly;
  final List<int> _searchPorts;

  String _id = newId();
  final _devices = <String, LanDevice>{};

  /// Keys that this device made for pairs of its devices, by the ids of both.
  final _meets = <String, ({String id, String key})>{};

  /// Devices that the person removed here. An introduction doesn't bring them back.
  final _unwanted = <String>{};
  ServerSocket? _server;
  RawDatagramSocket? _finder;
  StreamSubscription<void>? _changes;
  Timer? _debounce;
  String? _token;
  DateTime _tokenEnds = DateTime(0);
  bool _active = true, _closed = false, _findable = false;
  LanAsk? _asking;
  DateTime _quietUntil = DateTime(0);

  /// The devices that joined this one, and the PCs that this one joined.
  List<LanDevice> get devices {
    final by = <String, LanDevice>{};
    for (final d in _devices.values) {
      final key = d.peerId ?? d.id, old = by[key];
      // Two others may both have introduced the same device.
      if (old == null || (!old.connected && d.connected) || (old.connected == d.connected && old.via != null && d.via == null)) by[key] = d;
    }
    return by.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  bool get listening => _server != null;
  int? get boundPort => _server?.port;

  /// Other devices can find this PC and ask to join it.
  bool get findable => _findable;
  Future<void> setFindable(bool on) async {
    _findable = on;
    if (on) return _listen();
    _stopIfUnused();
  }

  void _stopIfUnused() {
    if (!_findable && _token == null && !_devices.values.any((d) => !d.isHub)) _stopListening();
  }

  Future<void> open(String? saved) async {
    _changes = store.changes.listen((_) {
      _debounce ??= Timer(const Duration(milliseconds: 60), () {
        _debounce = null;
        for (final d in _devices.values) {
          d._link?.push();
        }
      });
    });
    if (saved == null) return;
    final j = jsonDecode(saved) as Map<String, dynamic>;
    _id = j['id'] as String;
    for (final d in j['devices'] as List) {
      final v = LanDevice._fromJson(d as Map<String, dynamic>);
      _devices[v.id] = v;
    }
    for (final MapEntry(:key, :value) in (j['meets'] as Map? ?? {}).entries) {
      _meets[key as String] = (id: value['id'] as String, key: value['key'] as String);
    }
    _unwanted.addAll((j['unwanted'] as List? ?? []).cast<String>());
    if (_devices.values.any((d) => !d.isHub)) await _listen();
    for (final d in _devices.values.where((d) => d.isHub)) {
      unawaited(_stayConnected(d));
    }
  }

  Future<void> _store() => _save(jsonEncode({
        'id': _id,
        'devices': [for (final d in _devices.values) d._toJson()],
        'meets': {for (final MapEntry(:key, :value) in _meets.entries) key: {'id': value.id, 'key': value.key}},
        'unwanted': _unwanted.toList(),
      }));

  void _notify() {
    if (!_closed) onChange?.call();
  }

  // The meeting point

  Future<void> _listen() async {
    if (_server != null) return;
    final any = localOnly ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4;
    try {
      _server = await ServerSocket.bind(any, port);
    } on SocketException {
      _server = await ServerSocket.bind(any, 0);
    }
    _server!.listen((s) => unawaited(_accept(s)));
    try {
      final f = _finder = await RawDatagramSocket.bind(any, port, reuseAddress: false);
      f.listen((_) {
        final d = f.receive();
        if (d == null || !isLocalAddress(d.address.address)) return;
        final ask = ascii.decode(d.data, allowInvalid: true);
        if (ask == '${app.id}1 $_id' || (_findable && ask == '${app.id}1 ?')) {
          f.send(utf8.encode('${app.id}1 ${jsonEncode({'i': _id, 'n': store.deviceName, 'p': _server?.port})}'), d.address, d.port);
        }
      }, onError: (Object _) {});
    } on SocketException {
      // Devices still find this PC at the address they know.
    }
    _notify();
  }

  /// Makes a code that one device can use once, within five minutes.
  Future<String> pairingCode() async {
    await _listen();
    _token = base64Url.encode(randomBytes(32)).replaceAll('=', '');
    _tokenEnds = DateTime.now().add(_pairFor);
    final hosts = localOnly ? ['127.0.0.1'] : await localAddresses();
    if (hosts.isEmpty) throw SyncError('Connect this device to your Wi-Fi or network first.');
    return Uri(scheme: app.id, host: 'pair', queryParameters: {
      'v': '1', 't': _token!, 'i': _id, 'h': hosts.take(4).join(','), 'p': '${_server!.port}', 'n': store.deviceName, //
    }).toString();
  }

  void endPairing() {
    _token = null;
    _stopIfUnused();
  }

  Future<void> _accept(Socket socket) async {
    if (!isLocalAddress(socket.remoteAddress.address)) return socket.destroy();
    final wire = _Wire(socket, app.id);
    try {
      final hello = await wire.readPlain();
      if (hello['v'] != 1) return wire.close();
      final id = hello['id'];
      if (id == 'ask') return await _accepted(wire, hello);
      final Uint8List key;
      final pairing = id == 'pair';
      if (pairing) {
        final t = _token;
        if (t == null || DateTime.now().isAfter(_tokenEnds)) return wire.close();
        key = _decode(t);
      } else {
        final d = _devices[id];
        if (d == null || d.isHub) {
          await wire.writePlain({'gone': true});
          return wire.close();
        }
        if (d.off) {
          await wire.writePlain({'off': true});
          return wire.close();
        }
        key = d._key;
      }
      final mine = randomBytes(16);
      await wire.writePlain({'n': base64.encode(mine)});
      wire.secure(key, base64.decode(hello['n'] as String), mine, client: false);
      final hi = await wire.readJson(); // Only a device with the key gets past this line.
      if (hi['t'] != 'hi') return wire.close();
      final LanDevice device;
      if (pairing) {
        // The code works once, even when two devices scan it at the same moment.
        if (_token == null || !_same(key, _decode(_token!))) return wire.close();
        _token = null;
        device = await _welcome(wire, hi);
      } else {
        device = _devices[id]!;
        device.name = _name(hi['name']);
        await wire.writeJson({'t': 'hi', 'name': store.deviceName, 's': app.schema});
        device.otherVersion = hi['s'] != app.schema;
      }
      await _use(device, wire);
    } catch (_) {
      // Strangers can send anything.
      wire.close();
    }
  }

  Future<LanDevice> _welcome(_Wire wire, Map<String, dynamic> hi) async {
    final from = hi['i'];
    // A device that joins again replaces its old entry.
    if (from is String) {
      for (final old in _devices.values.where((d) => d.peer == from && !d.isHub).toList()) {
        _drop(old);
      }
      _unwanted.remove(from);
    }
    final d = LanDevice._(newId(), randomBytes(32), _name(hi['name']), hi['phone'] == true, false, [], 0, peer: from is String ? from : null);
    d.otherVersion = hi['s'] != app.schema;
    _devices[d.id] = d;
    await _store();
    await wire.writeJson({'t': 'paired', 'id': d.id, 'key': base64.encode(d._key), 'name': store.deviceName, 'i': _id, 's': app.schema});
    return d;
  }

  void _drop(LanDevice d) {
    d._removed = true;
    d._link?.close();
    if (d._wake?.isCompleted == false) d._wake!.complete();
    _devices.remove(d.id);
    _meets.removeWhere((pair, _) => pair.split(' ').contains(d.id));
    // What it introduced goes with it.
    for (final x in _devices.values.where((x) => x.via == d.id).toList()) {
      _drop(x);
    }
  }

  // Introductions

  /// Tells [to] about all the devices that it can also connect to directly. The list is always
  /// complete, so a device that is missing from it was removed.
  Future<void> _introduce(LanDevice to) async {
    final link = to._link;
    if (link == null || to.via != null || to.peerId == null) return;
    final list = <Map<String, Object?>>[];
    var made = false;
    for (final d in _devices.values.toList()) {
      if (d == to || d.via != null || d.rejected || d.peerId == null || d.peerId == to.peerId) continue;
      if (d.isPhone && to.isPhone) continue; // Phones can't wait for connections.
      final pair = ([d.id, to.id]..sort()).join(' ');
      final m = _meets.putIfAbsent(pair, () {
        made = true;
        return (id: newId(), key: base64.encode(randomBytes(32)));
      });
      // The PC waits and the phone connects. Between PCs, the order of their ids decides.
      final waits = to.isPhone ? false : d.isPhone || to.peerId!.compareTo(d.peerId!) < 0;
      list.add({'id': m.id, 'key': m.key, 'name': d.name, 'phone': d.isPhone, 'peer': d.peerId, 'waits': waits});
    }
    if (made) await _store();
    await link.wire.writeJson({'t': 'meet', 'all': list}).catchError((Object _) {});
  }

  void _introduceAll() {
    for (final d in _devices.values.toList()) {
      unawaited(_introduce(d));
    }
  }

  Future<void> _met(LanDevice from, Map<String, dynamic> m) async {
    if (from.via != null || !_devices.containsKey(from.id)) return;
    final all = (m['all'] as List).cast<Map<String, dynamic>>().take(50).toList();
    var changed = false;
    final ids = {for (final x in all) x['id'] as String};
    for (final d in _devices.values.where((d) => d.via == from.id && !ids.contains(d.id)).toList()) {
      _drop(d);
      changed = true;
    }
    for (final x in all) {
      final id = x['id'] as String, peer = x['peer'] as String, key = base64.decode(x['key'] as String);
      final waits = x['waits'] == true;
      if (key.length != 32 || !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) || !RegExp(r'^[0-9a-f]{32}$').hasMatch(peer)) continue;
      if (peer == _id || _devices.containsKey(id) || _unwanted.contains(peer) || (waits && store.isPhone)) continue;
      if (_devices.values.any((d) => d.peerId == peer && d.via == null)) continue; // Already connected directly.
      final d = LanDevice._(id, key, _name(x['name']), x['phone'] == true, !waits, [], port,
          hubId: waits ? null : peer, peer: waits ? peer : null, via: from.id);
      _devices[id] = d;
      changed = true;
      if (waits) {
        await _listen();
      } else {
        unawaited(_stayConnected(d));
      }
    }
    if (!changed) return;
    await _store();
    _stopIfUnused();
    _notify();
  }

  /// A device that found this PC asks to join. The two sides agree on a key, and both show a
  /// number made from everything they sent. Someone in between would cause different numbers:
  /// the asking side fixes its part first, so that nobody can choose parts that fit.
  Future<void> _accepted(_Wire wire, Map<String, dynamic> hello) async {
    if (!_findable || onAsk == null || _asking != null || DateTime.now().isBefore(_quietUntil)) {
      await wire.writePlain({'busy': true});
      return wire.close();
    }
    final ask = _asking = LanAsk._();
    try {
      final pair = await _agree.newKeyPair();
      final mine = Uint8List.fromList((await pair.extractPublicKey()).bytes), number = randomBytes(16);
      await wire.writePlain({'k': base64.encode(mine), 'n': base64.encode(number)});
      final r = await wire.readPlain();
      final theirs = base64.decode(r['k'] as String), theirNumber = base64.decode(r['n'] as String);
      if (theirs.length != 32 || theirNumber.length != 16) throw const FormatException();
      if (!_same(sha256.convert([...theirs, ...theirNumber]).bytes, base64.decode(hello['c'] as String))) throw const FormatException();
      final all = [...theirs, ...mine, ...theirNumber, ...number];
      wire.secure(await _shared(pair, theirs, all), theirNumber, number, client: false);
      final hi = await wire.readJson();
      if (hi['t'] != 'hi') throw const FormatException();
      ask
        ..name = _name(hi['name'])
        ..isPhone = hi['phone'] == true
        ..number = _number(all);
      onAsk?.call(ask);
      final yes = wire.readJson(wait: _askFor);
      unawaited(yes.then((_) {}, onError: (Object _) => ask._end(false)));
      if (!await ask._answer.future.timeout(_askFor, onTimeout: () => false)) {
        if (ask._refused) _quietUntil = DateTime.now().add(const Duration(seconds: 20));
        return wire.close();
      }
      if ((await yes)['t'] != 'yes') throw const FormatException();
      final d = await _welcome(wire, hi);
      ask._finish();
      _asking = null;
      await _use(d, wire);
    } finally {
      ask._finish();
      if (_asking == ask) _asking = null;
      wire.close();
    }
  }

  static final _agree = x.X25519();

  Future<Uint8List> _shared(x.SimpleKeyPair mine, List<int> theirs, List<int> all) async {
    final s = await _agree.sharedSecretKey(keyPair: mine, remotePublicKey: x.SimplePublicKey(theirs, type: x.KeyPairType.x25519));
    return Uint8List.fromList(Hmac(sha256, await s.extractBytes()).convert([...utf8.encode('${app.id}-ask-1'), ...all]).bytes);
  }

  /// Six digits that are the same on both devices.
  String _number(List<int> all) {
    final h = sha256.convert([...utf8.encode('${app.id}-number-1'), ...all]).bytes;
    final n = (ByteData.sublistView(Uint8List.fromList(h)).getUint32(0) % 1000000).toString().padLeft(6, '0');
    return '${n.substring(0, 3)} ${n.substring(3)}';
  }

  // The device that joins

  /// The PCs on this network that this device hasn't joined yet.
  Future<List<LanPlace>> nearby() async {
    final known = {_id, for (final d in _devices.values) if (d.isHub) d.hubId};
    final found = <String, LanPlace>{};
    for (final p in await _search('?')) {
      if (!known.contains(p.id)) found[p.id] = p;
    }
    return found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Asks a PC that [nearby] found. [show] gets the number that both devices must show, and
  /// returns whether the person allowed it here.
  Future<LanDevice> ask(LanPlace place, Future<bool> Function(LanAsk ask) show) async {
    final ask = LanAsk._()..name = place.name;
    _Wire? wire;
    try {
      final w = wire = _Wire(await Socket.connect(place.host, place.port, timeout: const Duration(seconds: 3)), app.id);
      final pair = await _agree.newKeyPair();
      final mine = Uint8List.fromList((await pair.extractPublicKey()).bytes), number = randomBytes(16);
      await w.writePlain({'v': 1, 'id': 'ask', 'c': base64.encode(sha256.convert([...mine, ...number]).bytes)});
      final r = await w.readPlain();
      if (r['busy'] == true) throw SyncError('${place.name} is busy with another device. Try again in a moment.');
      final theirs = base64.decode(r['k'] as String), theirNumber = base64.decode(r['n'] as String);
      if (theirs.length != 32) throw const FormatException();
      await w.writePlain({'k': base64.encode(mine), 'n': base64.encode(number)});
      final all = [...mine, ...theirs, ...number, ...theirNumber];
      w.secure(await _shared(pair, theirs, all), number, theirNumber, client: true);
      await w.writeJson(_hi);
      ask.number = _number(all);
      final paired = w.readJson(wait: _askFor);
      unawaited(paired.then((_) {}, onError: (Object _) => ask._finish()));
      if (!await show(ask)) throw SyncError(ask._ended ? '${place.name} said no, or did not answer.' : 'Not connected.');
      await w.writeJson({'t': 'yes'});
      final p = await paired;
      if (p['t'] != 'paired' || (place.id.isNotEmpty && p['i'] != place.id)) throw const FormatException();
      return await _joined(w, p, p['i'] as String, [place.host], place.port);
    } on SyncError {
      wire?.close();
      rethrow;
    } catch (_) {
      wire?.close();
      throw SyncError(ask._ended
          ? '${place.name} said no, or did not answer.'
          : "Can't reach ${place.name}. Allow ${app.name} in the PC's firewall, or use the code it shows.");
    } finally {
      ask._finish();
    }
  }

  Map<String, Object?> get _hi => {'t': 'hi', 'name': store.deviceName, 'phone': store.isPhone, 'i': _id, 's': app.schema};

  Future<LanDevice> _joined(_Wire wire, Map<String, dynamic> r, String hub, List<String> hosts, int port) async {
    // Joining the same PC again replaces the old entry.
    for (final old in _devices.values.where((d) => d.hubId == hub).toList()) {
      _drop(old);
    }
    _unwanted.remove(hub);
    final d = LanDevice._(r['id'] as String, base64.decode(r['key'] as String), _name(r['name']), false, true, hosts, port, hubId: hub);
    d.otherVersion = r['s'] != app.schema;
    await store.joined();
    _devices[d.id] = d;
    await _store();
    unawaited(() async {
      await _use(d, wire);
      await _stayConnected(d);
    }());
    return d;
  }

  /// Joins the PC that shows [code].
  Future<LanDevice> join(String code) async {
    final u = Uri.tryParse(code.trim());
    final q = u?.queryParameters ?? const {};
    if (u == null || u.scheme != app.id || u.host != 'pair' || q['t'] == null || q['i'] == null) {
      throw SyncError("This isn't a ${app.name} code. Open Local sync on your PC and choose Show code.");
    }
    if (q['v'] != '1') throw SyncError('Update ${app.name} on both devices, then try again.');
    if (q['i'] == _id) throw SyncError('This is the code of this device. Use it on another one.');
    final hosts = (q['h'] ?? '').split(',').where(isLocalAddress).toList();
    final port = int.tryParse(q['p'] ?? '') ?? 0;
    for (final host in hosts) {
      _Wire? wire;
      try {
        wire = await _dial(host, port, 'pair', _decode(q['t']!));
        final r = await wire.readJson();
        if (r['t'] != 'paired') throw const FormatException();
        return await _joined(wire, r, q['i']!, [host, ...hosts.where((h) => h != host)], port);
      } on Exception {
        wire?.close();
      }
    }
    throw SyncError("Can't reach the PC. Put both devices on the same Wi-Fi, allow ${app.name} in the PC's firewall, and use a new code.");
  }

  Future<_Wire> _dial(String host, int port, String id, Uint8List key) async {
    final wire = _Wire(await Socket.connect(host, port, timeout: const Duration(seconds: 3)), app.id);
    try {
      final mine = randomBytes(16);
      await wire.writePlain({'v': 1, 'id': id, 'n': base64.encode(mine)});
      final r = await wire.readPlain();
      if (r['gone'] == true) throw _Gone();
      if (r['off'] == true) throw _Off();
      wire.secure(key, mine, base64.decode(r['n'] as String), client: true);
      await wire.writeJson(_hi);
      return wire;
    } catch (_) {
      wire.close();
      rethrow;
    }
  }

  /// Connects to a PC again and again, until the person disconnects it.
  Future<void> _stayConnected(LanDevice d) async {
    if (d._trying) return;
    d._trying = true;
    var wait = 1;
    while (!_closed && !d._removed && !d.off && _active) {
      if (await _connect(d)) wait = 1;
      if (_closed || d._removed || d.off || !_active) break;
      d._wake = Completer<void>();
      await Future.any([d._wake!.future, Future<void>.delayed(Duration(seconds: wait))]);
      wait = min(wait * 2, store.isPhone ? 60 : 20); // A phone also tries when it joins a Wi-Fi network.
    }
    d._trying = false;
  }

  /// Returns true after a connection that worked has ended.
  Future<bool> _connect(LanDevice d) async {
    if (_devices.values.any((x) => x != d && x.connected && x.peerId == d.peerId)) return false;
    var searched = false;
    final places = [for (final h in d._hosts) (h, d._port)];
    while (true) {
      for (final (host, port) in places) {
        try {
          final wire = await _dial(host, port, d.id, d._key);
          final hi = await wire.readJson(); // Proves that it is the right PC.
          if (hi['t'] != 'hi') {
            wire.close();
            continue;
          }
          d.name = _name(hi['name']);
          d.rejected = d.offThere = false;
          d.otherVersion = hi['s'] != app.schema;
          if (d._hosts.firstOrNull != host || d._port != port) {
            d._hosts = [host, ...d._hosts.where((h) => h != host)].take(5).toList();
            d._port = port;
            await _store();
          }
          await _use(d, wire);
          return !d.otherVersion;
        } on _Gone {
          if (d.via != null) return false; // It may not have heard of this device yet.
          d.rejected = true;
          for (final x in _devices.values.where((x) => x.via == d.id).toList()) {
            _drop(x);
          }
          _notify();
        } on _Off {
          d.offThere = true;
          _notify();
          return false;
        } on Exception {
          // Try the next address.
        }
        if (_closed || d._removed || d.off || !_active) return false;
      }
      if (searched) return false;
      searched = true;
      places
        ..clear()
        ..addAll(await _find(d.hubId!));
    }
  }

  /// Asks the network where a PC is now. Its address can change every day.
  Future<List<(String, int)>> _find(String hub) async => [for (final p in await _search(hub)) if (p.id == hub) (p.host, p.port)];

  Future<List<LanPlace>> _search(String what) async {
    final out = <LanPlace>{};
    RawDatagramSocket? s;
    try {
      s = await RawDatagramSocket.bind(localOnly ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4, 0);
      final sock = s..broadcastEnabled = true;
      sock.listen((_) {
        final d = sock.receive();
        if (d == null || !isLocalAddress(d.address.address) || d.data.length > 1000 || out.length >= 30) return;
        try {
          final t = utf8.decode(d.data);
          if (!t.startsWith('${app.id}1 {')) return;
          final j = jsonDecode(t.substring(app.id.length + 2)) as Map<String, dynamic>;
          final id = j['i'] as String, port = j['p'] as int;
          if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) || port < 1 || port > 65535) return;
          out.add((id: id, name: _name(j['n']), host: d.address.address, port: port));
        } catch (_) {
          // Not an answer from this app.
        }
      }, onError: (Object _) {});
      final targets = {
        if (localOnly) '127.0.0.1' else '255.255.255.255',
        if (!localOnly)
          for (final a in await localAddresses()) '${a.substring(0, a.lastIndexOf('.'))}.255',
      };
      // Twice, because Wi-Fi may lose a message to everyone.
      for (var i = 0; i < 2; i++) {
        for (final t in targets) {
          for (final p in _searchPorts) {
            try {
              // Windows sends nothing, and says 0, while the message before is still on its way.
              for (var n = 0; n < 20 && sock.send(ascii.encode('${app.id}1 $what'), InternetAddress(t), p) == 0; n++) {
                await Future<void>.delayed(const Duration(milliseconds: 5));
              }
            } on SocketException {
              // This network allows no broadcast.
            }
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    } on SocketException {
      // No network.
    } finally {
      s?.close();
    }
    return out.toList();
  }

  // Both sides

  Future<void> _use(LanDevice d, _Wire wire) async {
    if (d.otherVersion) _notify();
    if (_closed || d._removed || d.off || d.otherVersion) return wire.close();
    d._link?.close();
    final link = d._link = _Link(store, wire, (m) => _met(d, m));
    d.lastSeen = DateTime.now();
    _notify();
    final running = link.run();
    _introduceAll();
    await running;
    d.lastSeen = DateTime.now();
    if (d._link == link) d._link = null;
    _notify();
  }

  Future<void> remove(LanDevice d) async {
    final peer = d.peerId;
    for (final x in _devices.values.where((x) => x == d || (peer != null && x.peerId == peer)).toList()) {
      _drop(x);
    }
    if (peer != null) _unwanted.add(peer);
    await _store();
    _introduceAll();
    _stopIfUnused();
    _notify();
  }

  /// Disconnects a device until the person connects it again. It stays in the list.
  Future<void> setOff(LanDevice d, bool off) async {
    for (final x in _devices.values.where((x) => x == d || (d.peerId != null && x.peerId == d.peerId)).toList()) {
      x.off = off;
      x.offThere = false;
      if (off) {
        x._link?.close();
        if (x._wake?.isCompleted == false) x._wake!.complete();
      } else if (x.isHub) {
        unawaited(_stayConnected(x));
      }
    }
    await _store();
    _notify();
  }

  void _stopListening() {
    _server?.close();
    _finder?.close();
    _server = _finder = null;
  }

  /// For a phone that keeps no connection in the background.
  void pause() {
    _active = false;
    for (final d in _devices.values) {
      d._link?.close();
    }
  }

  void resume() {
    _active = true;
    for (final d in _devices.values.where((d) => d.isHub)) {
      final w = d._wake;
      if (w != null && !w.isCompleted) w.complete();
      unawaited(_stayConnected(d));
    }
  }

  void close() {
    _closed = true;
    _changes?.cancel();
    _debounce?.cancel();
    _stopListening();
    for (final d in _devices.values) {
      d._link?.close();
      if (d._wake?.isCompleted == false) d._wake!.complete();
    }
  }

  static String _name(Object? s) {
    final t = '${s ?? ''}'.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
    return t.isEmpty ? 'Device' : t.substring(0, min(60, t.length));
  }

  static Uint8List _decode(String s) => base64Url.decode(base64Url.normalize(s));

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var x = 0;
    for (var i = 0; i < a.length; i++) {
      x |= a[i] ^ b[i];
    }
    return x == 0;
  }

  /// Only addresses that can't lead to the internet. A forged code must not make this
  /// device send data to a stranger.
  static bool isLocalAddress(String s) {
    final a = InternetAddress.tryParse(s);
    if (a == null || a.type != InternetAddressType.IPv4) return false;
    final b = a.rawAddress;
    return b[0] == 10 ||
        b[0] == 127 ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 169 && b[1] == 254);
  }

  /// The addresses of this device, with virtual networks last.
  static Future<List<String>> localAddresses() async {
    final virtual = RegExp('virtual|vethernet|vmware|vbox|hyper-v|wsl|docker|tap|tun|vpn|loopback', caseSensitive: false);
    final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
    all.sort((a, b) => (virtual.hasMatch(a.name) ? 1 : 0) - (virtual.hasMatch(b.name) ? 1 : 0));
    return [
      for (final i in all)
        for (final a in i.addresses)
          if (!a.isLoopback && !a.isLinkLocal && isLocalAddress(a.address)) a.address
    ];
  }
}

class _Gone implements Exception {}

class _Off implements Exception {}

/// A PC that answered a search.
typedef LanPlace = ({String id, String name, String host, int port});

/// A first connection that waits for the person, on both devices.
class LanAsk {
  LanAsk._();
  String name = '';
  bool isPhone = false;

  /// Both devices must show this same number.
  String number = '';
  final _answer = Completer<bool>(), _over = Completer<void>();
  bool _refused = false;
  bool get _ended => _over.isCompleted;

  /// Ends when the other side gave up, or when everything is done.
  Future<void> get over => _over.future;

  void allow() => _end(true);
  void refuse() {
    _refused = true;
    _end(false);
  }

  void _end(bool yes) {
    if (!_answer.isCompleted) _answer.complete(yes);
  }

  void _finish() {
    _end(false);
    if (!_over.isCompleted) _over.complete();
  }
}

/// Another device in this person's group.
class LanDevice {
  LanDevice._(this.id, this._key, this.name, this.isPhone, this.isHub, this._hosts, this._port, {this.hubId, this.peer, this.via});

  LanDevice._fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        _key = base64.decode(j['key'] as String),
        name = j['name'] as String,
        isPhone = j['phone'] as bool,
        isHub = j['hub'] != null,
        hubId = j['hub'] as String?,
        peer = j['peer'] as String?,
        via = j['via'] as String?,
        off = j['off'] == true,
        _hosts = (j['hosts'] as List).cast<String>(),
        _port = j['port'] as int;

  Map<String, Object?> _toJson() => {
        'id': id, 'key': base64.encode(_key), 'name': name, 'phone': isPhone, 'hub': hubId, 'peer': peer, 'via': via, 'off': off, 'hosts': _hosts, 'port': _port, //
      };

  final String id;
  final Uint8List _key;
  String name;
  final bool isPhone;

  /// True for a PC that this device joined, false for a device that joined this one.
  final bool isHub;
  final String? hubId;

  /// The number that a joined device gives itself, to know it when it joins again.
  final String? peer;
  String? get peerId => hubId ?? peer;

  /// The device that introduced this one, or null when the person allowed it here.
  final String? via;

  /// Disconnected by the person, here or on the other device.
  bool off = false, offThere = false;
  List<String> _hosts;
  int _port;

  /// The PC doesn't know this device any more.
  bool rejected = false;

  /// The other device has a version of the app with different data. Both need the same one.
  bool otherVersion = false;
  DateTime? lastSeen;
  _Link? _link;
  bool _trying = false, _removed = false;
  Completer<void>? _wake;

  bool get connected => _link != null;
}

/// Messages over one TCP connection: a length of four bytes, then the message.
class _Wire {
  _Wire(this._socket, this._app) {
    _socket.setOption(SocketOption.tcpNoDelay, true);
    _in = StreamIterator(_socket);
    // Errors reach the reader. This one only keeps them from being reported twice.
    unawaited(_socket.done.catchError((Object _) {}));
  }
  final Socket _socket;
  final String _app;
  late final StreamIterator<Uint8List> _in;
  final _have = BytesBuilder(copy: false);
  static const _firstLimit = 4096;
  static const _limit = 40 * 1024 * 1024;

  Uint8List? _sendKey, _readKey;
  int _sent = 0, _read = 0;
  Future<void> _writing = Future.value();
  bool _closed = false;

  /// New keys for each connection and direction, from the shared key and both numbers. A
  /// recorded message is useless later, and can't be repeated, moved or sent back.
  void secure(Uint8List key, List<int> clientNumber, List<int> serverNumber, {required bool client}) {
    if (clientNumber.length != 16 || serverNumber.length != 16) throw const FormatException();
    Uint8List make(String to) =>
        Uint8List.fromList(Hmac(sha256, key).convert([...utf8.encode('$_app-lan-1 $to'), ...clientNumber, ...serverNumber]).bytes);
    _sendKey = make(client ? 'server' : 'client');
    _readKey = make(client ? 'client' : 'server');
  }

  Future<Uint8List> _frame(int limit, Duration wait) async {
    Future<void> need(int n) async {
      while (_have.length < n) {
        if (!await _in.moveNext().timeout(wait)) throw const SocketException('closed');
        _have.add(_in.current);
      }
    }

    await need(4);
    final head = _have.takeBytes();
    final n = ByteData.sublistView(head).getUint32(0);
    if (n > limit) throw const FormatException('too long');
    _have.add(Uint8List.sublistView(head, 4));
    await need(n);
    final all = _have.takeBytes();
    if (all.length > n) _have.add(Uint8List.sublistView(all, n));
    return Uint8List.sublistView(all, 0, n);
  }

  Future<void> _write(Uint8List data) async {
    if (_closed) throw const SocketException('closed');
    _socket
      ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
      ..add(data);
    await _socket.flush();
  }

  static Map<String, dynamic> _map(Uint8List b) => switch (jsonDecode(utf8.decode(b))) {
        final Map<String, dynamic> m => m,
        _ => throw const FormatException(),
      };

  Future<Map<String, dynamic>> readPlain() async => _map(await _frame(_firstLimit, const Duration(seconds: 5)));
  Future<void> writePlain(Map<String, Object?> m) => _write(utf8.encode(jsonEncode(m)));

  Future<Uint8List> read({Duration? wait}) async {
    final first = _read == 0;
    final d = await _frame(first ? _firstLimit : _limit, wait ?? (first ? const Duration(seconds: 5) : const Duration(seconds: 60)));
    return unseal(_readKey!, '${_read++}', d);
  }

  /// Keeps the order of messages, also when several are sent at once.
  Future<void> write(Uint8List data) {
    final job = _writing.then((_) async => _write(await seal(_sendKey!, '${_sent++}', data)));
    _writing = job.catchError((Object _) {});
    return job;
  }

  Future<Map<String, dynamic>> readJson({Duration? wait}) async => _map(Uint8List.sublistView(await read(wait: wait), 1));
  Future<void> writeJson(Map<String, Object?> m) => write(Uint8List.fromList([0, ...utf8.encode(jsonEncode(m))]));

  void close() {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
  }
}

/// Passes messages between a connection and the app's data.
class _Link {
  _Link(LanData data, this.wire, this.onMeet) {
    _session = data.session((m) => wire.write(Uint8List.fromList([1, ...m])));
  }
  final _Wire wire;
  final Future<void> Function(Map<String, dynamic> m) onMeet;
  late final LanSession _session;

  Future<void> run() async {
    final ping = Timer.periodic(const Duration(seconds: 15), (_) => wire.writeJson({'t': 'ping'}).catchError((Object _) {}));
    try {
      unawaited(_session.start().catchError((Object _) => wire.close()));
      while (true) {
        final m = await wire.read();
        if (m.isEmpty) throw const FormatException();
        if (m[0] == 1) {
          await _session.receive(Uint8List.sublistView(m, 1));
          continue;
        }
        final j = _Wire._map(Uint8List.sublistView(m, 1));
        if (j['t'] == 'meet') {
          await onMeet(j);
        } else if (j['t'] == 'ping') {
          // A message wakes a sleeping phone for a moment, enough to answer.
          unawaited(wire.writeJson({'t': 'pong'}).catchError((Object _) {}));
        }
      }
    } catch (_) {
      // The other device left, or sent something wrong. Either way this connection ends.
    } finally {
      ping.cancel();
      wire.close();
    }
  }

  void push() => unawaited(_session.push().catchError((Object _) => wire.close()));
  void close() => wire.close();
}
