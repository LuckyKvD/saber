import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/flavor_config.dart';

void main() {
  final fav = Favorites.instance;

  setUpAll(FlavorConfig.setup);
  setUp(fav.reset);

  test('Art und Titel nach Pfad', () {
    expect(Favorites.kindOf('/Tabellen/Budget'), FavKind.sheet);
    expect(Favorites.kindOf('/Dokumente/Brief'), FavKind.doc);
    expect(Favorites.kindOf('/Regal/Notiz'), FavKind.note);
    expect(const FavItem(FavKind.note, '/Regal/Notiz').title, 'Notiz');
    expect(const FavItem(FavKind.pdf, 'SD/Bücher/Roman.pdf').title, 'Roman');
    expect(const FavItem(FavKind.sheet, '/Tabellen/Budget').route, contains('/sheet?path='));
    expect(const FavItem(FavKind.pdf, 'SD/a b.pdf').route, contains('key=SD%2Fa+b.pdf'));
  });

  test('Markieren und wieder herausnehmen', () async {
    expect(fav.isFav('/A/B'), isFalse);
    await fav.toggle('/A/B');
    expect(fav.isFav('/A/B'), isTrue);
    await fav.toggle('/A/B');
    expect(fav.isFav('/A/B'), isFalse);
  });

  test('Abgleich: je Eintrag gewinnt die neuere Zeit', () async {
    await fav.toggle('/lokal/neu'); // an, jetzt
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = fav.merge({
      'fav': {
        '/lokal/neu': [0, now - 100000], // älter: darf nicht gewinnen
        '/fremd/x': [1, now],
        '/fremd/y': [0, now],
      },
    });
    expect(changed, isTrue);
    expect(fav.isFav('/lokal/neu'), isTrue);
    expect(fav.isFav('/fremd/x'), isTrue);
    expect(fav.isFav('/fremd/y'), isFalse);

    // Neuere Entfernung auf dem anderen Gerät setzt sich durch
    fav.merge({
      'fav': {'/fremd/x': [0, now + 5000]},
    });
    expect(fav.isFav('/fremd/x'), isFalse);
  });

  test('Abgleich mit identischem oder kaputtem Stand ändert nichts', () async {
    await fav.toggle('/a');
    expect(fav.merge(fav.toJson().cast<String, dynamic>()), isFalse);
    expect(fav.merge({'fav': 'kaputt'}), isFalse);
    expect(fav.merge({'fav': {'/b': 'x'}}), isFalse);
    expect(fav.isFav('/a'), isTrue);
  });

  test('Verschieben nimmt den Favoriten mit', () async {
    await fav.toggle('/Alt/Notiz');
    fav.moved('/Alt/Notiz', '/Neu/Notiz');
    expect(fav.isFav('/Alt/Notiz'), isFalse);
    expect(fav.isFav('/Neu/Notiz'), isTrue);
    fav.moved('/Nicht/Favorit', '/Egal');
    expect(fav.isFav('/Egal'), isFalse);
  });

  test('Änderungen melden sich bei Zuhörern und beim Abgleich', () async {
    var heard = 0;
    var synced = 0;
    fav.addListener(() => heard++);
    fav.onChanged = () => synced++;
    addTearDown(() => fav.onChanged = null);
    await fav.toggle('/x');
    expect(heard, 1);
    expect(synced, 1);
  });
}
