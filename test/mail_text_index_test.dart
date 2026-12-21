import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/search/ai_search.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/search/index_location.dart';
import 'package:saber/data/search/mail_text_index.dart';

Future<List<int>> _enc(List<int> d) async => [7, ...d.map((b) => b ^ 0x5a)];
Future<List<int>> _dec(List<int> d) async {
  if (d.isEmpty || d.first != 7) throw StateError('falscher Schlüssel');
  return [for (final b in d.skip(1)) b ^ 0x5a];
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('feder-idx'));
  tearDown(() {
    IndexLocation.testInternal = null;
    IndexLocation.testSd = null;
    tmp.deleteSync(recursive: true);
  });

  test('Mailtext: nur Text, HTML wird zu Text', () {
    const raw = 'From: a@example.org\r\nTo: b@example.org\r\nSubject: Hi\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nGrüße zum Vertrag 4711.\r\n';
    expect(MailTextIndex.textOf(raw), 'Grüße zum Vertrag 4711.');
    const html = 'From: a@example.org\r\nSubject: Hi\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Hallo <b>Welt</b></p>\r\n';
    expect(MailTextIndex.textOf(html), contains('Hallo'));
  });

  test('Mailtext-Index: speichern, laden, suchen, Umlaute, Tippfehler, falscher Schlüssel', () async {
    final f = File('${tmp.path}/mailtext.fai');
    final idx = MailTextIndex(f, encrypt: _enc, decrypt: _dec);
    await idx.put('k1', 'a', 'INBOX', 1, 'Bitte die Kündigung der Versicherung bis Freitag senden.');
    await idx.put('k2', 'a', 'INBOX', 2, 'Treffen am Montag um zehn Uhr.');
    await idx.save();
    expect(f.readAsBytesSync().first, 7); // nicht im Klartext
    expect(String.fromCharCodes(f.readAsBytesSync()), isNot(contains('Versicherung')));

    final again = MailTextIndex(f, encrypt: _enc, decrypt: _dec);
    expect(await again.size(), 2);
    final h = await again.search('kuendigung versicherung');
    expect(h.single.uid, 1);
    expect(h.single.snippet, contains('Kündigung'));
    expect(await again.search('versicherrung'), isEmpty);
    final f2 = await again.search('versicherrung', fuzzy: true);
    expect(f2.single.uid, 1);
    expect(f2.single.fuzzy, isTrue);

    final wrong = MailTextIndex(f, encrypt: _enc, decrypt: (d) async => throw StateError('anderer Schlüssel'));
    expect(await wrong.size(), 0); // wird neu aufgebaut, kein Absturz
  });

  test('Index auslagern und zurückholen', () async {
    final a = Directory('${tmp.path}/intern')..createSync();
    final b = Directory('${tmp.path}/sd/search-index');
    IndexLocation.testInternal = a;
    IndexLocation.testSd = b;
    File('${a.path}/mailtext.fai').writeAsBytesSync([1, 2, 3, 4]);
    File('${a.path}/ablage_search.fai').writeAsBytesSync([9, 9]);
    expect(await IndexLocation.onSd(), isFalse);
    expect(await IndexLocation.moveTo(sdCard: true), isNull);
    expect(await IndexLocation.onSd(), isTrue);
    expect(File('${b.path}/mailtext.fai').readAsBytesSync(), [1, 2, 3, 4]);
    expect(File('${a.path}/mailtext.fai').existsSync(), isFalse);
    expect(await IndexLocation.bytes(), 6);
    expect(await IndexLocation.moveTo(sdCard: false), isNull);
    expect(await IndexLocation.onSd(), isFalse);
    expect(File('${a.path}/ablage_search.fai').readAsBytesSync(), [9, 9]);
  });

  test('SD-Karte fehlt: nichts wird verschoben', () async {
    final a = Directory('${tmp.path}/intern')..createSync();
    IndexLocation.testInternal = a;
    File('${a.path}/mailtext.fai').writeAsBytesSync([1]);
    expect(await IndexLocation.moveTo(sdCard: true), isNotNull);
    expect(File('${a.path}/mailtext.fai').existsSync(), isTrue);
    expect(await IndexLocation.onSd(), isFalse);
  });

  test('KI-Suche: Suchwörter, Auswahl, Text vor dem Senden, Antwort', () async {
    expect(AiSearch.keywords('Wie hoch war die Rechnung von Müller im März?'), ['hoch', 'Rechnung', 'Müller', 'März']);
    final s = GlobalSearch(
      GlobalData(
        mailText: (q, {fuzzy = false}) async => [
          if (!fuzzy) const GlobalHit(kind: GlobalKind.mail, title: 'Rechnung März', subtitle: 'Müller · 04.03.2026', snippet: 'Betrag 120 Euro fällig', score: 70),
        ],
      ),
    );
    final c = await AiSearch.candidates(s, 'Wie hoch war die Rechnung von Müller?');
    expect(c, isNotEmpty);
    final p = AiSearch.prompt('Wie hoch war die Rechnung?', c);
    expect(p, contains('Frage:'));
    expect(p, contains('[1] (Mail)'));
    expect(p, contains('120 Euro'));
    String? sent;
    final a = await AiSearch.ask('Frage?', c, complete: ({required system, required user, int maxTokens = 0}) async {
      sent = user;
      return 'Antwort [1]';
    });
    expect(a, 'Antwort [1]');
    expect(sent, p.replaceFirst('Wie hoch war die Rechnung?', 'Frage?'));
    final follow = AiSearch.prompt('Rechnung Müller nur 2025', c, previous: 'Es gibt zwei Rechnungen [1].');
    expect(follow, contains('bisherige Antwort'));
    expect(follow, contains('zwei Rechnungen'));
    expect(follow, contains('[1] (Mail)'));
    expect(AiSearch.excerptOf(GlobalHit(kind: GlobalKind.mail, title: 'x', subtitle: '', snippet: 'a' * 2000, score: 1)).length, lessThan(AiSearch.maxExcerpt + 10));
  });
}
