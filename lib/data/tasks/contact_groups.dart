import 'package:saber/data/tasks/dav_contacts.dart';

/// Sortierung der Kontaktliste.
enum ContactSort {
  name('Name A–Z'),
  lastName('Nachname A–Z'),
  group('Gruppe, dann Name');

  const ContactSort(this.label);
  final String label;
}

/// Gruppen = vCard-Kategorien (so speichert Nextcloud Contacts seine Gruppen).
/// Die Favoriten-Markierung („starred“ u. ä.) ist keine Gruppe und wird ausgeblendet.
abstract class ContactGroups {
  /// Filterwert für „keine Gruppe“.
  static const none = '\u0000none';

  static const _fold = {'ä': 'a', 'ö': 'o', 'ü': 'u', 'ß': 'ss', 'é': 'e', 'è': 'e', 'á': 'a', 'à': 'a', 'ó': 'o', 'ú': 'u', 'í': 'i', 'ç': 'c', 'ñ': 'n'};

  static String _key(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().trim().runes) {
      final ch = String.fromCharCode(r);
      b.write(_fold[ch] ?? ch);
    }
    return b.toString();
  }

  static bool _isFavMarker(String c) => DavContact.favMarkers.contains(c.trim().toLowerCase());

  /// Gruppen eines Kontakts (ohne Favoriten-Markierung).
  static List<String> of(DavContact c) => [for (final g in c.categories) if (g.trim().isNotEmpty && !_isFavMarker(g)) g.trim()];

  /// Alle vorkommenden Gruppen, Groß-/Kleinschreibung zusammengefasst, alphabetisch.
  static List<String> all(Iterable<DavContact> contacts) {
    final seen = <String, String>{};
    for (final c in contacts) {
      for (final g in of(c)) {
        seen.putIfAbsent(_key(g), () => g);
      }
    }
    final l = seen.values.toList()..sort((a, b) => _key(a).compareTo(_key(b)));
    return l;
  }

  /// Anzahl Kontakte je Gruppe (Schlüssel wie in [all]).
  static Map<String, int> counts(Iterable<DavContact> contacts) {
    final names = {for (final g in all(contacts)) _key(g): g};
    final out = <String, int>{for (final g in names.values) g: 0};
    for (final c in contacts) {
      final mine = {for (final g in of(c)) _key(g)};
      for (final k in mine) {
        final n = names[k];
        if (n != null) out[n] = out[n]! + 1;
      }
    }
    return out;
  }

  static bool inGroup(DavContact c, String group) {
    if (group == none) return of(c).isEmpty;
    final k = _key(group);
    return of(c).any((g) => _key(g) == k);
  }

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// Filtert nach Suchtext (Name, E-Mail, Rufnummer, Gruppe) und Gruppe.
  static List<DavContact> filter(Iterable<DavContact> contacts, {String query = '', String? group}) {
    final q = _key(query);
    final qd = _digits(query);
    return [
      for (final c in contacts)
        if ((group == null || inGroup(c, group)) &&
            (q.isEmpty ||
                _key(c.name).contains(q) ||
                c.emails.any((e) => _key(e).contains(q)) ||
                of(c).any((g) => _key(g).contains(q)) ||
                (qd.length >= 3 && c.phones.any((p) => _digits(p.number).contains(qd)))))
          c,
    ];
  }

  static String _lastWord(String name) {
    final p = name.trim().split(RegExp(r'\s+'));
    return p.isEmpty ? '' : p.last;
  }

  /// Sortiert eine Kopie der Liste.
  static List<DavContact> sorted(Iterable<DavContact> contacts, ContactSort sort) {
    String key(DavContact c) => switch (sort) {
      ContactSort.name => _key(c.name),
      ContactSort.lastName => '${_key(_lastWord(c.name))} ${_key(c.name)}',
      ContactSort.group => '${of(c).isEmpty ? '~' : _key(of(c).first)} ${_key(c.name)}',
    };
    final keys = {for (final c in contacts) c.uid: key(c)};
    return contacts.toList()..sort((a, b) => keys[a.uid]!.compareTo(keys[b.uid]!));
  }

  /// Setzt in [vcard] Gruppen: [add] hinzufügen, [remove] entfernen (Groß-/Kleinschreibung egal).
  /// Alle anderen Zeilen bleiben unverändert. Ändert sich die Gruppenliste nicht, kommt [vcard]
  /// unverändert zurück (dann wird nichts geschrieben).
  static String rewriteCategories(String vcard, {Set<String> add = const {}, Set<String> remove = const {}, DateTime? now}) {
    final lines = vcard.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    final end = lines.indexWhere((l) => l.trim().toUpperCase() == 'END:VCARD');
    if (end < 0) throw const FormatException('Keine gültige vCard.');
    final current = <String>[];
    final keep = <String>[];
    for (var i = 0; i < end; i++) {
      final l = lines[i];
      if (DavContacts.propName(l) == 'CATEGORIES') {
        final v = l.substring(l.indexOf(':') + 1);
        current.addAll(v.split(RegExp(r'(?<!\\),')).map(_unesc).map((s) => s.trim()).where((s) => s.isNotEmpty));
      } else if (DavContacts.propName(l) != 'REV') {
        keep.add(l);
      }
    }
    final removeKeys = {for (final r in remove) _key(r)};
    final next = <String, String>{};
    for (final g in current) {
      if (!removeKeys.contains(_key(g))) next.putIfAbsent(_key(g), () => g);
    }
    for (final g in add) {
      if (g.trim().isNotEmpty) next.putIfAbsent(_key(g), () => g.trim());
    }
    final before = {for (final g in current) _key(g)};
    if (before.length == next.length && before.containsAll(next.keys)) return vcard;
    final t = (now ?? DateTime.now()).toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final rev = '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    return [
      ...keep,
      if (next.isNotEmpty) 'CATEGORIES:${next.values.map(DavContacts.escape).join(',')}',
      'REV:$rev',
      'END:VCARD',
    ].join('\r\n') + '\r\n';
  }

  static String _unesc(String s) => s.replaceAll(r'\n', '\n').replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\\', r'\');
}
