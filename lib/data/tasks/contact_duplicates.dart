import 'package:saber/data/tasks/dav_contacts.dart';

class DupGroup {
  const DupGroup(this.contacts, {required this.phonesSame, required this.emailsSame});
  final List<DavContact> contacts;

  /// Alle Kontakte der Gruppe haben dieselben Nummern.
  final bool phonesSame;

  /// Alle Kontakte der Gruppe haben dieselben E-Mails (oder keiner hat eine).
  final bool emailsSame;

  /// Nur der Name unterscheidet sich nicht: Nummern und E-Mails stimmen ebenfalls überein.
  bool get identical => phonesSame && emailsSame;
}

/// Sucht Kontakte, die zusammengehören: gleicher Name (Reihenfolge, Komma, Umlaute egal),
/// gleiche E-Mail (Groß-/Kleinschreibung egal) oder gleiche Telefonnummer (Leerzeichen, +49/0049/0 egal).
/// Kontakte, die über mehrere dieser Merkmale verkettet sind, landen in einer Gruppe.
abstract class ContactDuplicates {
  static const _fold = {
    'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss',
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'å': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ç': 'c', 'ñ': 'n',
  };

  /// Schlüssel aus dem Namen; `null`, wenn der Name leer ist oder nur aus Ziffern besteht
  /// (Kontakte ohne Namen heißen wie ihre Nummer).
  static String? nameKey(String name) {
    final b = StringBuffer();
    for (final r in name.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      b.write(_fold[ch] ?? ch);
    }
    final tokens = b.toString().split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList()..sort();
    final key = tokens.join(' ');
    if (key.isEmpty || RegExp(r'^[0-9 ]+$').hasMatch(key)) return null;
    return key;
  }

  /// Vergleichbare Form einer Telefonnummer; `null`, wenn sie zu kurz ist (unter 6 Ziffern).
  static String? phoneKey(String number) {
    var s = number.replaceAll(RegExp(r'\(0\)'), '').replaceAll(RegExp(r'[^\d+]'), '');
    if (s.startsWith('+49')) {
      s = '0${s.substring(3)}';
    } else if (s.startsWith('0049')) {
      s = '0${s.substring(4)}';
    } else if (s.startsWith('00')) {
      s = '+${s.substring(2)}';
    }
    final digits = s.replaceAll('+', '');
    return digits.length < 6 ? null : s;
  }

  static String? emailKey(String e) {
    final v = e.trim().toLowerCase();
    return v.contains('@') ? v : null;
  }

  /// Gruppiert ausschließlich nach Name. Nummern und E-Mails gleicher Namen werden nur verglichen
  /// (für die Anzeige), nie als Grund für eine Gruppe benutzt (Firmennummern teilen sich viele Personen).
  static List<DupGroup> find(List<DavContact> all) {
    final byName = <String, List<DavContact>>{};
    for (final c in all) {
      final k = nameKey(c.name);
      if (k != null) byName.putIfAbsent(k, () => []).add(c);
    }
    bool same(Iterable<Set<String>> sets) {
      final l = sets.toList();
      return l.every((e) => e.length == l.first.length && e.containsAll(l.first));
    }

    final out = <DupGroup>[];
    for (final members in byName.values) {
      if (members.length < 2) continue;
      members.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      out.add(
        DupGroup(
          members,
          phonesSame: same(members.map((c) => {for (final p in c.phones) ?phoneKey(p.number)})),
          emailsSame: same(members.map((c) => {for (final e in c.emails) ?emailKey(e)})),
        ),
      );
    }
    out.sort((a, b) {
      final c = a.identical == b.identical ? 0 : (a.identical ? -1 : 1);
      return c != 0 ? c : a.contacts.first.name.toLowerCase().compareTo(b.contacts.first.name.toLowerCase());
    });
    return out;
  }

  /// Welcher Kontakt einer Gruppe als Haupteintrag taugt: die meisten Angaben (Foto, Nummern, E-Mails).
  static DavContact suggestKeeper(List<DavContact> g) {
    int score(DavContact c) => (c.photo != null ? 3 : 0) + c.phones.length + c.emails.length + (c.href != null ? 0 : -1);
    return g.reduce((a, b) => score(b) > score(a) ? b : a);
  }

  /// Nummern, die der Haupteintrag aus den anderen übernehmen würde (noch nicht vorhanden).
  static List<DavPhone> extraPhones(DavContact keep, Iterable<DavContact> others) {
    final have = {for (final p in keep.phones) ?phoneKey(p.number)};
    final out = <DavPhone>[];
    for (final o in others) {
      for (final p in o.phones) {
        final k = phoneKey(p.number);
        if (k == null || have.add(k)) out.add(p);
      }
    }
    return out;
  }
}
