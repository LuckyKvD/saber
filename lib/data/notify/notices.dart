import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/notify/diary_daily.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/notify/notice_ack.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/navigate.dart';

/// Merkt sich, was dieses Gerät schon gemeldet hat (nur lokal, auch im
/// Hintergrund-Isolate nutzbar, daher eine Datei statt der Einstellungen).
abstract class NoticeStateStore {
  Future<Map<String, dynamic>> read();
  Future<void> write(Map<String, dynamic> state);
}

class FileNoticeStateStore implements NoticeStateStore {
  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/notice_state.json');

  @override
  Future<Map<String, dynamic>> read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : {};
    } on Object {
      return {};
    }
  }

  @override
  Future<void> write(Map<String, dynamic> state) async {
    try {
      await (await _file()).writeAsString(jsonEncode(state));
    } on Object {
      // Nur eine Merkhilfe; ein Fehler führt höchstens zu einer doppelten Meldung.
    }
  }
}

class MemoryNoticeStateStore implements NoticeStateStore {
  Map<String, dynamic> data = {};
  @override
  Future<Map<String, dynamic>> read() async => Map<String, dynamic>.from(data);
  @override
  Future<void> write(Map<String, dynamic> state) async => data = Map<String, dynamic>.from(state);
}

/// Woher die Daten kommen (Nextcloud). In Tests durch Attrappen ersetzt.
class NoticeSources {
  const NoticeSources({
    required this.calendar,
    required this.unreadNews,
    required this.markNewsRead,
    required this.completeTask,
  });

  final Future<({List<DavEvent> events, List<DavTask> tasks})> Function() calendar;
  final Future<List<NewsItem>> Function() unreadNews;
  final Future<void> Function(int id) markNewsRead;
  final Future<void> Function(String href) completeTask;

  /// Die echten Nextcloud-Abfragen (Kalender/Listen der Startseite, News-App).
  static NoticeSources live() => NoticeSources(
    calendar: () async {
      final cals = stows.dashCalendars.value;
      final lists = stows.dashTaskLists.value;
      final now = DateTime.now();
      final from = DateTime(now.year, now.month, now.day);
      final to = from.add(ReminderPlanner.horizon + const Duration(days: 1));
      final events = <DavEvent>[];
      final tasks = <DavTask>[];
      const t = Duration(seconds: 20);
      if (cals.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.event).timeout(t)) {
          if (cals.contains(c.url.toString())) events.addAll(await NextcloudDav.fetchEvents(c, from, to).timeout(t));
        }
      }
      if (lists.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.task).timeout(t)) {
          if (lists.contains(c.url.toString())) tasks.addAll(await NextcloudDav.fetchOpenTasks(c).timeout(t));
        }
      }
      return (events: events, tasks: tasks);
    },
    unreadNews: () => NewsApi().items(batch: 40),
    markNewsRead: (id) => NewsApi().setRead(id, true),
    completeTask: (href) => NextcloudDav.updateTask(DavTask(title: '', href: href), complete: true),
  );
}

/// Eine fällige Erinnerung für das Fenster in der offenen App.
class DueItem {
  const DueItem({
    required this.key,
    required this.at,
    required this.title,
    required this.body,
    required this.isTask,
    this.href,
    this.loc,
    this.snoozed = false,
  });

  final String key;

  /// Zeitpunkt der Erinnerung (bei geschlummerten: wann sie wiederkommt).
  final DateTime at;
  final String title, body;
  final bool isTask;
  final String? href, loc;
  final bool snoozed;
}

/// Feder: Benachrichtigungen. Erinnerungen an Termine und Aufgaben (geplant mit
/// dem Android-Alarmdienst, laufen also auch ohne offene App) und eine
/// Sammelmeldung über neue News.
///
/// Abgleich zwischen Geräten:
///  * News: „gelesen“ steht in der Nextcloud-News-App; auf einem Gerät gelesene
///    Artikel verschwinden beim nächsten Abruf auch aus der Meldung des anderen.
///  * Aufgaben: „Erledigt“ in der Meldung schließt die Aufgabe in Nextcloud.
///  * Termine: „OK“ landet in `/_Meldungen/ack.<Gerät>.json` ([NoticeAck]) und
///    wirkt auf anderen Geräten, sobald sie die Datei erhalten haben.
class Notices {
  Notices({
    required this.platform,
    required this.store,
    required this.ack,
    required this.sources,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static final _log = Logger('Notices');

  /// Feste Id der Sammelmeldung für neue News.
  static const newsId = 1;

  /// So lange nach der Zeit wird eine unbeantwortete Erinnerung noch im Fenster gezeigt.
  static const dueWindow = Duration(hours: 6);

  final NoticePlatform platform;
  final NoticeStateStore store;
  final NoticeAck ack;
  final NoticeSources sources;
  final DateTime Function() _clock;

  /// Für die App: wohin Antippen führt (Navigation liegt in der Oberfläche).
  void Function(Map<String, Object?> payload)? onOpen;

  static Notices? _instance;
  static Notices get instance => _instance ??= Notices(
    platform: LocalNoticePlatform(onBackground: noticeBackgroundResponse),
    store: FileNoticeStateStore(),
    ack: NoticeAck(),
    sources: NoticeSources.live(),
  );

  static set testInstance(Notices? n) => _instance = n;

  bool get wantsAny =>
      stows.noticeEvents.value || stows.noticeTasks.value || stows.noticeNews.value || NoteReminders.instance.hasAny;

  Future<void> init() async {
    await platform.init(onTap: handleTap);
  }

  // ------------------------------------------------------------ Kalender

  /// Plant die Erinnerungen aus dem übergebenen Stand neu (z. B. direkt nach dem
  /// Laden der Startseite, ohne zweiten Abruf).
  ///
  /// [until] ist das Ende des Zeitraums, den die Daten abdecken. Frühere
  /// Erinnerungen jenseits davon bleiben unangetastet (der Stand deckt sie nicht ab).
  Future<int> planCalendar({
    required List<DavEvent> events,
    required List<DavTask> tasks,
    DateTime? until,
  }) async {
    final state = await store.read();
    final cover = (until ?? _clock().add(ReminderPlanner.horizon * 2)).millisecondsSinceEpoch;
    final old = <String, ({int id, int when})>{
      for (final e in ((state['sched'] as Map?) ?? const {}).entries)
        if (!e.key.toString().startsWith('r:') && !e.key.toString().startsWith('d:') && e.value is List && (e.value as List).length == 2)
          e.key.toString(): (id: ((e.value as List)[0] as num).toInt(), when: ((e.value as List)[1] as num).toInt()),
    };
    final withEvents = stows.noticeEvents.value, withTasks = stows.noticeTasks.value;
    await ack.load(now: _clock());
    final planned = (withEvents || withTasks)
        ? ReminderPlanner.plan(
            events: events,
            tasks: tasks,
            now: _clock(),
            withEvents: withEvents,
            withTasks: withTasks,
            leadMinutes: stows.noticeEventLead.value,
            acked: ack.isAcked,
          )
        : const <PlannedNotice>[];
    final keep = {for (final p in planned) p.key};
    // Was nicht mehr geplant ist (erledigt, gelöscht, verschoben, Funktion aus) wird zurückgenommen.
    final stay = <String, List<int>>{};
    for (final e in old.entries) {
      if (keep.contains(e.key)) continue;
      if (e.value.when >= cover) {
        stay[e.key] = [e.value.id, e.value.when];
      } else {
        await platform.cancel(e.value.id);
      }
    }
    for (final p in planned) {
      await platform.schedule(
        NoticeRequest(
          id: p.id,
          title: p.title,
          body: p.body,
          channel: NoticeChannel.calendar,
          payload: {
            'k': p.isTask ? 't' : 'e',
            'key': p.key,
            if (p.href != null) 'href': p.href,
            if (!p.isTask) 't': p.title,
            if (!p.isTask) 'b': p.body,
            if (!p.isTask && p.extra['loc'] != null) 'loc': p.extra['loc'],
          },
          actions: p.isTask
              ? const [NoticeAction('done', 'Erledigt')]
              : [
                  const NoticeAction('ok', 'OK'),
                  const NoticeAction('snooze', '10 Min.'),
                  if (p.extra['loc'] != null) const NoticeAction('nav', 'Navigation', opensApp: true),
                ],
        ),
        p.when,
      );
    }
    state['sched'] = {
      ...stay,
      for (final p in planned) p.key: [p.id, p.when.millisecondsSinceEpoch],
      // Notiz-Erinnerungen plant [planNotes]; hier unangetastet lassen.
      for (final e in ((state['sched'] as Map?) ?? const {}).entries)
        if (e.key.toString().startsWith('r:') || e.key.toString().startsWith('w:') || e.key.toString().startsWith('d:')) e.key.toString(): e.value,
    };
    // Für die Erinnerungsliste (offline lesbar): Termine und Aufgaben mit ihrer Meldezeit.
    final sorted = [...planned]..sort((a, b) => a.when.compareTo(b.when));
    state['cal'] = [
      for (final p in sorted.take(150)) [p.key, p.when.millisecondsSinceEpoch, p.title, p.body, p.isTask ? 1 : 0, p.href ?? '', (p.extra['loc'] as String?) ?? ''],
    ];
    await store.write(state);
    return planned.length;
  }

  /// Zuletzt geplante Meldungen zu Terminen und Aufgaben (für die Erinnerungsliste).
  Future<List<({String key, DateTime when, String title, String body, bool isTask})>> calendarCache() async {
    final state = await store.read();
    final out = <({String key, DateTime when, String title, String body, bool isTask})>[];
    for (final e in (state['cal'] as List? ?? const [])) {
      if (e is! List || e.length < 5) continue;
      out.add((
        key: e[0].toString(),
        when: DateTime.fromMillisecondsSinceEpoch((e[1] as num).toInt()),
        title: e[2].toString(),
        body: e[3].toString(),
        isTask: e[4] == 1,
      ));
    }
    return out;
  }

  // ------------------------------------------------------------ Fenster in der offenen App

  /// Erinnerungen, die fällig sind, solange Feder offen ist (zusätzlich zur Systemmeldung):
  /// Zeitpunkt erreicht (höchstens [dueWindow] her), nicht bestätigt, nicht geschlummert.
  /// Geschlummerte kommen wieder, sobald ihre Zeit um ist.
  Future<List<DueItem>> dueNow() async {
    final now = _clock();
    final state = await store.read();
    final snz = <String, DueItem>{};
    for (final e in ((state['snz'] as Map?) ?? const {}).entries) {
      final v = e.value;
      if (v is! List || v.length < 7) continue;
      snz[e.key.toString()] = DueItem(
        key: e.key.toString(),
        at: DateTime.fromMillisecondsSinceEpoch((v[0] as num).toInt()),
        title: v[1].toString(),
        body: v[2].toString(),
        isTask: v[3] == 1,
        href: v[4].toString().isEmpty ? null : v[4].toString(),
        loc: v[5].toString().isEmpty ? null : v[5].toString(),
        snoozed: true,
      );
    }
    await ack.load(now: now);
    final out = <DueItem>[];
    for (final e in (state['cal'] as List? ?? const [])) {
      if (e is! List || e.length < 5) continue;
      final key = e[0].toString();
      final when = DateTime.fromMillisecondsSinceEpoch((e[1] as num).toInt());
      if (when.isAfter(now) || now.difference(when) > dueWindow) continue;
      if (ack.isAcked(key) || snz.containsKey(key)) continue;
      String? opt(int i) => e.length > i && e[i].toString().isNotEmpty ? e[i].toString() : null;
      out.add(DueItem(key: key, at: when, title: e[2].toString(), body: e[3].toString(), isTask: e[4] == 1, href: opt(5), loc: opt(6)));
    }
    for (final d in snz.values) {
      if (!d.at.isAfter(now) && !ack.isAcked(d.key)) out.add(d);
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// „OK“ oder „Erledigt“ im Fenster. [done] schließt bei Aufgaben die Aufgabe in Nextcloud.
  Future<void> answerDue(DueItem d, {bool done = false}) async {
    try {
      if (done && d.isTask && d.href != null) await sources.completeTask(d.href!);
      await ack.load(now: _clock());
      ack.ack(d.key, now: _clock());
      await ack.save(now: _clock());
      final state = await store.read();
      (state['snz'] as Map?)?.remove(d.key);
      await store.write(state);
      await platform.cancel(ReminderPlanner.idFor(d.key));
      await platform.cancel(ReminderPlanner.idFor('snooze:${d.key}'));
    } on Object catch (e, st) {
      _log.warning('Erinnerungsfenster: Antwort fehlgeschlagen: $e', e, st);
    }
  }

  /// „Verschieben“: nach [by] kommt das Fenster (und die Systemmeldung) wieder.
  Future<void> snoozeDue(DueItem d, Duration by) async {
    final until = _clock().add(by);
    try {
      final state = await store.read();
      final snz = Map<String, dynamic>.from((state['snz'] as Map?) ?? const {});
      snz[d.key] = [until.millisecondsSinceEpoch, d.title, d.body, d.isTask ? 1 : 0, d.href ?? '', d.loc ?? '', 1];
      state['snz'] = snz;
      await store.write(state);
      await platform.cancel(ReminderPlanner.idFor(d.key));
      await platform.schedule(
        NoticeRequest(
          id: ReminderPlanner.idFor('snooze:${d.key}'),
          title: d.title,
          body: d.body,
          channel: NoticeChannel.calendar,
          payload: {
            'k': d.isTask ? 't' : 'e',
            'key': d.key,
            if (d.href != null) 'href': d.href,
            if (!d.isTask) 't': d.title,
            if (!d.isTask) 'b': d.body,
            if (d.loc != null) 'loc': d.loc,
          },
          actions: d.isTask
              ? const [NoticeAction('done', 'Erledigt')]
              : [const NoticeAction('ok', 'OK'), const NoticeAction('snooze', '10 Min.')],
        ),
        until,
      );
    } on Object catch (e, st) {
      _log.warning('Erinnerungsfenster: Verschieben fehlgeschlagen: $e', e, st);
    }
  }

  /// Plant die Erinnerungen an Notizen (nur lokal, ohne Netz) neu.
  Future<int> planNotes() async {
    final List<PlannedNotice> planned;
    try {
      await ack.load(now: _clock());
      await NoteReminders.instance.load(now: _clock());
      planned = NoteReminders.instance.plan(now: _clock(), acked: ack.isAcked);
    } on Object catch (e, st) {
      _log.warning('Notiz-Erinnerungen: Planung fehlgeschlagen: $e', e, st);
      return -1;
    }
    planned.sort((a, b) => a.when.compareTo(b.when));
    final list = planned.length > 30 ? planned.sublist(0, 30) : planned;
    final state = await store.read();
    final sched = <String, Object?>{for (final e in ((state['sched'] as Map?) ?? const {}).entries) e.key.toString(): e.value};
    final keep = {for (final p in list) p.key};
    for (final k in sched.keys.where((k) => k.startsWith('r:') && !keep.contains(k)).toList()) {
      final v = sched.remove(k);
      if (v is List && v.isNotEmpty) await platform.cancel((v[0] as num).toInt());
    }
    for (final p in list) {
      await platform.schedule(
        NoticeRequest(
          id: p.id,
          title: p.title,
          body: p.body,
          channel: NoticeChannel.calendar,
          payload: {...p.extra, 'key': p.key, 't': p.title, 'b': p.body},
          actions: const [NoticeAction('ok', 'OK'), NoticeAction('snooze', '10 Min.')],
        ),
        p.when,
      );
      sched[p.key] = [p.id, p.when.millisecondsSinceEpoch];
    }
    state['sched'] = sched;
    await store.write(state);
    return list.length;
  }

  /// Plant „Weiterschauen/Weiterlesen“ (täglich 20:00) neu. [items] nur für Tests.
  ///
  /// Mit [fromSaved] (Hintergrundlauf) wird aus dem zuletzt gespeicherten Stand neu geplant,
  /// damit die Meldungen auch weiterlaufen, wenn Feder länger nicht geöffnet wurde.
  Future<int> planResume({List<ResumeItem>? items, bool fromSaved = false}) async {
    final List<PlannedNotice> planned;
    List<ResumeItem> source = const [];
    try {
      if (fromSaved) {
        final saved = (await store.read())['resumeItems'];
        source = [
          if (saved is List)
            for (final j in saved) ?ResumeItem.tryFromJson(j),
        ];
        if (source.isEmpty) return 0;
      } else {
        await ResumeReminders.instance.load();
        source = items ?? ResumeReminders.collect();
      }
      planned = ResumeReminders.instance.plan(now: _clock(), items: source);
    } on Object catch (e, st) {
      _log.warning('Weiter-Erinnerungen: Planung fehlgeschlagen: $e', e, st);
      return -1;
    }
    planned.sort((a, b) => a.when.compareTo(b.when));
    // Ohne Meldungs-Erlaubnis kommt nichts an: einmal danach fragen, sobald es etwas zu melden gibt.
    if (!fromSaved && planned.isNotEmpty && !stows.resumePermAsked.value) {
      stows.resumePermAsked.value = true;
      try {
        if (!await platform.enabled()) await platform.requestPermission();
      } on Object catch (e) {
        _log.warning('Meldungs-Erlaubnis nicht abgefragt: $e');
      }
    }
    final state = await store.read();
    final sched = <String, Object?>{for (final e in ((state['sched'] as Map?) ?? const {}).entries) e.key.toString(): e.value};
    final keep = {for (final p in planned) p.key};
    for (final k in sched.keys.where((k) => k.startsWith('w:') && !keep.contains(k)).toList()) {
      final v = sched.remove(k);
      if (v is List && v.isNotEmpty) await platform.cancel((v[0] as num).toInt());
    }
    for (final p in planned) {
      await platform.schedule(
        NoticeRequest(
          id: p.id,
          title: p.title,
          body: p.body,
          channel: NoticeChannel.calendar,
          payload: {...p.extra, 'key': p.key, 't': p.title, 'b': p.body},
          actions: const [NoticeAction('off', 'Abschalten')],
        ),
        p.when,
      );
      sched[p.key] = [p.id, p.when.millisecondsSinceEpoch];
    }
    state['sched'] = sched;
    if (!fromSaved) {
      state['resumeItems'] = [
        for (final i in source)
          if (!ResumeReminders.instance.isOff(i.key)) i.toJson(),
      ];
      stows.resumeScheduled.value = planned.isNotEmpty;
    }
    await store.write(state);
    return planned.length;
  }

  /// Plant die tägliche Tagebuch-Meldung neu. [entries] nur für Tests.
  Future<int> planDiary({List<String>? entries}) async {
    final List<PlannedNotice> planned;
    try {
      planned = stows.noticeDiary.value ? DiaryDaily.plan(entries: entries ?? await Diary.allEntries(), now: _clock(), minute: stows.noticeDiaryMinute.value) : const [];
    } on Object catch (e, st) {
      _log.warning('Tagebuch-Meldung: Planung fehlgeschlagen: $e', e, st);
      return -1;
    }
    final state = await store.read();
    final sched = <String, Object?>{for (final e in ((state['sched'] as Map?) ?? const {}).entries) e.key.toString(): e.value};
    final keep = {for (final p in planned) p.key};
    for (final k in sched.keys.where((k) => k.startsWith('d:') && !keep.contains(k)).toList()) {
      final v = sched.remove(k);
      // Schon gezeigte Meldungen bleiben stehen, nur künftige werden zurückgenommen.
      if (v is List && v.length == 2 && (v[1] as num).toInt() > _clock().millisecondsSinceEpoch) await platform.cancel((v[0] as num).toInt());
    }
    for (final p in planned) {
      await platform.schedule(NoticeRequest(id: p.id, title: p.title, body: p.body, channel: NoticeChannel.diary, payload: {...p.extra}), p.when);
      sched[p.key] = [p.id, p.when.millisecondsSinceEpoch];
    }
    state['sched'] = sched;
    await store.write(state);
    return planned.length;
  }

  /// Holt Termine und Aufgaben aus Nextcloud und plant neu.
  Future<int> refreshCalendar() async {
    await planNotes();
    if (!stows.noticeEvents.value && !stows.noticeTasks.value) return planCalendar(events: const [], tasks: const []);
    if (!stows.loggedIn) return 0;
    try {
      final r = await sources.calendar();
      return await planCalendar(events: r.events, tasks: r.tasks);
    } on Object catch (e, st) {
      _log.warning('Erinnerungen: Abruf fehlgeschlagen: $e', e, st);
      return -1;
    }
  }

  // ---------------------------------------------------------------- News

  /// Prüft auf neue ungelesene Artikel und aktualisiert die Sammelmeldung.
  /// Der erste Lauf meldet nichts (sonst käme der gesamte Rückstand auf einmal).
  Future<void> checkNews() async {
    if (!stows.noticeNews.value) {
      await _clearNews();
      return;
    }
    if (!stows.loggedIn) return;
    final List<NewsItem> unread;
    try {
      unread = (await sources.unreadNews()).where((i) => i.unread).toList();
    } on Object catch (e) {
      _log.warning('News-Meldung: Abruf fehlgeschlagen: $e');
      return;
    }
    final state = await store.read();
    final last = (state['newsLast'] as num?)?.toInt();
    final shownBefore = <int>{for (final i in (state['newsShown'] as List? ?? const [])) (i as num).toInt()};
    final unreadIds = {for (final i in unread) i.id};
    final newest = unread.isEmpty ? (last ?? 0) : unread.map((i) => i.id).reduce((a, b) => a > b ? a : b);

    if (last == null) {
      state['newsLast'] = newest;
      state['newsShown'] = <int>[];
      await store.write(state);
      return;
    }
    final fresh = unread.where((i) => i.id > last).toList();
    // Auf einem anderen Gerät gelesene Artikel fallen hier heraus.
    final shown = {...shownBefore.where(unreadIds.contains), ...fresh.map((i) => i.id)};
    state['newsLast'] = newest > last ? newest : last;
    state['newsShown'] = shown.toList()..sort();
    await store.write(state);

    if (shown.isEmpty) {
      await platform.cancel(newsId);
      return;
    }
    if (fresh.isEmpty && shown.length == shownBefore.length) return;
    final items = unread.where((i) => shown.contains(i.id)).toList();
    final n = items.length;
    await platform.show(
      NoticeRequest(
        id: newsId,
        title: n == 1 ? items.first.title : '$n neue Nachrichten',
        body: 'Neu in der Lesestube',
        channel: NoticeChannel.news,
        payload: {'k': 'n', 'ids': (shown.toList()..sort())},
        actions: const [NoticeAction('read', 'Gelesen')],
        lines: n == 1 ? const [] : [for (final i in items.take(6)) i.title],
        quiet: fresh.isEmpty,
      ),
    );
    if (fresh.isNotEmpty) onNews?.call(n == 1 ? items.first.title : '$n neue Nachrichten', [for (final i in items) i.title], {'k': 'n', 'ids': (shown.toList()..sort())});
  }

  Future<void> _clearNews() async {
    final state = await store.read();
    if (state.containsKey('newsShown') && (state['newsShown'] as List).isNotEmpty) {
      await platform.cancel(newsId);
      state['newsShown'] = <int>[];
      await store.write(state);
    }
  }

  // --------------------------------------------------------------- Tippen

  /// Verlängert die geplanten Geburtstagsmeldungen (gesetzt in Haupt- und Hintergrundlauf).
  Future<void> Function()? onPlanBirthdays;

  /// Nur im Hauptprogramm gesetzt: Fenster zu neuen Artikeln.
  void Function(String title, List<String> lines, Map<String, Object?> payload)? onNews;

  /// Antippen der Meldung oder einer Schaltfläche.
  Future<void> handleTap(Map<String, Object?> payload, String? actionId) async {
    final kind = payload['k'];
    try {
      switch (kind) {
        case 'e':
        case 't':
        case 'r':
          final key = payload['key'] as String?;
          if (key == null) return;
          if ((kind == 'e' || kind == 'r') && actionId == 'snooze') {
            // Schlummern: gleiche Meldung in 10 Minuten noch einmal, nicht bestätigen.
            await platform.schedule(
              NoticeRequest(
                id: ReminderPlanner.idFor('snooze:$key'),
                title: (payload['t'] as String?) ?? 'Termin',
                body: (payload['b'] as String?) ?? '',
                channel: NoticeChannel.calendar,
                payload: {...payload},
                actions: [
                  const NoticeAction('ok', 'OK'),
                  const NoticeAction('snooze', '10 Min.'),
                  if (payload['loc'] != null) const NoticeAction('nav', 'Navigation', opensApp: true),
                ],
              ),
              _clock().add(const Duration(minutes: 10)),
            );
            return;
          }
          if (kind == 'e' && actionId == 'nav') {
            final loc = payload['loc'] as String?;
            if (loc != null && loc.isNotEmpty) await navigateTo(loc);
          }
          if (kind == 't' && actionId == 'done') {
            final href = payload['href'] as String?;
            if (href != null) await sources.completeTask(href);
          }
          if (actionId != null || kind == 'e' || kind == 'r') {
            // Bestätigt (Schaltfläche) oder gesehen (Termin angetippt).
            await ack.load(now: _clock());
            ack.ack(key, now: _clock());
            await ack.save(now: _clock());
          }
          if (actionId == null) onOpen?.call(payload);
        case 'v':
          onOpen?.call({...payload, 'a': ?actionId});
        case 'w':
          if (actionId == 'off') {
            final ik = payload['ik'] as String?;
            if (ik != null) await ResumeReminders.instance.setOff(ik, true);
          } else if (actionId == null) {
            onOpen?.call(payload);
          }
        case 'm':
        case 'b':
        case 'g':
        case 'p':
        case 'd':
          if (actionId == null) onOpen?.call(payload);
        case 'n':
          final ids = [for (final i in (payload['ids'] as List? ?? const [])) (i as num).toInt()];
          if (actionId == 'read') {
            for (final id in ids) {
              await sources.markNewsRead(id);
            }
            final state = await store.read();
            state['newsShown'] = <int>[];
            await store.write(state);
          } else {
            onOpen?.call(payload);
          }
      }
    } on Object catch (e, st) {
      _log.warning('Meldung: Aktion fehlgeschlagen: $e', e, st);
    }
  }

  /// Alle Prüfungen auf einmal (Hintergrundlauf, App-Start).
  Future<void> runAll() async {
    try {
      await planResume(fromSaved: true);
    } on Object catch (e) {
      _log.warning('Weiter-Erinnerungen: Verlängern fehlgeschlagen: $e');
    }
    await refreshCalendar();
    await checkNews();
    await planDiary();
    await onPlanBirthdays?.call();
  }
}
