import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

class GitHubReleaseInfo {
  const GitHubReleaseInfo({
    required this.tagName,
    required this.htmlUrl,
    this.windowsZipUrl,
    this.androidApkUrl,
    this.sha256SumsUrl,
  });

  final String tagName;
  final String htmlUrl;
  final String? windowsZipUrl;
  final String? androidApkUrl;
  final String? sha256SumsUrl;
}

class GitHubUpdateService {
  static bool isNewerVersion(String latestTag, String currentVersion) {
    final l = _parseSemVer(latestTag);
    final c = _parseSemVer(currentVersion);
    for (int i = 0; i < 3; i++) {
      if (l[i] > c[i]) return true;
      if (l[i] < c[i]) return false;
    }
    return false;
  }

  static List<int> _parseSemVer(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final parts = <int>[0, 0, 0];
    var idx = 0;
    var cur = 0;
    var hasDigit = false;
    for (var i = 0; i < s.length; i++) {
      final code = s.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        cur = cur * 10 + (code - 48);
        hasDigit = true;
      } else if (code == 46 && idx < 2) {
        parts[idx++] = hasDigit ? cur : 0;
        cur = 0;
        hasDigit = false;
      } else {
        break;
      }
    }
    if (idx < 3 && hasDigit) parts[idx] = cur;
    return parts;
  }

  /// Fetches the latest GitHub release if newer than [currentVersion].
  static Future<GitHubReleaseInfo?> fetchLatest({
    required String owner,
    required String repo,
    required String currentVersion,
  }) async {
    final res = await checkForUpdate(
      owner: owner,
      repo: repo,
      currentVersion: currentVersion,
    );
    return res.release;
  }

  /// Structured update check returning either a newer release or optional
  /// diagnostic message when a manual check fails.
  static Future<({GitHubReleaseInfo? release, String? error})> checkForUpdate({
    required String owner,
    required String repo,
    required String currentVersion,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.https(
        'api.github.com',
        '/repos/$owner/$repo/releases/latest',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, '$repo-Updater/1.1');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode == 404) {
        return (release: null, error: 'No published GitHub releases found.');
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return (
          release: null,
          error: 'GitHub update check failed (HTTP ${resp.statusCode}).',
        );
      }

      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return (release: null, error: 'Unexpected release payload.');
      }

      final tag = (decoded['tag_name'] ?? '').toString();
      if (tag.isEmpty || !isNewerVersion(tag, currentVersion)) {
        return (release: null, error: null);
      }

      final htmlUrl =
          (decoded['html_url'] ??
                  'https://github.com/$owner/$repo/releases/latest')
              .toString();
      String? winUrl;
      String? zipFallback;
      String? apkUrl;
      String? sumsUrl;
      final assets = decoded['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is Map<String, dynamic>) {
            final name = (item['name'] ?? '').toString().toLowerCase();
            final dl = (item['browser_download_url'] ?? '').toString();
            if (dl.isEmpty) continue;
            if (name == 'sha256sums.txt') {
              sumsUrl ??= dl;
            } else if (name.endsWith('.zip')) {
              if (name.contains('win')) {
                winUrl ??= dl;
              } else {
                zipFallback ??= dl;
              }
            } else if (name.endsWith('.apk')) {
              apkUrl ??= dl;
            }
          }
        }
      }
      return (
        release: GitHubReleaseInfo(
          tagName: tag,
          htmlUrl: htmlUrl,
          windowsZipUrl: winUrl ?? zipFallback,
          androidApkUrl: apkUrl,
          sha256SumsUrl: sumsUrl,
        ),
        error: null,
      );
    } catch (error) {
      return (release: null, error: 'Update check unreachable: $error');
    } finally {
      client.close(force: true);
    }
  }

  /// Parses standard `sha256sum` text lines (`<hex>  <filename>`) and
  /// returns the lowercase SHA-256 hex digest for [fileName], if listed.
  static String? parseSha256ForAsset(String sumsContent, String fileName) {
    final target = fileName.trim().toLowerCase();
    for (final rawLine in sumsContent.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+[*]?(.+)$').firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final name = match.group(2)!.trim().toLowerCase();
      if (name == target ||
          name.endsWith('/$target') ||
          name.endsWith('\\$target')) {
        return hash;
      }
    }
    return null;
  }

  static Future<String> _streamSha256File(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString().toLowerCase();
  }

  static Future<String?> _fetchExpectedSha256(
    HttpClient client,
    String sumsUrl,
    String assetName,
  ) async {
    try {
      final req = await client.getUrl(Uri.parse(sumsUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'Readora-Updater/1.1');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final text = await resp.transform(utf8.decoder).join();
      return parseSha256ForAsset(text, assetName);
    } catch (_) {
      return null;
    }
  }

  static String _psSingleQuote(String value) =>
      "'${value.replaceAll("'", "''")}'";

  static Future<bool> applyUpdate(
    GitHubReleaseInfo info,
    String appName, {
    Future<void> Function()? onBeforeRestart,
    void Function(String message)? onError,
  }) async {
    if (Platform.isWindows && info.windowsZipUrl != null) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final assetUri = Uri.parse(info.windowsZipUrl!);
        final assetName = assetUri.pathSegments.isNotEmpty
            ? assetUri.pathSegments.last
            : '${appName}_update.zip';
        final req = await client.getUrl(assetUri);
        req.headers.set(HttpHeaders.userAgentHeader, '$appName-Updater/1.1');
        final resp = await req.close().timeout(const Duration(seconds: 90));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final tempDir = Directory.systemTemp.path;
          final zipPath =
              '$tempDir${Platform.pathSeparator}${appName}_update.zip';
          final extractDir =
              '$tempDir${Platform.pathSeparator}${appName}_update_dir';
          final file = File(zipPath);
          final sink = file.openWrite();
          try {
            await resp.forEach(sink.add);
            await sink.flush();
          } finally {
            await sink.close();
          }

          if (info.sha256SumsUrl != null) {
            final expected = await _fetchExpectedSha256(
              client,
              info.sha256SumsUrl!,
              assetName,
            );
            if (expected != null) {
              final actual = await _streamSha256File(zipPath);
              if (actual != expected) {
                try {
                  await file.delete();
                } catch (_) {}
                onError?.call(
                  'Update checksum mismatch for $assetName. Aborted for safety.',
                );
                return false;
              }
            }
          }

          final dirObj = Directory(extractDir);
          if (await dirObj.exists()) await dirObj.delete(recursive: true);

          final exRes = await Process.run('powershell', <String>[
            '-NoProfile',
            '-Command',
            'Expand-Archive -LiteralPath ${_psSingleQuote(zipPath)} '
                '-DestinationPath ${_psSingleQuote(extractDir)} -Force',
          ]);
          if (exRes.exitCode == 0) {
            final exePath = Platform.resolvedExecutable;
            final appDir = File(exePath).parent.path;
            final batPath =
                '$tempDir${Platform.pathSeparator}${appName}_self_update.bat';
            await File(batPath).writeAsString(
              '@echo off\r\n'
              'setlocal\r\n'
              'timeout /t 2 /nobreak > nul\r\n'
              'set "RETRIES=0"\r\n'
              ':retry\r\n'
              'xcopy /E /Y /Q "$extractDir\\*" "$appDir\\"\r\n'
              'if errorlevel 1 (\r\n'
              '  set /a RETRIES+=1\r\n'
              '  if %RETRIES% lss 4 (\r\n'
              '    timeout /t 1 /nobreak > nul\r\n'
              '    goto retry\r\n'
              '  )\r\n'
              ')\r\n'
              'rmdir /S /Q "$extractDir" 2>nul\r\n'
              'del /Q "$zipPath" 2>nul\r\n'
              'start "" "$exePath"\r\n'
              'del "%~f0"\r\n',
            );
            try {
              await onBeforeRestart?.call();
            } catch (_) {}
            await Process.start(
              batPath,
              <String>[],
              mode: ProcessStartMode.detached,
            );
            exit(0);
          }
          onError?.call('Could not extract update archive.');
        }
      } catch (_) {
        // Fallback to browser release page below
      } finally {
        client.close(force: true);
      }
    }

    final url = (Platform.isAndroid && info.androidApkUrl != null)
        ? info.androidApkUrl!
        : info.htmlUrl;
    if (Platform.isWindows) {
      try {
        await Process.start('cmd', <String>[
          '/c',
          'start',
          '',
          url,
        ], mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    return false;
  }
}

class AutoUpdateGate extends StatefulWidget {
  const AutoUpdateGate({
    super.key,
    required this.repoName,
    required this.currentVersion,
    required this.child,
    this.owner = 'alimul-avro',
    this.enabled = true,
    this.skippedVersion,
    this.onSkipVersion,
    this.onBeforeRestart,
  });

  final String owner;
  final String repoName;
  final String currentVersion;
  final Widget child;
  final bool enabled;
  final String? skippedVersion;
  final ValueChanged<String>? onSkipVersion;
  final Future<void> Function()? onBeforeRestart;

  @override
  State<AutoUpdateGate> createState() => _AutoUpdateGateState();
}

class _AutoUpdateGateState extends State<AutoUpdateGate> {
  GitHubReleaseInfo? _available;
  bool _updating = false;
  bool _dismissed = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    if (widget.enabled && !Platform.environment.containsKey('FLUTTER_TEST')) {
      Future<void>.delayed(const Duration(seconds: 4), _runCheck);
    }
  }

  @override
  void didUpdateWidget(covariant AutoUpdateGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _available != null) {
      setState(() => _available = null);
    }
    if (widget.skippedVersion != oldWidget.skippedVersion &&
        _available != null &&
        widget.skippedVersion == _available!.tagName) {
      setState(() => _available = null);
    }
  }

  Future<void> _runCheck() async {
    if (!widget.enabled) return;
    final info = await GitHubUpdateService.fetchLatest(
      owner: widget.owner,
      repo: widget.repoName,
      currentVersion: widget.currentVersion,
    );
    if (!mounted || info == null || _dismissed) return;
    if (widget.skippedVersion != null &&
        widget.skippedVersion == info.tagName) {
      return;
    }
    setState(() {
      _available = info;
      _statusError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final info = _available;
    return Stack(
      children: <Widget>[
        widget.child,
        if (info != null && !_dismissed)
          Positioned(
            right: 16,
            bottom: 16,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              color: Theme.of(context).colorScheme.surface,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 400),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary
                        .withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.system_update_alt_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${widget.repoName} ${info.tagName} Available',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _statusError ??
                                    (_updating
                                        ? 'Verifying & installing...'
                                        : 'A new GitHub release is ready.'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (!_updating) ...<Widget>[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          if (widget.onSkipVersion != null)
                            TextButton(
                              onPressed: () {
                                widget.onSkipVersion!(info.tagName);
                                setState(() => _dismissed = true);
                              },
                              child: const Text('Skip'),
                            ),
                          TextButton(
                            onPressed: () => setState(() => _dismissed = true),
                            child: const Text('Later'),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            onPressed: () async {
                              setState(() {
                                _updating = true;
                                _statusError = null;
                              });
                              try {
                                final ok =
                                    await GitHubUpdateService.applyUpdate(
                                      info,
                                      widget.repoName,
                                      onBeforeRestart: widget.onBeforeRestart,
                                      onError: (msg) {
                                        if (mounted) {
                                          setState(() => _statusError = msg);
                                        }
                                      },
                                    );
                                if (!ok && mounted && _statusError == null) {
                                  setState(
                                    () => _statusError =
                                        'Download from: ${info.htmlUrl}',
                                  );
                                }
                              } finally {
                                if (mounted) setState(() => _updating = false);
                              }
                            },
                            child: const Text('Update'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
