import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/extern/extern_files.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Dateiname, Endung und Art werden erkannt', () {
    const a = ExternalFileInfo(uri: 'content://x/1', name: 'Bericht.v2.DOCX', canWrite: true);
    expect(a.ext, 'docx');
    expect(a.baseName, 'Bericht.v2');
    expect(a.isDoc, isTrue);
    expect(a.supported, isTrue);
    const b = ExternalFileInfo(uri: 'u', name: 'Zahlen.ods', canWrite: false);
    expect(b.isSheet, isTrue);
    const c = ExternalFileInfo(uri: 'u', name: 'foto.png', canWrite: true);
    expect(c.supported, isFalse);
    const d = ExternalFileInfo(uri: 'u', name: 'a/b:c.odt', canWrite: true);
    expect(d.baseName, 'a_b_c');
  });

  test('Extern geöffnetes PDF: nur in der Sitzung auffindbar, Größenänderung wird übernommen', () async {
    const info = ExternalFileInfo(uri: 'content://x/p', name: 'Vertrag.pdf', canWrite: true);
    expect(info.isPdf, isTrue);
    expect(info.supported, isTrue);
    final lib = PdfLibrary.instance;
    final b = lib.addExternal(name: info.name, uri: info.uri, size: 100, modified: 5);
    expect(lib.byKey(b.key), same(b));
    expect(lib.books.where((x) => x.key == b.key), isEmpty);
    final nb = await lib.updateBookMeta(b, 150, 9);
    expect(lib.byKey(b.key)!.size, 150);
    expect(nb.modified, 9);
  });

  test('PDF-Kopf wird auch mit Vorspann erkannt, Fremddaten nicht', () {
    expect(ExternalFiles.looksLikePdf(Uint8List.fromList('%PDF-1.7\n...'.codeUnits)), isTrue);
    expect(ExternalFiles.looksLikePdf(Uint8List.fromList('junk\r\n%PDF-1.4'.codeUnits)), isTrue);
    expect(ExternalFiles.looksLikePdf(Uint8List.fromList('PK\x03\x04 zip'.codeUnits)), isFalse);
    expect(ExternalFiles.looksLikePdf(Uint8List(0)), isFalse);
  });

  group('Zurückschreiben', () {
    final writes = <Map<Object?, Object?>>[];

    setUp(() {
      writes.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('de.luckykvd.feder/extfile'),
        (call) async {
          if (call.method == 'write') {
            writes.add(call.arguments as Map<Object?, Object?>);
            return true;
          }
          return null;
        },
      );
      ExternalFiles.hookSaves();
    });

    tearDown(() {
      Documents.onSaved = null;
      Sheets.onSaved = null;
      ExternalFiles.instance.sessions.clear();
    });

    test('Dokument wird nach dem Speichern als .docx zurückgeschrieben und ist wieder lesbar', () async {
      const info = ExternalFileInfo(uri: 'content://x/doc', name: 'Brief.docx', canWrite: true);
      ExternalFiles.instance.sessions['/_Extern/1/Brief'] = ExternalSession(info: info, path: '/_Extern/1/Brief');
      final doc = FederDoc();
      Documents.onSaved!('/_Extern/1/Brief', doc);
      Documents.onSaved!('/_Extern/1/Brief', doc); // zweites Speichern innerhalb der Wartezeit: nur ein Schreibvorgang
      await ExternalFiles.instance.flush();
      expect(writes, hasLength(1));
      expect(writes.single['uri'], 'content://x/doc');
      final bytes = writes.single['bytes'] as Uint8List;
      expect(bytes.sublist(0, 2), [0x50, 0x4B]); // "PK" = ZIP
      expect(() => DocxImport.parse(bytes), returnsNormally);
    });

    test('ODT-Datei bekommt ODT-Inhalt', () async {
      const info = ExternalFileInfo(uri: 'content://x/odt', name: 'Brief.odt', canWrite: true);
      ExternalFiles.instance.sessions['/_Extern/2/Brief'] = ExternalSession(info: info, path: '/_Extern/2/Brief');
      Documents.onSaved!('/_Extern/2/Brief', FederDoc());
      await ExternalFiles.instance.flush();
      expect(writes, hasLength(1));
      expect(() => OdtImport.parse(writes.single['bytes'] as Uint8List), returnsNormally);
    });

    test('Tabelle wird als .xlsx zurückgeschrieben', () async {
      const info = ExternalFileInfo(uri: 'content://x/xls', name: 'Zahlen.xlsx', canWrite: true);
      ExternalFiles.instance.sessions['/_Extern/3/Zahlen'] = ExternalSession(info: info, path: '/_Extern/3/Zahlen');
      Sheets.onSaved!('/_Extern/3/Zahlen', Workbook());
      await ExternalFiles.instance.flush();
      expect(writes, hasLength(1));
      expect(() => XlsxImport.parse(writes.single['bytes'] as Uint8List), returnsNormally);
    });

    test('Beim ersten Anlegen der Arbeitskopie wird nichts geschrieben, normale Dokumente bleiben unberührt', () async {
      const info = ExternalFileInfo(uri: 'content://x/a', name: 'A.docx', canWrite: true);
      ExternalFiles.instance.sessions['/_Extern/4/A'] =
          ExternalSession(info: info, path: '/_Extern/4/A', skipFirst: true);
      Documents.onSaved!('/_Extern/4/A', FederDoc());
      Documents.onSaved!('/Dokumente/Normal', FederDoc());
      await ExternalFiles.instance.flush();
      expect(writes, isEmpty);
    });
  });
}
