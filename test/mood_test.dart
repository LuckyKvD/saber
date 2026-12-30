import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/mood_notice.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/notify/later_dialog.dart';
import 'package:saber/pages/move/mood_page.dart';
import 'package:saber/pages/move/mood_prompt.dart';

class _Store implements MoveStore {
  String? text;
  @override
  Future<String?> load() async => text;
  @override
  Future<void> save(String t) async => text = t;
}

class _Exchange implements MoveExchange {
  final files = <String, String>{};
  @override
  Future<Map<String, String?>> readAll() async => {...files};
  @override
  Future<void> write(String device, String text) async => files[device] = text;
}

void main() {
  FlavorConfig.setup();
  final now = DateTime(2030, 6, 10, 13);
  final day = DateTime(2030, 6, 10);
  MoveRepo repo(_Exchange ex, String device) => MoveRepo(store: _Store(), exchange: ex, device: () => device, now: () => now);

  test('Angaben zweier Geräte ohne Netz bleiben beide erhalten', () async {
    final ex = _Exchange();
    final a = repo(ex, 'a'), b = repo(ex, 'b');
    await MoodLog.save(a, day, MoodSlot.morning, Mood.good, '');
    await MoodLog.save(b, day, MoodSlot.morning, Mood.bad, 'Rücken');
    await a.sync();
    await b.sync();
    await a.sync();
    expect(MoodLog.all(a.state), hasLength(2));
    expect(MoodLog.answered(a.state, day, MoodSlot.morning), isTrue);
    expect(MoodLog.lines(a.state, now).join('\n'), contains('mies – Rücken'));
  });

  test('Meldungen: beantwortet entfernt, nur die jüngste offene bleibt', () async {
    final r = repo(_Exchange(), 'a');
    await r.load();
    var plan = MoodNotices.plan(r, now);
    // Morgens ist durch die Mittagsabfrage überholt, mittags bleibt stehen.
    expect(plan.cancel, contains(MoodNotices.idFor(day, MoodSlot.morning)));
    expect(plan.cancel, isNot(contains(MoodNotices.idFor(day, MoodSlot.noon))));
    expect(plan.schedule.first.slot, MoodSlot.evening);
    expect(plan.schedule.first.until, DateTime(2030, 6, 11, 6));
    await MoodLog.save(r, day, MoodSlot.noon, Mood.medium, '');
    await r.set(MoodLog.configKey, const MoodConfig([360, 720, -1], ai: false).toJson());
    plan = MoodNotices.plan(r, now);
    expect(plan.cancel, contains(MoodNotices.idFor(day, MoodSlot.noon)));
    expect(plan.schedule.where((s) => s.slot == MoodSlot.evening), isEmpty);
    expect(MoodLog.lines(r.state, now), isEmpty);
  });

  test('Fällige Abfrage: die jüngste offene, beantwortet keine', () async {
    final r = repo(_Exchange(), 'a');
    await r.load();
    expect(MoodNotices.due(r, now)?.slot, MoodSlot.noon);
    // Nachts gilt noch die Abendabfrage vom Vortag.
    expect(MoodNotices.due(r, DateTime(2030, 6, 11, 1))?.day, day);
    await MoodLog.save(r, day, MoodSlot.noon, Mood.good, '');
    expect(MoodNotices.due(r, now), isNull);
  });

  testWidgets('Fällige Abfrage erscheint von selbst und nach „Später“ erst nach einer halben Stunde wieder', (t) async {
    addTearDown(MoodPrompt.reset);
    final r = repo(_Exchange(), 'a');
    await r.load();
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    Future<void> check(DateTime at) async {
      unawaited(MoodPrompt.check(repo: r, context: context, now: at));
      await t.pumpAndSettle();
    }

    await check(now);
    expect(find.byKey(const Key('mood-dialog')), findsOneWidget);
    await t.tap(find.text('Später'));
    await t.pumpAndSettle();
    await check(now.add(const Duration(minutes: 5)));
    expect(find.byKey(const Key('mood-dialog')), findsNothing);
    await check(now.add(const Duration(minutes: 31)));
    expect(find.byKey(const Key('mood-dialog')), findsOneWidget);
    await t.tap(find.text('Später'));
    await t.pumpAndSettle();
  });

  test('Kennungen wiederholen sich im Planungszeitraum nicht', () {
    final ids = {
      for (var i = -1; i <= MoodNotices.days; i++)
        for (final s in MoodSlot.values) MoodNotices.idFor(DateTime(2030, 3, 25 + i), s),
    };
    expect(ids, hasLength((MoodNotices.days + 2) * 3));
  });

  test('Konto: Zähler und Meldungen bleiben beim Speichern erhalten', () {
    final a = MailAccount(id: 'x', name: 'Muster', email: 'a@example.org', imapHost: 'imap.example.org', smtpHost: 'smtp.example.org', user: 'a', password: 'p');
    expect(a.countBadge, isTrue);
    final b = MailAccount.fromJson(a.copyWith(countBadge: false, inUnified: false).toJson());
    expect(b.countBadge, isFalse);
    expect(b.inUnified, isFalse);
  });

  test('Uhrzeit für „Später“: heute oder morgen', () {
    expect(untilClock(now, 14, 30), const Duration(minutes: 90));
    expect(untilClock(now, 12, 0), const Duration(hours: 23));
  });

  testWidgets('„Später“ fragt nach der Zeit', (t) async {
    Duration? got;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () async => got = await showLaterDialog(c), child: const Text('los'))))));
    await t.tap(find.text('los'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('later-minutes')), '45');
    await t.tap(find.byKey(const Key('later-ok')));
    await t.pumpAndSettle();
    expect(got, const Duration(minutes: 45));
  });

  testWidgets('Eintragen und im Verlauf sehen', (t) async {
    final r = repo(_Exchange(), 'a');
    await r.load();
    await t.pumpWidget(MaterialApp(home: MoodPage(repo: r, now: () => now)));
    await t.tap(find.byKey(const Key('mood-add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('mood-bad')));
    await t.enterText(find.byKey(const Key('mood-text')), 'Fieber');
    await t.pump();
    await t.tap(find.byKey(const Key('mood-save')));
    await t.pumpAndSettle();
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Mittags: mies'), findsOneWidget);
    expect(find.text('Fieber'), findsOneWidget);
  });
}
