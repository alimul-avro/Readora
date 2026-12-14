import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/markup/markup_controller.dart';
import 'package:readora/markup/markup_exporter.dart';
import 'package:readora/markup/markup_models.dart';

void main() {
  group('MarkupShape', () {
    test('round-trips through JSON in PDF coordinate space', () {
      const shape = MarkupShape(
        id: 'shape-1',
        page: 2,
        type: MarkupTool.rectangle,
        x1: 40,
        y1: 60,
        x2: 240,
        y2: 180,
        colorValue: 0xFFEF4444,
        strokeWidth: 3.5,
        filled: true,
        opacity: 0.85,
      );
      final restored = MarkupShape.decode(shape.encode());
      expect(restored, isNotNull);
      expect(restored!.id, 'shape-1');
      expect(restored.page, 2);
      expect(restored.type, MarkupTool.rectangle);
      expect(restored.x1, 40);
      expect(restored.y1, 60);
      expect(restored.x2, 240);
      expect(restored.y2, 180);
      expect(restored.colorValue, 0xFFEF4444);
      expect(restored.strokeWidth, 3.5);
      expect(restored.filled, isTrue);
      expect(restored.opacity, 0.85);
    });

    test('hit-tests rectangle, circle, and line accurately', () {
      const rect = MarkupShape(
        id: 'r1',
        page: 1,
        type: MarkupTool.rectangle,
        x1: 100,
        y1: 100,
        x2: 200,
        y2: 200,
        colorValue: 0xFFEAB308,
      );
      expect(rect.hitTest(100, 150), isTrue); // on left border
      expect(rect.hitTest(150, 150), isFalse); // hollow interior
      expect(rect.copyWith(filled: true).hitTest(150, 150), isTrue);

      const circle = MarkupShape(
        id: 'c1',
        page: 1,
        type: MarkupTool.circle,
        x1: 100,
        y1: 100,
        x2: 200,
        y2: 200,
        colorValue: 0xFF3B82F6,
      );
      expect(circle.hitTest(150, 100), isTrue); // top of ellipse
      expect(circle.hitTest(150, 150), isFalse); // hollow center
      expect(circle.hitTest(102, 102), isFalse); // outside corner

      const line = MarkupShape(
        id: 'l1',
        page: 1,
        type: MarkupTool.line,
        x1: 10,
        y1: 10,
        x2: 110,
        y2: 10,
        colorValue: 0xFF22C55E,
      );
      expect(line.hitTest(60, 12), isTrue);
      expect(line.hitTest(60, 40), isFalse);
    });
  });

  group('MarkupController', () {
    test('supports drawing preview, selection, deletion, undo, and redo', () {
      var persistCalls = 0;
      final ctrl = MarkupController()..onShapesChanged = () => persistCalls++;

      ctrl.setTool(MarkupTool.rectangle);
      expect(ctrl.active, isTrue);
      expect(ctrl.isDrawingToolActive, isTrue);

      ctrl.beginDraft(1, 20, 20);
      ctrl.updateDraft(120, 90);
      expect(ctrl.draft, isNotNull);
      ctrl.commitDraft();
      expect(ctrl.draft, isNull);
      expect(ctrl.shapesForPage(1), hasLength(1));
      expect(persistCalls, 1);

      // Select & delete
      ctrl.setTool(MarkupTool.select);
      expect(ctrl.isDrawingToolActive, isFalse);
      final hit = ctrl.selectAt(1, 20, 55);
      expect(hit, isNotNull);
      expect(ctrl.deleteSelected(), isTrue);
      expect(ctrl.shapesForPage(1), isEmpty);

      // Undo restores deleted shape, redo deletes it again
      expect(ctrl.undo(), isTrue);
      expect(ctrl.shapesForPage(1), hasLength(1));
      expect(ctrl.redo(), isTrue);
      expect(ctrl.shapesForPage(1), isEmpty);
      ctrl.dispose();
    });
  });

  test(
    'applyMarkupExport embeds rectangle, circle, and line into a PDF copy',
    () {
      final original = File('test/fixtures/sample.pdf').readAsBytesSync();
      final shapes = [
        const MarkupShape(
          id: 'rect-1',
          page: 1,
          type: MarkupTool.rectangle,
          x1: 50,
          y1: 50,
          x2: 200,
          y2: 140,
          colorValue: 0xFFEAB308,
          strokeWidth: 2.0,
          filled: true,
        ),
        const MarkupShape(
          id: 'circle-1',
          page: 1,
          type: MarkupTool.circle,
          x1: 220,
          y1: 60,
          x2: 320,
          y2: 160,
          colorValue: 0xFF3B82F6,
          strokeWidth: 2.5,
        ),
        const MarkupShape(
          id: 'line-1',
          page: 2,
          type: MarkupTool.line,
          x1: 40,
          y1: 80,
          x2: 260,
          y2: 120,
          colorValue: 0xFFEF4444,
          strokeWidth: 2.0,
        ),
      ];

      final exported = applyMarkupExport(
        MarkupExportRequest(
          pdfBytes: original,
          encodedShapes: shapes.map((s) => s.encode()).toList(),
        ),
      );
      final reopened = PdfDocument.open(exported);
      expect(reopened.pageCount, 2);
      expect(exported.length, greaterThan(original.length));
    },
  );

  test(
    'handles large 120-page PDF markup export without modifying source bytes',
    () {
      final originalBytes = _buildMultiPagePdf(120);
      final originalCopy = Uint8List.fromList(originalBytes);

      final shapes = [
        const MarkupShape(
          id: 'large-p1',
          page: 1,
          type: MarkupTool.rectangle,
          x1: 30,
          y1: 30,
          x2: 200,
          y2: 120,
          colorValue: 0xFFEAB308,
        ),
        const MarkupShape(
          id: 'large-p60',
          page: 60,
          type: MarkupTool.circle,
          x1: 100,
          y1: 100,
          x2: 240,
          y2: 220,
          colorValue: 0xFF3B82F6,
          filled: true,
        ),
        const MarkupShape(
          id: 'large-p120',
          page: 120,
          type: MarkupTool.line,
          x1: 40,
          y1: 60,
          x2: 320,
          y2: 90,
          colorValue: 0xFFEF4444,
        ),
      ];

      final exported = applyMarkupExport(
        MarkupExportRequest(
          pdfBytes: originalBytes,
          encodedShapes: shapes.map((s) => s.encode()).toList(),
        ),
      );
      expect(originalBytes, equals(originalCopy));
      final reopened = PdfDocument.open(exported);
      expect(reopened.pageCount, 120);
    },
  );
}

Uint8List _buildMultiPagePdf(int pageCount) {
  final buffer = BytesBuilder(copy: false);
  final offsets = List<int>.filled(3 + pageCount, 0);
  void write(String s) => buffer.add(ascii.encode(s));

  write('%PDF-1.7\n');
  offsets[1] = buffer.length;
  write('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

  offsets[2] = buffer.length;
  final kids = List<String>.generate(
    pageCount,
    (i) => '${3 + i} 0 R',
  ).join(' ');
  write(
    '2 0 obj\n<< /Type /Pages /Kids [$kids] /Count $pageCount >>\nendobj\n',
  );

  for (var i = 0; i < pageCount; i++) {
    offsets[3 + i] = buffer.length;
    write(
      '${3 + i} 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>\nendobj\n',
    );
  }

  final xrefOffset = buffer.length;
  write('xref\n0 ${3 + pageCount}\n0000000000 65535 f \n');
  for (var i = 1; i < 3 + pageCount; i++) {
    write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${3 + pageCount} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
  );
  return buffer.toBytes();
}
