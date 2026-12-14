import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/outline_edit.dart';
import 'package:readora/main.dart';
import 'package:readora/platform/document_activation.dart';

/// Runs on a real Windows desktop or Android device:
///   flutter test integration_test
///
/// The first test is a launch smoke test; it does not exercise native file
/// pickers or PDF rendering. The second test uses the real PDFium engine to
/// verify that a bookmark destination edit is visible to an independent reader.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Readora starts and shows the library shell', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: ReadoraApp(
          initialLaunch: ParsedLaunchArgs(newWindow: true, documents: []),
        ),
      ),
    );
    // The library loads from SQLite asynchronously; avoid pumpAndSettle so a
    // pending first-run database or spinner cannot hang the test.
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('Readora'), findsWidgets);
    expect(find.text('Library'), findsOneWidget);
  });

  testWidgets('PDFium sees the edited bookmark destination', (tester) async {
    final fixture = _fixture();
    expect(
      fixture,
      isNotNull,
      reason:
          'test/fixtures/sample.pdf must be reachable from '
          '${Directory.current.path}',
    );
    await pdfrxFlutterInitialize();
    final original = fixture!.readAsBytesSync();
    final result = applyOutlineEdit(
      OutlineEditRequest(
        action: 'destination',
        bytes: original,
        path: const [0],
        pageIndex: 1,
      ),
    );
    expect(result.title, 'Existing Chapter');
    expect(result.destinationPageIndex, 1);

    final document = await PdfDocument.openData(result.bytes);
    final outline = await document.loadOutline();
    expect(document.pages.length, 2);
    expect(outline.single.title, 'Existing Chapter');
    expect(
      outline.single.dest?.pageNumber,
      2,
      reason: 'PDFium/pdfrx report one-based page numbers',
    );
    expect(outline.single.children.single.title, 'Existing Section');
    expect(
      outline.single.children.single.dest?.pageNumber,
      2,
      reason: 'the child bookmark was left on page 2 (one-based)',
    );
    await document.dispose();
  });
}

/// Walks up from the current directory so the test works regardless of the
/// working directory the desktop runner starts in.
File? _fixture() {
  var directory = Directory.current;
  final separator = Platform.pathSeparator;
  for (var depth = 0; depth < 6; depth++) {
    final file = File(
      '${directory.path}${separator}test${separator}fixtures${separator}sample.pdf',
    );
    if (file.existsSync()) return file;
    directory = directory.parent;
  }
  return null;
}
