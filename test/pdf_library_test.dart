import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

PdfBook _b(String root, String rel, {int modified = 0}) =>
    PdfBook(rootName: root, rel: rel, uri: 'content://x/$rel', size: 10, modified: modified);

void main() {
  final lib = PdfLibrary.instance;

  setUp(() {
    lib.roots
      ..clear()
      ..addAll([PdfRoot(uri: 'u1', name: 'SD'), PdfRoot(uri: 'u2', name: 'Leer')]);
    lib.books = [
      _b('SD', 'lose.pdf'),
      _b('SD', 'Bücher/Roman.pdf'),
      _b('SD', 'Bücher/Kategorie/tief.pdf'),
      _b('SD', 'Zeitschriften/Heft 2.pdf', modified: 5),
      _b('SD', 'Zeitschriften/Heft 1.pdf', modified: 9),
    ];
    lib.favorites.clear();
    lib.lastOpened.clear();
    lib.sort = PdfSort.name;
  });

  test('Buchfelder: Titel, Ordner, Schlüssel', () {
    final b = _b('SD', 'Bücher/Kategorie/tief.pdf');
    expect(b.title, 'tief');
    expect(b.fileName, 'tief.pdf');
    expect(b.folder, 'Bücher/Kategorie');
    expect(b.key, 'SD/Bücher/Kategorie/tief.pdf');
    expect(_b('SD', 'lose.PDF').title, 'lose');
    expect(_b('SD', 'lose.pdf').folder, '');
  });

  test('Regale: Favoriten zuerst, dann Wurzel und Ordner alphabetisch (N2)', () {
    final s = lib.shelves();
    expect(s.first.favorites, isTrue);
    expect([for (final x in s.skip(1)) x.title], ['Bücher', 'Leer', 'SD', 'Zeitschriften']);
    // Wurzel ohne PDFs erscheint trotzdem als leeres Regal.
    expect(s.any((x) => x.rootName == 'Leer' && x.folder.isEmpty), isTrue);
  });

  test('Sortierung nach Name, Änderung und zuletzt geöffnet', () {
    final z = lib.books.where((b) => b.folder == 'Zeitschriften');
    expect([for (final b in lib.sorted(z)) b.title], ['Heft 1', 'Heft 2']);
    lib.sort = PdfSort.modified;
    expect([for (final b in lib.sorted(z)) b.title], ['Heft 1', 'Heft 2']);
    lib.sort = PdfSort.lastOpened;
    lib.lastOpened['SD/Zeitschriften/Heft 2.pdf'] = 100;
    expect([for (final b in lib.sorted(z)) b.title], ['Heft 2', 'Heft 1']);
  });

  test('Favoriten: Schlüssel und Umbenennen der Wurzel', () async {
    final b = lib.books.first;
    lib.favorites.add(b.key);
    expect(lib.isFavorite(b), isTrue);
    expect(lib.byKey(b.key), same(b));
    expect(lib.byKey('SD/gibt-es-nicht.pdf'), isNull);
    await lib.renameRoot(lib.roots.first, 'Karte');
    expect(lib.favorites, contains('Karte/lose.pdf'));
    expect(lib.byKey('Karte/lose.pdf'), isNotNull);
    expect(lib.byKey('SD/lose.pdf'), isNull);
  });
}
