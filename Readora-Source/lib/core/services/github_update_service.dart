import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

class GitHubReleaseInfo {
  const GitHubReleaseInfo({
    required this.tagName,
    required this.htmlUrl,
    this.windowsZipUrl,
    this.androidApkUrl,
  });

  final String tagName;
  final String htmlUrl;
  final String? windowsZipUrl;
  final String? androidApkUrl;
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

  static Future<GitHubReleaseInfo?> fetchLatest({
    required String owner,
    required String repo,
    required String currentVersion,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.https('api.github.com', '/repos/$owner/$repo/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, '$repo-Updater/1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;

      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;

      final tag = (decoded['tag_name'] ?? '').toString();
      if (tag.isEmpty || !isNewerVersion(tag, currentVersion)) return null;

      final htmlUrl = (decoded['html_url'] ?? 'https://github.com/$owner/$repo/releases/latest').toString();
      String? winUrl;
      String? zipFallback;
      String? apkUrl;
      final assets = decoded['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is Map<String, dynamic>) {
            final name = (item['name'] ?? '').toString().toLowerCase();
            final dl = (item['browser_download_url'] ?? '').toString();
            if (dl.isEmpty) continue;
            if (name.endsWith('.zip')) {
              // A self update on Windows may only use a Windows zip. Any
              // other zip is remembered but used only as a last resort.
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
      return GitHubReleaseInfo(
        tagName: tag,
        htmlUrl: htmlUrl,
        windowsZipUrl: winUrl ?? zipFallback,
        androidApkUrl: apkUrl,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> applyUpdate(GitHubReleaseInfo info, String appName) async {
    if (Platform.isWindows && info.windowsZipUrl != null) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await client.getUrl(Uri.parse(info.windowsZipUrl!));
        req.headers.set(HttpHeaders.userAgentHeader, '$appName-Updater/1.0');
        final resp = await req.close().timeout(const Duration(seconds: 60));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final tempDir = Directory.systemTemp.path;
          final zipPath = '$tempDir${Platform.pathSeparator}${appName}_update.zip';
          final extractDir = '$tempDir${Platform.pathSeparator}${appName}_update_dir';
          final file = File(zipPath);
          final sink = file.openWrite();
          try {
            await resp.forEach(sink.add);
            await sink.flush();
          } finally {
            await sink.close();
          }

          final dirObj = Directory(extractDir);
          if (await dirObj.exists()) await dirObj.delete(recursive: true);

          final exRes = await Process.run('powershell', <String>[
            '-NoProfile',
            '-Command',
            'Expand-Archive -LiteralPath "$zipPath" -DestinationPath "$extractDir" -Force',
          ]);
          if (exRes.exitCode == 0) {
            final exePath = Platform.resolvedExecutable;
            final appDir = File(exePath).parent.path;
            final batPath = '$tempDir${Platform.pathSeparator}${appName}_self_update.bat';
            await File(batPath).writeAsString(
              '@echo off\r\n'
              'ping 127.0.0.1 -n 3 > nul\r\n'
              'xcopy /E /Y /Q "$extractDir\\*" "$appDir\\"\r\n'
              'start "" "$exePath"\r\n'
              'del "%~f0"\r\n',
            );
            await Process.start(batPath, <String>[], mode: ProcessStartMode.detached);
            exit(0);
          }
        }
      } catch (_) {
        // Fallback to browser release page below
      } finally {
        client.close(force: true);
      }
    }

    final url = (Platform.isAndroid && info.androidApkUrl != null) ? info.androidApkUrl! : info.htmlUrl;
    if (Platform.isWindows) {
      try {
        await Process.start('cmd', <String>['/c', 'start', '', url],
            mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    // An Android app may not run the `am` shell tool, and opening a link
    // needs the url_launcher plugin, which this app does not use. The caller
    // shows the release page address when this returns false.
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
  });

  final String owner;
  final String repoName;
  final String currentVersion;
  final Widget child;

  @override
  State<AutoUpdateGate> createState() => _AutoUpdateGateState();
}

class _AutoUpdateGateState extends State<AutoUpdateGate> {
  GitHubReleaseInfo? _available;
  bool _updating = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      Future<void>.delayed(const Duration(seconds: 4), _runCheck);
    }
  }

  Future<void> _runCheck() async {
    final info = await GitHubUpdateService.fetchLatest(
      owner: widget.owner,
      repo: widget.repoName,
      currentVersion: widget.currentVersion,
    );
    if (!mounted || info == null || _dismissed) return;
    setState(() => _available = info);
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
                constraints: const BoxConstraints(maxWidth: 360),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.system_update_alt_rounded, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${widget.repoName} ${info.tagName} Available',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _updating ? 'Downloading & installing...' : 'A new GitHub release is ready.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!_updating) ...<Widget>[
                      TextButton(
                        onPressed: () => setState(() => _dismissed = true),
                        child: const Text('Later'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          setState(() => _updating = true);
                          try {
                            await GitHubUpdateService.applyUpdate(info, widget.repoName);
                          } finally {
                            if (mounted) setState(() => _updating = false);
                          }
                        },
                        child: const Text('Update'),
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
