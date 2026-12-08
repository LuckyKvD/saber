import 'dart:convert';

import 'package:saber/data/mail/mail_db.dart';

/// Angeheftete Mails: stehen im jeweiligen Ordner (und im Sammeleingang, wenn es der Posteingang ist)
/// immer ganz oben. Schlüssel `pins` = JSON-Liste „konto|pfad|uid“ in der Mail-Datenbank.
/// Fakt: Die UID ändert sich, wenn eine Mail in einen anderen Ordner verschoben wird; die Heftung gilt
/// dann nicht mehr (sie bezieht sich auf Ordner und UID).
extension MailPins on MailDb {
  static String keyOf(MailHeader h) => '${h.acc}|${h.path}|${h.uid}';

  List<String> pinKeys() {
    try {
      final s = getValue('pins');
      if (s == null) return [];
      return [for (final e in jsonDecode(s) as List) '$e'];
    } catch (_) {
      return [];
    }
  }

  bool isPinned(MailHeader h) => pinKeys().contains(keyOf(h));

  void setPinned(Iterable<MailHeader> list, bool pinned) {
    final keys = pinKeys();
    for (final h in list) {
      final k = keyOf(h);
      keys.remove(k);
      if (pinned) keys.add(k);
    }
    setValue('pins', jsonEncode(keys));
  }

  /// Angeheftete Mails der gegebenen (Konto, Ordner)-Paare, neueste zuerst.
  List<MailHeader> pinnedIn(Iterable<(String, String)> scopes) {
    final want = {for (final s in scopes) '${s.$1}|${s.$2}'};
    final out = <MailHeader>[];
    for (final k in pinKeys()) {
      final i = k.lastIndexOf('|');
      if (i < 0 || !want.contains(k.substring(0, i))) continue;
      final uid = int.tryParse(k.substring(i + 1));
      if (uid == null) continue;
      final scope = k.substring(0, i);
      final j = scope.indexOf('|');
      final h = headerAt(scope.substring(0, j), scope.substring(j + 1), uid);
      if (h != null) out.add(h);
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// Angeheftete zuerst, danach der Rest unverändert (ohne Doppelte).
  List<MailHeader> withPinsFirst(List<MailHeader> list, Iterable<(String, String)> scopes, {bool Function(MailHeader h)? keep}) {
    final pins = pinnedIn(scopes).where((h) => keep?.call(h) ?? true).toList();
    if (pins.isEmpty) return list;
    final keys = {for (final h in pins) keyOf(h)};
    return [...pins, ...list.where((h) => !keys.contains(keyOf(h)))];
  }
}
