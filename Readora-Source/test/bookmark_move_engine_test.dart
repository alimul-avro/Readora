import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_destinations.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_writer.dart';

BookmarkMoveNode<int> _n(
  String id,
  String title,
  int page, [
  List<BookmarkMoveNode<int>> children = const [],
]) => BookmarkMoveNode<int>(
  id: id,
  title: title,
  payload: page,
  children: children,
);

List<String> _dump<T>(List<BookmarkMoveNode<T>> roots, [int depth = 0]) {
  final lines = <String>[];
  final pad = '  ' * depth;
  for (final node in roots) {
    lines.add('$pad${node.id}:${node.title}@${node.payload}');
    lines.addAll(_dump(node.children, depth + 1));
  }
  return lines;
}

Uint8List _buildMultiPagePdfWithOutline(int pageCount) {
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  void object(int n, String body) {
    offsets.add(buffer.length);
    buffer.write('$n 0 obj\n$body\nendobj\n');
  }

  final kids = [for (var i = 0; i < pageCount; i++) '${3 + i} 0 R'].join(' ');
  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  object(2, '<< /Type /Pages /Count $pageCount /Kids [$kids] >>');
  for (var i = 0; i < pageCount; i++) {
    object(
      3 + i,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
    );
  }
  final totalObjs = 3 + pageCount;
  final xref = buffer.length;
  buffer.write('xref\n0 $totalObjs\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size $totalObjs /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  final base = Uint8List.fromList(ascii.encode(buffer.toString()));
  final reopened = PdfDocument.open(base);
  final editor = PdfEditor(reopened);
  final chA = editor.addOutlineItem('Chapter A', pageIndex: 0);
  final secA1 = editor.addOutlineItem('Section A1', pageIndex: 1, parent: chA);
  editor.addOutlineItem('Topic A1.1', pageIndex: 2, parent: secA1);
  editor.addOutlineItem('Section A2', pageIndex: 3, parent: chA);
  final chB = editor.addOutlineItem('Chapter B', pageIndex: 4);
  editor.addOutlineItem('Section B1', pageIndex: 5, parent: chB);
  editor.addOutlineItem('Chapter C', pageIndex: 6);
  return editor.save();
}

void main() {
  group('BookmarkMoveEngine — basic reordering (Scenario A)', () {
    test(
      'moves top-level bookmark before another (Chapter C above Chapter A)',
      () {
        final roots = [
          _n('a', 'Chapter A', 1),
          _n('b', 'Chapter B', 2),
          _n('c', 'Chapter C', 3),
        ];
        final res = BookmarkMoveEngine.moveBefore(roots, 'c', 'a');
        expect(res.roots.map((n) => n.id), ['c', 'a', 'b']);
        expect(res.roots.map((n) => n.payload), [3, 1, 2]);
        // Original tree is untouched (immutable)
        expect(roots.map((n) => n.id), ['a', 'b', 'c']);
      },
    );

    test('moves top-level bookmark after another (first to last & middle)', () {
      final roots = [
        _n('a', 'Chapter A', 1),
        _n('b', 'Chapter B', 2),
        _n('c', 'Chapter C', 3),
      ];
      final toMiddle = BookmarkMoveEngine.moveAfter(roots, 'a', 'b');
      expect(toMiddle.roots.map((n) => n.id), ['b', 'a', 'c']);

      final toLast = BookmarkMoveEngine.moveAfter(roots, 'a', 'c');
      expect(toLast.roots.map((n) => n.id), ['b', 'c', 'a']);

      final lastToFirst = BookmarkMoveEngine.moveBefore(roots, 'c', 'a');
      expect(lastToFirst.roots.map((n) => n.id), ['c', 'a', 'b']);
    });

    test('recalculates same-parent sibling indexes accurately', () {
      final roots = [
        _n('p', 'Parent', 1, [
          _n('s1', 'S1', 2),
          _n('s2', 'S2', 3),
          _n('s3', 'S3', 4),
          _n('s4', 'S4', 5),
        ]),
      ];
      final down = BookmarkMoveEngine.moveAfter(roots, 's1', 's3');
      expect(down.roots.single.children.map((n) => n.id), [
        's2',
        's3',
        's1',
        's4',
      ]);
      expect(down.steps.single.targetIndex, 2);

      final up = BookmarkMoveEngine.moveBefore(roots, 's4', 's2');
      expect(up.roots.single.children.map((n) => n.id), [
        's1',
        's4',
        's2',
        's3',
      ]);
      expect(up.steps.single.targetIndex, 1);
    });
  });

  group('BookmarkMoveEngine — nesting, unnesting & deep hierarchies (Scenarios B, C, D, E)', () {
    test(
      'Scenario B: nests top-level bookmark under another top-level bookmark',
      () {
        final roots = [
          _n('a', 'Chapter A', 1),
          _n('b', 'Chapter B', 2),
          _n('c', 'Chapter C', 3),
        ];
        final res = BookmarkMoveEngine.moveInto(roots, 'b', 'a');
        expect(_dump(res.roots), [
          'a:Chapter A@1',
          '  b:Chapter B@2',
          'c:Chapter C@3',
        ]);
        expect(res.autoExpandParentId, 'a');
      },
    );

    test('Scenario C: moves nested bookmark under another parent with existing children', () {
      final roots = [
        _n('a', 'Chapter A', 1, [
          _n('a1', 'Section A1', 2),
          _n('a2', 'Section A2', 3),
        ]),
        _n('b', 'Chapter B', 4, [_n('b1', 'Section B1', 5)]),
      ];
      final res = BookmarkMoveEngine.moveInto(roots, 'a2', 'b');
      expect(_dump(res.roots), [
        'a:Chapter A@1',
        '  a1:Section A1@2',
        'b:Chapter B@4',
        '  b1:Section B1@5',
        '  a2:Section A2@3',
      ]);
    });

    test('Scenario D: moves nested bookmark out to root level', () {
      final roots = [
        _n('a', 'Chapter A', 1, [_n('a1', 'Section A1', 2)]),
        _n('b', 'Chapter B', 4),
      ];
      final res = BookmarkMoveEngine.moveAfter(roots, 'a1', 'b');
      expect(_dump(res.roots), [
        'a:Chapter A@1',
        'b:Chapter B@4',
        'a1:Section A1@2',
      ]);

      final viaRootHelper = BookmarkMoveEngine.moveToTopLevel(roots, 'a1');
      expect(_dump(viaRootHelper.roots), [
        'a:Chapter A@1',
        'a1:Section A1@2',
        'b:Chapter B@4',
      ]);
    });

    test('Scenario E: moves parent with 4-level deep descendants without losing any node', () {
      final roots = [
        _n('a', 'Chapter A', 1, [
          _n('a1', 'Section A1', 2, [
            _n('a11', 'Topic A1.1', 3, [_n('a111', 'Subtopic A1.1.1', 4)]),
          ]),
          _n('a2', 'Section A2', 5),
        ]),
        _n('b', 'Chapter B', 6),
      ];
      final res = BookmarkMoveEngine.moveAfter(roots, 'a', 'b');
      expect(_dump(res.roots), [
        'b:Chapter B@6',
        'a:Chapter A@1',
        '  a1:Section A1@2',
        '    a11:Topic A1.1@3',
        '      a111:Subtopic A1.1.1@4',
        '  a2:Section A2@5',
      ]);
      expect(BookmarkMoveEngine.countNodes(res.roots), 6);
    });

    test('moves deeply nested bookmark to root and top-level bookmark under deep parent', () {
      final roots = [
        _n('c1', 'Chapter 1', 1, [
          _n('s11', 'Section 1.1', 2, [
            _n('t111', 'Topic 1.1.1', 3, [_n('sub', 'Subtopic 1.1.1.1', 4)]),
          ]),
        ]),
        _n('c2', 'Chapter 2', 5),
      ];
      final unnested = BookmarkMoveEngine.move(
        roots,
        'sub',
        's11',
        BookmarkDropPosition.rootAfter,
      );
      expect(unnested.roots.map((n) => n.id), ['c1', 'sub', 'c2']);

      final nestedDeep = BookmarkMoveEngine.moveInto(
        unnested.roots,
        'c2',
        't111',
      );
      expect(nestedDeep.pathsById['c2'], [0, 0, 0, 0]);
      expect(BookmarkMoveEngine.countNodes(nestedDeep.roots), 5);
    });

    test('indent, outdent, moveUp, and moveDown work across depths', () {
      final roots = [_n('a', 'A', 1), _n('b', 'B', 2), _n('c', 'C', 3)];
      final indented = BookmarkMoveEngine.indent(roots, 'b');
      expect(_dump(indented.roots), ['a:A@1', '  b:B@2', 'c:C@3']);

      final outdented = BookmarkMoveEngine.outdent(indented.roots, 'b');
      expect(_dump(outdented.roots), ['a:A@1', 'b:B@2', 'c:C@3']);

      final movedUp = BookmarkMoveEngine.moveUp(outdented.roots, 'c');
      expect(movedUp.roots.map((n) => n.id), ['a', 'c', 'b']);

      final movedDown = BookmarkMoveEngine.moveDown(movedUp.roots, 'a');
      expect(movedDown.roots.map((n) => n.id), ['c', 'a', 'b']);
    });
  });

  group('BookmarkMoveEngine — validation & multi-selection (Scenario G)', () {
    test(
      'rejects self-move, descendant-move, missing IDs, and invalid indexes',
      () {
        final roots = [
          _n('a', 'Chapter A', 1, [
            _n('a1', 'Section A1', 2, [_n('t1', 'Topic 1', 3)]),
          ]),
          _n('b', 'Chapter B', 4),
        ];
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'a',
            'a',
            BookmarkDropPosition.into,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'a',
            'a1',
            BookmarkDropPosition.into,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'a',
            't1',
            BookmarkDropPosition.into,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'a',
            't1',
            BookmarkDropPosition.before,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'missing',
            'b',
            BookmarkDropPosition.after,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMove(
            roots,
            'a',
            'missing',
            BookmarkDropPosition.after,
          ).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMoveToRoot(roots, 'a', -1).isValid,
          isFalse,
        );
        expect(
          BookmarkMoveEngine.validateMoveToRoot(roots, 'a', 99).isValid,
          isFalse,
        );
        expect(
          () => BookmarkMoveEngine.moveInto(roots, 'a', 't1'),
          throwsStateError,
        );
      },
    );

    test('multi-selection prunes selected descendants and preserves relative order', () {
      final roots = [
        _n('a', 'A', 1, [_n('a1', 'A1', 2)]),
        _n('b', 'B', 3),
        _n('c', 'C', 4),
        _n('d', 'D', 5),
      ];
      // Both 'a' and its child 'a1' are selected, plus 'b'
      final normalized = BookmarkMoveEngine.normalizeSelection(roots, [
        'b',
        'a1',
        'a',
      ]);
      expect(normalized, ['a', 'b']);

      final movedAfter = BookmarkMoveEngine.moveMultiple(
        roots,
        ['b', 'a1', 'a'],
        'd',
        BookmarkDropPosition.after,
      );
      expect(_dump(movedAfter.roots), [
        'c:C@4',
        'd:D@5',
        'a:A@1',
        '  a1:A1@2',
        'b:B@3',
      ]);
    });
  });

  group('BookmarkDropHitTest — deterministic zones', () {
    test('distinguishes before, into, after, and root gutter zones', () {
      expect(
        BookmarkDropHitTest.resolve(
          localY: 4,
          rowHeight: 40,
          localX: 80,
          targetDepth: 0,
        ),
        BookmarkDropPosition.before,
      );
      expect(
        BookmarkDropHitTest.resolve(
          localY: 20,
          rowHeight: 40,
          localX: 80,
          targetDepth: 0,
        ),
        BookmarkDropPosition.into,
      );
      expect(
        BookmarkDropHitTest.resolve(
          localY: 36,
          rowHeight: 40,
          localX: 80,
          targetDepth: 0,
        ),
        BookmarkDropPosition.after,
      );
      expect(
        BookmarkDropHitTest.resolve(
          localY: 36,
          rowHeight: 40,
          localX: 10,
          targetDepth: 2,
          rootGutterWidth: 24,
        ),
        BookmarkDropPosition.rootAfter,
      );
      expect(
        BookmarkDropHitTest.resolve(
          localY: 4,
          rowHeight: 40,
          localX: 10,
          targetDepth: 1,
          rootGutterWidth: 24,
        ),
        BookmarkDropPosition.rootBefore,
      );
    });
  });

  group('PDF-native persistence & destination preservation (Scenario F & Section 11)', () {
    test('persists complex multi-step reorganization + destination override into real PDF', () async {
      final originalBytes = _buildMultiPagePdfWithOutline(8);
      final initialDoc = PdfDocument.open(originalBytes);
      final initialOutline = PdfOutline.of(initialDoc).items;

      BookmarkMoveNode<int?> wrap(PdfOutlineItem item, String id) =>
          BookmarkMoveNode<int?>(
            id: id,
            title: item.title,
            payload: item.destination?.pageIndex,
            children: [
              for (var i = 0; i < item.children.length; i++)
                wrap(item.children[i], '$id.$i'),
            ],
          );

      var tree = [
        for (var i = 0; i < initialOutline.length; i++)
          wrap(initialOutline[i], '$i'),
      ];
      final steps = <OutlineMoveStep>[];

      // 1. Move Section A2 (id '0.1', page 3) under Chapter B (id '1')
      final m1 = BookmarkMoveEngine.moveInto(tree, '0.1', '1');
      tree = m1.roots;
      steps.addAll(m1.steps);

      // 2. Move Chapter C (id '2', page 6) before Chapter A (id '0')
      final m2 = BookmarkMoveEngine.moveBefore(tree, '2', '0');
      tree = m2.roots;
      steps.addAll(m2.steps);

      // 3. Move Chapter A (with Section A1 -> Topic A1.1) after Chapter B
      final m3 = BookmarkMoveEngine.moveAfter(tree, '0', '1');
      tree = m3.roots;
      steps.addAll(m3.steps);

      // 4. Move Topic A1.1 (id '0.0.0', page 2) out to root after Chapter C
      final m4 = BookmarkMoveEngine.moveAfter(tree, '0.0.0', '2');
      tree = m4.roots;
      steps.addAll(m4.steps);

      // Section 11: also embed a destination override on Section A2 (now under Chapter B)
      final secA2PostMovePath = m4.pathsById['0.1']!;
      final savedBytes = await persistOutlineChangesInIsolate(
        BatchOutlinePersistRequest(
          bytes: originalBytes,
          moves: steps,
          destinationEdits: [(path: secA2PostMovePath, pageIndex: 7)],
        ),
      );

      // Reopen PDF from saved bytes and verify every single node & destination!
      final reopened = PdfDocument.open(savedBytes);
      expect(reopened.pageCount, 8);
      final items = PdfOutline.of(reopened).items;

      expect(items.map((e) => e.title), [
        'Chapter C',
        'Topic A1.1',
        'Chapter B',
        'Chapter A',
      ]);
      expect(items[0].destination?.pageIndex, 6);
      expect(items[1].destination?.pageIndex, 2);
      expect(items[2].destination?.pageIndex, 4);
      expect(items[2].children.map((e) => e.title), [
        'Section B1',
        'Section A2',
      ]);
      expect(items[2].children[0].destination?.pageIndex, 5);
      // Destination override on moved Section A2 survived move + save + reopen!
      expect(items[2].children[1].destination?.pageIndex, 7);

      expect(items[3].destination?.pageIndex, 0);
      expect(items[3].children.map((e) => e.title), ['Section A1']);
      expect(items[3].children[0].destination?.pageIndex, 1);
      expect(items[3].children[0].children, isEmpty);
    });

    test(
      'OutlineWriter.moveItem rejects cycle attempts without modifying bytes',
      () {
        final originalBytes = _buildMultiPagePdfWithOutline(8);
        expect(
          () => const OutlineWriter().moveItem(
            originalBytes,
            const [0],
            targetParentPath: const [0, 0],
            targetIndex: 0,
          ),
          throwsArgumentError,
        );
      },
    );

    test('scales smoothly to 1,000 bookmarks', () {
      final roots = [
        for (var i = 0; i < 1000; i++) _n('n$i', 'Bookmark $i', i + 1),
      ];
      final sw = Stopwatch()..start();
      final r1 = BookmarkMoveEngine.moveBefore(roots, 'n999', 'n0');
      final r2 = BookmarkMoveEngine.moveInto(r1.roots, 'n500', 'n999');
      sw.stop();
      expect(BookmarkMoveEngine.countNodes(r2.roots), 1000);
      expect(r2.roots.first.id, 'n999');
      expect(r2.roots.first.children.single.id, 'n500');
      expect(sw.elapsedMilliseconds, lessThan(250));
    });
  });
}
