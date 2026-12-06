import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/task_text_parser.dart';

void main() {
  final now = DateTime(2026, 12, 7, 10); // Montag

  test('Datum, Uhrzeit und Dringlichkeit wandern in die Felder, der Rest bleibt Titel', () {
    final r = TaskTextParser.parse('Angebot schreiben bis Freitag 14 Uhr dringend', now);
    expect(r.title, 'Angebot schreiben');
    expect(r.due, DateTime(2026, 12, 11, 14));
    expect(r.hasTime, isTrue);
    expect(r.priority, 1);
  });

  test('Tags und morgen', () {
    final r = TaskTextParser.parse('Steuer vorbereiten morgen #Privat #Geld', now);
    expect(r.title, 'Steuer vorbereiten');
    expect(r.due, DateTime(2026, 12, 8));
    expect(r.hasTime, isFalse);
    expect(r.tags, ['Privat', 'Geld']);
  });

  test('Nur Uhrzeit: heute, wenn noch nicht vorbei, sonst morgen', () {
    expect(TaskTextParser.parse('Anruf um 15:30', now).due, DateTime(2026, 12, 7, 15, 30));
    expect(TaskTextParser.parse('Anruf um 9 Uhr', now).due, DateTime(2026, 12, 8, 9));
  });

  test('Datum mit Punkten und Monatsname, niedrige Priorität', () {
    expect(TaskTextParser.parse('Rechnung zahlen am 15.12.', now).due, DateTime(2026, 12, 15));
    final r = TaskTextParser.parse('Keller aufräumen 3. Januar unwichtig', now);
    expect(r.due, DateTime(2027, 1, 3));
    expect(r.priority, 9);
    expect(r.title, 'Keller aufräumen');
  });

  test('Nichts erkannt: Titel unverändert; Nur-Datum-Text behält Originaltitel', () {
    final r = TaskTextParser.parse('Milch kaufen', now);
    expect(r.title, 'Milch kaufen');
    expect(r.foundAnything, isFalse);
    expect(TaskTextParser.parse('morgen', now).title, 'morgen');
  });

  test('„morgens“ oder „Mittwochsrunde“ lösen nichts aus', () {
    expect(TaskTextParser.parse('Mittwochsrunde planen', now).due, isNull);
  });
}
