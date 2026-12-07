import 'dart:convert';
import 'dart:typed_data';

/// Eine Rufnummer eines Kontakts mit Bezeichnung (Mobil, Arbeit, …).
class DavPhone {
  const DavPhone(this.label, this.number);
  final String label;
  final String number;
}

/// Ein Kontakt aus dem Nextcloud-Adressbuch (nur, was die Startseite braucht).
class DavContact {
  const DavContact({
    required this.uid,
    required this.name,
    this.phones = const [],
    this.categories = const [],
    this.photo,
    this.href,
    this.emails = const [],
  });

  final String uid;
  final String name;
  final List<DavPhone> phones;
  final List<String> categories;
  final Uint8List? photo;

  /// Pfad der vCard auf dem Server (zum Ändern und Löschen); fehlt bei älteren Zwischenspeichern.
  final String? href;

  /// E-Mail-Adressen (für die Suche nach Doppelten).
  final List<String> emails;

  DavContact copyWith({String? name, List<DavPhone>? phones, String? href, Uint8List? photo, bool clearPhoto = false, List<String>? emails}) => DavContact(
    uid: uid,
    name: name ?? this.name,
    phones: phones ?? this.phones,
    categories: categories,
    photo: clearPhoto ? null : (photo ?? this.photo),
    href: href ?? this.href,
    emails: emails ?? this.emails,
  );

  /// Kategorien, die Nextcloud-Kontakte und gängige Apps für Favoriten nutzen.
  static const favMarkers = {'starred', 'favorit', 'favoriten', 'favorite', 'favorites', 'favourite', 'favourites'};

  /// Fakt: ob und wie Nextcloud Contacts den Stern speichert, ist nicht verbindlich
  /// dokumentiert. Erkannt wird deshalb eine Kategorie wie „starred“ oder „Favorit“.
  bool get markedFavorite => categories.any((c) => favMarkers.contains(c.trim().toLowerCase()));

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  Map<String, dynamic> toJson() => {
    'u': uid,
    'n': name,
    if (phones.isNotEmpty) 'p': [for (final p in phones) [p.label, p.number]],
    if (categories.isNotEmpty) 'c': categories,
    if (photo != null) 'f': base64Encode(photo!),
    if (href != null) 'h': href,
    if (emails.isNotEmpty) 'e': emails,
  };

  static DavContact? fromJson(Object? o) {
    if (o is! Map) return null;
    final u = o['u'], n = o['n'];
    if (u is! String || n is! String) return null;
    Uint8List? photo;
    final f = o['f'];
    if (f is String) {
      try {
        photo = base64Decode(f);
      } catch (_) {}
    }
    return DavContact(
      uid: u,
      name: n,
      phones: [
        if (o['p'] is List)
          for (final e in o['p'] as List)
            if (e is List && e.length == 2) DavPhone('${e[0]}', '${e[1]}'),
      ],
      categories: [
        if (o['c'] is List) for (final e in o['c'] as List) '$e',
      ],
      photo: photo,
      href: o['h'] is String ? o['h'] as String : null,
      emails: [for (final e in (o['e'] as List?) ?? const []) e as String],
    );
  }
}

/// Felder einer vCard, die der Bearbeiten-Dialog zeigt.
class DavContactDetail {
  const DavContactDetail({this.first = '', this.last = '', this.org = '', this.email = '', this.note = '', this.phones = const []});
  final String first, last, org, email, note;
  final List<DavPhone> phones;
}

abstract class DavContacts {
  static String escape(String s) => s.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll('\n', r'\n');

  /// Name der Eigenschaft einer vCard-Zeile (Großbuchstaben, ohne Gruppe und Parameter).
  static String propName(String line) => _prop(line);

  static String _prop(String line) {
    final colon = line.indexOf(':');
    var head = colon < 0 ? line : line.substring(0, colon);
    final dot = head.indexOf('.');
    if (dot > 0 && !head.substring(0, dot).contains(';')) head = head.substring(dot + 1);
    final semi = head.indexOf(';');
    return (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
  }

  /// Liest Vor-/Nachname, Firma, E-Mail, Notiz und Nummern der ersten vCard in [text].
  static DavContactDetail detail(String text) {
    final lines = text.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n'));
    var first = '', last = '', org = '', email = '', note = '';
    var inCard = false;
    for (final l in lines) {
      final u = l.trim().toUpperCase();
      if (u == 'BEGIN:VCARD') {
        inCard = true;
        continue;
      }
      if (u == 'END:VCARD') break;
      if (!inCard) continue;
      final colon = l.indexOf(':');
      if (colon <= 0) continue;
      final v = l.substring(colon + 1);
      switch (_prop(l)) {
        case 'N':
          final p = v.split(RegExp(r'(?<!\\);'));
          last = _unescape(p.first);
          first = p.length > 1 ? _unescape(p[1]) : '';
        case 'ORG':
          if (org.isEmpty) org = _unescape(v.split(RegExp(r'(?<!\\);')).first);
        case 'EMAIL':
          if (email.isEmpty) email = _unescape(v);
        case 'NOTE':
          note = _unescape(v);
      }
    }
    final phones = parse(text).firstOrNull?.phones ?? const <DavPhone>[];
    return DavContactDetail(first: first, last: last, org: org, email: email, note: note, phones: phones);
  }

  /// PHOTO-Zeile für ein JPEG (vCard 3.0: ENCODING=b; vCard 4.0: data-URI), nach Spezifikation auf 75 Zeichen gefaltet.
  static String photoLine(Uint8List jpeg, {bool v4 = false}) {
    final b64 = base64Encode(jpeg);
    final line = v4 ? 'PHOTO:data:image/jpeg;base64,$b64' : 'PHOTO;ENCODING=b;TYPE=JPEG:$b64';
    final sb = StringBuffer(line.substring(0, line.length < 75 ? line.length : 75));
    for (var i = 75; i < line.length; i += 74) {
      sb.write('\r\n ');
      sb.write(line.substring(i, i + 74 > line.length ? line.length : i + 74));
    }
    return sb.toString();
  }

  static String _telType(String label) => switch (label) {
    'Mobil' => 'CELL',
    'Arbeit' => 'WORK',
    'Privat' => 'HOME',
    'Haupt' => 'PREF',
    _ => 'VOICE',
  };

  /// Setzt Name, Firma, Nummern, E-Mail und Notiz in der vCard [text] neu; alles andere
  /// (Foto, Adresse, Kategorien, Geburtstag …) bleibt unverändert. Faxnummern bleiben ebenfalls.
  static String rewrite(
    String text, {
    required String first,
    required String last,
    String org = '',
    List<DavPhone> phones = const [],
    String email = '',
    String note = '',
    DateTime? now,
    Uint8List? photo,
    bool removePhoto = false,
  }) {
    final lines = text.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    final end = lines.indexWhere((l) => l.trim().toUpperCase() == 'END:VCARD');
    if (end < 0) throw const FormatException('Keine gültige vCard.');
    final keep = <String>[];
    var inCard = false;
    var emailDropped = false;
    final seenMails = <String>{if (email.trim().isNotEmpty) email.trim().toLowerCase()};
    for (var i = 0; i < end; i++) {
      final l = lines[i];
      if (l.trim().toUpperCase() == 'BEGIN:VCARD') inCard = true;
      if (inCard && l.trim().toUpperCase() != 'BEGIN:VCARD') {
        final p = _prop(l);
        if (const {'FN', 'N', 'ORG', 'NOTE', 'REV'}.contains(p)) continue;
        if (p == 'EMAIL') {
          // Nur die erste E-Mail ist im Dialog bearbeitbar (sie wird ersetzt); weitere bleiben erhalten,
          // außer sie sind eine Wiederholung.
          final v = l.substring(l.indexOf(':') + 1).trim().toLowerCase();
          if (!emailDropped) {
            emailDropped = true;
            continue;
          }
          if (!seenMails.add(v)) continue;
        }
        if (p == 'PHOTO' && (photo != null || removePhoto)) continue;
        if (p == 'TEL' && !l.toLowerCase().contains('fax')) continue;
      }
      keep.add(l);
    }
    final f = first.trim(), la = last.trim(), o = org.trim();
    final nums = [for (final p in phones) if (p.number.trim().isNotEmpty) p];
    final display = [f, la].where((s) => s.isNotEmpty).join(' ').trim();
    final fn = display.isNotEmpty ? display : (o.isNotEmpty ? o : (nums.isNotEmpty ? nums.first.number.trim() : ''));
    final t = (now ?? DateTime.now()).toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final rev = '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    return [
      ...keep,
      'FN:${escape(fn)}',
      'N:${escape(la)};${escape(f)};;;',
      if (o.isNotEmpty) 'ORG:${escape(o)}',
      for (final p in nums) 'TEL;TYPE=${_telType(p.label)}:${escape(p.number.trim())}',
      if (email.trim().isNotEmpty) 'EMAIL;TYPE=INTERNET:${escape(email.trim())}',
      if (note.trim().isNotEmpty) 'NOTE:${escape(note.trim())}',
      if (photo != null && !removePhoto) photoLine(photo, v4: lines.any((l) => l.trim().toUpperCase() == 'VERSION:4.0')),
      'REV:$rev',
      'END:VCARD',
    ].join('\r\n') + '\r\n';
  }

  /// Baut eine vollständige vCard 3.0 für einen neuen Kontakt. Leere Felder entfallen.
  /// [birthday]: `2001-05-17` oder ohne Jahr `--05-17`. [addresses]: je `[Art, Straße, Ort, Region, PLZ, Land]`.
  static String buildCard({
    required String uid,
    String first = '',
    String last = '',
    String org = '',
    String displayName = '',
    List<DavPhone> phones = const [],
    List<String> emails = const [],
    List<String> groups = const [],
    String note = '',
    String birthday = '',
    List<List<String>> addresses = const [],
    List<String> urls = const [],
    Uint8List? photo,
    DateTime? now,
  }) {
    final f = first.trim(), l = last.trim(), o = org.trim();
    final nums = [for (final p in phones) if (p.number.trim().isNotEmpty) p];
    final fn = [f, l].where((s) => s.isNotEmpty).join(' ').isNotEmpty
        ? [f, l].where((s) => s.isNotEmpty).join(' ')
        : (displayName.trim().isNotEmpty ? displayName.trim() : (o.isNotEmpty ? o : (nums.isNotEmpty ? nums.first.number.trim() : '')));
    final t = (now ?? DateTime.now()).toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final rev = '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    String? bday;
    final b = birthday.trim();
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(b)) {
      bday = 'BDAY:$b';
    } else if (RegExp(r'^--\d{2}-?\d{2}$').hasMatch(b)) {
      // Ohne Jahr: gängige Schreibweise für „Jahr unbekannt“ (Apple); ob jede Anwendung sie versteht, ist unsicher.
      final md = b.replaceAll('-', '');
      bday = 'BDAY;X-APPLE-OMIT-YEAR=1604:1604-${md.substring(0, 2)}-${md.substring(2)}';
    }
    String adrType(String t) => switch (t) { '1' => 'HOME', '2' => 'WORK', _ => 'OTHER' };
    return [
      'BEGIN:VCARD',
      'VERSION:3.0',
      'PRODID:-//Feder//Nextcloud//DE',
      'UID:$uid',
      'FN:${escape(fn)}',
      'N:${escape(l)};${escape(f)};;;',
      if (o.isNotEmpty) 'ORG:${escape(o)}',
      for (final p in nums) 'TEL;TYPE=${p.label == 'Fax' ? 'FAX' : _telType(p.label)}:${escape(p.number.trim())}',
      for (final e in emails) if (e.trim().isNotEmpty) 'EMAIL;TYPE=INTERNET:${escape(e.trim())}',
      for (final a in addresses)
        if (a.length >= 6 && a.skip(1).any((x) => x.trim().isNotEmpty)) 'ADR;TYPE=${adrType(a[0])}:;;${escape(a[1])};${escape(a[2])};${escape(a[3])};${escape(a[4])};${escape(a[5])}',
      for (final u in urls) if (u.trim().isNotEmpty) 'URL:${escape(u.trim())}',
      ?bday,
      if (groups.isNotEmpty) 'CATEGORIES:${groups.map(escape).join(',')}',
      if (note.trim().isNotEmpty) 'NOTE:${escape(note.trim())}',
      if (photo != null) photoLine(photo),
      'REV:$rev',
      'END:VCARD',
    ].join('\r\n') + '\r\n';
  }

  /// Fügt einer vorhandenen vCard fehlende Nummern, E-Mails und (falls keins da ist) ein Foto hinzu.
  /// Alles andere bleibt unverändert. Ist nichts zu ergänzen, kommt [text] unverändert zurück.
  static String augment(
    String text, {
    List<DavPhone> phones = const [],
    List<String> emails = const [],
    Uint8List? photo,
    String note = '',
    String birthday = '',
    List<List<String>> addresses = const [],
    List<String> urls = const [],
    DateTime? now,
  }) {
    final lines = text.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    final end = lines.indexWhere((l) => l.trim().toUpperCase() == 'END:VCARD');
    if (end < 0) throw const FormatException('Keine gültige vCard.');
    final hasPhoto = lines.any((l) => _prop(l) == 'PHOTO');
    final has = {for (final l in lines) _prop(l)};
    // Nur ergänzen, was in der vCard noch ganz fehlt; vorhandene Notizen, Adressen usw. bleiben unangetastet.
    final extra = [
      if (note.trim().isNotEmpty && !has.contains('NOTE')) 'NOTE:${escape(note.trim())}',
      if (birthday.trim().isNotEmpty && !has.contains('BDAY'))
        ...(() {
          final c = buildCard(uid: 'x', birthday: birthday).split('\r\n').where((l) => l.startsWith('BDAY'));
          return c;
        })(),
      if (!has.contains('ADR'))
        for (final a in addresses)
          if (a.length >= 6 && a.skip(1).any((x) => x.trim().isNotEmpty)) 'ADR;TYPE=${a[0] == '1' ? 'HOME' : a[0] == '2' ? 'WORK' : 'OTHER'}:;;${escape(a[1])};${escape(a[2])};${escape(a[3])};${escape(a[4])};${escape(a[5])}',
      if (!has.contains('URL')) for (final u in urls) if (u.trim().isNotEmpty) 'URL:${escape(u.trim())}',
    ];
    if (phones.isEmpty && emails.isEmpty && extra.isEmpty && (photo == null || hasPhoto)) return text;
    final keep = [for (var i = 0; i < end; i++) if (_prop(lines[i]) != 'REV') lines[i]];
    final t = (now ?? DateTime.now()).toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final rev = '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    return [
      ...keep,
      for (final p in phones) 'TEL;TYPE=${p.label == 'Fax' ? 'FAX' : _telType(p.label)}:${escape(p.number.trim())}',
      for (final e in emails) 'EMAIL;TYPE=INTERNET:${escape(e.trim())}',
      ...extra,
      if (photo != null && !hasPhoto) photoLine(photo, v4: lines.any((l) => l.trim().toUpperCase() == 'VERSION:4.0')),
      'REV:$rev',
      'END:VCARD',
    ].join('\r\n') + '\r\n';
  }

  /// Größte Bilddatei, die wir für die Startseite behalten (Bytes).
  static const maxPhotoBytes = 800 * 1024;

  static String _unescape(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\N', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  static String _label(String params) {
    final p = params.toLowerCase();
    if (p.contains('cell') || p.contains('mobile')) return 'Mobil';
    if (p.contains('work')) return 'Arbeit';
    if (p.contains('home')) return 'Privat';
    if (p.contains('main')) return 'Haupt';
    return 'Telefon';
  }

  /// Liest alle vCards aus [text] (auch mehrere hintereinander).
  static List<DavContact> parse(String text) {
    final unfolded = text.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    final out = <DavContact>[];
    String? uid, fn, nameFromN;
    var phones = <DavPhone>[];
    var cats = <String>[];
    var mails = <String>[];
    Uint8List? photo;
    var inCard = false;
    for (final raw in unfolded.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      final upper = line.toUpperCase();
      if (upper == 'BEGIN:VCARD') {
        inCard = true;
        uid = fn = nameFromN = null;
        phones = <DavPhone>[];
        cats = <String>[];
        mails = <String>[];
        photo = null;
        continue;
      }
      if (upper == 'END:VCARD') {
        if (inCard) {
          final name = (fn ?? nameFromN ?? '').trim();
          if (name.isNotEmpty || phones.isNotEmpty) {
            out.add(DavContact(uid: uid ?? name, name: name.isEmpty ? phones.first.number : name, phones: phones, categories: cats, photo: photo, emails: mails));
          }
        }
        inCard = false;
        continue;
      }
      if (!inCard) continue;
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      var head = line.substring(0, colon);
      final value = line.substring(colon + 1);
      final dot = head.indexOf('.');
      if (dot > 0 && !head.substring(0, dot).contains(';')) head = head.substring(dot + 1);
      final semi = head.indexOf(';');
      final prop = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
      final params = semi < 0 ? '' : head.substring(semi + 1);
      switch (prop) {
        case 'UID':
          uid = value.trim();
        case 'FN':
          fn = _unescape(value);
        case 'N':
          final p = value.split(';');
          final first = p.length > 1 ? _unescape(p[1]) : '';
          final last = _unescape(p.first);
          nameFromN = [first, last].where((s) => s.trim().isNotEmpty).join(' ');
        case 'TEL':
          if (params.toLowerCase().contains('fax')) break;
          var number = _unescape(value).trim();
          if (number.toLowerCase().startsWith('tel:')) number = number.substring(4);
          if (number.isNotEmpty) phones.add(DavPhone(_label(params), number));
        case 'EMAIL':
          final m = _unescape(value).trim();
          if (m.isNotEmpty) mails.add(m.toLowerCase().startsWith('mailto:') ? m.substring(7) : m);
        case 'CATEGORIES':
          cats.addAll(value.split(RegExp(r'(?<!\\),')).map(_unescape).map((s) => s.trim()).where((s) => s.isNotEmpty));
        case 'PHOTO':
          try {
            String? b64;
            if (value.toLowerCase().startsWith('data:')) {
              final i = value.indexOf('base64,');
              if (i >= 0) b64 = value.substring(i + 7);
            } else if (params.toLowerCase().contains('base64') || params.toLowerCase().contains('encoding=b')) {
              b64 = value;
            }
            if (b64 != null) {
              final bytes = base64Decode(b64.replaceAll(RegExp(r'\s'), ''));
              if (bytes.length <= maxPhotoBytes) photo = bytes;
            }
          } catch (_) {}
      }
    }
    return out;
  }
}
