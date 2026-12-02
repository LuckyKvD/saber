import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

void main() {
  test('Favoriten-Abgleich: neuere Änderung gewinnt, Entfernen wandert, Altbestand bleibt', () async {
    final lib = PdfLibrary.instance;
    lib.favorites
      ..clear()
      ..addAll({'Bücher/alt.pdf', 'Bücher/a.pdf'});
    lib.favTimes
      ..clear()
      ..['Bücher/a.pdf'] = 100;
    lib.favoriteFolders.clear();
    lib.folderTimes.clear();

    // anderes Gerät: a.pdf später entfernt, b.pdf neu, alt.pdf vor langer Zeit entfernt (t=0 = gleich alt)
    final changed = await lib.mergeFavorites({
      'v': 1,
      'b': {
        'Bücher/a.pdf': [0, 200],
        'Bücher/b.pdf': [1, 150],
        'Bücher/alt.pdf': [0, 0],
      },
      'f': {
        'Bücher/Ordner': [1, 120],
      },
    });
    expect(changed, isTrue);
    expect(lib.favorites, {'Bücher/alt.pdf', 'Bücher/b.pdf'});
    expect(lib.favoriteFolders, {'Bücher/Ordner'});

    // älterer Stand ändert nichts
    final again = await lib.mergeFavorites({
      'v': 1,
      'b': {
        'Bücher/a.pdf': [1, 120],
      },
    });
    expect(again, isFalse);
    expect(lib.favorites.contains('Bücher/a.pdf'), isFalse);

    final out = lib.favoritesJson();
    expect((out['b']! as Map)['Bücher/a.pdf'], [0, 200]);
    expect((out['b']! as Map)['Bücher/b.pdf'], [1, 150]);
    expect((out['b']! as Map)['Bücher/alt.pdf'], [1, 0]);
  });
}
