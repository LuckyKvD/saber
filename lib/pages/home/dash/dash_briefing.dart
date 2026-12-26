import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_report.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_extra.dart' show DashMailData, dashMailLoad;
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/mail/mail_ai.dart';
import 'package:saber/pages/move/health_page.dart';
import 'package:saber/pages/move/move_week.dart';

/// Nummer der Briefing-Meldung: ein neues Briefing ersetzt das vorige.
const briefingNoticeId = 7340;

typedef BriefingEventWeather = Future<WxPoint?> Function(String location, DateTime when, bool allDay);

/// Was „Bewegung“ zum Briefing beiträgt, samt den beiden KI-Schaltern.
class BriefingMove {
  const BriefingMove(this.report, {this.aiMovement = false, this.aiHealth = false, this.remember});
  final MoveReport report;
  final bool aiMovement, aiHealth;

  /// Merkt sich die Schalter (`movement` bzw. `health`).
  final Future<void> Function(String which, bool value)? remember;
}

typedef BriefingMoveLoader = Future<BriefingMove?> Function(BriefingRange range, DateTime now);

/// Liest den Stand von „Bewegung“; ohne Einrichtung oder bei einem Fehler fehlt der Abschnitt.
Future<BriefingMove?> loadBriefingMove(BriefingRange range, DateTime now) async {
  if (!MoveService.started) return null;
  try {
    final repo = MoveService.repo;
    await repo.load();
    if (!repo.state.hasSetup) return null;
    await MoveHealthService.refresh(repo);
    final data = await readMoveWeek(repo, const MoveSources());
    return BriefingMove(
      buildMoveReport(range: range, now: now, state: repo.state, plans: data.plans, planned: data.view.planned, stepsGoal: data.steps?.goal ?? 10000),
      aiMovement: repo.state.value('ai/movement') == true,
      aiHealth: repo.state.value('ai/health') == true,
      remember: (which, value) async => repo.set('ai/$which', value),
    );
  } on Object {
    return null;
  }
}

typedef BriefingMailLoader = Future<DashMailData> Function(int n, bool unreadOnly);

String _two(int n) => n.toString().padLeft(2, '0');
String _wd(DateTime d) => const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'][d.weekday - 1];
String _date(DateTime d) => '${_wd(d)} ${_two(d.day)}.${_two(d.month)}.';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Sammelt die Angaben für das Briefing und baut daraus die gegliederte Übersicht.
/// [forecast], [place], [resume], [loadMail] und [eventWeather] sind für Tests austauschbar.
Future<BriefingInput> collectBriefing(
  DashHost host,
  BriefingRange range, {
  DateTime? now,
  BriefingMailLoader? loadMail,
  WxForecast? forecast,
  String? place,
  List<ResumeItem>? resume,
  BriefingEventWeather? eventWeather,
  AiCalendarGuard? guard,
  BriefingMove? move,
}) async {
  // Was aus den Kalendern an die KI darf; ohne Angabe die eigenen Einstellungen, im Zweifel gesperrt.
  final g = guard ?? await AiCalendarGuard.load();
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

  // Derselbe Termin in mehreren Kalendern: es gilt die strengste Regel.
  String same(DavEvent e) => '${e.title}|${e.start.millisecondsSinceEpoch}';
  final strictest = <String, String?>{};
  for (final e in [...host.events, ...host.monthEvents]) {
    final old = strictest.containsKey(same(e)) ? strictest[same(e)] : e.calendarUrl;
    final stricter = g.share(e.calendarUrl).index < g.share(old).index || (g.isDuty(e.calendarUrl) && !g.isDuty(old));
    strictest[same(e)] = stricter ? e.calendarUrl : old;
  }
  String aiTitle(DavEvent e) => g.title(strictest[same(e)], e.title);
  String aiPlace(DavEvent e) => g.location(strictest[same(e)], e.location);

  // Diese Zeile geht an die KI, nie direkt Titel oder Ort des Termins verwenden.
  String eventLine(DavEvent e) {
    final when = e.allDay ? 'ganztägig' : _time(e.start);
    final at = aiPlace(e);
    return '${day ? '' : '${_date(e.start)} '}$when ${aiTitle(e)}${at.isEmpty ? '' : ' ($at)'}';
  }

  String taskLine(DavTask t) {
    final d = t.due!;
    final late = d.isBefore(today);
    final at = late ? 'überfällig seit ${_date(d)}' : (day ? (t.dueHasTime ? 'bis ${_time(d)}' : '') : 'fällig ${_date(d)}${t.dueHasTime ? ' ${_time(d)}' : ''}');
    return '${t.title}${at.isEmpty ? '' : ' ($at)'}';
  }

  final eventRows = [
    for (final e in events)
      BriefingRow(
        day ? (e.allDay ? 'ganztägig' : _time(e.start)) : '${_date(e.start)}${e.allDay ? '' : ' ${_time(e.start)}'}',
        e.title,
        trail: (e.location ?? '').trim(),
      ),
  ];
  final taskRows = [
    for (final t in tasks)
      BriefingRow(
        t.due!.isBefore(today) ? _date(t.due!) : (day ? (t.dueHasTime ? _time(t.due!) : 'heute') : '${_date(t.due!)}${t.dueHasTime ? ' ${_time(t.due!)}' : ''}'),
        t.title,
        trail: t.due!.isBefore(today) ? 'überfällig' : '',
        warn: t.due!.isBefore(today),
      ),
  ];

  // Wetter
  final f = forecast ?? Weather.instance.home;
  final weather = <String>[];
  final weatherRows = <BriefingRow>[];
  if (f == null) {
    notes.add('Kein Wetter verfügbar.');
  } else {
    final p = place ?? Weather.instance.place;
    if (p.isNotEmpty) weather.add('Ort: $p');
    String dayLine(WxDay w) => '${_date(w.day)}: ${WxIcons.label(w.code)}, ${w.minText} bis ${w.maxText}, Regen ${w.rain} %';
    BriefingRow dayRow(WxDay w, String lead) => BriefingRow('${w.emoji} $lead', WxIcons.label(w.code), trail: '${w.minText} bis ${w.maxText} · 💧 ${w.rain} %');
    if (day) {
      weather.add('Jetzt ${f.now.tempText}, ${WxIcons.label(f.now.code)}');
      weatherRows.add(BriefingRow('${f.now.emoji} Jetzt', WxIcons.label(f.now.code), trail: f.now.tempText));
      final w = f.day(today);
      if (w != null) {
        weather.add(dayLine(w));
        weatherRows.add(dayRow(w, 'Heute'));
      }
    } else {
      final count = range == BriefingRange.week ? 7 : 14;
      for (var i = 0; i < count; i++) {
        final w = f.day(DateTime(today.year, today.month, today.day + i));
        if (w == null) continue;
        weather.add(dayLine(w));
        weatherRows.add(dayRow(w, i == 0 ? 'Heute' : _date(w.day)));
      }
      if (range == BriefingRange.month) notes.add('Wettervorhersage gibt es nur für etwa die nächsten 14 Tage.');
    }
    if (weatherRows.isNotEmpty && p.isNotEmpty) weatherRows.insert(0, BriefingRow('📍', p));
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
      if (w != null) {
        final at = aiPlace(e);
        if (at.isNotEmpty) {
          weather.add('Am Terminort $at (${aiTitle(e)}, ${_date(e.start)}${e.allDay ? '' : ' ${_time(e.start)}'}): ${w.tempText}, ${WxIcons.label(w.code)}, Regen ${w.rain} %');
        }
        weatherRows.add(BriefingRow('${w.emoji} ${_date(e.start)}', '$loc · ${e.title}', trail: '${w.tempText} · 💧 ${w.rain} %'));
      }
    } on Object {
      // ohne Ortswetter weiter
    }
  }

  // Mails (nur Betreff, kein Absender)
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
  final mailRows = [
    if (unread > 0) BriefingRow('$unread', unread == 1 ? 'ungelesene Mail' : 'ungelesene Mails'),
    for (final l in mailLines.take(AiBriefing.maxMailLines)) BriefingRow('•', l),
    if (unread > mailLines.length && mailLines.isNotEmpty) BriefingRow('', '… und ${unread - mailLines.length} weitere'),
  ];

  // Angefangene Filme, Serien und Lesestücke
  final items = [
    for (final r in resume ?? ResumeReminders.collect())
      if (r.extra['kind'] == 'kino' || r.extra['kind'] == 'pdf') r,
  ];
  final started = [for (final r in items) r.body.isEmpty ? r.title : '${r.title} (${r.body})'];
  final startedRows = [
    for (final r in items)
      BriefingRow(r.extra['kind'] == 'kino' ? '🎬' : '📖', r.title.replaceFirst(RegExp('^Weiter(schauen|lesen): '), ''), trail: r.body),
  ];

  final calls = host.callsAllowed
      ? [
          for (final c in host.calls)
            if (c.missed && !c.date.isBefore(DateTime(today.year, today.month, today.day - (day ? 2 : range.days)))) c,
        ]
      : <CallEntry>[];

  return BriefingInput(
    range: range,
    today: today,
    events: [for (final e in events) eventLine(e)],
    tasks: [for (final t in tasks) taskLine(t)],
    missedCalls: [for (final c in calls) '${_date(c.date)} ${_time(c.date)} ${c.label}'],
    weather: weather,
    unreadMails: unread,
    unreadMailLines: mailLines,
    started: started,
    notes: notes,
    movement: move?.report.aiMovement ?? const [],
    health: move?.report.aiHealth ?? const [],
    sections: [
      if (move != null) move.report.movement,
      ?move?.report.health,
      BriefingSection('🌤️', 'Wetter', weatherRows, empty: f == null ? 'Kein Wetter verfügbar' : ''),
      BriefingSection('📅', 'Termine', eventRows, empty: 'Keine Termine'),
      BriefingSection('✅', 'Aufgaben', taskRows, empty: 'Keine fälligen Aufgaben'),
      if (host.callsAllowed) BriefingSection('📞', 'Verpasste Anrufe', [for (final c in calls) BriefingRow('${_date(c.date)} ${_time(c.date)}', c.label, warn: true)], empty: 'Keine verpassten Anrufe'),
      BriefingSection('✉️', 'Mails', mailRows, empty: 'Keine ungelesenen Mails'),
      BriefingSection('🎬', 'Weiterschauen und Weiterlesen', startedRows, empty: 'Nichts angefangen'),
    ],
  );
}

/// Briefing aufrufen (Knopf in der Kopfzeile der Startseite): Zeitraum wählen, Übersicht bauen (lokal),
/// dazu optional eine kurze KI-Einschätzung, anzeigen, unter „Erinnerungen“ speichern und als
/// ausklappbare Meldung stehen lassen, bis das nächste Briefing abgerufen wird.
/// Nur nach Tipp auf den Knopf; es läuft nichts von selbst. Ohne KI (oder bei KI-Fehler) gibt es die Übersicht trotzdem.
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
  AiCalendarGuard? guard,
  BriefingMoveLoader? loadMove,
}) async {
  final range = await showDialog<BriefingRange>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('briefing-choose'),
      title: const Text('Briefing'),
      content: const Text(
        'Übersicht aus Wetter, Terminen, Aufgaben, verpassten Anrufen, ungelesenen Mails sowie angefangenen Filmen und Lesestücken. '
        'Die Übersicht entsteht in Feder. Ist eine KI eingerichtet, schreibt sie noch eine kurze Einschätzung dazu; dafür gehen '
        'Betreffzeilen ungelesener Mails (ohne Absender), Aufgabentitel und Titel angefangener Filme und Bücher an den Anbieter. '
        'Von Terminen gehen nur die Zeiten hinaus, außer du hast den Kalender freigegeben. Vor dem Senden siehst du den genauen Text.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
        TextButton.icon(
          key: const Key('briefing-gesundheit'),
          icon: const Icon(Icons.monitor_heart_outlined),
          label: const Text('Gesundheit'),
          onPressed: () {
            Navigator.pop(d);
            unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HealthPage())));
          },
        ),
        for (final r in BriefingRange.values) FilledButton.tonal(key: Key('briefing-${r.name}'), onPressed: () => Navigator.pop(d, r), child: Text(r.label)),
      ],
    ),
  );
  if (range == null || !context.mounted) return;
  final move = await (loadMove ?? loadBriefingMove)(range, now ?? DateTime.now());
  final input = await collectBriefing(host, range, now: now, loadMail: loadMail, forecast: forecast, place: place, resume: resume, eventWeather: eventWeather, guard: guard, move: move);
  if (!context.mounted) return;
  var wantsAi = complete != null || AiClient.configured;
  var withMove = move?.aiMovement ?? false;
  var withHealth = move?.aiHealth ?? false;
  if (wantsAi) {
    final choice = await _confirmSend(context, input, move);
    if (!context.mounted) return;
    wantsAi = choice != null;
    withMove = choice?.movement ?? false;
    withHealth = choice?.health ?? false;
  }
  final sentMove = withMove && input.movement.isNotEmpty;
  final sentHealth = withHealth && input.health.isNotEmpty;
  String summary = '';
  var aiFailed = false;
  if (wantsAi) {
    final text = await aiAsk(
      context,
      title: range.title,
      system: '${AiBriefing.system(range)}${sentMove || sentHealth ? AiBriefing.goalsSystem : ''}',
      user: AiBriefing.request(input, movement: withMove, health: withHealth),
      maxTokens: sentMove || sentHealth ? 5000 : 3000,
      complete: complete,
    );
    if (text == null) {
      aiFailed = true;
    } else {
      summary = text.trim();
    }
  }
  if (!context.mounted) return;
  final b = SavedBriefing(
    range: range,
    time: now ?? DateTime.now(),
    sections: input.sections,
    summary: summary,
    notes: [...input.notes, if (aiFailed) 'Die KI-Einschätzung fehlt (KI-Fehler, siehe Meldung).'],
  );
  // Eine Einschätzung mit Gesundheitswerten bleibt nur auf dem Bildschirm: nicht gespeichert, nicht gemeldet.
  final kept = sentHealth && b.summary.isNotEmpty
      ? SavedBriefing(range: b.range, time: b.time, sections: b.sections, notes: [...b.notes, 'Die Einschätzung mit Gesundheitswerten wird nicht gespeichert.'])
      : b;
  try {
    stows.briefingSaved.value = BriefingStore.encodeWith(stows.briefingSaved.value, kept);
  } on Object {
    // Speichern ist Zugabe; die Anzeige geht vor.
  }
  unawaited(_postNotice(kept, platform));
  await showSavedBriefing(context, b);
}

/// Zeigt den genauen Text, der an die KI ginge. Ohne Ja bleibt es bei der Übersicht (`null`).
Future<({bool movement, bool health})?> _confirmSend(BuildContext context, BriefingInput input, BriefingMove? move) {
  var movement = move?.aiMovement ?? false;
  var health = move?.aiHealth ?? false;
  return showDialog<({bool movement, bool health})>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        key: const Key('briefing-preview'),
        title: const Text('An die KI senden?'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (input.movement.isNotEmpty)
                  SwitchListTile(
                    key: const Key('briefing-ai-movement'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bewegungsdaten an die KI geben'),
                    value: movement,
                    onChanged: (v) {
                      set(() => movement = v);
                      unawaited(move?.remember?.call('movement', v));
                    },
                  ),
                if (input.health.isNotEmpty)
                  SwitchListTile(
                    key: const Key('briefing-ai-health'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gesundheitswerte an die KI geben'),
                    value: health,
                    onChanged: (v) {
                      set(() => health = v);
                      unawaited(move?.remember?.call('health', v));
                    },
                  ),
                Text(AiBriefing.request(input, movement: movement, health: health), style: Theme.of(d).textTheme.bodySmall),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(key: const Key('briefing-local'), onPressed: () => Navigator.pop(d), child: const Text('Nur Übersicht')),
          FilledButton(key: const Key('briefing-send'), onPressed: () => Navigator.pop(d, (movement: movement, health: health)), child: const Text('Senden')),
        ],
      ),
    ),
  );
}

Future<void> _postNotice(SavedBriefing b, NoticePlatform? platform) async {
  try {
    final p = platform ?? Notices.instance.platform;
    await p.init();
    if (!await p.enabled()) await p.requestPermission();
    await p.show(
      NoticeRequest(
        id: briefingNoticeId,
        title: b.range.title,
        body: b.plain,
        channel: NoticeChannel.briefing,
        payload: const {'k': 'b'},
        quiet: true,
        persistent: true,
      ),
    );
  } on Object {
    // Ohne Meldungserlaubnis bleibt das Fenster, gespeichert ist es trotzdem.
  }
}

/// Zeigt ein (auch gespeichertes) Briefing.
Future<void> showSavedBriefing(BuildContext context, SavedBriefing b) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    key: const Key('briefing-result'),
    title: Text('${b.range.title} · ${_date(b.time)} ${_time(b.time)}'),
    contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: BriefingView(b))),
    actions: [
      TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: b.plain)), child: const Text('Kopieren')),
      FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
    ],
  ),
);

/// Gegliederte Anzeige: Einschätzung oben, darunter je Abschnitt eine Tabelle.
class BriefingView extends StatelessWidget {
  const BriefingView(this.b, {super.key});
  final SavedBriefing b;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (b.summary.isNotEmpty)
          Container(
            key: const Key('briefing-summary'),
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
            child: Text(b.summary, style: t.bodyMedium),
          ),
        for (final s in b.sections)
          if (s.private && s.rows.isNotEmpty)
            // Zugeklappt: Gesundheitswerte erst auf Antippen (Beamer, Schulterblick).
            ExpansionTile(
              key: const Key('briefing-health'),
              tilePadding: EdgeInsets.zero,
              title: Text('${s.icon}  ${s.title}', style: t.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.bold)),
              children: [
                for (final r in s.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text('${r.lead}: ${r.text}', style: t.bodyMedium)),
                        if (r.trail.isNotEmpty) Text(r.trail, style: t.bodySmall?.copyWith(color: cs.outline)),
                      ],
                    ),
                  ),
              ],
            )
          else if (s.rows.isNotEmpty || s.empty.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text('${s.icon}  ${s.title}', style: t.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.bold)),
            ),
            if (s.rows.isEmpty)
              Text(s.empty, style: t.bodyMedium?.copyWith(color: cs.outline))
            else
              Table(
                columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth(), 2: IntrinsicColumnWidth()},
                defaultVerticalAlignment: TableCellVerticalAlignment.top,
                children: [
                  for (final r in s.rows)
                    TableRow(
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)))),
                      children: [
                        Padding(padding: const EdgeInsets.fromLTRB(0, 5, 10, 5), child: Text(r.lead, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: r.warn ? cs.error : null))),
                        Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(r.text, style: t.bodyMedium?.copyWith(color: r.warn ? cs.error : null))),
                        Padding(padding: const EdgeInsets.fromLTRB(10, 5, 0, 5), child: Text(r.trail, textAlign: TextAlign.end, style: t.bodySmall?.copyWith(color: r.warn ? cs.error : cs.outline))),
                      ],
                    ),
                ],
              ),
          ],
        for (final n in b.notes)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('Hinweis: $n', style: t.bodySmall?.copyWith(color: cs.outline))),
      ],
    );
  }
}
