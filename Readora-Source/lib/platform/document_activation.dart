import 'dart:async';

import 'package:flutter/services.dart';

/// Represents an external PDF activation coming from Windows command-line /
/// single-instance IPC or an Android `ACTION_VIEW` / `ACTION_SEND` intent.
class ActivatedDocument {
  const ActivatedDocument({
    required this.uriOrPath,
    this.displayName,
    this.isContentUri = false,
    this.persisted = false,
  });

  /// Filesystem path on Windows, or `content://` / `file://` URI string on Android.
  final String uriOrPath;
  final String? displayName;
  final bool isContentUri;
  final bool persisted;

  @override
  bool operator ==(Object other) =>
      other is ActivatedDocument &&
      other.uriOrPath == uriOrPath &&
      other.displayName == displayName &&
      other.isContentUri == isContentUri &&
      other.persisted == persisted;

  @override
  int get hashCode =>
      Object.hash(uriOrPath, displayName, isContentUri, persisted);
}

/// Parsed startup options from Windows command-line arguments.
class ParsedLaunchArgs {
  const ParsedLaunchArgs({required this.newWindow, required this.documents});

  /// True when launched with `--new-window` or `--window-mode` for native
  /// multi-window mode.
  final bool newWindow;

  /// Extracted PDF file paths in order of appearance.
  final List<ActivatedDocument> documents;
}

/// Pure parser for Windows CLI arguments and Android intent payloads.
abstract final class DocumentActivationParser {
  /// Parses command-line arguments passed to `main(List<String> args)`.
  ///
  /// Handles:
  /// * `--new-window` / `--window-mode` flags
  /// * `--open <path>` explicit path flag
  /// * Positional local paths, paths with spaces/Unicode, UNC paths
  ///   (`\\server\share\book.pdf`), and `file:///` URIs
  /// * Ignores Flutter engine / diagnostic flags (`--enable-...`, etc.)
  static ParsedLaunchArgs parseWindowsArgs(List<String> args) {
    var newWindow = false;
    final docs = <ActivatedDocument>[];
    final seen = <String>{};

    void addCandidate(String raw) {
      var trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
          (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
        trimmed = trimmed.substring(1, trimmed.length - 1).trim();
      }
      if (trimmed.isEmpty) return;

      String normalized = trimmed;
      if (trimmed.toLowerCase().startsWith('file://')) {
        final uri = Uri.tryParse(trimmed);
        if (uri != null) {
          try {
            normalized = uri.toFilePath(windows: true);
          } catch (_) {
            normalized = trimmed;
          }
        }
      }
      if (seen.add(normalized.toLowerCase())) {
        docs.add(ActivatedDocument(uriOrPath: normalized));
      }
    }

    for (var i = 0; i < args.length; i++) {
      final arg = args[i].trim();
      if (arg.isEmpty) continue;
      if (arg == '--new-window' || arg == '--window-mode') {
        newWindow = true;
        continue;
      }
      if (arg == '--open' && i + 1 < args.length) {
        addCandidate(args[++i]);
        continue;
      }
      if (arg.startsWith('--open=')) {
        addCandidate(arg.substring('--open='.length));
        continue;
      }
      if (arg.startsWith('-')) {
        // Ignore unknown engine or runner flags.
        continue;
      }
      addCandidate(arg);
    }

    return ParsedLaunchArgs(
      newWindow: newWindow,
      documents: List<ActivatedDocument>.unmodifiable(docs),
    );
  }

  /// Parses an incoming payload delivered over `app.readora/activation`.
  static List<ActivatedDocument> parsePlatformPayload(Object? raw) {
    if (raw is! List) return const [];
    final docs = <ActivatedDocument>[];
    for (final entry in raw) {
      if (entry is String && entry.trim().isNotEmpty) {
        final trimmed = entry.trim();
        docs.add(
          ActivatedDocument(
            uriOrPath: trimmed,
            isContentUri: trimmed.startsWith('content://'),
          ),
        );
      } else if (entry is Map) {
        final uri = (entry['uri'] ?? entry['path']) as String?;
        if (uri == null || uri.trim().isEmpty) continue;
        final trimmed = uri.trim();
        docs.add(
          ActivatedDocument(
            uriOrPath: trimmed,
            displayName: entry['name'] as String?,
            isContentUri:
                entry['isContentUri'] == true ||
                trimmed.startsWith('content://'),
            persisted: entry['persisted'] == true,
          ),
        );
      }
    }
    return List<ActivatedDocument>.unmodifiable(docs);
  }
}

/// Bridges native OS document-opening events (Windows warm-start `WM_COPYDATA`
/// and Android cold/warm `ACTION_VIEW` / `ACTION_SEND` intents) into Flutter.
class DocumentActivationService {
  DocumentActivationService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'app.readora/activation';

  final MethodChannel _channel;
  final StreamController<List<ActivatedDocument>> _controller =
      StreamController<List<ActivatedDocument>>.broadcast();
  bool _listening = false;

  /// Stream of warm-start document activations arriving while the app runs.
  Stream<List<ActivatedDocument>> get onDocumentsOpened => _controller.stream;

  /// Starts listening for native warm-start activation calls and fetches any
  /// pending cold-start documents queued by the native host (e.g., Android).
  Future<List<ActivatedDocument>> startAndConsumeInitial() async {
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onDocumentsOpened') {
          final docs = DocumentActivationParser.parsePlatformPayload(
            call.arguments,
          );
          if (docs.isNotEmpty && !_controller.isClosed) {
            _controller.add(docs);
          }
        }
      });
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'consumeInitialDocuments',
      );
      return DocumentActivationParser.parsePlatformPayload(raw);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<void> dispose() async {
    if (_listening) {
      _channel.setMethodCallHandler(null);
      _listening = false;
    }
    await _controller.close();
  }
}
