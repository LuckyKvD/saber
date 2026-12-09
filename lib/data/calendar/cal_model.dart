import 'package:saber/data/calendar/attendee.dart';
import 'dart:convert';

/// Ein Kalender auf dem Nextcloud-Server.
class CalCalendar {
  const CalCalendar({
    required this.url,
    required this.name,
    this.color,
    this.readOnly = false,
    this.ctag,
  });

  /// Absolute Adresse der Sammlung (endet mit `/`).
  final String url;
  final String name;

  /// Farbe als ARGB-Zahl (vom Server), `null` = keine.
  final int? color;

  /// Nur lesen (geteilt ohne Schreibrecht, Geburtstage …).
  final bool readOnly;

  /// Änderungskennung der Sammlung; gleich geblieben = nichts Neues.
  final String? ctag;

  CalCalendar copyWith({String? name, int? color, bool? readOnly, String? ctag}) => CalCalendar(
    url: url,
    name: name ?? this.name,
    color: color ?? this.color,
    readOnly: readOnly ?? this.readOnly,
    ctag: ctag ?? this.ctag,
  );

  Map<String, Object?> toJson() => {
    'u': url,
    'n': name,
    if (color != null) 'c': color,
    if (readOnly) 'r': 1,
    if (ctag != null) 't': ctag,
  };

  static CalCalendar fromJson(Map<String, dynamic> j) => CalCalendar(
    url: j['u'] as String,
    name: j['n'] as String,
    color: (j['c'] as num?)?.toInt(),
    readOnly: j['r'] == 1,
    ctag: j['t'] as String?,
  );
}

/// Eine Datei (.ics) auf dem Server. Der Text bleibt unverändert erhalten, damit
/// beim Speichern nichts verloren geht, was andere Programme geschrieben haben.
class CalObject {
  const CalObject({required this.href, required this.calendarUrl, required this.ics, this.etag});

  final String href, calendarUrl, ics;

  /// `null` bei einem noch nicht übertragenen neuen Termin.
  final String? etag;

  CalObject copyWith({String? ics, String? etag, bool clearEtag = false}) => CalObject(
    href: href,
    calendarUrl: calendarUrl,
    ics: ics ?? this.ics,
    etag: clearEtag ? null : (etag ?? this.etag),
  );

  Map<String, Object?> toJson() => {'h': href, 'c': calendarUrl, 'i': ics, if (etag != null) 'e': etag};

  static CalObject fromJson(Map<String, dynamic> j) => CalObject(
    href: j['h'] as String,
    calendarUrl: j['c'] as String,
    ics: j['i'] as String,
    etag: j['e'] as String?,
  );
}

/// Ein VEVENT aus einer Datei (Serien-Stamm oder einzelne abweichende Instanz).
class CalEvent {
  const CalEvent({
    required this.uid,
    required this.href,
    required this.calendarUrl,
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    this.etag,
    this.location,
    this.description,
    this.status,
    this.rrule,
    this.rid,
    this.exdates = const [],
    this.rdates = const [],
    this.tzid,
    this.utc = false,
    this.color,
    this.attendees = 0,
    this.people = const [],
    this.organizer,
    this.hasOrganizer = false,
    this.sequence = 0,
    this.transparent = false,
    this.categories = const [],
    this.alarms = const [],
    this.links = const [],
  });

  final String uid, href, calendarUrl, title;
  final String? etag, location, description;

  /// Beginn/Ende als Geräte-Ortszeit. Ganztägig: Beginn = Tagesbeginn, Ende = exklusiv.
  final DateTime start, end;
  final bool allDay;

  /// `CONFIRMED`, `TENTATIVE` oder `CANCELLED` (sonst `null`).
  final String? status;
  final String? rrule;

  /// Bei einer abweichenden Instanz: die ursprüngliche Zeit der Instanz.
  final DateTime? rid;
  final List<DateTime> exdates, rdates;

  /// Zeitzone des Beginns (IANA-Name), falls angegeben und bekannt.
  final String? tzid;

  /// Beginn war in UTC angegeben (`…Z`).
  final bool utc;
  final int? color;
  final int attendees;

  /// Teilnehmer mit Rolle und Status.
  final List<Attendee> people;

  /// Adresse des Einladenden (ORGANIZER ohne „mailto:“), falls vorhanden.
  final String? organizer;
  final bool hasOrganizer;
  final int sequence;

  /// „Frei“ statt „belegt“ (TRANSP:TRANSPARENT).
  final bool transparent;
  final List<String> categories;

  /// Erinnerungen (VALARM) als Minuten vor dem Beginn (negativ = danach). Bei ganztägigen
  /// Terminen gilt der Tagesbeginn (00:00) als Beginn.
  final List<int> alarms;

  /// `feder://`-Verweise (ATTACH).
  final List<String> links;

  bool get isSeries => rrule != null || rdates.isNotEmpty || rid != null;
  bool get isCancelled => status == 'CANCELLED';
  bool get hasAttendees => attendees > 0;

  Duration get duration => end.difference(start);
}

/// Ein einzelnes Vorkommen in einem Zeitraum (bei Serien: eine Wiederholung).
class CalOccurrence {
  const CalOccurrence(this.event, this.start, this.end);

  final CalEvent event;
  final DateTime start, end;

  bool get allDay => event.allDay;

  /// Eindeutig je Termin und Vorkommen.
  String get key => '${event.calendarUrl}|${event.uid}|${start.millisecondsSinceEpoch}';

  /// Letzter Tag, an dem das Vorkommen noch stattfindet (ganztägig: Ende ist exklusiv).
  DateTime get lastDay {
    final e = allDay || end.isAfter(start) ? end.subtract(const Duration(milliseconds: 1)) : end;
    return DateTime(e.year, e.month, e.day);
  }

  /// Tage (Datum ohne Uhrzeit), die das Vorkommen berührt.
  Iterable<DateTime> get days sync* {
    var d = DateTime(start.year, start.month, start.day);
    final last = lastDay;
    while (!d.isAfter(last)) {
      yield d;
      d = DateTime(d.year, d.month, d.day + 1);
    }
  }
}

/// Neue Werte für einen Termin (Anlegen und Ändern).
class EventEdit {
  const EventEdit({
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    this.location,
    this.description,
    this.status,
    this.rrule,
    this.editRrule = false,
    this.alarms,
    this.color,
    this.editColor = false,
    this.links,
    this.people,
    this.organizer,
  });

  final String title;
  final DateTime start, end;
  final bool allDay;
  final String? location, description, status;

  /// Teilnehmer. `null` = unverändert lassen, sonst ersetzt die Liste alle bisherigen (leer = keine).
  final List<Attendee>? people;

  /// Eigene Adresse als ORGANIZER; nötig, damit der Server Einladungen verschickt.
  final String? organizer;

  /// Wiederholungsregel (RRULE ohne „RRULE:“). Beim Ändern nur wirksam, wenn [editRrule] gesetzt ist
  /// (dann ersetzt sie die bisherige Regel; `null` entfernt die Wiederholung).
  final String? rrule;
  final bool editRrule;

  /// Erinnerungen in Minuten vor dem Beginn. `null` = bestehende Erinnerungen unverändert lassen,
  /// sonst ersetzt die Liste alle bisherigen (leer = keine).
  final List<int>? alarms;

  /// Eigene Farbe des Termins (ARGB). Nur wirksam, wenn [editColor] gesetzt ist (`null` entfernt sie).
  final int? color;
  final bool editColor;

  /// Verweise (`feder://`-Links) als ATTACH. `null` = unverändert, sonst ersetzt die Liste die
  /// bisherigen Feder-Verweise (andere Anhänge bleiben erhalten).
  final List<String>? links;
}

/// Eine noch nicht zum Server übertragene Änderung.
class CalOp {
  CalOp({
    required this.id,
    required this.kind,
    required this.calendarUrl,
    required this.href,
    required this.uid,
    this.ics,
    this.baseEtag,
    this.state = CalOpState.pending,
    this.serverIcs,
    this.serverEtag,
    this.error,
    int? created,
  }) : created = created ?? DateTime.now().millisecondsSinceEpoch;

  final int id;
  final CalOpKind kind;
  final String calendarUrl, href, uid;

  /// Neuer Inhalt (nur beim Speichern).
  String? ics;

  /// ETag der Version, auf der die Änderung aufbaut; `null` = neu anlegen.
  String? baseEtag;
  CalOpState state;

  /// Bei einem Konflikt: die Fassung auf dem Server (`null` = dort gelöscht).
  String? serverIcs, serverEtag, error;
  final int created;

  Map<String, Object?> toJson() => {
    'id': id,
    'k': kind.name,
    'c': calendarUrl,
    'h': href,
    'u': uid,
    if (ics != null) 'i': ics,
    if (baseEtag != null) 'b': baseEtag,
    's': state.name,
    if (serverIcs != null) 'si': serverIcs,
    if (serverEtag != null) 'se': serverEtag,
    if (error != null) 'er': error,
    'cr': created,
  };

  static CalOp fromJson(Map<String, dynamic> j) => CalOp(
    id: (j['id'] as num).toInt(),
    kind: CalOpKind.values.firstWhere((k) => k.name == j['k'], orElse: () => CalOpKind.put),
    calendarUrl: j['c'] as String,
    href: j['h'] as String,
    uid: j['u'] as String,
    ics: j['i'] as String?,
    baseEtag: j['b'] as String?,
    state: CalOpState.values.firstWhere((k) => k.name == j['s'], orElse: () => CalOpState.pending),
    serverIcs: j['si'] as String?,
    serverEtag: j['se'] as String?,
    error: j['er'] as String?,
    created: (j['cr'] as num?)?.toInt(),
  );
}

enum CalOpKind { put, delete }

/// `pending`: wartet auf Übertragung. `conflict`: auf dem Server inzwischen anders,
/// wartet auf deine Entscheidung. `rejected`: vom Server abgelehnt (z. B. keine Rechte).
enum CalOpState { pending, conflict, rejected }

String encodeJson(Object? o) => jsonEncode(o);
