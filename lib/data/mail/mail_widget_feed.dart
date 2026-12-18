import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';

/// Feder: Daten für das Android-Widget „E-Mail“. Geschrieben wird nur, solange ein Mail-Widget auf dem
/// Startbildschirm liegt (Android legt dann die Marke `mail_widget_on` an). Die Datei enthält Absender
/// und Betreff der neuesten Mails und liegt unverschlüsselt im privaten App-Speicher – wie bei den
/// anderen Widgets. Sie verschwindet, sobald das letzte Mail-Widget entfernt wird.
abstract final class MailWidgetFeed {
  static final _log = Logger('MailWidgetFeed');
  static const _channel = MethodChannel('de.luckykvd.feder/widget');
  static const flagName = 'mail_widget_on';
  static const fileName = 'mail_widget.json';
  static const maxItems = 30;

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  static String? _last;

  static const _wdLong = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const _monShort = ['Jan.', 'Feb.', 'März', 'Apr.', 'Mai', 'Juni', 'Juli', 'Aug.', 'Sep.', 'Okt.', 'Nov.', 'Dez.'];
  static const _monTile = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Kennung einer Mail für das Widget: `Konto|Ordner|Nummer`, Konto und Ordner Prozent-kodiert.
  static String idOf(MailHeader m) => '${Uri.encodeComponent(m.acc)}|${Uri.encodeComponent(m.path)}|${m.uid}';

  /// Gegenstück zu [idOf]; `null`, wenn die Kennung nicht stimmt.
  static ({String acc, String path, int uid})? parseId(String id) {
    final p = id.split('|');
    if (p.length != 3) return null;
    final uid = int.tryParse(p[2]);
    if (uid == null || p[0].isEmpty || p[1].isEmpty) return null;
    try {
      return (acc: Uri.decodeComponent(p[0]), path: Uri.decodeComponent(p[1]), uid: uid);
    } on Object {
      return null;
    }
  }

  /// Tagesüberschrift: „Heute“, „Gestern“, sonst „Montag 8. Dez.“.
  static String group(DateTime d, DateTime now) {
    final diff = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return 'Heute';
    if (diff == 1) return 'Gestern';
    return '${_wdLong[d.weekday - 1]} ${d.day}. ${_monShort[d.month - 1]}';
  }

  /// JSON für Android: `{"unread": n, "items": [{t, s, k, g, tm, ts, c}]}`; Reihenfolge wie geliefert.
  /// Kachel: heute Stunde und Minute („09“ + „30“), sonst Tag und Monat („08“ + „Dez“).
  static Map<String, Object> build(List<MailHeader> items, int unread, DateTime now) => {
    'unread': unread,
    'items': [
      for (final m in items.take(maxItems))
        {
          // Kennung der Mail (Konto, Ordner, Nummer), damit ein Tipp im Widget genau diese Mail öffnet.
          'i': MailWidgetFeed.idOf(m),
          't': m.seen ? m.fromLabel : '● ${m.fromLabel}',
          's': m.subject.isEmpty ? '(kein Betreff)' : m.subject,
          'k': m.date.millisecondsSinceEpoch,
          'g': group(m.date, now),
          'tm': DateTime(m.date.year, m.date.month, m.date.day) == DateTime(now.year, now.month, now.day) ? _two(m.date.hour) : _two(m.date.day),
          'ts': DateTime(m.date.year, m.date.month, m.date.day) == DateTime(now.year, now.month, now.day) ? _two(m.date.minute) : _monTile[m.date.month - 1],
          // ARGB: Blau für ungelesen, Graublau für gelesen
          'c': m.seen ? 0xFF546E7A : 0xFF1E88E5,
        },
    ],
  };

  /// Schreibt die neuesten Mails für das Widget und stößt dessen Aktualisierung an.
  /// Läuft auch im Hintergrund (dort fehlt der Kanal zu Android; das Widget liest die Datei dann
  /// beim nächsten Android-Update).
  static Future<void> push(MailDb db, List<MailAccount> accounts) async {
    if (!_supported) return;
    try {
      final dir = (await getApplicationSupportDirectory()).path;
      final flag = File('$dir/$flagName');
      final out = File('$dir/$fileName');
      if (!flag.existsSync()) {
        if (out.existsSync()) out.deleteSync();
        _last = null;
        return;
      }
      final unified = [for (final a in accounts) if (a.inUnified) a.id];
      final ids = unified.isEmpty ? [for (final a in accounts) a.id] : unified;
      final body = jsonEncode(
        build(
          db.unifiedInbox(ids, limit: maxItems),
          db.unifiedCount(ids, filter: MailFilter.unread),
          DateTime.now(),
        ),
      );
      if (body == _last && out.existsSync()) return;
      // Die Daten gehen verschlüsselt über Android in die Datei (Schlüsselspeicher), nie im Klartext von hier.
      try {
        await _channel.invokeMethod<void>('setMail', body);
        _last = body;
      } on MissingPluginException {
        // Hintergrund-Isolate haben diesen Kanal nicht: dort wird nichts geschrieben, das Widget zeigt den
        // Stand vom letzten Lauf der App, bis sie wieder offen war.
      }
    } on Object catch (e) {
      _log.warning('Mail-Widget konnte nicht aktualisiert werden: $e');
    }
  }
}
