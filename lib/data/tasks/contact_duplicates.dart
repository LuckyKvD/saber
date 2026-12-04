import 'package:saber/data/tasks/dav_contacts.dart';

/// Warum Kontakte als Doppelte gelten.
enum DupReason {
  name('Gleicher Name'),
  email('Gleiche E-Mail'),
  phone('Gleiche Telefonnummer');

  const DupReason(this.label);
  final String label;
}

class DupGroup {
  const DupGroup(this.contacts, this.reasons);
  final List<DavContact> contacts;
  final Set<DupReason> reasons;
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

  static Set<String> _keys(DavContact c, DupReason r) => switch (r) {
    DupReason.name => {?nameKey(c.name)},
    DupReason.email => {for (final e in c.emails) ?emailKey(e)},
    DupReason.phone => {for (final p in c.phones) ?phoneKey(p.number)},
  };

  static List<DupGroup> find(List<DavContact> all) {
    final parent = List<int>.generate(all.length, (i) => i);
    int root(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (final r in DupReason.values) {
      final first = <String, int>{};
      for (var i = 0; i < all.length; i++) {
        for (final k in _keys(all[i], r)) {
          final j = first[k];
          if (j == null) {
            first[k] = i;
          } else {
            parent[root(i)] = root(j);
          }
        }
      }
    }
    final comps = <int, List<DavContact>>{};
    for (var i = 0; i < all.length; i++) {
      comps.putIfAbsent(root(i), () => []).add(all[i]);
    }
    final out = <DupGroup>[];
    for (final members in comps.values) {
      if (members.length < 2) continue;
      final reasons = <DupReason>{};
      for (final r in DupReason.values) {
        final seen = <String>{};
        for (final c in members) {
          for (final k in _keys(c, r)) {
            if (!seen.add(k)) reasons.add(r);
          }
        }
      }
      members.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      out.add(DupGroup(members, reasons));
    }
    out.sort((a, b) {
      final c = b.contacts.length.compareTo(a.contacts.length);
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
