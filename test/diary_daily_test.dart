import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/notify/diary_daily.dart';

void main() {
  final entries = [for (final d in [DateTime(2019, 1, 2), DateTime(2025, 1, 2), DateTime(2030, 1, 2), DateTime(2030, 3, 4)]) Diary.pathFor(d)];

  test('Je Tag eine Meldung, Wahl bleibt beim Neuplanen, keine ganz neuen Einträge', () {
    final now = DateTime(2030, 1, 5, 12);
    final a = DiaryDaily.plan(entries: entries, now: now, minute: 19 * 60);
    expect(a.length, DiaryDaily.days);
    expect(a.first.when, DateTime(2030, 1, 5, 19));
    final b = DiaryDaily.plan(entries: entries, now: now.add(const Duration(hours: 2)), minute: 19 * 60);
    expect(b.first.extra['path'], a.first.extra['path']);
    expect(a.first.extra['path'], isNot(entries[2]));
    expect(a.first.body, isNot(contains(entries.first)));
    expect(DiaryDaily.plan(entries: const [], now: now, minute: 0), isEmpty);
  });

  test('Heute in früheren Jahren: nur derselbe Tag, neueste zuerst', () {
    expect(Diary.onThisDay(entries, DateTime(2030, 1, 2)), [entries[1], entries[0]]);
    expect(Diary.onThisDay(entries, DateTime(2030, 1, 3)), isEmpty);
  });
}
