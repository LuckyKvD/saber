import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';

void main() {
  final start = DateTime(2026, 12, 21, 14, 5);
  CallEntry entry(String number, DateTime date) => CallEntry(number: number, type: 1, date: date, duration: 60);

  setUp(CallNotes.resetForTest);

  group('Texte', () {
    test('Kopfzeile mit Name und Nummer', () {
      final c = CallInfo(number: '0123456789', name: 'Erika Muster', start: start);
      expect(CallNotes.headerFor(c), 'Anruf von Erika Muster (0123456789) · 21.12.2026 14:05');
    });

    test('Kopfzeile nur mit Nummer, nur mit Name, ohne alles', () {
      expect(CallNotes.headerFor(CallInfo(number: '0123', name: '', start: start)), 'Anruf von 0123 · 21.12.2026 14:05');
      expect(CallNotes.headerFor(CallInfo(number: '', name: 'Max', start: start)), 'Anruf von Max · 21.12.2026 14:05');
      expect(CallNotes.headerFor(CallInfo(number: '', name: '', start: start)), 'Anruf von unbekannt · 21.12.2026 14:05');
    });

    test('Lesezeichen ist kurz und trägt das Datum', () {
      final c = CallInfo(number: '0123', name: 'Max', start: start);
      expect(CallNotes.bookmarkFor(c), 'Anruf 21.12. 14:05 Max');
    });
  });

  group('Datei', () {
    test('Schreiben und Lesen ergibt dieselben Verbindungen', () {
      final l = [CallNoteLink(tail: '123456789', start: start.millisecondsSinceEpoch, page: 3, bookmark: 'Anruf 21.12. 14:05 Max')];
      final back = CallNotes.tryParse(CallNotes.encode(l))!;
      expect(back.single.tail, '123456789');
      expect(back.single.page, 3);
      expect(back.single.start, start.millisecondsSinceEpoch);
      expect(back.single.bookmark, 'Anruf 21.12. 14:05 Max');
    });

    test('Kaputte oder zu neue Dateien werden abgelehnt', () {
      expect(CallNotes.tryParse('kein json'), isNull);
      expect(CallNotes.tryParse('{"v":99,"links":[]}'), isNull);
      expect(CallNotes.tryParse('{"v":1,"links":[{"t":"x"}]}'), isEmpty);
    });
  });

  group('Zuordnung', () {
    setUp(() {
      CallNotes.setLinksForTest([
        CallNoteLink(tail: '123456789', start: start.millisecondsSinceEpoch, page: 2, bookmark: 'b'),
      ]);
    });

    test('gleiche Nummer, Beginn wenige Sekunden verschoben: gefunden', () {
      final e = entry('0123456789', start.add(const Duration(seconds: 40)));
      expect(CallNotes.linkFor(e)?.page, 2);
    });

    test('Nummer mit Ländervorwahl und Leerzeichen: gefunden', () {
      final e = entry('+49 123 456789', start);
      expect(CallNotes.linkFor(e)?.page, 2);
    });

    test('andere Nummer oder anderer Zeitpunkt: nicht gefunden', () {
      expect(CallNotes.linkFor(entry('0999999999', start)), isNull);
      expect(CallNotes.linkFor(entry('0123456789', start.add(const Duration(hours: 1)))), isNull);
    });
  });

  group('Ablauf', () {
    test('ohne offenes Notizbuch: Gespräch wartet, Notizbuch wird geöffnet', () async {
      String? opened;
      await CallNotes.start((p) => opened = p);
      expect(opened, CallNotes.notebook);
      expect(CallNotes.takePending('/andere'), isNull);
      expect(CallNotes.takePending(CallNotes.notebook), isNotNull);
      expect(CallNotes.takePending(CallNotes.notebook), isNull);
    });

    test('mit offenem Notizbuch: Seite dort anlegen, nichts neu öffnen', () async {
      final owner = Object();
      CallInfo? got;
      CallNotes.attach(CallNotes.notebook, owner, (c) => got = c);
      String? opened;
      await CallNotes.start((p) => opened = p);
      expect(got, isNotNull);
      expect(opened, isNull);
      CallNotes.detach(owner);
      await CallNotes.start((p) => opened = p);
      expect(opened, CallNotes.notebook);
    });

    test('anderes Notizbuch meldet sich nicht an', () async {
      CallNotes.attach('/Schnellnotiz', Object(), (_) => fail('darf nicht aufgerufen werden'));
      String? opened;
      await CallNotes.start((p) => opened = p);
      expect(opened, CallNotes.notebook);
    });
  });
}
