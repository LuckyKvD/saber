import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/move/move_state.dart';

/// Was von einem Termin an die KI gehen darf.
enum AiEventShare { times, place, full }

/// Zentrale Prüfstelle für Kalenderangaben an die KI.
///
/// Grundsatz: gesperrt, solange nichts freigegeben ist. Titel gehen nur aus Kalendern hinaus, für die
/// „Titel an KI“ gewählt wurde; „dienstlich“ sticht jede Freigabe. Unbekannter Kalender, fehlende
/// Einstellungen oder ein Ladefehler ergeben nur Zeiten.
class AiCalendarGuard {
  AiCalendarGuard([MoveState? state]) : state = state ?? MoveState();

  final MoveState state;

  /// Öffentliche Zusatzebenen ohne persönlichen Inhalt.
  static const publicCalendars = {'overlay:holidays', 'overlay:stpauli', 'overlay:gamescom'};

  static String key(String url) => 'aititle/$url';

  /// Lädt die eigenen Einstellungen; bei jedem Fehler bleibt alles gesperrt.
  static Future<AiCalendarGuard> load() async {
    try {
      await MoveService.repo.load();
      return AiCalendarGuard(MoveService.repo.state);
    } on Object {
      return AiCalendarGuard();
    }
  }

  static String _norm(String url) {
    if (url.startsWith('overlay:')) return url;
    final p = Uri.tryParse(url)?.path ?? url;
    return p.endsWith('/') ? p.substring(0, p.length - 1) : p;
  }

  /// Alle Regeln, die zu diesem Kalender gehören (die Adresse kann sich in der Schreibweise unterscheiden).
  List<MoveCalRule> _rules(String url) => [
    for (final e in state.withPrefix('cal/').entries)
      if (_norm(e.key.substring(4)) == _norm(url)) ?MoveCalRule.fromJson(e.value),
  ];

  bool isDuty(String? url) => url != null && url.isNotEmpty && _rules(url).any((r) => r.duty);

  bool _released(String url) {
    for (final e in state.withPrefix('aititle/').entries) {
      if (e.value == true && _norm(e.key.substring(8)) == _norm(url)) return true;
    }
    return false;
  }

  AiEventShare share(String? url) {
    if (url == null || url.isEmpty) return AiEventShare.times;
    final rules = _rules(url);
    if (rules.any((r) => r.duty)) {
      return rules.every((r) => r.location) ? AiEventShare.place : AiEventShare.times;
    }
    if (publicCalendars.contains(url) || _released(url)) return AiEventShare.full;
    return AiEventShare.times;
  }

  String title(String? url, String title) => share(url) == AiEventShare.full ? title : (isDuty(url) ? 'dienstlicher Termin' : 'Termin');

  String location(String? url, String? location) => switch (share(url)) {
    AiEventShare.full => (location ?? '').trim(),
    AiEventShare.place => cleanLocation(location ?? ''),
    AiEventShare.times => '',
  };

  /// Kurzfassung eines Kalendertermins für die KI-Suche.
  String occurrenceText(CalOccurrence o) {
    String two(int n) => n.toString().padLeft(2, '0');
    String date(DateTime d) => '${two(d.day)}.${two(d.month)}.${d.year}';
    final url = o.event.calendarUrl;
    final loc = location(url, o.event.location);
    return [title(url, o.event.title), o.allDay ? '${date(o.start)} ganztägig' : '${date(o.start)} ${two(o.start.hour)}:${two(o.start.minute)}', if (loc.isNotEmpty) loc].join(' – ');
  }

  static final _meeting = RegExp(r'einwahl|meeting|besprechungs-?id|konferenz-?id|kenncode|passcode|passwort|zugangscode|\bpin\b|\bcode\b|\bid\b|teams|zoom|webex|skype|join|beitreten|dial', caseSensitive: false);
  static final _link = RegExp(r'(https?|mailto|tel|sip|msteams|zoommtg):\S+|www\.\S+|\S+@\S+|\S+\.(de|com|net|org|eu)(/\S*)?', caseSensitive: false);
  static final _number = RegExp(r'\+?\d[\d\s()/.-]{4,}\d');

  /// Ort ohne Links, Adressen, Einwahlnummern und Besprechungskennungen.
  static String cleanLocation(String raw) {
    final parts = <String>[];
    for (var p in raw.split(RegExp(r'[\n\r;|]+'))) {
      if (_meeting.hasMatch(p)) continue;
      p = p.replaceAll(_link, ' ');
      p = p.replaceAllMapped(_number, (m) => RegExp(r'\d').allMatches(m[0]!).length >= 6 ? ' ' : m[0]!);
      p = p.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s,:/-]+|[\s,:/-]+$'), '');
      if (p.isNotEmpty) parts.add(p);
    }
    final out = parts.join(', ');
    return out.length > 80 ? out.substring(0, 80) : out;
  }
}
