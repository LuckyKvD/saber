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
  });

  final String uid;
  final String name;
  final List<DavPhone> phones;
  final List<String> categories;
  final Uint8List? photo;

  /// Kategorien, die Nextcloud-Kontakte und gängige Apps für Favoriten nutzen.
  static const _favMarkers = {'starred', 'favorit', 'favoriten', 'favorite', 'favorites', 'favourite', 'favourites'};

  /// Fakt: ob und wie Nextcloud Contacts den Stern speichert, ist nicht verbindlich
  /// dokumentiert. Erkannt wird deshalb eine Kategorie wie „starred“ oder „Favorit“.
  bool get markedFavorite => categories.any((c) => _favMarkers.contains(c.trim().toLowerCase()));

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
    );
  }
}

abstract class DavContacts {
  /// Größte Bilddatei, die wir für die Startseite behalten (Bytes).
  static const maxPhotoBytes = 200 * 1024;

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
        photo = null;
        continue;
      }
      if (upper == 'END:VCARD') {
        if (inCard) {
          final name = (fn ?? nameFromN ?? '').trim();
          if (name.isNotEmpty || phones.isNotEmpty) {
            out.add(DavContact(uid: uid ?? name, name: name.isEmpty ? phones.first.number : name, phones: phones, categories: cats, photo: photo));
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
