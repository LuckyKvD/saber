import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_extra.dart' show DashMailData, dashMailLoad;
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/mail/mail_ai.dart';

/// Nummer der Briefing-Meldung: ein neues Briefing ersetzt das vorige.
const briefingNoticeId = 7340;

typedef BriefingEventWeather = Future<WxPoint?> Function(String location, DateTime when, bool allDay);

typedef BriefingMailLoader = Future<DashMailData> Function(int n, bool unreadOnly);

String _two(int n) => n.toString().padLeft(2, '0');
String _wd(DateTime d) => const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'][d.weekday - 1];
String _date(DateTime d) => '${_wd(d)} ${_two(d.day)}.${_two(d.month)}.';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Sammelt die Angaben für das Briefing. Alles Lokale; die Ergebnisse sind Textzeilen.
/// [forecast], [place], [resume] und [loadMail] sind für Tests austauschbar.
Future<BriefingInput> collectBriefing(
  DashHost host,
  BriefingRange range, {
  DateTime? now,
  BriefingMailLoader? loadMail,
  WxForecast? forecast,
  String? place,
  List<ResumeItem>? resume,
  BriefingEventWeather? eventWeather,
}) async {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final end = range.end(today);
  final day = range == BriefingRange.day;
  final notes = <String>[];

  // Termine: die nächsten 7 Tage und der angezeigte Monat zusammen, ohne Doppelte.
  final seen = <String>{};
  final events = [
    for (final e in [...host.events, ...host.monthEvents])
      if (seen.add('${e.title}|${e.start.millisecondsSinceEpoch}') &&
          e.start.isBefore(end) &&
          (e.allDay ? e.end.isAfter(today) : !e.end.isBefore(today)))
        e,
  ]..sort((a, b) => a.start.compareTo(b.start));
  if (range == BriefingRange.month) notes.add('Termine nur, soweit sie in Feder geladen sind (nächste 7 Tage und der angezeigte Monat).');

  final tasks = [
    for (final t in host.tasks)
      if (t.due != null && t.due!.isBefore(end)) t,
  ]..sort((a, b) => a.due!.compareTo(b.due!));

  String eventLine(DavEvent e) {
    final when = e.allDay ? 'ganztägig' : _time(e.start);
    return '${day ? '' : '${_date(e.start)} '}$when ${e.title}${(e.location ?? '').isEmpty ? '' : ' (${e.location})'}';
  }

  String taskLine(DavTask t) {
    final d = t.due!;
    final late = d.isBefore(today);
    final at = late ? 'überfällig seit ${_date(d)}' : (day ? (t.dueHasTime ? 'bis ${_time(d)}' : '') : 'fällig ${_date(d)}${t.dueHasTime ? ' ${_time(d)}' : ''}');
    return '${t.title}${at.isEmpty ? '' : ' ($at)'}';
  }

  // Wetter
  final f = forecast ?? Weather.instance.home;
  final weather = <String>[];
  if (f == null) {
    notes.add('Kein Wetter verfügbar.');
  } else {
    final p = place ?? Weather.instance.place;
    if (p.isNotEmpty) weather.add('Ort: $p');
    String dayLine(WxDay w) => '${_date(w.day)}: ${WxIcons.label(w.code)}, ${w.minText} bis ${w.maxText}, Regen ${w.rain} %';
    if (day) {
      weather.add('Jetzt ${f.now.tempText}, ${WxIcons.label(f.now.code)}');
      final w = f.day(today);
      if (w != null) weather.add(dayLine(w));
    } else {
      final count = range == BriefingRange.week ? 7 : 14;
      for (var i = 0; i < count; i++) {
        final w = f.day(DateTime(today.year, today.month, today.day + i));
        if (w != null) weather.add(dayLine(w));
      }
      if (range == BriefingRange.month) notes.add('Wettervorhersage gibt es nur für etwa die nächsten 14 Tage.');
    }
  }

  // Wetter am Ort von Terminen (nur Termine mit Ortsangabe, höchstens acht).
  final ew = eventWeather ?? (l, w, a) => Weather.instance.forEvent(l, w, allDay: a);
  var asked = 0;
  for (final e in events) {
    final loc = (e.location ?? '').trim();
    if (loc.isEmpty || asked >= 8) continue;
    asked++;
    try {
      final w = await ew(loc, e.start, e.allDay);
      if (w != null) weather.add('Am Terminort $loc (${e.title}, ${_date(e.start)}${e.allDay ? '' : ' ${_time(e.start)}'}): ${w.tempText}, ${WxIcons.label(w.code)}, Regen ${w.rain} %');
    } on Object {
      // ohne Ortswetter weiter
    }
  }

  // Mails
  var unread = 0;
  final mailLines = <String>[];
  try {
    final m = await (loadMail ?? dashMailLoad)(AiBriefing.maxMailLines, true);
    if (m.locked) {
      notes.add('Mails sind gesperrt (Feder nicht entsperrt).');
    } else if (m.noAccounts) {
      notes.add('Kein Mail-Konto eingerichtet.');
    } else {
      unread = m.unread;
      for (final h in m.items) {
        mailLines.add(h.subject.isEmpty ? '(kein Betreff)' : h.subject);
      }
    }
  } on Object {
    notes.add('Mails konnten nicht gelesen werden.');
  }

  // Angefangene Filme, Serien und Lesestücke
  final started = [
    for (final r in resume ?? ResumeReminders.collect())
      if (r.extra['kind'] == 'kino' || r.extra['kind'] == 'pdf') r.body.isEmpty ? r.title : '${r.title} (${r.body})',
  ];

  return BriefingInput(
    range: range,
    today: today,
    events: [for (final e in events) eventLine(e)],
    tasks: [for (final t in tasks) taskLine(t)],
    missedCalls: host.callsAllowed
        ? [
            for (final c in host.calls)
              if (c.missed && !c.date.isBefore(DateTime(today.year, today.month, today.day - (day ? 2 : range.days)))) '${_date(c.date)} ${_time(c.date)} ${c.label}',
          ]
        : const [],
    weather: weather,
    unreadMails: unread,
    unreadMailLines: mailLines,
    started: started,
    notes: notes,
  );
}

/// Briefing aufrufen (Knopf in der Kopfzeile der Startseite): Zeitraum wählen, KI fragen, Fenster zeigen
/// und den Text als ausklappbare Meldung bis zum nächsten Briefing stehen lassen.
/// Nur nach Tipp auf den Knopf; es läuft nichts von selbst.
Future<void> showBriefing(
  BuildContext context,
  DashHost host, {
  AiMailComplete? complete,
  BriefingMailLoader? loadMail,
  NoticePlatform? platform,
  WxForecast? forecast,
  String? place,
  List<ResumeItem>? resume,
  BriefingEventWeather? eventWeather,
  DateTime? now,
}) async {
  final range = await showDialog<BriefingRange>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('briefing-choose'),
      title: const Text('Briefing'),
      content: const Text(
        'Zusammenfassung aus Wetter, Terminen, Aufgaben, verpassten Anrufen, ungelesenen Mails sowie angefangenen Filmen und Lesestücken. '
        'Dafür gehen Betreff ungelesener Mails (ohne Absender), Termin- und Aufgabentitel samt Ort sowie Titel angefangener Filme und Bücher an den KI-Anbieter.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
        for (final r in BriefingRange.values) FilledButton.tonal(key: Key('briefing-${r.name}'), onPressed: () => Navigator.pop(d, r), child: Text(r.label)),
      ],
    ),
  );
  if (range == null || !context.mounted) return;
  final input = await collectBriefing(host, range, now: now, loadMail: loadMail, forecast: forecast, place: place, resume: resume, eventWeather: eventWeather);
  if (!context.mounted) return;
  final text = await aiAsk(context, title: range.title, system: AiBriefing.system(range), user: AiBriefing.request(input), maxTokens: 1500, complete: complete);
  if (text == null || text.isEmpty || !context.mounted) return;
  unawaited(_postNotice(range, text, platform));
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('briefing-result'),
      title: Text(range.title),
      content: SingleChildScrollView(child: SelectableText(text)),
      actions: [
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: text)), child: const Text('Kopieren')),
        FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
      ],
    ),
  );
}

Future<void> _postNotice(BriefingRange range, String text, NoticePlatform? platform) async {
  try {
    final p = platform ?? Notices.instance.platform;
    await p.init();
    if (!await p.enabled()) await p.requestPermission();
    await p.show(
      NoticeRequest(
        id: briefingNoticeId,
        title: range.title,
        body: text,
        channel: NoticeChannel.briefing,
        payload: const {'k': 'b'},
        quiet: true,
        persistent: true,
      ),
    );
  } on Object {
    // Ohne Meldungserlaubnis bleibt nur das Fenster.
  }
}
