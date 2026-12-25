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
    lib.shelfOrder.clear();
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
    expect([for (final x in s.skip(1)) x.title], ['Bücher', 'SD', 'Zeitschriften']);
    // Eine Wurzel ohne PDFs direkt darin ist kein Regal (nur ihre Unterordner).
    expect(s.any((x) => x.rootName == 'Leer'), isFalse);
  });

  test('Regale lassen sich verschieben, Favoriten bleiben vorn', () async {
    await lib.moveShelf(3, 1);
    expect([for (final x in lib.shelves().skip(1)) x.title], ['Zeitschriften', 'Bücher', 'SD']);
    await lib.moveShelf(2, 0);
    expect(lib.shelves().first.favorites, isTrue);
    expect(lib.shelves()[1].title, 'Bücher');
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

  test('Lesestand: Seite von Seiten und Prozent', () {
    final b = _b('SD', 'Zeitschriften/Heft 1.pdf');
    lib.lastPage.clear();
    lib.pageCount.clear();
    expect(lib.readFraction(b), isNull);
    lib.pageCount[b.key] = 90;
    expect(lib.readFraction(b), isNull);
    lib.lastPage[b.key] = 0;
    expect(lib.readLabel(b), isNull);
    lib.lastPage[b.key] = 29;
    expect(lib.readFraction(b), closeTo(30 / 90, 1e-9));
    expect(lib.readLabel(b), 'Seite 30 von 90 · 33 %');
    lib.lastPage[b.key] = 89;
    expect(lib.readLabel(b), 'Seite 90 von 90 · 100 %');
    lib.lastPage.clear();
    lib.pageCount.clear();
  });
}
