import 'dart:io';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/core/local_sync/local_sync.dart';
import 'package:readora/core/local_sync/local_sync_widgets.dart';
import 'package:readora/markup/markup_controller.dart';
import 'package:readora/markup/markup_models.dart';
import 'package:readora/navigation/reading_history.dart';
import 'package:readora/storage/reader_database.dart';
import 'package:readora/storage/readora_sync.dart';
import 'package:readora/ui/brand.dart';

final _a = 'a' * 64, _b = 'b' * 64;

typedef _Shape = ({String id, int page, String data});
_Shape _shape(String id, [int page = 1]) => (id: id, page: page, data: id);

class _Device {
  _Device(this.phone, int port)
    : id = phone ? 'content://docs/secret' : 'file:///C:/secret/book.pdf' {
    db = ReaderDatabase(
      NativeDatabase(
        File('${dir.path}${Platform.pathSeparator}readora.sqlite'),
      ),
    );
    sync = readoraSync(
      db,
      directory: () async => dir,
      testNetwork: true,
      isPhone: phone,
      port: port,
    );
  }

  final bool phone;
  final String id;
  final Directory dir = Directory.systemTemp.createTempSync('readora_sync');
  late final ReaderDatabase db;
  late final LocalSync sync;

  /// What the reader does when it opens a PDF.
  Future<({int page, List<String> marks, Map<String, int> targets})> open(
    String digest,
  ) async {
    await db.ensureDocument(id, 'secret.pdf');
    await db.shareDocument(id, digest);
    return (
      page: (await db.loadState(id))!.destination.page,
      marks: await db.loadAnnotations(id),
      targets: {
        for (final e in (await db.loadBookmarkOverrides(id)).entries)
          e.key: e.value.page,
      },
    );
  }

  Future<void> read(int page) => db.saveState(
    id,
    ReadingDestination(page: page, x: 5, y: 6, zoom: 1.5),
    ReadingHistory(),
  );

  Future<void> close() async {
    sync.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

Future<void> _until(Future<bool> Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 12));
  while (!await ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late _Device pc, phone;
  setUp(() async {
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    pc = _Device(false, port);
    phone = _Device(true, port);
  });
  tearDown(() async {
    await phone.close();
    await pc.close();
  });

  Future<void> connect() async {
    await pc.sync.setOn(true);
    await phone.sync.setOn(true);
    pc.sync.onAsk = (ask) => ask.allow();
    await pc.sync.setOpen(true);
    await phone.sync.look();
    await phone.sync.connect(phone.sync.nearby.single, (_) async => true);
  }

  test('the same PDF on two devices shares page, markup and targets', () async {
    await pc.open(_a);
    await pc.read(40);
    await pc.db.replaceDocumentAnnotations(pc.id, [_shape('m1')]);
    await pc.db.upsertBookmarkOverride(
      documentId: pc.id,
      bookmarkId: 'x|y',
      page: 7,
      path: '0',
      title: 'T',
    );
    await phone.open(_a);
    await phone.read(12);
    await phone.db.replaceDocumentAnnotations(phone.id, [_shape('m2')]);
    await connect();
    await _until(
      () async => (await phone.db.loadAnnotations(phone.id)).length == 2,
    );
    await _until(() async => (await phone.open(_a)).page == 40);
    final there = await phone.open(_a);
    expect(there.marks.toSet(), {'m1', 'm2'});
    expect(there.targets, {'x|y': 7});

    // The PC stays open at page 40 while the phone reads on.
    await phone.read(55);
    await phone.db.replaceDocumentAnnotations(phone.id, [
      _shape('m2'),
      _shape('m3'),
    ]);
    await _until(() async {
      final r = await pc.db
          .customSelect(
            'SELECT 1 FROM shared_documents WHERE page=55 AND (SELECT COUNT(*) FROM shared_markup)=2',
          )
          .get();
      return r.isNotEmpty;
    });
    await pc.read(40);
    // It still shows m1, which the phone deleted, and does not know m3.
    await pc.db.replaceDocumentAnnotations(pc.id, [_shape('m1')]);
    final here = await pc.open(_a);
    expect(here.page, 55);
    expect(here.marks.toSet(), {'m2', 'm3'});

    // Names and places never leave a device.
    for (final d in [pc, phone]) {
      for (final t in readoraSyncTables) {
        final rows = await d.db.customSelect('SELECT * FROM ${t.name}').get();
        expect('${rows.map((r) => r.data)}', isNot(contains('secret')));
      }
    }
  });

  test(
    'removing a PDF from one library leaves the markup of the other',
    () async {
      await pc.open(_a);
      await pc.db.replaceDocumentAnnotations(pc.id, [_shape('m1')]);
      await phone.open(_a);
      await connect();
      await _until(
        () async => (await phone.db.loadAnnotations(phone.id)).length == 1,
      );
      await phone.db.removeDocument(phone.id, keepShared: true);
      await phone.db.setSetting('k', 'v');
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(await pc.db.loadAnnotations(pc.id), ['m1']);
      expect((await phone.open(_a)).marks, ['m1']);
    },
  );

  test('without sync, a removed PDF leaves nothing', () async {
    await pc.open(_a);
    await pc.db.replaceDocumentAnnotations(pc.id, [_shape('m1')]);
    await pc.db.removeDocument(pc.id);
    for (final t in readoraSyncTables) {
      expect(
        await pc.db.customSelect('SELECT * FROM ${t.name}').get(),
        isEmpty,
      );
    }
  });

  test('markup from before and after a saved change stays', () async {
    await pc.db.ensureDocument(pc.id, 'n');
    await pc.db.replaceDocumentAnnotations(pc.id, [_shape('old')]);
    await pc.read(9);
    final first = await pc.open(_a);
    expect([first.page, first.marks], [9, ['old']]);
    await pc.db.upsertBookmarkOverride(
      documentId: pc.id,
      bookmarkId: 'b',
      page: 3,
      path: '0',
      title: 'T',
    );
    // Saving writes the targets into the PDF, which gets a new digest.
    await pc.db.clearBookmarkOverrides(pc.id);
    await pc.db.shareDocument(pc.id, _b);
    await pc.db.replaceDocumentAnnotations(pc.id, [
      _shape('old'),
      _shape('new'),
    ]);
    final next = await pc.open(_b);
    expect([next.page, next.marks.toSet()], [9, {'old', 'new'}]);
    expect(next.targets, isEmpty);
    final before = await pc.db
        .customSelect(
          'SELECT data FROM shared_markup WHERE digest=?',
          variables: [Variable.withString(_a)],
        )
        .get();
    expect(before.map((r) => r.data['data']), ['old']);
    // A relinked entry keeps its markup.
    await pc.db.relinkDocument(pc.id, 'file:///moved.pdf', 'n');
    expect((await pc.db.loadAnnotations('file:///moved.pdf')).toSet(), {
      'old',
      'new',
    });
  });

  test('markup that arrives does not disturb drawing', () {
    MarkupShape shape(String id) => MarkupShape(
      id: id,
      page: 1,
      type: MarkupTool.rectangle,
      x1: 0,
      y1: 0,
      x2: 50,
      y2: 50,
      colorValue: 1,
      strokeWidth: 2,
    );
    final c = MarkupController()..addShape(shape('a'));
    c.mergeShapes([shape('a')]);
    expect(c.canUndo, isTrue);
    c
      ..setActive(true)
      ..beginDraft(1, 0, 0)
      ..mergeShapes([shape('a'), shape('b')]);
    expect(c.allShapes, hasLength(2));
    expect(c.draft, isNotNull);
    c
      ..updateDraft(60, 60)
      ..commitDraft();
    expect(c.allShapes, hasLength(3));
  });

  testWidgets('the section follows the theme and fits a narrow phone', (
    t,
  ) async {
    t.view.physicalSize = const Size(340, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: Brand.dark(),
        home: Scaffold(
          body: SingleChildScrollView(child: LocalSyncSettings(phone.sync)),
        ),
      ),
    );
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(t.takeException(), isNull);
  });
}
