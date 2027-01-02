import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_palette.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/notify/collected_popup.dart';
import 'package:saber/data/notify/popup_mails.dart';
import 'package:saber/data/notify/mail_popup.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_warnings.dart';

MailHeader mail(int uid, {bool seen = false}) => MailHeader(
  acc: 'a',
  path: 'INBOX',
  uid: uid,
  date: DateTime(2030),
  fromName: 'Muster',
  fromAddr: 'muster@example.org',
  to: '',
  subject: 'Betreff $uid',
  seen: seen,
  flagged: false,
  answered: false,
  size: 1,
);

void main() {
  setUpAll(FlavorConfig.setup);

  test('Das Fenster über anderen Apps bekommt die Farben der Farbmischung', () {
    final look = jsonDecode(PopupLook.encode()) as Map;
    expect(look['mode'], stows.appTheme.value.name);
    expect((look['dark'] as Map)['primary'], FederPalette.current.dark.primary.toARGB32());
    expect((look['light'] as Map)['window'], FederPalette.current.light.surfaceContainerHigh.toARGB32());
  });

  test('Nicht stören schlägt jeden Einzelschalter; News ist von Haus aus aus', () {
    expect(PopupRules.allows(PopupKind.mail), isTrue);
    expect(PopupRules.allows(PopupKind.news), isFalse);
    stows.popupDnd.value = true;
    expect(PopupKind.values.any(PopupRules.allows), isFalse);
    stows.popupDnd.value = false;
  });

  test('Neu ist nur, was nach dem ersten Stand ungelesen dazukommt', () {
    final t = NewMailTracker();
    expect(t.fresh([mail(3)]), isEmpty);
    expect(t.fresh([mail(5, seen: true), mail(4), mail(3)]).map((h) => h.uid), [4]);
    expect(t.fresh([mail(4), mail(3)]), isEmpty);
  });

  test('Starker Wechsel wird einmal am Nachmittag gemeldet', () {
    final now = DateTime(2030, 6, 16, 15);
    const warn = WxWarn(change: -10);
    final plan = planWarnings(now, [(key: 'k', name: 'Musterstadt', warn: warn)], {}, homeKey: 'k');
    expect(plan.title, 'Wetterwechsel');
    expect(plan.lines.single, 'Musterstadt: morgen 10° kälter');
    expect(planWarnings(now, [(key: 'k', name: 'Musterstadt', warn: warn)], plan.state).any, isFalse);
  });

  testWidgets('Ein Fenster für alle Nachrichten mit Wegen je Zeile', (t) async {
    PopupEntry entry(String id) => PopupEntry(id: id, icon: Icons.mail_outline, title: 'Muster $id', text: 'Betreff', open: () async {}, reply: () async {}, forward: () async {}, delete: (_) async {});
    CollectedPopup.instance.entries.value = [entry('a'), entry('b')];
    addTearDown(() => CollectedPopup.instance.entries.value = const []);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CollectedDialog())));
    expect(find.text('2 neue Nachrichten'), findsOneWidget);
    for (final k in ['popup-open-0', 'popup-reply-0', 'popup-forward-0', 'popup-delete-0', 'popup-remove-1', 'popup-clear', 'popup-later']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    await t.tap(find.byKey(const Key('popup-remove-0')));
    await t.pump();
    expect(find.text('1 neue Nachricht'), findsOneWidget);
  });

  test('Neue Mails für das Sammelfenster: angehängt, ohne Doppelte, Inhalt abschaltbar', () {
    final a = mergePopupMails(const [], [mail(1), mail(2)], withContent: true);
    expect(a.map((m) => m['key']), [popupMailKey(mail(1)), popupMailKey(mail(2))]);
    final b = mergePopupMails(a, [mail(2), mail(3)], withContent: false);
    expect(b, hasLength(3));
    expect(b.last['from'], '');
    expect(mergePopupMails(b, [mail(4)], withContent: true, max: 2), hasLength(2));
  });
}
