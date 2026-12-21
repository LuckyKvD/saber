import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_store.dart';

AblageDoc _d(String path, {int size = 10, int modified = 0, int added = 0, String id = ''}) {
  final i = path.lastIndexOf('/');
  return AblageDoc(
    id: id.isEmpty ? path.hashCode.toRadixString(16).padLeft(32, '0') : id,
    rev: 1,
    name: i < 0 ? path : path.substring(i + 1),
    folder: i < 0 ? '' : path.substring(0, i),
    size: size,
    modified: modified,
    sha256: 'x',
    created: 5,
    added: added,
  );
}

void main() {
  group('Typen und Namen', () {
    test('Endung und Typ', () {
      expect(AblageBrowse.extOf('A.PDF'), 'pdf');
      expect(AblageBrowse.extOf('.versteckt'), '');
      expect(AblageBrowse.extOf('ohne'), '');
      expect(AblageBrowse.extOf('a.tar.gz'), 'gz');
      expect(AblageBrowse.typeLabel('x.jpeg'), 'Bild');
      expect(AblageBrowse.typeLabel('x.docx'), 'Textdokument');
      expect(AblageBrowse.typeLabel('x.xlsx'), 'Tabelle');
      expect(AblageBrowse.typeLabel('x.fdoc'), 'Feder-Dokument');
      expect(AblageBrowse.typeLabel('x.ftab'), 'Feder-Tabelle');
      expect(AblageBrowse.typeLabel('x.unbekannt'), 'Datei');
    });

    test('Ordner- und Dateinamen werden geprüft', () {
      expect(AblageBrowse.cleanFolderName('  Verträge '), 'Verträge');
      expect(AblageBrowse.cleanFolderName(''), isNull);
      expect(AblageBrowse.cleanFolderName('..'), isNull);
      expect(AblageBrowse.cleanFolderName('a/b'), isNull);
      expect(AblageBrowse.cleanFolderName('a\\b'), isNull);
      expect(AblageBrowse.cleanFolderName('a\u0001b'), isNull);
      expect(AblageBrowse.cleanFolderName('x' * 101), isNull);
    });

    test('Freier Name: nichts wird überschrieben', () {
      expect(AblageBrowse.uniqueName(['a.pdf'], 'b.pdf'), 'b.pdf');
      expect(AblageBrowse.uniqueName(['a.pdf'], 'a.pdf'), 'a (2).pdf');
      expect(AblageBrowse.uniqueName(['a.pdf', 'A (2).PDF'], 'a.pdf'), 'a (3).pdf');
      expect(AblageBrowse.uniqueName(['ohne'], 'ohne'), 'ohne (2)');
      expect(AblageBrowse.uniqueName(['.x'], '.x'), '.x (2)');
    });
  });

  group('Ordneransicht', () {
    final docs = [
      _d('b.pdf', size: 300, modified: 20, added: 200),
      _d('A.docx', size: 100, modified: 30, added: 100),
      _d('c.jpg', size: 200, modified: 10, added: 300),
      _d('Verträge/2024/miete.pdf', size: 50, modified: 40, added: 400),
      _d('Verträge/strom.pdf', size: 60, modified: 5, added: 50),
      _d('Fotos/x.png', size: 70, modified: 1, added: 10),
    ];

    test('Oberste Ebene: Eingang steht immer da und zuerst, Ordner vor Dateien, Zähler zählen alles darunter', () {
      final l = AblageBrowse.list(docs, '');
      expect(l.folders.map((f) => f.name), ['Eingang', 'Fotos', 'Verträge']);
      expect(l.folders.map((f) => f.count), [0, 1, 2]);
      expect(l.files.map((f) => f.name), ['A.docx', 'b.pdf', 'c.jpg']);
    });

    test('Unterordner und tiefer', () {
      final l = AblageBrowse.list(docs, 'Verträge');
      expect(l.folders.map((f) => f.path), ['Verträge/2024']);
      expect(l.files.map((f) => f.name), ['strom.pdf']);
      final t = AblageBrowse.list(docs, 'Verträge/2024');
      expect(t.folders, isEmpty);
      expect(t.files.single.name, 'miete.pdf');
      expect(AblageBrowse.list(docs, 'Eingang').files, isEmpty);
    });

    test('Eingang zeigt seine Dateien, wenn welche drin sind', () {
      final l = AblageBrowse.list([_d('Eingang/a.png'), _d('Eingang/b.png')], '');
      expect(l.folders.single.name, 'Eingang');
      expect(l.folders.single.count, 2);
    });

    test('Sortieren nach allen Merkmalen, auf- und absteigend', () {
      List<String> names(AblageSort s, {bool asc = true}) => AblageBrowse.list(docs, '', sort: s, ascending: asc).files.map((f) => f.name).toList();
      expect(names(AblageSort.name), ['A.docx', 'b.pdf', 'c.jpg']);
      expect(names(AblageSort.name, asc: false), ['c.jpg', 'b.pdf', 'A.docx']);
      // Bild < PDF < Textdokument
      expect(names(AblageSort.type), ['c.jpg', 'b.pdf', 'A.docx']);
      expect(names(AblageSort.modified), ['c.jpg', 'b.pdf', 'A.docx']);
      expect(names(AblageSort.modified, asc: false), ['A.docx', 'b.pdf', 'c.jpg']);
      expect(names(AblageSort.added), ['A.docx', 'b.pdf', 'c.jpg']);
      expect(names(AblageSort.size), ['A.docx', 'c.jpg', 'b.pdf']);
      expect(names(AblageSort.size, asc: false), ['b.pdf', 'c.jpg', 'A.docx']);
    });

    test('Gleichstand wird nach Name entschieden (stabile Reihenfolge)', () {
      final same = [_d('z.pdf', size: 1), _d('a.pdf', size: 1), _d('m.pdf', size: 1)];
      expect(AblageBrowse.sortFiles(same, AblageSort.size).map((f) => f.name), ['a.pdf', 'm.pdf', 'z.pdf']);
    });

    test('Ohne Änderungsdatum zählt die Zeit des Ablegens', () {
      final l = AblageBrowse.sortFiles([_d('a', modified: 0, added: 900), _d('b', modified: 500, added: 1)], AblageSort.modified);
      expect(l.map((f) => f.name), ['b', 'a']);
    });

    test('Suche geht durch die ganze Ablage (Name und Ordner), ohne Groß/Klein', () {
      final l = AblageBrowse.list(docs, 'Fotos', query: 'MIETE');
      expect(l.folders, isEmpty);
      expect(l.files.single.name, 'miete.pdf');
      expect(AblageBrowse.list(docs, '', query: 'verträge').files.length, 2);
      expect(AblageBrowse.list(docs, '', query: 'gibtesnicht').files, isEmpty);
    });

    test('Alle Ordner mit Zwischenstufen', () {
      expect(AblageBrowse.allFolders(docs), ['Eingang', 'Fotos', 'Verträge', 'Verträge/2024']);
    });
  });

  group('Ordner verschieben', () {
    test('Pfade umsetzen', () {
      expect(AblageBrowse.rebase('A', 'A', 'B/A'), 'B/A');
      expect(AblageBrowse.rebase('A/x/y', 'A', 'Neu'), 'Neu/x/y');
      expect(AblageBrowse.docsUnder([_d('A/a'), _d('A/b/c'), _d('AB/d'), _d('e')], 'A').map((d) => d.path), ['A/a', 'A/b/c']);
    });

    test('Nicht in sich selbst, nicht in einen Unterordner, nicht dorthin, wo er schon liegt', () {
      expect(AblageBrowse.canMoveFolder('A', 'A'), isFalse);
      expect(AblageBrowse.canMoveFolder('A', 'A/B'), isFalse);
      expect(AblageBrowse.canMoveFolder('A/B', 'A'), isFalse);
      expect(AblageBrowse.canMoveFolder('A', 'AB'), isTrue);
      expect(AblageBrowse.canMoveFolder('A/B', ''), isTrue);
    });
  });

  group('Ordner-Markierung', () {
    AblageDoc d(String name, String folder) => AblageDoc(id: name + folder, rev: 1, name: name, folder: folder, size: 1, modified: 0, sha256: '', created: 5);

    test('Leerer Ordner wird gezeigt, die Markierung nie, und sie zählt nicht', () {
      final docs = [d(AblageBrowse.folderMarker, 'Neu'), d('a.pdf', 'Alt'), d(AblageBrowse.folderMarker, 'Alt')];
      final top = AblageBrowse.list(docs, '');
      expect([for (final f in top.folders) f.name], containsAll(['Neu', 'Alt']));
      expect(top.folders.firstWhere((f) => f.name == 'Neu').count, 0);
      expect(top.folders.firstWhere((f) => f.name == 'Alt').count, 1);
      expect(AblageBrowse.list(docs, 'Neu').files, isEmpty);
      expect(AblageBrowse.list(docs, 'Alt').files.map((f) => f.name), ['a.pdf']);
      expect(AblageBrowse.list(docs, '', query: 'ordner').files, isEmpty);
    });

    test('Verschachtelter leerer Ordner und Ordnerliste', () {
      final docs = [d(AblageBrowse.folderMarker, 'A/B')];
      expect(AblageBrowse.allFolders(docs), containsAll(['A', 'A/B']));
      expect(AblageBrowse.list(docs, 'A').folders.single.name, 'B');
    });

    test('Beim Verschieben des Ordners zieht die Markierung mit', () {
      final docs = [d(AblageBrowse.folderMarker, 'A')];
      expect(AblageBrowse.docsUnder(docs, 'A'), hasLength(1));
    });
  });
}
