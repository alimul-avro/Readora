import 'dart:async';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import '../bookmarks/android_documents.dart';
import '../bookmarks/bookmark_move_engine.dart';
import '../markup/markup_controller.dart';
import '../navigation/reading_history.dart';
import '../reader/bookmark_tree_state.dart';
import '../reader/view_mode.dart';

/// Multi-document workspace behavior selectable in Settings.
enum WorkspaceMode {
  tabs('Tab Mode', 'Open multiple PDFs as tabs inside one Readora window.'),
  windows(
    'Window Mode',
    'Open each PDF in its own separate native Windows window.',
  );

  const WorkspaceMode(this.label, this.description);

  final String label;
  final String description;

  static WorkspaceMode fromName(String? raw) {
    for (final value in WorkspaceMode.values) {
      if (value.name == raw) return value;
    }
    return WorkspaceMode.tabs;
  }
}

/// Explicit persistence/save lifecycle status for an open [DocumentSession].
enum DocumentSaveState {
  saved,
  unsaved,
  saving,
  failed,
  readOnly,
  externallyModified,
}

/// Structural undo/redo snapshot owned by a [DocumentSession].
class BookmarkHistoryEntry {
  const BookmarkHistoryEntry({
    required this.tree,
    required this.pendingMoves,
    required this.pendingDestinationEdits,
    required this.bookmarkOverrides,
  });

  final List<BookmarkMoveNode<PdfOutlineNode>> tree;
  final List<OutlineMoveStep> pendingMoves;
  final Map<String, ({List<int> path, int page, String title})>
  pendingDestinationEdits;
  final Map<String, int> bookmarkOverrides;
}

/// Completely independent per-document session holding its own PDF controller,
/// search controller, reading history, markup state, bookmark edits, and save
/// lifecycle so multiple open PDFs never share mutable state.
class DocumentSession {
  DocumentSession({
    required this.id,
    required this.name,
    this.localPath,
    this.sourceUri,
    this.sourceDigest,
    this.bytes,
    this.fileSizeBytes,
    this.readOnly = false,
    this.viewMode = ReaderViewMode.fitWidth,
    this.singlePage = false,
    this.rotationQuarterTurns = 0,
    this.savedBookmarkTreeState,
    ReadingHistory? history,
    Map<String, int>? bookmarkOverrides,
    this.pendingRestore,
    this.openDurationMs = 0,
  }) : controller = PdfViewerController(),
       history = history ?? ReadingHistory(),
       bookmarkOverrides = Map<String, int>.of(
         bookmarkOverrides ?? const <String, int>{},
       ),
       openedAt = DateTime.now(),
       lastActiveAt = DateTime.now() {
    searcher = PdfTextSearcher(controller);
    markupController = MarkupController();
    saveState = readOnly ? DocumentSaveState.readOnly : DocumentSaveState.saved;
  }

  /// Canonical stable identifier (`file:///...` on Windows, `content://...` on Android).
  String id;
  String name;
  String? localPath;
  Uri? sourceUri;
  String? sourceDigest;
  Uint8List? bytes;
  Uint8List? stagedBytes;
  int? fileSizeBytes;
  int openDurationMs;

  final PdfViewerController controller;
  late final PdfTextSearcher searcher;
  final ReadingHistory history;
  late final MarkupController markupController;

  int page = 1;
  int count = 0;
  int revision = 0;
  int zoomPercent = 100;
  ReaderViewMode viewMode;
  bool singlePage;
  int rotationQuarterTurns;
  bool openingViewer = true;
  bool viewerDetachedForSave = false;
  ReadingDestination? pendingRestore;

  List<PdfOutlineNode> outline = <PdfOutlineNode>[];
  List<BookmarkMoveNode<PdfOutlineNode>> bookmarkTree = const [];
  final List<OutlineMoveStep> pendingOutlineMoves = <OutlineMoveStep>[];
  final List<BookmarkHistoryEntry> bookmarkUndoStack = <BookmarkHistoryEntry>[];
  final List<BookmarkHistoryEntry> bookmarkRedoStack = <BookmarkHistoryEntry>[];
  Map<String, int> bookmarkOverrides;
  final Map<String, ({List<int> path, int page, String title})>
  pendingDestinationEdits =
      <String, ({List<int> path, int page, String title})>{};
  BookmarkTreeState? savedBookmarkTreeState;
  Set<String> selectedBookmarkIds = const <String>{};
  List<String> cutBookmarkIds = const <String>[];

  bool readOnly;
  DocumentSaveState saveState = DocumentSaveState.saved;
  String? lastSaveError;
  final DateTime openedAt;
  DateTime lastActiveAt;

  bool get hasPendingBookmarkEdits =>
      stagedBytes != null ||
      pendingDestinationEdits.isNotEmpty ||
      pendingOutlineMoves.isNotEmpty;

  void syncSaveState() {
    if (saveState == DocumentSaveState.saving) return;
    if (hasPendingBookmarkEdits) {
      saveState = DocumentSaveState.unsaved;
    } else if (readOnly) {
      saveState = DocumentSaveState.readOnly;
    } else {
      saveState = DocumentSaveState.saved;
    }
  }

  void clearPendingOutlineReorg() {
    bookmarkTree = const [];
    pendingOutlineMoves.clear();
    bookmarkUndoStack.clear();
    bookmarkRedoStack.clear();
    selectedBookmarkIds = const <String>{};
    cutBookmarkIds = const <String>[];
  }

  /// Captures the exact visible viewport destination before switching tabs or
  /// detaching the viewer so inactive tabs can release native PDFium caches
  /// without losing the user's exact scroll/zoom position.
  ReadingDestination captureDestination() {
    if (!controller.isReady) {
      return pendingRestore ??
          ReadingDestination(page: page < 1 ? 1 : page, x: 0, y: 0, zoom: 1);
    }
    final rect = controller.visibleRect;
    return ReadingDestination(
      page: controller.pageNumber ?? page,
      x: rect.left,
      y: rect.top,
      zoom: controller.currentZoom,
    );
  }

  /// Disposes session controllers and releases Android staged cache files.
  void dispose({bool releaseAndroidCache = true}) {
    searcher.dispose();
    markupController.dispose();
    if (releaseAndroidCache && sourceUri != null && localPath != null) {
      unawaited(const AndroidDocuments().release(localPath!));
    }
  }
}
