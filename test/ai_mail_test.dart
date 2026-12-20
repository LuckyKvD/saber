import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_mail.dart';

void main() {
  test('Antwort mit Text drumherum und Zaun wird gelesen', () {
    const answer = '''Hier das Ergebnis:
```json
{"termine":[{"titel":"Besprechung","start":"2027-01-14T10:30","ende":"2027-01-14T11:30","ort":"Raum 3","hinweis":"Unterlagen mitbringen"},
{"titel":"Betriebsferien","start":"2027-02-01","ende":"2027-02-05","ort":"","hinweis":""}],
"aufgaben":[{"titel":"Rechnung prüfen","faellig":"2027-01-10","hinweis":""},{"titel":"Rückruf","faellig":null,"hinweis":""}]}
```''';
    final f = AiMail.parseFindings(answer);
    expect(f.events, hasLength(2));
    expect(f.events[0].title, 'Besprechung');
    expect(f.events[0].start, DateTime(2027, 1, 14, 10, 30));
    expect(f.events[0].end, DateTime(2027, 1, 14, 11, 30));
    expect(f.events[0].allDay, isFalse);
    expect(f.events[0].place, 'Raum 3');
    expect(f.events[1].allDay, isTrue);
    expect(f.events[1].start, DateTime(2027, 2, 1));
    expect(f.tasks, hasLength(2));
    expect(f.tasks[0].due, DateTime(2027, 1, 10));
    expect(f.tasks[0].dueHasTime, isFalse);
    expect(f.tasks[1].due, isNull);
  });

  test('Ungültige Einträge werden übersprungen, Unsinn liefert leere Listen', () {
    final f = AiMail.parseFindings('{"termine":[{"titel":"","start":"2027-01-01"},{"titel":"Ohne Datum","start":"bald"},{"titel":"Falscher Monat","start":"2027-13-01"},{"titel":"Ok","start":"2027-03-04T25:00"}],"aufgaben":[{"titel":"  "}]}');
    expect(f.isEmpty, isTrue);
    expect(AiMail.parseFindings('Es gibt nichts.').isEmpty, isTrue);
    expect(AiMail.parseFindings('{kaputt').isEmpty, isTrue);
    expect(AiMail.parseFindings('{"termine":"x","aufgaben":5}').isEmpty, isTrue);
  });

  test('Ende vor Beginn wird verworfen', () {
    final f = AiMail.parseFindings('{"termine":[{"titel":"A","start":"2027-01-02T10:00","ende":"2027-01-02T09:00"}],"aufgaben":[]}');
    expect(f.events.single.end, isNull);
  });

  test('Aufträge: Kürzung, Wunsch, Briefing', () {
    final long = 'x' * (AiMail.maxChars + 500);
    expect(AiMail.summaryRequest(long).length, lessThan(AiMail.maxChars + 100));
    expect(AiMail.summaryRequest(long), contains('gekürzt'));
    expect(AiMail.replyRequest('Hallo', ' bitte Termin absagen '), contains('Auftrag für die Antwort: bitte Termin absagen'));
    expect(AiMail.replyRequest('Hallo', ''), contains('passende, höfliche Antwort'));
    final b = AiMail.briefingRequest(today: DateTime(2027, 1, 4), events: ['09:00 Besprechung'], tasks: [], missedCalls: []);
    expect(b, contains('Montag, 2027-01-04'));
    expect(b, contains('- 09:00 Besprechung'));
    expect(b, contains('Aufgaben:\n(keine)'));
    expect(AiMail.extractSystem(DateTime(2027, 1, 4)), contains('2027-01-04'));
  });

  test('Antwortentwurf als Quill-Delta', () {
    expect(AiMail.replyDelta('  Hallo\nWelt  '), [
      {'insert': 'Hallo\nWelt\n\n'},
    ]);
  });
}
