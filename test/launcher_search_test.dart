import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/app_search.dart';
import 'package:saber/pages/launcher/all_apps_page.dart';

void main() {
  test('normalize: Umlaute, Sonderzeichen, Groß/Klein', () {
    expect(AppSearch.normalize('Östereich-Äpp!'), 'ostereichapp');
    expect(AppSearch.normalize('Straße'), 'strasse');
  });

  test('Rang: Anfang vor enthalten vor verstreut vor Tippfehler', () {
    expect(AppSearch.rank('WhatsApp', 'what'), 0);
    expect(AppSearch.rank('Google Maps', 'maps'), 0);
    expect(AppSearch.rank('WhatsApp', 'tsap'), 1);
    expect(AppSearch.rank('WhatsApp', 'wtsp'), 2);
    expect(AppSearch.rank('WhatsApp', 'whatsap'), 0);
    expect(AppSearch.rank('Kalender', 'kalnder'), 2);
    expect(AppSearch.rank('Kalender', 'klaender'), isNotNull);
  });

  test('Tippfehler durch Vertauschung', () {
    expect(AppSearch.rank('Spotify', 'sptoify'), isNotNull);
  });

  test('kein Treffer', () {
    expect(AppSearch.rank('Kamera', 'xyz'), isNull);
    expect(AppSearch.rank('Kamera', 'zzzz'), isNull);
  });

  test('leere Suche zeigt alles', () {
    expect(AppSearch.rank('Irgendwas', '  '), 0);
  });

  test('Buchstabe für die Leiste', () {
    expect(_letter('Äpfel'), 'A');
    expect(_letter('1Password'), '#');
    expect(_letter(''), '#');
  });
}

String _letter(String s) => AllAppsPageTestHook.letterOf(s);
