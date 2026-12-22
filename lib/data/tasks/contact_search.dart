import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Feder: Kontaktsuche über alle Felder (Version 1.59.0): Name, Firma, Nummern, E-Mail, Adressen,
/// Geburtstag, Gruppen, Webadressen, Notiz und alle weiteren Angaben der Visitenkarte.
abstract class ContactSearch {
  static final _folded = Expando<String>();
  static final _phoneLike = RegExp(r'^[\d\s+\-/().]+$');
  static final _nonDigit = RegExp(r'\D');

  static String _birthday(String b) {
    final full = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(b);
    if (full != null) return '${full[3]}.${full[2]}.${full[1]}';
    final noYear = RegExp(r'^--(\d{2})-(\d{2})$').firstMatch(b);
    return noYear == null ? '' : '${noYear[2]}.${noYear[1]}.';
  }

  /// Alle durchsuchbaren Angaben außer dem Namen.
  static List<String> others(DavContact c) => [
    for (final p in c.phones) p.number,
    ...c.emails,
    ...c.categories,
    for (final a in c.addresses) ...a.skip(1),
    ...c.urls,
    if (c.birthday.isNotEmpty) _birthday(c.birthday),
    ...c.extra,
  ];

  /// Alle Wörter aus [query] müssen irgendwo im Kontakt vorkommen (auch in verschiedenen Feldern).
  /// Reine Ziffernfolgen finden Nummern unabhängig von Leerzeichen und Strichen.
  static bool matches(DavContact c, String query) {
    final q = query.trim();
    if (q.isEmpty) return true;
    final text = _folded[c] ??= AblageSearchIndex.fold([c.name, ...others(c)].join('\n'));
    if (AblageSearchIndex.fold(q).split(RegExp(r'\s+')).every(text.contains)) return true;
    if (!_phoneLike.hasMatch(q)) return false;
    final digits = q.replaceAll(_nonDigit, '');
    return digits.length >= 3 && c.phones.any((p) => p.number.replaceAll(_nonDigit, '').contains(digits));
  }
}
