import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';

LauncherApp _a(String pkg, String label, {bool work = false}) =>
    LauncherApp(package: pkg, cls: 'Main', label: label, profile: work ? 10 : 0, work: work);

void main() {
  final apps = [
    _a('com.whatsapp', 'WhatsApp'),
    _a('com.whatsapp', 'WhatsApp', work: true),
    _a('org.thoughtcrime.securesms', 'Signal'),
    _a('com.example.mail', 'Mail'),
  ];

  test('Speicherformat: leer und kaputt gelten als nicht gespeichert', () {
    expect(LauncherFavorites.parse(''), isNull);
    expect(LauncherFavorites.parse('{kaputt'), isNull);
    expect(LauncherFavorites.parse('[]'), isEmpty);
    expect(LauncherFavorites.parse(LauncherFavorites.encode(['a', 'b'])), ['a', 'b']);
  });

  test('Favoriten: Reihenfolge bleibt, nicht installierte fallen weg, private App vor Arbeitsprofil', () {
    final f = LauncherFavorites.favoriteApps(apps, ['org.thoughtcrime.securesms', 'ch.threema.app', 'com.whatsapp']);
    expect([for (final a in f) a.package], ['org.thoughtcrime.securesms', 'com.whatsapp']);
    expect(f.last.work, isFalse);
  });

  test('Hinweise: nur Apps mit Zähler, viele zuerst, je Paket eine', () {
    final h = LauncherFavorites.hintApps(apps, {'com.whatsapp': 3, 'org.thoughtcrime.securesms': 3, 'com.example.mail': 0});
    expect([for (final a in h) a.package], ['org.thoughtcrime.securesms', 'com.whatsapp']);
    expect(LauncherFavorites.hintApps(apps, {'org.thoughtcrime.securesms': 1, 'com.whatsapp': 5}).first.package, 'com.whatsapp');
    expect(LauncherFavorites.total({'a': 2, 'b': 3}), 5);
  });

  test('Umschalten fügt hinten an oder entfernt', () {
    expect(LauncherFavorites.toggled(['a'], 'b'), ['a', 'b']);
    expect(LauncherFavorites.toggled(['a', 'b'], 'a'), ['b']);
  });

  test('Favorit verschieben: vor ein anderes, ans Ende, unbekannte ändern nichts', () {
    const l = ['a', 'b', 'c', 'd'];
    expect(LauncherFavorites.movedBefore(l, 'd', 'a'), ['d', 'a', 'b', 'c']);
    expect(LauncherFavorites.movedBefore(l, 'a', 'c'), ['b', 'a', 'c', 'd']);
    expect(LauncherFavorites.movedBefore(l, 'a', null), ['b', 'c', 'd', 'a']);
    expect(LauncherFavorites.movedBefore(l, 'a', 'a'), l);
    expect(LauncherFavorites.movedBefore(l, 'x', 'a'), l);
    expect(LauncherFavorites.movedBefore(l, 'a', 'x'), l);
  });
}
