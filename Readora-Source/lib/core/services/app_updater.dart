import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as sign;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../app_version.dart';
import 'update_config.dart';
import 'update_parts.dart';

/// The page where people can download the app themselves.
const String kReleasesPage = 'https://github.com/$kUpdateRepo/releases/latest';

/// The public half of the release key. The private half never leaves the owner's PC.
const String kOfficialUpdateKey =
    'e9czaGNeYayeKVeanHERyn9o3ocBuL7vYAXl/Q1ucsg=';

enum UpdateStep { idle, checking, current, downloading, ready, ask, failed }

/// What went wrong. The texts are in `update_widgets.dart`, in each language of the app.
enum UpdateProblem {
  offline,
  unreadable,
  incomplete,
  unsigned,
  damaged,
  notSaved,
  notInstalled,

  /// The new version didn't start, so the one before it is back.
  notStarted,
}

class UpdateError implements Exception {
  const UpdateError(this.problem);
  final UpdateProblem problem;
  @override
  String toString() => 'UpdateError(${problem.name})';
}

class Update {
  const Update(
    this.version,
    this.name,
    this.url,
    this.hash,
    this.notes, [
    this.files = const {},
  ]);
  final String version, name, hash;

  /// The release notes. They aren't signed, so they are only shown as plain text.
  final String notes;
  final Uri url;

  /// The signed hashes of the files in the ZIP, by their paths in it. May be empty.
  final Map<String, String> files;
}

/// Finds and downloads new releases. A release counts only when its SHA256SUMS.txt is
/// signed with the project's own key, so that someone else's file is never installed.
class UpdateSource {
  UpdateSource({
    this.source = _source,
    this.publicKey = _publicKey,
    this.current = kAppVersion,
  });

  // Both can be replaced in a test build with --dart-define.
  static const _source = String.fromEnvironment(
    'UPDATE_SOURCE',
    defaultValue: 'https://api.github.com/repos/$kUpdateRepo/releases/latest',
  );
  static const _publicKey = String.fromEnvironment(
    'UPDATE_KEY',
    defaultValue: kOfficialUpdateKey,
  );

  final String source, publicKey, current;

  static const _wait = Duration(seconds: 30);
  static const _largest = 600 * 1024 * 1024;
  static const sumsName = 'SHA256SUMS.txt';

  static String fileName(String version, {required bool android}) =>
      '$kUpdateApp-v$version-${android ? 'android.apk' : 'win64-portable.zip'}';

  Future<HttpClientResponse> _open(HttpClient client, Uri url) async {
    final request = await client.getUrl(url).timeout(_wait);
    request.headers
      ..set(HttpHeaders.userAgentHeader, '$kUpdateApp-Updater')
      ..set(HttpHeaders.acceptHeader, 'application/json, */*');
    return request.close().timeout(_wait);
  }

  /// The text at [url], or null when there is none.
  Future<String?> _read(HttpClient client, Uri url) async {
    try {
      final response = await _open(client, url);
      if (response.statusCode == 404) return null;
      if (response.statusCode == 200) {
        return await utf8.decodeStream(response).timeout(_wait);
      }
    } on Exception {
      // Said below.
    }
    throw const UpdateError(UpdateProblem.offline);
  }

  /// The newest release for this kind of device, or null when this version is the newest.
  Future<Update?> check({required bool android}) async {
    final client = HttpClient()..connectionTimeout = _wait;
    try {
      final body = await _read(client, Uri.parse(source));
      if (body == null) return null;
      final Map<String, dynamic> json;
      final Map<String, Uri> files;
      try {
        json = jsonDecode(body) as Map<String, dynamic>;
        files = {
          for (final a in json['assets'] as List)
            (a as Map)['name'] as String: Uri.parse(
              a['browser_download_url'] as String,
            ),
        };
      } on Object {
        throw const UpdateError(UpdateProblem.unreadable);
      }
      final version = '${json['tag_name']}'.replaceFirst('v', '');
      if (json['draft'] == true ||
          json['prerelease'] == true ||
          !isNewerVersion(version, current)) {
        return null;
      }
      final name = fileName(version, android: android);
      final list = files[sumsName], url = files[name];
      if (list == null || url == null) {
        throw const UpdateError(UpdateProblem.incomplete);
      }
      final sums = await _read(client, list);
      if (sums == null) throw const UpdateError(UpdateProblem.incomplete);
      final signed = await verifiedSums(sums, publicKey);
      final hash = signed[name];
      if (hash == null) throw const UpdateError(UpdateProblem.incomplete);
      return Update(version, name, url, hash, '${json['body'] ?? ''}'.trim(), {
        for (final MapEntry(:key, :value) in signed.entries)
          if (key.startsWith('$name/')) key.substring(name.length + 1): value,
      });
    } finally {
      client.close(force: true);
    }
  }

  /// Where the files of [update] are put.
  static Directory unpacked(Update update, Directory folder) => Directory(
    '${folder.path}${Platform.pathSeparator}'
    '${update.name.substring(0, update.name.length - 4)}-files',
  );

  /// Downloads only what changed since this version. Returns the folder with the new one, or
  /// null when that isn't possible.
  Future<String?> downloadParts(
    Update update,
    Directory folder, {
    Directory? installed,
    void Function(double part)? onProgress,
  }) async {
    final to = unpacked(update, folder);
    final done = await fetchUpdateParts(
      url: update.url,
      files: update.files,
      installed: installed ?? File(Platform.resolvedExecutable).parent,
      to: to,
      agent: '$kUpdateApp-Updater',
      onProgress: onProgress,
    );
    return done ? to.path : null;
  }

  /// Downloads into [folder], which holds nothing else. Returns the finished file.
  Future<File> download(
    Update update,
    Directory folder, {
    void Function(double part)? onProgress,
  }) async {
    final file = File('${folder.path}${Platform.pathSeparator}${update.name}');
    if (await file.exists() && await _hash(file) == update.hash) return file;
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final part = File('${file.path}.part');
    final client = HttpClient()..connectionTimeout = _wait;
    final out = part.openWrite();
    try {
      final response = await _open(client, update.url);
      if (response.statusCode != 200) {
        throw const UpdateError(UpdateProblem.offline);
      }
      var done = 0;
      await out.addStream(
        response.timeout(_wait).map((bytes) {
          done += bytes.length;
          if (done > _largest) throw const UpdateError(UpdateProblem.damaged);
          if (response.contentLength > 0) {
            onProgress?.call(done / response.contentLength);
          }
          return bytes;
        }),
      );
      await out.close();
    } on Exception catch (e) {
      await out.close().catchError((Object _) {});
      if (e is UpdateError) rethrow;
      throw UpdateError(
        e is FileSystemException
            ? UpdateProblem.notSaved
            : UpdateProblem.offline,
      );
    } finally {
      client.close(force: true);
    }
    if (await _hash(part) != update.hash) {
      await part.delete();
      throw const UpdateError(UpdateProblem.damaged);
    }
    return part.rename(file.path);
  }

  static Future<String> _hash(File file) async =>
      '${await sha256.bind(file.openRead()).first}';
}

/// Whether version [a] comes after [b]. Anything that isn't three numbers is never newer.
bool isNewerVersion(String a, String b) {
  final pattern = RegExp(r'^(\d{1,6})\.(\d{1,6})\.(\d{1,6})$');
  final left = pattern.firstMatch(a), right = pattern.firstMatch(b);
  if (left == null || right == null) return false;
  for (var i = 1; i <= 3; i++) {
    final d = int.parse(left[i]!) - int.parse(right[i]!);
    if (d != 0) return d > 0;
  }
  return false;
}

const _mark = 'signature ';

/// The hashes by file name from a SHA256SUMS.txt whose last line is a valid signature.
Future<Map<String, String>> verifiedSums(String text, String publicKey) async {
  final all = text.replaceAll('\r\n', '\n');
  final at = all.lastIndexOf('\n$_mark') + 1;
  try {
    if (at == 0) throw const FormatException();
    final good = await sign.Ed25519().verify(
      utf8.encode(all.substring(0, at)),
      signature: sign.Signature(
        base64.decode(all.substring(at + _mark.length).trim()),
        publicKey: sign.SimplePublicKey(
          base64.decode(publicKey),
          type: sign.KeyPairType.ed25519,
        ),
      ),
    );
    if (!good) throw const FormatException();
  } on Object {
    throw const UpdateError(UpdateProblem.unsigned);
  }
  final pattern = RegExp(r'^([0-9a-f]{64})  (.+)$');
  return {
    for (final line in all.substring(0, at).split('\n'))
      if (pattern.firstMatch(line) case final m?) m[2]!: m[1]!,
  };
}

/// Checks once a day, downloads, and installs while nobody uses the app: on Windows when
/// the app is closed, on Android some minutes after it went to the background.
class AppUpdater extends ChangeNotifier with WidgetsBindingObserver {
  AppUpdater({UpdateSource? source, Future<Directory> Function()? folder})
    : _source = source ?? UpdateSource(),
      _base = folder ?? getApplicationSupportDirectory;

  static final AppUpdater instance = AppUpdater();

  static const _channel = MethodChannel('app_updates');
  // Shorter in test builds.
  static const _firstCheck = int.fromEnvironment(
    'UPDATE_FIRST_CHECK',
    defaultValue: 10,
  );
  // A test build goes online without the question.
  static const _online = bool.fromEnvironment('UPDATE_ONLINE');
  static const _idle = int.fromEnvironment('UPDATE_IDLE', defaultValue: 600);

  final UpdateSource _source;
  final Future<Directory> Function() _base;

  /// Whether this device can update the app itself.
  static bool get supported =>
      Platform.isWindows || (Platform.isAndroid && kUpdateOnAndroid);

  UpdateStep step = UpdateStep.idle;
  UpdateProblem? problem;
  double progress = 0;
  String? version;
  String notes = '';

  /// Called before the app closes for an update that the person started.
  Future<void> Function()? beforeRestart;

  Map<String, dynamic> _state = {};
  Directory? _home;
  String? _path;
  Timer? _timer;

  /// Nothing goes online before this, so that an update never slows down the start.
  Future<void>? readyToCheck;
  DateTime _tried = DateTime(0);
  static const _pause = Duration(minutes: 15);
  bool _started = false, _leaving = false;

  /// Whether the app may go online. Null until the person answers the question that the
  /// app asks once. Until then, and when this is false, the app makes no connection.
  bool? get internet => _state['internet'] as bool? ?? (_online ? true : null);
  bool get online => internet ?? false;

  /// Whether the question should be shown now.
  bool get asksForInternet => _started && _home != null && internet == null;

  Future<void> setInternet(bool value) async {
    await _load();
    _state['internet'] = value;
    notifyListeners();
    await _save();
    if (value) {
      await _round();
    } else if (_started && Platform.isAndroid) {
      await _channel.invokeMethod<void>('cancel');
    }
  }

  bool get auto => _state['auto'] as bool? ?? true;

  Future<void> setAuto(bool value) async {
    await _load();
    _state['auto'] = value;
    notifyListeners();
    await _save();
    if (value) await _round();
  }

  Future<void> start() async {
    if (_started ||
        !supported ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'failed') _failed(UpdateProblem.notInstalled);
      });
    }
    await _load();
    notifyListeners();
    await _confirm();
    await readyToCheck?.timeout(const Duration(minutes: 2), onTimeout: () {});
    _timer = Timer(const Duration(seconds: _firstCheck), () {
      _round();
      // This costs nothing on most rounds: it compares two times.
      _timer = Timer.periodic(const Duration(hours: 1), (_) => _round());
    });
  }

  /// Tells windows/runner/updater.cpp that this version works, once it shows something. Without
  /// that, the version before comes back after some starts.
  Future<void> _confirm() async {
    if (!Platform.isWindows) return;
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    final folder = File(Platform.resolvedExecutable).parent.path;
    String at(String name) => '$folder${Platform.pathSeparator}$name';
    try {
      final wentBack = File(at('update-went-back'));
      if (await wentBack.exists()) {
        await wentBack.delete();
        _state['bad'] = _state['tried'];
        await _save();
        _failed(UpdateProblem.notStarted);
      }
      final waits = File(at('update-pending'));
      if (await waits.exists()) await waits.delete();
      final before = Directory(at('previous-version'));
      if (await before.exists()) await before.delete(recursive: true);
    } on FileSystemException {
      // The next start tries again.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_home != null) return;
    final base = await _base();
    final home = Directory('${base.path}${Platform.pathSeparator}updates');
    try {
      await home.create(recursive: true);
      _state = jsonDecode(
        await _stateFile(home).readAsString(),
      ) as Map<String, dynamic>;
    } on Object {
      _state = {};
    }
    _home = home;
  }

  File _stateFile(Directory home) =>
      File('${home.path}${Platform.pathSeparator}state.json');
  Directory get _downloads =>
      Directory('${_home!.path}${Platform.pathSeparator}download');

  Future<void> _save() async {
    try {
      await _stateFile(_home!).writeAsString(jsonEncode(_state), flush: true);
    } on FileSystemException {
      // The next check then comes earlier, which does no harm.
    }
  }

  Future<void> _round() async {
    if (!online ||
        !auto ||
        step == UpdateStep.ready ||
        step == UpdateStep.ask) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _state['checked'] as int? ?? 0;
    // A clock that was set back must not stop the checks. A version that waits is found
    // again, because the app forgets it when it closes.
    final waits = isNewerVersion('${_state['found']}', _source.current);
    if (!waits &&
        (now - last).abs() < const Duration(hours: 23).inMilliseconds) {
      return;
    }
    if (Platform.isAndroid &&
        await _channel.invokeMethod<bool>('unmetered') != true) {
      return;
    }
    _tried = DateTime.now();
    await check(byHand: false);
  }

  void _go(UpdateStep next) {
    step = next;
    notifyListeners();
  }

  void _failed(UpdateProblem why) {
    problem = why;
    _go(UpdateStep.failed);
  }

  /// Looks for a new version and downloads it.
  Future<void> check({bool byHand = true}) async {
    if (step == UpdateStep.checking || step == UpdateStep.downloading) return;
    await _load();
    if (!online) return;
    problem = null;
    _go(UpdateStep.checking);
    try {
      final found = await _source.check(android: Platform.isAndroid);
      // A version that didn't start here is installed only when the person asks for it.
      if (found == null || !byHand && found.version == _state['bad']) {
        _path = null;
        // Also removes what the last update left.
        if (await _downloads.exists()) {
          await _downloads
              .delete(recursive: true)
              .catchError((Object _) => _downloads);
        }
      } else {
        version = found.version;
        notes = found.notes;
        progress = 0;
        _go(UpdateStep.downloading);
        void onProgress(double part) {
          if (part > progress && part - progress < 0.01) return;
          progress = part;
          notifyListeners();
        }

        Future<File> whole() =>
            _source.download(found, _downloads, onProgress: onProgress);
        _path = Platform.isWindows
            ? await _source.downloadParts(
                    found,
                    _downloads,
                    onProgress: onProgress,
                  ) ??
                  await unpack(await whole())
            : (await whole()).path;
      }
      _state['found'] = found?.version;
      _state['checked'] = DateTime.now().millisecondsSinceEpoch;
      await _save();
      _go(_path == null ? UpdateStep.current : UpdateStep.ready);
    } on Exception catch (e) {
      final why = e is UpdateError ? e.problem : UpdateProblem.notSaved;
      byHand ? _failed(why) : _go(UpdateStep.idle);
    }
  }

  /// Unpacks the Windows download next to it and returns the folder.
  @visibleForTesting
  static Future<String> unpack(File zip) async {
    final to = Directory('${zip.path.substring(0, zip.path.length - 4)}-files');
    if (await to.exists()) await to.delete(recursive: true);
    String quoted(String s) => "'${s.replaceAll("'", "''")}'";
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    final result = await Process.run(
      '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "\$ErrorActionPreference='Stop'; "
            "\$ProgressPreference='SilentlyContinue'; "
            'Expand-Archive -LiteralPath ${quoted(zip.path)} '
            '-DestinationPath ${quoted(to.path)} -Force',
      ],
      // PowerShell 7 leaves a path that this older one can't use, when it started the app.
      environment: {
        'PSModulePath': '$root\\System32\\WindowsPowerShell\\v1.0\\Modules',
      },
    );
    if (result.exitCode != 0) throw const UpdateError(UpdateProblem.notSaved);
    return to.path;
  }

  /// Installs the downloaded version now. On Windows, the app closes and opens again.
  Future<void> install() async {
    if (_path == null || _leaving) return;
    if (Platform.isAndroid) {
      final answer = await _channel.invokeMethod<String>('install', {
        'path': _path,
      });
      if (answer == 'ask') _go(UpdateStep.ask);
      return;
    }
    await beforeRestart?.call();
    if (!await _launch(restart: true)) {
      return _failed(UpdateProblem.notInstalled);
    }
    Timer(const Duration(seconds: 5), () => exit(0));
    await ServicesBinding.instance.exitApplication(ui.AppExitType.required);
  }

  /// Opens the Android page where the person allows this app to install its updates.
  Future<void> allow() async {
    await _channel.invokeMethod<void>('allow');
    _go(UpdateStep.ready);
  }

  Future<void> openReleases() async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('open', {'url': kReleasesPage});
    } else {
      await Process.start('rundll32', [
        'url.dll,FileProtocolHandler',
        kReleasesPage,
      ], mode: ProcessStartMode.detached);
    }
  }

  /// Starts the new version, which waits for this one to end and then takes its place.
  /// See windows/runner/updater.cpp.
  Future<bool> _launch({required bool restart}) async {
    final own = File(Platform.resolvedExecutable), folder = own.parent.path;
    final name = own.path.substring(folder.length + 1);
    final next = File('$_path${Platform.pathSeparator}$name');
    try {
      if (!await next.exists()) return false;
      final probe = File('$folder${Platform.pathSeparator}update-probe.tmp');
      await probe.writeAsString('');
      await probe.delete();
      // Each version is tried once by itself, so that a problem can't come back at
      // every exit.
      _state['tried'] = version;
      await _save();
      await Process.start(
        next.path,
        ['--apply-update', folder, '$pid', if (!restart) '--no-start'],
        workingDirectory: _path,
        mode: ProcessStartMode.detached,
      );
      return _leaving = true;
    } on Exception {
      return false;
    }
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (Platform.isWindows &&
        auto &&
        !_leaving &&
        step == UpdateStep.ready &&
        _state['tried'] != version) {
      await _launch(restart: false);
    }
    return ui.AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.paused && auto && step == UpdateStep.ready) {
      _channel.invokeMethod<void>('installLater', {
        'path': _path,
        'version': version,
        'seconds': _idle,
      });
    } else if (state == AppLifecycleState.resumed) {
      _channel.invokeMethod<void>('cancel');
      // Wi-Fi may be on now. Without this, a phone app that is open for a minute at a time
      // would miss its checks.
      final now = DateTime.now();
      if (_home != null && now.difference(_tried).abs() > _pause) _round();
    }
  }
}
