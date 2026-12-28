import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/ablage/edit_sessions.dart';


Uint8List _key() => Uint8List.fromList([for (var i = 0; i < 32; i++) i * 3 & 255]);
Uint8List _t(String s) => Uint8List.fromList(utf8.encode(s));

class _Mem implements FederFiles {
  final m = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String path) async => m[path];
  @override
  Future<void> write(String path, Uint8List bytes) async => m[path] = bytes;
  @override
  Future<void> delete(String path) async => m.remove(path);
  @override
  bool exists(String path) => m.containsKey(path);
}

void main() {
  late Directory tmp;
  late AblageStore store;
  late _Mem files;
  late AblageEdits edits;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ablage_feder');
    store = AblageStore(DirBackend(Directory('${tmp.path}/Feder-Ablage')), _key(), useIsolate: false);
    files = _Mem();
    edits = AblageEdits(File('${tmp.path}/edits.json'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<List<AblageDoc>> docs() async => (await store.scan()).docs;

  test('Konflikt-Fassungen: nicht bearbeitbar, keine weitere Kopie; nach dem Lösen normal', () async {
    final d = (await AblageFeder.put(store, name: 'K.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    await store.replaceContent(d, BytesSource(_t('eins')), modified: 1000);
    await store.replaceContent(d, BytesSource(_t('zwei')), modified: 2000);
    final both = await docs();
    expect(both.length, 2);
    final loser = both.singleWhere((x) => x.conflictCopy);
    await expectLater(AblageFeder.startEdit(store, loser, files, edits), throwsA(isA<AblageException>()));
    expect((await docs()).length, 2);

    final kept = await store.resolveConflict(loser, [for (final x in both) if (x.metaFile != loser.metaFile) x]);
    final e = await AblageFeder.startEdit(store, kept, files, edits);
    files.m[e.workPath] = _t('drei');
    final r = await AblageFeder.finishEdit(store, e, files, edits, await docs());
    expect(r.outcome, EditOutcome.saved);
    expect((await docs()).where((x) => x.deleted == 0).length, 1);
  });

  test('Ablegen: Inhalt unverändert, gleicher Name bekommt (2)', () async {
    final a = await AblageFeder.put(store, name: 'Brief.fdoc', bytes: _t('eins'), folder: 'Dokumente', existing: await docs());
    expect(a.native.name, 'Brief.fdoc');
    final b = await AblageFeder.put(store, name: 'Brief.fdoc', bytes: _t('zwei'), folder: 'Dokumente', existing: await docs());
    expect(b.native.name, 'Brief (2).fdoc');
    expect(await store.readAll(a.native), _t('eins'));
  });

  test('Word-Kopie kommt daneben', () async {
    final r = await AblageFeder.put(store, name: 'T.ftab', bytes: _t('x'), folder: 'Tabellen', existing: const [], officeName: 'T.xlsx', officeBytes: _t('xl'));
    expect(r.office?.name, 'T.xlsx');
    expect((await docs()).length, 2);
  });

  test('Bearbeiten ohne Änderung: Arbeitskopie weg, Ablage unverändert', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    expect(e.workPath, '/Dokumente/Aus der Ablage/A.fdoc');
    expect(files.m[e.workPath], _t('alt'));
    final r = await AblageFeder.finishEdit(store, e, files, edits, await docs());
    expect(r.outcome, EditOutcome.unchanged);
    expect(files.m, isEmpty);
    expect((await docs()).single.rev, d.rev);
    expect(await edits.all(), isEmpty);
  });

  test('Bearbeiten mit Änderung: neue Fassung, alte bleibt als Datei erhalten', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    files.m[e.workPath] = _t('neu');
    final r = await AblageFeder.finishEdit(store, e, files, edits, await docs());
    expect(r.outcome, EditOutcome.saved);
    final now = (await docs()).single;
    expect(now.rev, d.rev + 1);
    expect(now.id, d.id);
    expect(now.prev, [d.blob]);
    expect(await store.readAll(now), _t('neu'));
    expect(files.m, isEmpty);
    // alte Inhaltsdatei ist weiterhin da und gilt nicht als Rest
    final scan = await store.scan();
    expect(scan.orphans, isEmpty);
    expect(File('${tmp.path}/Feder-Ablage/${d.blob}.fab').existsSync(), isTrue);
  });

  test('Zweimal nacheinander ändern: beide früheren Fassungen bleiben', () async {
    var d = (await AblageFeder.put(store, name: 'A.ftab', bytes: _t('1'), folder: 'Tabellen', existing: const [])).native;
    for (final v in ['2', '3']) {
      final e = await AblageFeder.startEdit(store, d, files, edits);
      files.m[e.workPath] = _t(v);
      final r = await AblageFeder.finishEdit(store, e, files, edits, await docs());
      d = r.doc!;
    }
    expect(d.prev.length, 2);
    expect(await store.readAll(d), _t('3'));
    expect((await store.scan()).orphans, isEmpty);
  });

  test('Anderes Gerät hat inzwischen geändert: eigene Datei, nichts überschrieben', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    files.m[e.workPath] = _t('meine');
    await store.replaceContent(d, BytesSource(_t('fremde')), modified: 5);
    final r = await AblageFeder.finishEdit(store, e, files, edits, await docs(), now: DateTime(2026, 12, 20));
    expect(r.outcome, EditOutcome.savedAsCopy);
    expect(r.doc!.name, 'A (Bearbeitung 20.12.2026).fdoc');
    final all = await docs();
    expect(all.length, 2);
    expect(await store.readAll(all.firstWhere((x) => x.name == 'A.fdoc')), _t('fremde'));
    expect(await store.readAll(r.doc!), _t('meine'));
  });

  test('Dokument inzwischen gelöscht: Fassung geht in den Eingang, nichts geht verloren', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    files.m[e.workPath] = _t('meine');
    Directory('${tmp.path}/Feder-Ablage').deleteSync(recursive: true);
    final r = await AblageFeder.finishEdit(store, e, files, edits, const []);
    expect(r.outcome, EditOutcome.savedAsNew);
    expect(r.doc!.folder, 'Eingang');
  });

  test('Fehler beim Zurückschreiben lässt die Arbeitskopie stehen', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    files.m[e.workPath] = _t('neu');
    final broken = AblageStore(DirBackend(Directory('${tmp.path}/gibts-nicht-schreibbar/x')), _key(), useIsolate: false);
    Directory('${tmp.path}/gibts-nicht-schreibbar').createSync();
    File('${tmp.path}/gibts-nicht-schreibbar/x').writeAsStringSync('datei statt ordner');
    await expectLater(AblageFeder.finishEdit(broken, e, files, edits, [d]), throwsA(anything));
    expect(files.m[e.workPath], _t('neu'));
    expect((await edits.all()).length, 1);
  });

  test('Merkzettel überlebt Neustart; zweites Öffnen setzt die Bearbeitung fort', () async {
    final d = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('alt'), folder: 'Dokumente', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    final again = await AblageFeder.startEdit(store, d, files, AblageEdits(File('${tmp.path}/edits.json')));
    expect(again.workPath, e.workPath);
    expect(files.m.length, 1);
  });

  test('Kein Feder-Format: abgelehnt', () async {
    final d = (await AblageFeder.put(store, name: 'A.pdf', bytes: _t('p'), folder: '', existing: const [])).native;
    await expectLater(AblageFeder.startEdit(store, d, files, edits), throwsA(isA<AblageException>()));
  });

  group('Konflikt lösen', () {
    Future<(AblageDoc, AblageDoc)> conflict() async {
      final d = (await AblageFeder.put(store, name: 'K.fdoc', bytes: _t('basis'), folder: 'Dokumente', existing: const [])).native;
      // zwei Geräte ändern gleichzeitig (gleiche Ausgangs-Fassung)
      await store.replaceContent(d, BytesSource(_t('gerät-a')), modified: 1);
      await store.replaceContent(d, BytesSource(_t('gerät-b')), modified: 2);
      final all = await docs();
      return (all.firstWhere((x) => !x.conflictCopy), all.firstWhere((x) => x.conflictCopy));
    }

    test('Hauptfassung übernehmen: Konflikt weg, andere Fassung bleibt als frühere Fassung', () async {
      final (win, copy) = await conflict();
      final r = await store.resolveConflict(win, [copy]);
      final all = await docs();
      expect(all.length, 1);
      expect(all.single.name, 'K.fdoc');
      expect(r.rev, greaterThan(copy.rev));
      expect(await store.readAll(all.single), await store.readAll(win));
      expect(all.single.prev, contains(copy.blob));
      expect((await store.scan()).orphans, isEmpty);
      expect(File('${tmp.path}/Feder-Ablage/${copy.blob}.fab').existsSync(), isTrue);
    });

    test('Konflikt-Kopie übernehmen: bekommt den ursprünglichen Namen, Hauptfassung wird frühere Fassung', () async {
      final (win, copy) = await conflict();
      await store.resolveConflict(copy, [win]);
      final all = await docs();
      expect(all.length, 1);
      expect(all.single.name, 'K.fdoc');
      expect(await store.readAll(all.single), await store.readAll(copy));
      expect(all.single.prev, contains(win.blob));
    });

    test('Fremdes Dokument wird abgelehnt', () async {
      final a = (await AblageFeder.put(store, name: 'A.fdoc', bytes: _t('a'), folder: '', existing: const [])).native;
      final b = (await AblageFeder.put(store, name: 'B.fdoc', bytes: _t('b'), folder: '', existing: await docs())).native;
      await expectLater(store.resolveConflict(a, [b]), throwsA(isA<AblageException>()));
    });
  });

  test('Zwei gleichzeitige Abschlüsse: eine neue Fassung, keine Kopie', () async {
    final d = (await AblageFeder.put(store, name: 'A.fpres', bytes: _t('alt'), folder: 'Präsentationen', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    files.m[e.workPath] = _t('neu');
    final current = await docs();
    final r = await Future.wait([
      AblageFeder.finishEdit(store, e, files, edits, current),
      AblageFeder.finishEdit(store, e, files, edits, current),
    ]);
    expect(r.map((x) => x.outcome), [EditOutcome.saved, EditOutcome.alreadyDone]);
    expect((await docs()).single.rev, d.rev + 1);
  });

  test('Offene Editoren: erst nach dem letzten Speichern frei', () async {
    final write = Completer<void>();
    EditSessions.open('/Test/a');
    EditSessions.close('/Test/a', write.future);
    var closed = false;
    unawaited(EditSessions.closed('/Test/a').then((_) => closed = true));
    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    expect(EditSessions.isOpen('/Test/a'), isTrue);
    write.complete();
    await Future<void>.delayed(Duration.zero);
    expect(closed, isTrue);
    expect(EditSessions.isOpen('/Test/a'), isFalse);
  });


  test('Excel-Datei wird im eigenen Format bearbeitet, das Original bleibt daneben', () async {
    final wb = Workbook();
    wb.sheets.first.cells[Sheet.key(0, 0)] = SheetCell('alt');
    final d = (await AblageFeder.put(store, name: 'Liste.xlsx', bytes: XlsxExport.build(wb), folder: 'Tabellen', existing: const [])).native;
    final e = await AblageFeder.startEdit(store, d, files, edits);
    expect([e.office, e.kind, e.workPath], [true, FederKind.sheet, '/Tabellen/Aus der Ablage/Liste.ftab']);
    final work = Workbook.fromJsonString(utf8.decode(files.m[e.workPath]!));
    work.sheets.first.cells[Sheet.key(0, 0)] = SheetCell('neu');
    files.m[e.workPath] = _t(work.toJsonString());
    // Ein vermerktes Original bleibt auch ohne Hinweise beim Lesen erhalten, wenn keep gesetzt ist.
    final kept = AblageEdit.fromJson({...e.toJson(), 'p': 1});
    await edits.put(kept);
    final r = await AblageFeder.finishEdit(store, kept, files, edits, await docs());
    expect(r.outcome, EditOutcome.saved);
    final all = await docs();
    expect({for (final x in all) x.name}, {'Liste.xlsx', 'Liste (Original).xlsx'});
    final now = XlsxImport.parse(await store.readAll(all.singleWhere((x) => x.name == 'Liste.xlsx')));
    expect(now.workbook.sheets.first.cells[Sheet.key(0, 0)]!.raw, 'neu');
    final before = XlsxImport.parse(await store.readAll(all.singleWhere((x) => x.name == 'Liste (Original).xlsx')));
    expect(before.workbook.sheets.first.cells[Sheet.key(0, 0)]!.raw, 'alt');
  });
}

