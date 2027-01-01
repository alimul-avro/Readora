import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/markup/markup_controller.dart';
import 'package:readora/markup/markup_exporter.dart';
import 'package:readora/markup/markup_models.dart';
import 'package:readora/markup/marks_dialog.dart';
import 'package:readora/markup/text_marks.dart';

import 'plain_pdf.dart';

void main() {
  const pen = MarkupShape(
    id: 'pen',
    page: 1,
    type: MarkupTool.pen,
    x1: 0,
    y1: 50,
    x2: 100,
    y2: 50,
    colorValue: 0xFFEF4444,
    points: [0, 50, 100, 50],
    pressures: [.2, .8],
  );

  test('the eraser cuts a line in two and undo brings it back', () {
    final controller = MarkupController()
      ..addShape(pen)
      ..setActive(true)
      ..setTool(MarkupTool.eraser)
      ..beginDraft(1, 50, 50)
      ..eraseAt(1, 52, 50)
      ..commitDraft();
    final parts = controller.allShapes;
    expect(parts, hasLength(2));
    expect(parts.first.right, lessThan(44));
    expect(parts.last.left, greaterThan(58));
    for (final part in parts) {
      expect(part.pressures.length * 2, part.points.length);
      expect(MarkupShape.decode(part.encode())!.pressures, isNotEmpty);
    }
    controller.undo();
    expect(controller.allShapes.single.id, 'pen');
    controller.dispose();
  });

  test('a tool gets its own color and width back', () {
    final kept = <String, (int, double)>{};
    final controller = MarkupController()
      ..styleOf = ((tool) => kept[tool])
      ..onStyle = ((tool, color, width) => kept[tool] = (color, width))
      ..setTool(MarkupTool.pen)
      ..setColor(0xFF22C55E)
      ..setStrokeWidth(5)
      ..setTool(MarkupTool.line)
      ..setColor(0xFFEF4444)
      ..setTool(MarkupTool.pen);
    expect((controller.colorValue, controller.strokeWidth), (0xFF22C55E, 5));
    controller.dispose();
  });

  test('drawings in the PDF can be found and removed', () async {
    final dir = Directory.systemTemp.createTempSync('readora-marks-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = plainPdf('${dir.path}/a.pdf', 2);
    var digest = await appendToPdf(path, await fingerprint(path), [
      MarkupChange([pen.encode()]),
    ]);
    final drawing = (await readMarks(path)).single;
    expect((drawing.kind, drawing.name), (MarkKind.drawing, 'pen'));
    digest = await appendToPdf(path, digest, [
      MarksChange(remove: [drawing]),
    ]);
    expect(await readMarks(path), isEmpty);
  });

  test('marks can be searched, filtered and sorted', () {
    TextMark mark(int page, MarkKind kind, String text, int made) => TextMark(
      page: page,
      kind: kind,
      rects: const [(0, 0, 10, 10)],
      text: text,
      name: 'readora-$made-0',
    );
    final marks = [
      mark(3, MarkKind.note, 'Café', 1),
      mark(1, MarkKind.highlight, 'House', 2),
      mark(2, MarkKind.note, 'cafeteria', 3),
    ];
    List<int> pages(List<TextMark> found) => [for (final m in found) m.page];
    expect(pages(chooseMarks(marks)), [1, 2, 3]);
    expect(pages(chooseMarks(marks, query: 'CAFE')), [2, 3]);
    expect(pages(chooseMarks(marks, kinds: {MarkKind.highlight})), [1]);
    expect(pages(chooseMarks(marks, order: MarkOrder.newest)), [2, 1, 3]);
  });
}
