import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/tasks/task_view.dart';

/// Ziel eines angetippten Widget-Eintrags: `open:event:<Adresse>|<Beginn in ms>`, `open:task:<Adresse>`
/// `open:news:<Kennung>` oder `open:mail:<Konto>|<Ordner>|<Nummer>`.
class WidgetTarget {
  const WidgetTarget(this.kind, this.ref, [this.ms]);
  final String kind, ref;
  final int? ms;

  static WidgetTarget? parse(String? s) {
    if (s == null || !s.startsWith('open:')) return null;
    final rest = s.substring(5);
    final i = rest.indexOf(':');
    if (i < 0) return null;
    final kind = rest.substring(0, i);
    var ref = rest.substring(i + 1);
    int? ms;
    if (kind == 'event') {
      final j = ref.lastIndexOf('|');
      if (j >= 0) {
        ms = int.tryParse(ref.substring(j + 1));
        ref = ref.substring(0, j);
      }
    }
    if (ref.isEmpty || !const {'event', 'task', 'news', 'mail'}.contains(kind)) return null;
    return WidgetTarget(kind, ref, ms);
  }
}

/// Feder: Daten für die Android-Widgets „Aufgaben“, „Termine“ und „Agenda“. Die Startseite übergibt
/// nach jedem Abruf die angezeigten Termine und Aufgaben; Android zeigt sie ohne eigene Netzabfrage.
/// Gespeichert wird nur Titel, Zeittext und Farbe (privater App-Speicher, nicht verschlüsselt).
abstract class AgendaWidget {
  static final _log = Logger('AgendaWidget');
  static const _channel = MethodChannel('de.luckykvd.feder/widget');

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  /// Die Startseite trägt sich hier ein, solange sie sichtbar ist, und wertet dann das Widget-Ziel aus.
  static VoidCallback? dashboardPoke;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dayText(DateTime d, DateTime now) {
    final diff = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (diff == 0) return 'Heute';
    if (diff == 1) return 'Morgen';
    const wd = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
    return '${wd[d.weekday - 1]} ${_two(d.day)}.${_two(d.month)}.';
  }

  /// Zeitangabe eines Termins: „Heute 14:30–15:30“, „Mi 11.12. ganztägig“.
  static String eventText(DavEvent e, DateTime now) {
    final day = _dayText(e.start, now);
    if (e.allDay) return '$day ganztägig';
    return '$day ${_two(e.start.hour)}:${_two(e.start.minute)}–${_two(e.end.hour)}:${_two(e.end.minute)}';
  }

  static const _wdLong = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const _monShort = ['Jan.', 'Feb.', 'März', 'Apr.', 'Mai', 'Juni', 'Juli', 'Aug.', 'Sep.', 'Okt.', 'Nov.', 'Dez.'];

  /// ISO-Kalenderwoche.
  static int kw(DateTime d) {
    final th = DateTime(d.year, d.month, d.day).add(Duration(days: 4 - d.weekday));
    return th.difference(DateTime(th.year, 1, 1)).inDays ~/ 7 + 1;
  }

  /// Tagesüberschrift im Widget: „Heute KW 49“, „Morgen KW 50“, „Dienstag 8. Dez. KW 50“.
  static String group(DateTime d, DateTime now) {
    final diff = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (diff < 0) return 'Überfällig';
    if (diff == 0) return 'Heute · KW ${kw(d)}';
    if (diff == 1) return 'Morgen · KW ${kw(d)}';
    return '${_wdLong[d.weekday - 1]} ${d.day}. ${_monShort[d.month - 1]} · KW ${kw(d)}';
  }

  /// Zeitkachel: Stunde und Minute, ganztägig „24“ + „H“.
  static (String, String) tile(DateTime d, {required bool allDay}) => allDay ? ('24', 'H') : (_two(d.hour), _two(d.minute));

  /// JSON-Daten für Android. `k` = Sortierzeit in ms, `d` = Aufgabe hat ein Datum, `g` = Tagesüberschrift,
  /// `tm`/`ts` = Zeitkachel, `r` = zweite Zeile, `w` = Wetter am Terminort (Symbol und Temperatur),
  /// `h` = Adresse der Aufgabe bzw. des Termins (Haken und Öffnen im Widget).
  static Map<String, Object> build(List<DavEvent> events, List<DavTask> tasks, DateTime now, {int maxItems = 40, List<String?>? weather, String homeWx = ''}) {
    final ev = [
      for (final (i, e) in events.take(maxItems).indexed)
        {
          't': e.title.isEmpty ? '(ohne Titel)' : e.title,
          's': eventText(e, now),
          'c': e.shownColor ?? 0,
          'k': e.start.millisecondsSinceEpoch,
          'g': group(e.start.isBefore(now) && !e.allDay ? now : e.start, now),
          'tm': tile(e.start, allDay: e.allDay).$1,
          'ts': tile(e.start, allDay: e.allDay).$2,
          'r': [
            e.allDay ? 'Ganztägig' : '${_two(e.start.hour)}:${_two(e.start.minute)} – ${_two(e.end.hour)}:${_two(e.end.minute)}',
            if (e.location != null && e.location!.trim().isNotEmpty) e.location!.trim(),
          ].join(' · '),
          'w': (weather != null && i < weather.length ? weather[i] : null) ?? '',
          'h': e.href ?? '',
        },
    ];
    final top = [for (final t in tasks) if (!t.isSub) t];
    top.sort((a, b) {
      final x = a.due, y = b.due;
      if (x == null && y == null) return a.title.compareTo(b.title);
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    });
    final ta = [
      for (final t in top.take(maxItems))
        {
          't': t.title,
          's': TaskView.dueText(t, now) + (t.list == null ? '' : ' · ${t.list}'),
          'c': t.shownColor ?? 0,
          'k': (t.due ?? DateTime(9999)).millisecondsSinceEpoch,
          'd': t.due != null,
          'g': t.due == null ? 'Ohne Datum' : group(t.due!, now),
          'tm': t.due == null ? '·' : tile(t.due!, allDay: !t.dueHasTime).$1,
          'ts': t.due == null ? '' : tile(t.due!, allDay: !t.dueHasTime).$2,
          'r': TaskView.dueText(t, now) + (t.list == null ? '' : ' · ${t.list}'),
          'h': t.href ?? '',
        },
    ];
    return {'events': ev, 'tasks': ta, 'stand': now.millisecondsSinceEpoch, 'wx': homeWx};
  }

  /// Aufgabe sofort aus den Widgets ausblenden (z. B. in der App erledigt), ohne auf den nächsten
  /// Abruf der Startseite zu warten. Frische Daten aus Nextcloud ersetzen den Stand wieder.
  static Future<void> hideDone(String href) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('confirmDone', href);
    } catch (e) {
      _log.fine('Widget: Ausblenden nicht möglich (Hintergrund?): $e');
    }
  }

  static Future<void> push(List<DavEvent> events, List<DavTask> tasks) async {
    if (!_supported) return;
    try {
      final shown = events.take(40).toList();
      List<String?> wx = const [];
      try {
        final ps = await Future.wait([for (final e in shown) Weather.instance.forEvent(e.location, e.start, allDay: e.allDay)]).timeout(const Duration(seconds: 10));
        wx = [for (final p in ps) p == null ? null : '${p.emoji} ${p.tempText}'];
      } on Object {
        // ohne Wetter weiter
      }
      final h = Weather.instance.home?.now;
      await _channel.invokeMethod<void>(
        'setAgenda',
        jsonEncode(build(events, tasks, DateTime.now(), weather: wx, homeWx: h == null || !stows.weatherOn.value ? '' : '${h.emoji} ${h.tempText}')),
      );
    } catch (e) {
      _log.warning('Widgets konnten nicht aktualisiert werden: $e');
    }
  }

  static String _ago(DateTime? d, DateTime now) {
    if (d == null) return '';
    final diff = now.difference(d);
    if (diff.inMinutes < 60) return 'vor ${diff.inMinutes.clamp(1, 59)} Min.';
    if (diff.inHours < 24) return 'vor ${diff.inHours} Std.';
    return '${d.day}.${d.month}.';
  }

  /// Schlagzeilen für das News-Widget: Titel, „Quelle · vor 2 Std.“, Adresse zum Öffnen im Browser.
  static List<Map<String, Object>> buildNews(List<NewsItem> items, Map<int, String> feedNames, DateTime now, {int maxItems = 30}) => [
    for (final i in items.take(maxItems))
      {
        't': i.title.isEmpty ? '(ohne Titel)' : i.title,
        's': [?feedNames[i.feedId], _ago(i.published, now)].where((e) => e.isNotEmpty).join(' · '),
        'u': i.url,
        'i': i.id,
        'c': 0,
        'k': (i.published ?? DateTime(1970)).millisecondsSinceEpoch,
      },
  ];

  /// Aktion aus dem „+“ des Widgets: 'event', 'task' oder null.
  static Future<String?> consumeAction() async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<String>('consumeWidgetAction');
    } catch (e) {
      return null;
    }
  }

  /// Im Widget abgehakte Aufgaben, die der Hintergrundauftrag nach gut einer Minute noch nicht erledigt hat.
  static Future<List<String>> pendingDone() async {
    if (!_supported) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('pendingDone');
      return [for (final h in jsonDecode(raw ?? '[]') as List) h as String];
    } catch (e) {
      _log.warning('Offene Widget-Haken nicht lesbar: $e');
      return const [];
    }
  }

  /// Meldet dem Widget, dass Nextcloud die Aufgabe erledigt hat.
  static Future<void> confirmDone(String href) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('confirmDone', href);
    } catch (e) {
      _log.warning('Widget-Haken nicht bestätigt: $e');
    }
  }

  static Future<void> pushNews(List<NewsItem> items, Map<int, String> feedNames) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('setNews', jsonEncode(buildNews(items, feedNames, DateTime.now())));
    } catch (e) {
      _log.warning('News-Widget konnte nicht aktualisiert werden: $e');
    }
  }
}
