import 'package:saber/data/day_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/diary_export.dart';

void main() {
  final e1 = Diary.pathFor(DateTime(2026, 3, 31));
  final e2 = Diary.pathFor(DateTime(2026, 4, 1));
  final e3 = Diary.pathFor(DateTime(2026, 4, 15));
  final e4 = Diary.pathFor(DateTime(2026, 4, 30));
  final e5 = Diary.pathFor(DateTime(2026, 5, 1));

  test('Zeitraum: Randtage zählen mit, außerhalb nicht', () {
    final r = DiaryExport.inRange([e1, e2, e3, e4, e5], DateTime(2026, 4, 1), DateTime(2026, 4, 30));
    expect(r, [e2, e3, e4]);
  });

  test('Zeitraum: Uhrzeit spielt keine Rolle, vertauschte Grenzen werden geordnet', () {
    final r = DiaryExport.inRange([e1, e2, e3, e4, e5], DateTime(2026, 4, 15, 23, 59), DateTime(2026, 4, 1, 0, 1));
    expect(r, [e2, e3]);
  });

  test('Zeitraum: ein einzelner Tag, und Namen ohne Datum fallen heraus', () {
    expect(DiaryExport.inRange([e3, '/Tagebuch/irgendwas'], DateTime(2026, 4, 15), DateTime(2026, 4, 15)), [e3]);
  });

  test('Tagesbilanz für das PDF: Abschnitte nur mit Inhalt, Gesundheit abschaltbar', () {
    final log = DayLog(health: const {'steps': 1234}, films: const {'Erfundener Film': 100});
    expect(DiaryExport.daySections(log).map((s) => s.$1), ['Gesundheit', 'Filme und Serien']);
    expect(DiaryExport.daySections(log, health: false).map((s) => s.$1), ['Filme und Serien']);
  });
}
