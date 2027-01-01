import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/mediathek_kind.dart';
import 'package:saber/data/kino/xmltv.dart';
import 'package:saber/data/kino/xmltv_store.dart';
import 'package:saber/pages/kino/program_page.dart';

String stamp(DateTime d) {
  String t(int n) => n.toString().padLeft(2, '0');
  final u = d.toUtc();
  return '${u.year}${t(u.month)}${t(u.day)}${t(u.hour)}${t(u.minute)}00 +0000';
}

final day = DateTime(2031, 3, 5);

String sample() =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="a.example"><display-name>ZDF HD</display-name></channel>
  <channel id="b.example"><display-name>Fremdsender</display-name></channel>
  <programme start="${stamp(day.add(const Duration(hours: 20, minutes: 15)))}" stop="${stamp(day.add(const Duration(hours: 21, minutes: 45)))}" channel="a.example">
    <title lang="de">Die Reise</title><desc>Ein Weg.</desc><category>Spielfilm</category>
  </programme>
  <programme start="${stamp(day.add(const Duration(hours: 21, minutes: 45)))}" stop="${stamp(day.add(const Duration(hours: 22, minutes: 15)))}" channel="a.example">
    <title>Spätnachrichten</title><category>Nachrichten</category>
  </programme>
  <programme start="${stamp(day.add(const Duration(hours: 20)))}" stop="${stamp(day.add(const Duration(hours: 21)))}" channel="b.example">
    <title>Anderes</title>
  </programme>
</tv>''';

Future<File> temp(List<int> bytes) async {
  final dir = await Directory.systemTemp.createTemp('xmltv');
  addTearDown(() => dir.delete(recursive: true));
  return File('${dir.path}/datei')..writeAsBytesSync(bytes);
}

Future<TvProgram> read(File f, {Set<String> chosen = const {}}) =>
    Xmltv.parse([f], chosen: chosen, from: day, to: day.add(const Duration(days: 2)));

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Zeit mit Zeitzone', () {
    expect(Xmltv.time('20310305201500 +0100')!.toUtc(), DateTime.utc(2031, 3, 5, 19, 15));
    expect(Xmltv.time('203103052015'), DateTime(2031, 3, 5, 20, 15));
    expect(Xmltv.time('kaputt'), isNull);
  });

  test('Vorauswahl nimmt bekannte Sender; eigene Wahl gewinnt', () async {
    final f = await temp(utf8.encode(sample()));
    final p = await read(f);
    expect([for (final s in p.shows) s.title], ['Die Reise', 'Spätnachrichten']);
    expect(p.channels.length, 2);
    expect(p.chosen, {'a.example'});
    expect((await read(f, chosen: {'b.example'})).shows.single.title, 'Anderes');
  });

  test('gepackte Datei, Spielfilm erkannt', () async {
    final p = await read(await temp(gzip.encode(utf8.encode(sample()))));
    expect(p.shows.first.isFilm, isTrue);
    expect(p.shows.last.isFilm, isFalse);
    expect(MediathekKind.of(p.shows.first.toItem('ZDF')), MediathekKind.film);
  });

  test('nur https-Adressen', () {
    expect(XmltvStore.parseAddresses('https://example.org/a.xml\nhttp://example.org/b.xml  unsinn'), ['https://example.org/a.xml']);
  });

  testWidgets('Seite: nach Sendern, Filter Spielfilme', (tester) async {
    final program = TvProgram(
      channels: const {'a': 'ZDF'},
      shows: [
        TvShow(channel: 'a', start: day.add(const Duration(hours: 18)), end: day.add(const Duration(hours: 19)), title: 'Vorabend'),
        TvShow(channel: 'a', start: day.add(const Duration(hours: 20)), end: day.add(const Duration(hours: 22)), title: 'Die Reise', category: 'Spielfilm'),
      ],
    );
    await tester.pumpWidget(MaterialApp(home: ProgramPage(preview: program, clock: () => day.add(const Duration(hours: 12)))));
    await tester.pumpAndSettle();
    expect(find.text('ZDF'), findsOneWidget);
    expect(find.text('Vorabend'), findsOneWidget);
    await tester.tap(find.text('Spielfilme'));
    await tester.pumpAndSettle();
    expect(find.text('Vorabend'), findsNothing);
    expect(find.text('Die Reise'), findsOneWidget);
  });
}
