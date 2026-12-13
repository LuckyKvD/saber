import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/agenda_changes.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/mail/mail_widget_feed.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

void main() {
  test('Widget-Ziel: Termin, Aufgabe und Nachricht werden gelesen', () {
    final e = WidgetTarget.parse('open:event:https://nc.example/cal/a.ics|1781000000000')!;
    expect((e.kind, e.ref, e.ms), ('event', 'https://nc.example/cal/a.ics', 1781000000000));
    final t = WidgetTarget.parse('open:task:https://nc.example/tasks/b.ics')!;
    expect((t.kind, t.ref, t.ms), ('task', 'https://nc.example/tasks/b.ics', null));
    final m = WidgetTarget.parse('open:mail:a1|INBOX|42')!;
    expect(m.kind, 'mail');
    expect(MailWidgetFeed.parseId(m.ref)!.uid, 42);
    final n = WidgetTarget.parse('open:news:4711')!;
    expect((n.kind, n.ref), ('news', '4711'));
  });

  test('Widget-Ziel: Unbrauchbares ergibt null', () {
    expect(WidgetTarget.parse(null), isNull);
    expect(WidgetTarget.parse('task'), isNull);
    expect(WidgetTarget.parse('mail'), isNull);
    expect(WidgetTarget.parse('open:'), isNull);
    expect(WidgetTarget.parse('open:event:'), isNull);
    expect(WidgetTarget.parse('open:foto:1'), isNull);
  });

  test('Widget-Daten tragen Adresse des Termins und Kennung der Nachricht', () {
    final now = DateTime(2026, 5, 4, 9);
    final j = AgendaWidget.build([DavEvent(title: 'A', start: DateTime(2026, 5, 4, 14), end: DateTime(2026, 5, 4, 15), allDay: false, href: 'https://nc.example/cal/a.ics')], const [], now);
    final ev = (j['events']! as List).single as Map;
    expect(ev['h'], 'https://nc.example/cal/a.ics');
    expect(ev['k'], DateTime(2026, 5, 4, 14).millisecondsSinceEpoch);

    final news = AgendaWidget.buildNews([const NewsItem(id: 4711, feedId: 1, title: 'N', url: 'https://x.example/n', body: '')], const {1: 'Quelle'}, now);
    expect(news.single['i'], 4711);
  });

  test('Speichern des Nachrichten-Zwischenspeichers meldet die Änderung', () async {
    final before = AgendaChanges.news.value;
    await NewsCache(MemoryNewsStore()).save();
    expect(AgendaChanges.news.value, before + 1);
  });
}
