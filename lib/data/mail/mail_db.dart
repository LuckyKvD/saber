import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:sqlite3/sqlite3.dart';

/// Ein Ordner eines Kontos.
class MailFolder {
  const MailFolder({required this.acc, required this.path, required this.name, required this.flags, this.unseen = 0, this.sep = ''});
  final String acc;

  /// Ordner-Trennzeichen des Servers (z. B. „.“ oder „/“), leer = unbekannt.
  final String sep;
  final String path;
  final String name;

  /// Sonderordner-Kennung: inbox, sent, drafts, trash, junk, archive oder leer.
  final String flags;
  final int unseen;

  int get sortRank => switch (flags) {
    'inbox' => 0,
    'drafts' => 1,
    'sent' => 2,
    'archive' => 3,
    'junk' => 4,
    'trash' => 5,
    _ => 10,
  };
}

/// Filter der Mailliste.
enum MailFilter {
  all('Alle'),
  unread('Ungelesen'),
  read('Gelesen'),
  flagged('Markiert');

  const MailFilter(this.label);
  final String label;
}

/// Kopfzeile einer Mail in der Liste.
class MailHeader {
  const MailHeader({
    required this.acc,
    required this.path,
    required this.uid,
    required this.date,
    required this.fromName,
    required this.fromAddr,
    required this.to,
    required this.subject,
    required this.seen,
    required this.flagged,
    required this.answered,
    required this.size,
    this.messageId,
    this.hasAttachment,
  });

  final String acc;
  final String path;
  final int uid;
  final DateTime date;
  final String fromName;
  final String fromAddr;
  final String to;
  final String subject;
  final bool seen;
  final bool flagged;
  final bool answered;
  final int size;
  final String? messageId;

  /// Anhang vorhanden (null = noch unbekannt).
  final bool? hasAttachment;

  String get fromLabel => fromName.isNotEmpty ? fromName : fromAddr;
}

/// Verschlüsselte Mail-Datenbank (SQLite3MultipleCiphers) im internen Speicher.
/// Der Schlüssel wird aus Feders Hauptschlüssel abgeleitet; ohne Entsperren
/// gibt es keinen Zugriff.
class MailDb {
  MailDb._(this.db);

  final Database db;

  static MailDb? _instance;

  /// Öffnet die Datenbank des Geräts (einmal pro App-Lauf).
  static Future<MailDb> instance() async {
    final i = _instance;
    if (i != null) return i;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/post');
    await dir.create(recursive: true);
    final key = await FederCrypto.postDbKeyBytes(FederSession.masterKey);
    return _instance = MailDb.open('${dir.path}/post.db', key);
  }

  static String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  /// Öffnet (oder erzeugt) die Datenbank mit [key]. Wirft, wenn keine
  /// Verschlüsselung verfügbar ist oder der Schlüssel nicht passt.
  factory MailDb.open(String path, List<int> key) {
    final db = sqlite3.open(path);
    try {
      // Schlüssel zuerst setzen: Jeder vorherige Zugriff würde die Datei
      // unverschlüsselt lesen wollen.
      db.execute("PRAGMA hexkey = '${_hex(key)}'");
      // Nur SQLite3MultipleCiphers kennt diese Funktion. Fehlt sie, wäre die
      // Datenbank unverschlüsselt: dann lieber gar nicht öffnen.
      db.select('SELECT sqlite3mc_version()');
      // Erster echter Zugriff prüft den Schlüssel.
      db.select('SELECT count(*) FROM sqlite_master');
      db.execute('PRAGMA journal_mode = WAL');
      final m = MailDb._(db).._migrate();
      return m;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void close() {
    db.close();
    if (identical(_instance, this)) _instance = null;
  }

  void _migrate() {
    final v = db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (v < 1) {
      db.execute('''
        CREATE TABLE IF NOT EXISTS folders(
          acc TEXT NOT NULL, path TEXT NOT NULL, name TEXT NOT NULL, flags TEXT NOT NULL DEFAULT '',
          uidvalidity INTEGER, unseen INTEGER NOT NULL DEFAULT 0, synced INTEGER,
          PRIMARY KEY(acc, path));
        CREATE TABLE IF NOT EXISTS msgs(
          acc TEXT NOT NULL, path TEXT NOT NULL, uid INTEGER NOT NULL,
          msgid TEXT, date INTEGER NOT NULL, from_name TEXT NOT NULL DEFAULT '', from_addr TEXT NOT NULL DEFAULT '',
          to_addr TEXT NOT NULL DEFAULT '', subject TEXT NOT NULL DEFAULT '',
          seen INTEGER NOT NULL DEFAULT 0, flagged INTEGER NOT NULL DEFAULT 0, answered INTEGER NOT NULL DEFAULT 0,
          size INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(acc, path, uid));
        CREATE INDEX IF NOT EXISTS msgs_by_date ON msgs(acc, path, date DESC);
        PRAGMA user_version = 1;
      ''');
    }
    if (v < 2) {
      db.execute('''
        ALTER TABLE folders ADD COLUMN months INTEGER;
        PRAGMA user_version = 2;
      ''');
    }
    if (v < 3) {
      db.execute('''
        CREATE TABLE IF NOT EXISTS move_targets(
          acc TEXT NOT NULL, path TEXT NOT NULL, uses INTEGER NOT NULL DEFAULT 0, last INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(acc, path));
        CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT);
        PRAGMA user_version = 3;
      ''');
    }
    if (v < 4) {
      db.execute('''
        ALTER TABLE folders ADD COLUMN sep TEXT NOT NULL DEFAULT '';
        PRAGMA user_version = 4;
      ''');
    }
    if (v < 5) {
      db.execute('''
        ALTER TABLE msgs ADD COLUMN attach INTEGER;
        PRAGMA user_version = 5;
      ''');
    }
    if (v < 6) {
      db.execute('''
        CREATE TABLE IF NOT EXISTS snooze(
          acc TEXT NOT NULL, path TEXT NOT NULL, uid INTEGER NOT NULL, until INTEGER NOT NULL,
          PRIMARY KEY(acc, path, uid));
        PRAGMA user_version = 6;
      ''');
    }
  }

  // ---------- Erinnerung: Mail verschwindet bis zum gewählten Zeitpunkt ----------

  static const _notSnoozed = 'NOT EXISTS (SELECT 1 FROM snooze z WHERE z.acc = {t}acc AND z.path = {t}path AND z.uid = {t}uid)';

  void snooze(MailHeader h, DateTime until) => db.execute(
    'INSERT OR REPLACE INTO snooze(acc, path, uid, until) VALUES(?, ?, ?, ?)',
    [h.acc, h.path, h.uid, until.millisecondsSinceEpoch],
  );

  void unsnooze(String acc, String path, int uid) => db.execute('DELETE FROM snooze WHERE acc = ? AND path = ? AND uid = ?', [acc, path, uid]);

  DateTime? snoozeUntil(String acc, String path, int uid) {
    final r = db.select('SELECT until FROM snooze WHERE acc = ? AND path = ? AND uid = ?', [acc, path, uid]);
    return r.isEmpty ? null : DateTime.fromMillisecondsSinceEpoch(r.first['until'] as int);
  }

  /// Zurückgestellte Mails, deren Zeitpunkt erreicht ist.
  List<MailHeader> dueSnoozed(DateTime now) => [
    for (final r in db.select(
      'SELECT m.* FROM snooze z JOIN msgs m ON m.acc = z.acc AND m.path = z.path AND m.uid = z.uid WHERE z.until <= ? ORDER BY z.until',
      [now.millisecondsSinceEpoch],
    ))
      _row(r),
  ];

  /// Alle noch zurückgestellten Mails (für die Übersicht).
  List<(MailHeader, DateTime)> snoozedList() => [
    for (final r in db.select(
      'SELECT m.*, z.until AS z_until FROM snooze z JOIN msgs m ON m.acc = z.acc AND m.path = z.path AND m.uid = z.uid ORDER BY z.until',
    ))
      (_row(r), DateTime.fromMillisecondsSinceEpoch(r['z_until'] as int)),
  ];

  /// Zeile ohne Verweis in `msgs` (Mail gelöscht/verschoben) aufräumen.
  void _cleanSnooze() => db.execute('DELETE FROM snooze WHERE NOT EXISTS (SELECT 1 FROM msgs m WHERE m.acc = snooze.acc AND m.path = snooze.path AND m.uid = snooze.uid)');

  // ---------- Häufige Verschiebe-Ziele ----------

  void noteMoveTarget(String acc, String path) => db.execute(
    'INSERT INTO move_targets(acc, path, uses, last) VALUES(?, ?, 1, ?) '
    'ON CONFLICT(acc, path) DO UPDATE SET uses = uses + 1, last = excluded.last',
    [acc, path, DateTime.now().millisecondsSinceEpoch],
  );

  /// Die [n] meistgenutzten Ziele (bei Gleichstand das zuletzt genutzte zuerst).
  List<String> topMoveTargets(String acc, {int n = 5}) => [
    for (final r in db.select('SELECT path FROM move_targets WHERE acc = ? ORDER BY uses DESC, last DESC LIMIT ?', [acc, n])) r['path'] as String,
  ];

  // ---------- Kleiner Merkspeicher (z. B. zuletzt gemeldete UID) ----------

  String? getValue(String k) => db.select('SELECT v FROM kv WHERE k = ?', [k]).firstOrNull?['v'] as String?;

  void setValue(String k, String v) => db.execute('INSERT OR REPLACE INTO kv(k, v) VALUES(?, ?)', [k, v]);

  /// Posteingänge aller Konten zusammen (Sammeleingang), neueste zuerst.
  List<MailHeader> unifiedInbox(List<String> accs, {int limit = 200, MailFilter filter = MailFilter.all}) {
    if (accs.isEmpty) return const [];
    final marks = List.filled(accs.length, '?').join(',');
    final rows = db.select(
      'SELECT m.* FROM msgs m JOIN folders f ON f.acc = m.acc AND f.path = m.path '
      "WHERE f.flags = 'inbox' AND m.acc IN ($marks) AND ${_notSnoozed.replaceAll('{t}', 'm.')}${_filterSql(filter, 'm.')} ORDER BY m.date DESC, m.uid DESC LIMIT ?",
      [...accs, limit],
    );
    return [for (final r in rows) _row(r)];
  }

  int unifiedCount(List<String> accs, {MailFilter filter = MailFilter.all}) {
    if (accs.isEmpty) return 0;
    final marks = List.filled(accs.length, '?').join(',');
    return db.select(
      "SELECT count(*) AS n FROM msgs m JOIN folders f ON f.acc = m.acc AND f.path = m.path WHERE f.flags = 'inbox' AND m.acc IN ($marks) AND ${_notSnoozed.replaceAll('{t}', 'm.')}${_filterSql(filter, 'm.')}",
      accs,
    ).first['n'] as int;
  }

  /// Ungelesene Kopfzeilen im Posteingang eines Kontos mit UID größer [afterUid].
  List<MailHeader> unseenInboxAfter(String acc, String inboxPath, int afterUid) => [
    for (final r in db.select(
      'SELECT * FROM msgs WHERE acc = ? AND path = ? AND seen = 0 AND uid > ? ORDER BY uid DESC',
      [acc, inboxPath, afterUid],
    ))
      _row(r),
  ];

  int maxUid(String acc, String path) =>
      (db.select('SELECT max(uid) AS m FROM msgs WHERE acc = ? AND path = ?', [acc, path]).first['m'] as int?) ?? 0;

  /// Zeitraum dieses Ordners in Monaten (null = Grundzeitraum des Kontos; 0 = alles).
  int? folderMonths(String acc, String path) =>
      db.select('SELECT months FROM folders WHERE acc = ? AND path = ?', [acc, path]).firstOrNull?['months'] as int?;

  void setFolderMonths(String acc, String path, int months) =>
      db.execute('UPDATE folders SET months = ? WHERE acc = ? AND path = ?', [months, acc, path]);

  // ---------- Ordner ----------

  void replaceFolders(String acc, List<MailFolder> folders) {
    db.execute('BEGIN');
    try {
      final keep = folders.map((f) => f.path).toSet();
      for (final row in db.select('SELECT path FROM folders WHERE acc = ?', [acc])) {
        final p = row['path'] as String;
        if (!keep.contains(p)) {
          db.execute('DELETE FROM folders WHERE acc = ? AND path = ?', [acc, p]);
          db.execute('DELETE FROM msgs WHERE acc = ? AND path = ?', [acc, p]);
        }
      }
      final st = db.prepare(
        'INSERT INTO folders(acc, path, name, flags, sep) VALUES(?, ?, ?, ?, ?) '
        'ON CONFLICT(acc, path) DO UPDATE SET name = excluded.name, flags = excluded.flags, sep = excluded.sep',
      );
      for (final f in folders) {
        st.execute([acc, f.path, f.name, f.flags, f.sep]);
      }
      st.close();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<MailFolder> folders(String acc) {
    final rows = db.select('SELECT path, name, flags, unseen, sep FROM folders WHERE acc = ?', [acc]);
    final list = [
      for (final r in rows)
        MailFolder(acc: acc, path: r['path'] as String, name: r['name'] as String, flags: r['flags'] as String, unseen: r['unseen'] as int, sep: r['sep'] as String),
    ];
    list.sort((a, b) {
      final c = a.sortRank.compareTo(b.sortRank);
      return c != 0 ? c : a.path.toLowerCase().compareTo(b.path.toLowerCase());
    });
    return list;
  }

  List<int> unseenUids(String acc, String path) => [
    for (final r in db.select('SELECT uid FROM msgs WHERE acc = ? AND path = ? AND seen = 0', [acc, path]))
      r['uid'] as int,
  ];

  void markAllSeen(String acc, String path) {
    db.execute('UPDATE msgs SET seen = 1 WHERE acc = ? AND path = ?', [acc, path]);
    setUnseen(acc, path, 0);
  }

  void setUnseen(String acc, String path, int unseen) =>
      db.execute('UPDATE folders SET unseen = ? WHERE acc = ? AND path = ?', [unseen, acc, path]);

  int? uidValidity(String acc, String path) =>
      db.select('SELECT uidvalidity FROM folders WHERE acc = ? AND path = ?', [acc, path]).firstOrNull?['uidvalidity'] as int?;

  /// Neue UIDVALIDITY: alle bekannten Kopfzeilen des Ordners sind ungültig.
  void resetFolder(String acc, String path, int uidValidity) {
    db.execute('DELETE FROM msgs WHERE acc = ? AND path = ?', [acc, path]);
    db.execute('UPDATE folders SET uidvalidity = ? WHERE acc = ? AND path = ?', [uidValidity, acc, path]);
  }

  void markSynced(String acc, String path) => db.execute(
    'UPDATE folders SET synced = ? WHERE acc = ? AND path = ?',
    [DateTime.now().millisecondsSinceEpoch, acc, path],
  );

  DateTime? lastSynced(String acc, String path) {
    final v = db.select('SELECT synced FROM folders WHERE acc = ? AND path = ?', [acc, path]).firstOrNull?['synced'] as int?;
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  // ---------- Kopfzeilen ----------

  Set<int> uids(String acc, String path) => {
    for (final r in db.select('SELECT uid FROM msgs WHERE acc = ? AND path = ?', [acc, path])) r['uid'] as int,
  };

  void upsertHeaders(List<MailHeader> list) {
    if (list.isEmpty) return;
    db.execute('BEGIN');
    try {
      final st = db.prepare(
        'INSERT OR REPLACE INTO msgs(acc, path, uid, msgid, date, from_name, from_addr, to_addr, subject, seen, flagged, answered, size, attach) '
        'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      );
      for (final h in list) {
        st.execute([
          h.acc, h.path, h.uid, h.messageId, h.date.millisecondsSinceEpoch, h.fromName, h.fromAddr, h.to, h.subject,
          h.seen ? 1 : 0, h.flagged ? 1 : 0, h.answered ? 1 : 0, h.size,
          h.hasAttachment == null ? null : (h.hasAttachment! ? 1 : 0),
        ]);
      }
      st.close();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void setFlags(String acc, String path, Map<int, ({bool seen, bool flagged, bool answered})> flags) {
    if (flags.isEmpty) return;
    db.execute('BEGIN');
    try {
      final st = db.prepare('UPDATE msgs SET seen = ?, flagged = ?, answered = ? WHERE acc = ? AND path = ? AND uid = ?');
      flags.forEach((uid, f) => st.execute([f.seen ? 1 : 0, f.flagged ? 1 : 0, f.answered ? 1 : 0, acc, path, uid]));
      st.close();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void removeUids(String acc, String path, Iterable<int> uids) {
    final list = uids.toList();
    if (list.isEmpty) return;
    db.execute('BEGIN');
    try {
      final st = db.prepare('DELETE FROM msgs WHERE acc = ? AND path = ? AND uid = ?');
      for (final u in list) {
        st.execute([acc, path, u]);
      }
      st.close();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _cleanSnooze();
  }

  static String _filterSql(MailFilter f, [String t = '']) => switch (f) {
    MailFilter.all => '',
    MailFilter.unread => ' AND ${t}seen = 0',
    MailFilter.read => ' AND ${t}seen = 1',
    MailFilter.flagged => ' AND ${t}flagged = 1',
  };

  /// Kopfzeilen eines Ordners, neueste zuerst.
  List<MailHeader> headers(String acc, String path, {int limit = 200, int offset = 0, MailFilter filter = MailFilter.all}) {
    final rows = db.select(
      'SELECT m.* FROM msgs m WHERE m.acc = ? AND m.path = ? AND ${_notSnoozed.replaceAll('{t}', 'm.')}${_filterSql(filter, 'm.')} ORDER BY m.date DESC, m.uid DESC LIMIT ? OFFSET ?',
      [acc, path, limit, offset],
    );
    return [for (final r in rows) _row(r)];
  }

  /// Eine Kopfzeile oder null.
  MailHeader? headerAt(String acc, String path, int uid) {
    final rows = db.select('SELECT * FROM msgs WHERE acc = ? AND path = ? AND uid = ?', [acc, path, uid]);
    return rows.isEmpty ? null : _row(rows.first);
  }

  static MailHeader _row(Row r) => MailHeader(
          acc: r['acc'] as String,
          path: r['path'] as String,
          uid: r['uid'] as int,
          messageId: r['msgid'] as String?,
          date: DateTime.fromMillisecondsSinceEpoch(r['date'] as int),
          fromName: r['from_name'] as String,
          fromAddr: r['from_addr'] as String,
          to: r['to_addr'] as String,
          subject: r['subject'] as String,
          seen: r['seen'] == 1,
          flagged: r['flagged'] == 1,
          answered: r['answered'] == 1,
          size: r['size'] as int,
          hasAttachment: r['attach'] == null ? null : r['attach'] == 1,
        );

  /// UIDs, für die noch nicht bekannt ist, ob sie Anhänge haben.
  List<int> uidsWithoutAttachInfo(String acc, String path, {int limit = 2000}) => [
    for (final r in db.select('SELECT uid FROM msgs WHERE acc = ? AND path = ? AND attach IS NULL ORDER BY uid DESC LIMIT ?', [acc, path, limit])) r['uid'] as int,
  ];

  void setAttach(String acc, String path, Map<int, bool> m) {
    if (m.isEmpty) return;
    db.execute('BEGIN');
    try {
      final st = db.prepare('UPDATE msgs SET attach = ? WHERE acc = ? AND path = ? AND uid = ?');
      m.forEach((uid, a) => st.execute([a ? 1 : 0, acc, path, uid]));
      st.close();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void setAnswered(String acc, String path, int uid) =>
      db.execute('UPDATE msgs SET answered = 1 WHERE acc = ? AND path = ? AND uid = ?', [acc, path, uid]);

  void setFlagged(String acc, String path, int uid, {bool? seen, bool? flagged}) {
    if (seen != null) db.execute('UPDATE msgs SET seen = ? WHERE acc = ? AND path = ? AND uid = ?', [seen ? 1 : 0, acc, path, uid]);
    if (flagged != null) db.execute('UPDATE msgs SET flagged = ? WHERE acc = ? AND path = ? AND uid = ?', [flagged ? 1 : 0, acc, path, uid]);
  }

  /// Lokale Suche in Absender, Empfänger und Betreff (geladene Kopfzeilen).
  /// Ohne [path] über alle Ordner des Kontos.
  List<MailHeader> search(String acc, String query, {String? path, int limit = 300}) {
    final q = '%${query.trim().replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';
    final rows = db.select(
      "SELECT * FROM msgs WHERE acc = ? ${path == null ? '' : 'AND path = ?'} AND "
      "(subject LIKE ? ESCAPE '\\' OR from_name LIKE ? ESCAPE '\\' OR from_addr LIKE ? ESCAPE '\\' OR to_addr LIKE ? ESCAPE '\\') "
      'ORDER BY date DESC LIMIT ?',
      [acc, if (path != null) path, q, q, q, q, limit],
    );
    return [for (final r in rows) _row(r)];
  }

  /// Alle geladenen Kopfzeilen (alle Konten), neueste zuerst, für die lokale Gesamtsuche.
  List<MailHeader> allHeaders({int limit = 200000}) {
    final rows = db.select('SELECT * FROM msgs ORDER BY date DESC LIMIT ?', [limit]);
    return [for (final r in rows) _row(r)];
  }

  int count(String acc, String path, {MailFilter filter = MailFilter.all}) =>
      db.select('SELECT count(*) AS n FROM msgs WHERE acc = ? AND path = ?${_filterSql(filter)}', [acc, path]).first['n'] as int;

  /// Alles eines Kontos entfernen (Konto gelöscht).
  void removeAccount(String acc) {
    db.execute('DELETE FROM msgs WHERE acc = ?', [acc]);
    db.execute('DELETE FROM folders WHERE acc = ?', [acc]);
    db.execute('DELETE FROM move_targets WHERE acc = ?', [acc]);
    db.execute('DELETE FROM snooze WHERE acc = ?', [acc]);
    db.execute("DELETE FROM kv WHERE k LIKE ?", ['$acc:%']);
  }
}
