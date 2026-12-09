/// Ein Teilnehmer eines Termins (ATTENDEE).
class Attendee {
  const Attendee({required this.email, this.name = '', this.optional = false, this.partstat = 'NEEDS-ACTION'});

  /// Adresse ohne „mailto:“, so wie sie im Termin steht.
  final String email;
  final String name;

  /// ROLE=OPT-PARTICIPANT statt REQ-PARTICIPANT.
  final bool optional;

  /// `ACCEPTED`, `DECLINED`, `TENTATIVE`, `NEEDS-ACTION` (auch `DELEGATED` o. Ä., wird nur angezeigt).
  final String partstat;

  String get label => name.isNotEmpty ? name : email;

  Attendee copyWith({bool? optional}) => Attendee(email: email, name: name, optional: optional ?? this.optional, partstat: partstat);

  /// Vergleichsschlüssel einer Adresse.
  static String key(String email) => email.trim().toLowerCase();

  static final _mail = RegExp(r'^[^\s@;,<>"]+@[^\s@;,<>"]+\.[^\s@;,<>"]+$');
  static bool valid(String s) => _mail.hasMatch(s.trim());

  /// Zeile für die Termin-Datei. Der Server verschickt die Einladung, deshalb kein SCHEDULE-AGENT.
  String toLine() {
    // Keine Steuerzeichen in Name und Adresse: sonst ließen sich eigene Zeilen in die Datei schmuggeln.
    final cn = name.replaceAll(RegExp(r'[\x00-\x1f"]'), '').trim();
    final mail = email.replaceAll(RegExp(r'[\x00-\x20;,<>"]'), '');
    final ps = partstat.replaceAll(RegExp(r'[^A-Za-z-]'), '');
    return 'ATTENDEE${cn.isEmpty ? '' : ';CN="$cn"'};ROLE=${optional ? 'OPT' : 'REQ'}-PARTICIPANT;PARTSTAT=${ps.isEmpty ? 'NEEDS-ACTION' : ps};RSVP=TRUE:mailto:$mail';
  }

  /// Anzeige des Status auf Deutsch.
  String get statusText => switch (partstat.toUpperCase()) {
    'ACCEPTED' => 'zugesagt',
    'DECLINED' => 'abgesagt',
    'TENTATIVE' => 'vorläufig',
    'NEEDS-ACTION' => 'offen',
    _ => partstat.toLowerCase(),
  };
}
