import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_destinations.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/safe_copy.dart';
import 'package:readora/bookmarks/safe_save.dart';
import 'package:readora/explorer/explorer_service.dart';
import 'package:readora/notifications/notification_capsule.dart';
import 'package:readora/notifications/notification_center.dart';
import 'package:readora/platform/document_activation.dart';
import 'package:readora/reader/reading_filters.dart';
import 'package:readora/reader/reading_toolbar.dart';
import 'package:readora/reader/view_mode.dart';
import 'package:readora/storage/reader_database.dart';
import 'package:readora/ui/brand.dart';
import 'package:readora/ui/liquid_glass.dart';
import 'package:readora/workspace/document_session.dart';
import 'package:readora/workspace/tab_bar.dart';
import 'package:readora/workspace/workspace_layout.dart';

Uint8List _sampleMultiPagePdf() {
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  void obj(int n, String body) {
    offsets.add(buffer.length);
    buffer.write('$n 0 obj\n$body\nendobj\n');
  }

  obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  obj(2, '<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] >>');
  for (var i = 0; i < 3; i++) {
    obj(
      3 + i,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
    );
  }
  final xref = buffer.length;
  buffer.write('xref\n0 6\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write('trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  final base = Uint8List.fromList(ascii.encode(buffer.toString()));
  final doc = PdfDocument.open(base);
  final editor = PdfEditor(doc);
  editor.addOutlineItem('Chapter 1', pageIndex: 0);
  editor.addOutlineItem('Chapter 2', pageIndex: 1);
  return editor.save();
}

void main() {
  group('Stage 1 — DocumentActivationParser (Windows & Android)', () {
    test('parses single, multiple, spaces, Unicode, UNC, and file:// args', () {
      final parsed = DocumentActivationParser.parseWindowsArgs([
        '--enable-dart-profiling',
        '"C:\\My Books\\Übung 1.pdf"',
        '--open',
        r'\\nas\library\বাংলা.pdf',
        'file:///D:/Docs/Report%20Final.pdf',
        '--new-window',
      ]);
      expect(parsed.newWindow, isTrue);
      expect(parsed.documents.map((d) => d.uriOrPath), [
        r'C:\My Books\Übung 1.pdf',
        r'\\nas\library\বাংলা.pdf',
        r'D:\Docs\Report Final.pdf',
      ]);
    });

    test('parses Android content URI and string payloads cleanly', () {
      final docs = DocumentActivationParser.parsePlatformPayload([
        {
          'uri': 'content://com.android.providers.downloads/document/42',
          'name': 'Guide.pdf',
          'isContentUri': true,
          'persisted': true,
        },
        r'D:\Books\Alpha.pdf',
      ]);
      expect(docs, hasLength(2));
      expect(docs[0].isContentUri, isTrue);
      expect(docs[0].displayName, 'Guide.pdf');
      expect(docs[0].persisted, isTrue);
      expect(docs[1].isContentUri, isFalse);
      expect(docs[1].uriOrPath, r'D:\Books\Alpha.pdf');
    });
  });

  group('Stage 2 — Existing-file safe save round-trip', () {
    test('replaces writable PDF in place with moved & retargeted bookmarks and preserves backup', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'readora_save_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final pdfFile = File('${tempDir.path}${Platform.pathSeparator}book.pdf');
      final initialBytes = _sampleMultiPagePdf();
      await pdfFile.writeAsBytes(initialBytes, flush: true);

      const saver = SafePdfSave();
      final originalDigest = await saver.digestFile(pdfFile.path);

      // Reorder Chapter 2 before Chapter 1 AND change Chapter 2 destination to page 3 (idx 2)
      final candidate = await persistOutlineChangesInIsolate(
        BatchOutlinePersistRequest(
          bytes: initialBytes,
          moves: const [
            OutlineMoveStep(
              sourcePath: [1],
              targetParentPath: null,
              targetIndex: 0,
            ),
          ],
          destinationEdits: const [
            (path: [0], pageIndex: 2),
          ],
        ),
      );

      final result = await saver.replace(
        path: pdfFile.path,
        expectedSourceDigest: originalDigest,
        candidate: candidate,
        backupDirectory: '${tempDir.path}${Platform.pathSeparator}Backups',
      );

      expect(await File(result.backupPath).exists(), isTrue);
      final reopened = PdfDocument.open(await pdfFile.readAsBytes());
      expect(reopened.pageCount, 3);
      final items = PdfOutline.of(reopened).items;
      expect(items.map((e) => e.title), ['Chapter 2', 'Chapter 1']);
      expect(items[0].destination?.pageIndex, 2);
      expect(items[1].destination?.pageIndex, 0);
    });
  });

  group('Stage 5 — Mini Explorer history & directory listing', () {
    test('tracks independent back/forward navigation and lists only folders and PDFs', () async {
      final history = ExplorerHistory();
      const locA = ExplorerLocation(label: 'A', pathOrUri: '/a');
      const locB = ExplorerLocation(label: 'B', pathOrUri: '/a/b');
      const locC = ExplorerLocation(label: 'C', pathOrUri: '/a/c');
      history.visit(locA);
      history.visit(locB);
      expect(history.canGoBack, isTrue);
      expect(history.back(), locA);
      expect(history.canGoForward, isTrue);
      history.visit(locC);
      expect(history.canGoForward, isFalse);
      expect(history.current, locC);

      final tempDir = await Directory.systemTemp.createTemp(
        'readora_explorer_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));
      await Directory('${tempDir.path}${Platform.pathSeparator}Sub').create();
      await File('${tempDir.path}${Platform.pathSeparator}Alpha.pdf')
          .writeAsBytes([1, 2, 3]);
      await File('${tempDir.path}${Platform.pathSeparator}notes.txt')
          .writeAsString('ignore me');

      const service = ExplorerService();
      final entries = await service.list(
        ExplorerLocation(label: 'Root', pathOrUri: tempDir.path),
      );
      expect(entries.map((e) => e.name), ['Sub', 'Alpha.pdf']);
      expect(entries[0].isDirectory, isTrue);
      expect(entries[1].isDirectory, isFalse);
      expect(entries[1].sizeBytes, 3);
    });

    test('supports A -> B -> C -> D back/forward, branch invalidation, scroll offsets, and JSON persistence', () {
      final history = ExplorerHistory();
      const locA = ExplorerLocation(label: 'A', pathOrUri: r'C:\Docs\A');
      const locB = ExplorerLocation(label: 'B', pathOrUri: r'C:\Docs\A\B');
      const locC = ExplorerLocation(label: 'C', pathOrUri: r'C:\Docs\A\B\C');
      const locD = ExplorerLocation(label: 'D', pathOrUri: r'C:\Docs\A\B\C\D');
      const locE = ExplorerLocation(label: 'E', pathOrUri: r'C:\Docs\E');

      history.visit(locA);
      history.visit(locB);
      history.visit(locC);
      history.visit(locD);
      history.saveScrollOffset(locB, 142.5);

      expect(history.current, locD);
      expect(history.back(), locC);
      expect(history.back(), locB);
      expect(history.back(), locA);
      expect(history.canGoBack, isFalse);

      expect(history.forward(), locB);
      expect(history.forward(), locC);
      expect(history.forward(), locD);
      expect(history.canGoForward, isFalse);

      // Encode and restore into a brand new ExplorerHistory instance
      final encoded = history.encode();
      final restored = ExplorerHistory();
      expect(restored.restoreFromEncoded(encoded), isTrue);
      expect(restored.current, locD);
      expect(restored.scrollOffsetFor(locB), 142.5);
      expect(restored.back(), locC);
      expect(restored.back(), locB);

      // Navigating to a new folder E after going back invalidates C and D
      restored.visit(locE);
      expect(restored.current, locE);
      expect(restored.canGoForward, isFalse);
      expect(restored.back(), locB);
      expect(restored.back(), locA);
    });

    test('resolves parent directories for Android SAF subfolder trees and sorts entries accurately', () {
      const service = ExplorerService();
      final treeUri = Uri.parse(
        'content://com.android.externalstorage.documents/tree/primary%3A%40ABC%20Folder',
      );
      final nested = ExplorerLocation(
        label: 'PetSmart',
        pathOrUri: treeUri.toString(),
        androidTreeUri: treeUri,
        androidDocumentId: 'primary:@ABC Folder/Everything/PetSmart',
      );
      final parent1 = service.parentOf(nested);
      expect(parent1, isNotNull);
      expect(parent1!.label, 'Everything');
      expect(parent1.androidDocumentId, 'primary:@ABC Folder/Everything');

      final parent2 = service.parentOf(parent1);
      expect(parent2, isNotNull);
      expect(parent2!.androidDocumentId, 'primary:@ABC Folder');

      final parentRoot = service.parentOf(parent2);
      expect(parentRoot, isNull);

      // Verify sorting keeps folders first and respects size/date/name order
      final list = [
        ExplorerEntry(
          name: 'Small.pdf',
          pathOrUri: '/Small.pdf',
          isDirectory: false,
          sizeBytes: 100,
        ),
        ExplorerEntry(
          name: 'ZFolder',
          pathOrUri: '/ZFolder',
          isDirectory: true,
        ),
        ExplorerEntry(
          name: 'Large.pdf',
          pathOrUri: '/Large.pdf',
          isDirectory: false,
          sizeBytes: 9000,
        ),
      ];
      const ExplorerSortOrder(
        field: ExplorerSortField.size,
        ascending: false,
      ).sort(list);
      expect(list.map((e) => e.name), ['ZFolder', 'Large.pdf', 'Small.pdf']);
    });

    test('SafePdfCopy supports customFileName for Save As without touching original', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'readora_save_as_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final source = File('${tempDir.path}${Platform.pathSeparator}orig.pdf');
      final bytes = _sampleMultiPagePdf();
      await source.writeAsBytes(bytes, flush: true);
      const copier = SafePdfCopy();
      final sourceDigest = await copier.digestFile(source.path);

      final savedAs = await copier.write(
        sourcePath: source.path,
        expectedSourceDigest: sourceDigest,
        directory: tempDir.path,
        candidate: bytes,
        customFileName: 'My Custom Export.pdf',
      );
      expect(savedAs.path.endsWith('My Custom Export.pdf'), isTrue);
      expect(await copier.digestFile(source.path), sourceDigest);
    });
  });

  group('Stage 7 — Brightness & PDF Reading Filters', () {
    test('returns null filter for default mode and valid ColorFilter for every reading mode', () {
      const defaults = ReadingFilterSettings();
      expect(defaults.isDefault, isTrue);
      expect(defaults.buildColorFilter(), isNull);

      for (final mode in PdfReadingFilter.values) {
        final cfg = ReadingFilterSettings(brightness: 0.85, filter: mode);
        expect(cfg.isDefault, isFalse);
        expect(cfg.buildColorFilter(), isNotNull);
      }

      // Clamping guards
      final clamped = defaults.copyWith(brightness: 5.0);
      expect(clamped.brightness, ReadingFilterSettings.maxBrightness);
    });
  });

  group('Stage 8 — Dynamic Floating Notification Center & Capsule', () {
    test('prioritizes errors over info and maintains dismissible history', () {
      final center = NotificationCenter();
      addTearDown(center.dispose);

      center.notify(
        message: 'Save failed: file locked',
        kind: ReadoraNotificationKind.error,
      );
      center.notify(
        message: 'Opened folder',
        kind: ReadoraNotificationKind.info,
      );
      // Active error is never hidden behind routine info
      expect(center.active?.kind, ReadoraNotificationKind.error);
      expect(center.historyCount, 2);

      center.dismissActive();
      expect(center.active?.message, 'Opened folder');

      center.dismissActive();
      expect(center.active, isNull);

      center.clearHistory();
      expect(center.historyCount, 0);
    });

    testWidgets(
      'ReadoraNotificationCapsule renders, runs action, and dismisses',
      (tester) async {
        final center = NotificationCenter();
        addTearDown(center.dispose);
        var actionTriggered = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: Brand.light(),
            home: GlassScope(
              mode: GlassMode.solid,
              child: Scaffold(body: ReadoraNotificationCapsule(center: center)),
            ),
          ),
        );

        center.notify(
          message: 'Provider is read-only',
          kind: ReadoraNotificationKind.warning,
          actionLabel: 'Save As',
          onAction: () => actionTriggered = true,
        );
        await tester.pumpAndSettle();

        expect(find.text('Provider is read-only'), findsOneWidget);
        await tester.tap(find.text('Save As'));
        await tester.pumpAndSettle();

        expect(actionTriggered, isTrue);
        expect(center.active, isNull);
      },
    );
  });

  group('Stage 3 & 9 — DocumentTabBar & SQLite v5 Workspace Tabs', () {
    testWidgets(
      'DocumentTabBar renders independent sessions and handles select/close',
      (tester) async {
        final s1 = DocumentSession(id: 'file:///a.pdf', name: 'Alpha.pdf');
        final s2 = DocumentSession(
          id: 'file:///b.pdf',
          name: 'Beta.pdf',
          readOnly: true,
        );
        addTearDown(() {
          s1.dispose(releaseAndroidCache: false);
          s2.dispose(releaseAndroidCache: false);
        });
        int? selected;
        int? closed;

        await tester.pumpWidget(
          MaterialApp(
            theme: Brand.light(),
            home: GlassScope(
              mode: GlassMode.solid,
              child: Scaffold(
                body: SizedBox(
                  width: 640,
                  child: DocumentTabBar(
                    sessions: [s1, s2],
                    activeIndex: 0,
                    compact: false,
                    onSelect: (i) => selected = i,
                    onClose: (i) => closed = i,
                    onCloseOthers: (_) {},
                    onCloseAll: () {},
                    onReorder: (_, _) {},
                    onNewTab: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Alpha.pdf'), findsOneWidget);
        expect(find.text('Beta.pdf'), findsOneWidget);
        await tester.tap(find.text('Beta.pdf'));
        expect(selected, 1);
        await tester.tap(find.byIcon(Icons.close_rounded).first);
        expect(closed, 0);
      },
    );

    test('persists and restores ordered workspace tabs in SQLite v5', () async {
      final db = ReaderDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.saveWorkspaceTabs([
        (documentId: 'file:///one.pdf', name: 'One.pdf', isActive: false),
        (documentId: 'file:///two.pdf', name: 'Two.pdf', isActive: true),
      ]);

      final loaded = await db.loadWorkspaceTabs();
      expect(loaded, hasLength(2));
      expect(loaded[0].documentId, 'file:///one.pdf');
      expect(loaded[0].isActive, isFalse);
      expect(loaded[1].documentId, 'file:///two.pdf');
      expect(loaded[1].isActive, isTrue);
    });

    testWidgets(
      'Android compact portrait & vertical toolbar expose View History Back and Forward buttons',
      (tester) async {
        var backTapped = 0;
        var forwardTapped = 0;

        Widget buildToolbar({
          required bool wide,
          required ToolbarDock dock,
          required bool canGoBack,
          required bool canGoForward,
        }) {
          return MaterialApp(
            theme: Brand.dark(),
            home: GlassScope(
              mode: GlassMode.solid,
              child: Scaffold(
                body: Center(
                  child: UnifiedReadingToolbar(
                    wide: wide,
                    dock: dock,
                    documentName: 'Sample.pdf',
                    page: 25,
                    pageCount: 100,
                    zoomPercent: 100,
                    canGoBack: canGoBack,
                    canGoForward: canGoForward,
                    hasStagedBookmarkEdits: false,
                    currentPageBookmarked: false,
                    panelVisible: false,
                    searchVisible: false,
                    markupActive: false,
                    hasMarkupShapes: false,
                    immersive: false,
                    busy: false,
                    viewMode: ReaderViewMode.fitWidth,
                    singlePage: false,
                    rotationQuarterTurns: 0,
                    glassMode: GlassMode.solid,
                    isDarkTheme: true,
                    toolbarAutoHideEnabled: false,
                    bookmarkAutoHideEnabled: false,
                    onBack: () => backTapped++,
                    onForward: () => forwardTapped++,
                    onPreviousPage: () {},
                    onNextPage: () {},
                    onJumpToPage: () {},
                    onZoomOut: () {},
                    onZoomIn: () {},
                    onResetZoom: () {},
                    onSetViewMode: (_) {},
                    onToggleSinglePage: () {},
                    onRotateCw: () {},
                    onRotateCcw: () {},
                    onResetRotation: () {},
                    onToggleBookmarkCurrentPage: () {},
                    onToggleBookmarkPanel: () {},
                    onToggleSearch: () {},
                    onToggleMarkup: () {},
                    onExportMarkupPdf: () {},
                    onSaveAction: (_) {},
                    onToggleImmersive: () {},
                    onToggleTheme: () {},
                    onToggleGlass: () {},
                    onOpenToolbarAutoHideSettings: () {},
                    onOpenBookmarkAutoHideSettings: () {},
                    onSetToolbarDock: (_) {},
                    onCollapseToBubble: () {},
                    onHideToolbar: () {},
                    onDragStart: () {},
                    onDragUpdate: (_) {},
                    onDragEnd: () {},
                    onOpenSettings: () {},
                    onShowAbout: () {},
                    onCloseDocument: () {},
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(
          buildToolbar(
            wide: false,
            dock: ToolbarDock.top,
            canGoBack: true,
            canGoForward: false,
          ),
        );
        expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
        expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pump();
        expect(backTapped, 1);

        await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
        await tester.pump();
        expect(forwardTapped, 0);

        await tester.pumpWidget(
          buildToolbar(
            wide: false,
            dock: ToolbarDock.left,
            canGoBack: true,
            canGoForward: true,
          ),
        );
        expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
        expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
        await tester.pump();
        expect(forwardTapped, 1);
      },
    );
  });
}
