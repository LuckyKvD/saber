import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/mail/mail_widget_feed.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_rules.dart';
import 'package:saber/data/mail/server_check.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/prefs.dart';

/// Anhang einer gelesenen Mail.
class MailAttachment {
  const MailAttachment({required this.name, required this.mime, required this.fetchId, this.size});
  final String name;
  final String mime;
  final String fetchId;
  final int? size;
}

/// Gelesene Mail. [message] bleibt im Speicher, damit Anhänge ohne neuen Abruf geöffnet werden können.
class MailContent {
  const MailContent({
    required this.header,
    required this.from,
    required this.to,
    required this.cc,
    required this.text,
    required this.html,
    required this.cidImages,
    required this.attachments,
    required this.message,
    required this.fromCache,
  });
  final MailHeader header;
  final String from;
  final String to;
  final String cc;

  /// Nur-Text-Teil (oder aus HTML gewonnen).
  final String text;

  /// Roh-HTML (vor der Bereinigung), falls vorhanden.
  final String? html;

  /// Eingebettete Bilder: Content-ID → data:-URI.
  final Map<String, String> cidImages;
  final List<MailAttachment> attachments;
  final MimeMessage message;
  final bool fromCache;

  /// Es gab nur HTML; der Text wurde daraus gewonnen.
  bool get isHtmlFallback => html != null && text.isEmpty;

  /// Rohdaten eines Anhangs.
  Uint8List? attachmentBytes(MailAttachment a) => message.getPart(a.fetchId)?.decodeContentBinary();
}

/// Abgleich mit dem IMAP-Server (Phase 1: im Vordergrund, auf Knopfdruck/beim Öffnen).
/// Jede Aktion baut eine eigene Verbindung auf und schließt sie wieder.
class MailSync {
  MailSync(this.account, this.db);

  final MailAccount account;
  final MailDb db;

  /// Fortschritt für die Oberfläche („120 von 940 Kopfzeilen“).
  void Function(String text)? onProgress;

  static const _timeout = Duration(seconds: 30);

  /// Angemeldete Verbindung (für den Sofort-Abruf mit IDLE).
  Future<ImapClient> connectImap() => _connect();

  Future<ImapClient> _connect() async {
    NetPolicy.guard('Der Mailabruf');
    final c = ImapClient(defaultResponseTimeout: _timeout, defaultWriteTimeout: _timeout);
    final secure = account.imapSecurity == MailSecurity.sslTls;
    await c.connectToServer(account.imapHost, account.imapPort, isSecure: secure, timeout: _timeout);
    if (!secure) await c.startTls();
    await c.login(account.user, account.password);
    return c;
  }

  static Future<void> _close(ImapClient c) async {
    try {
      await c.logout();
    } catch (_) {}
    try {
      await c.disconnect();
    } catch (_) {}
  }

  /// Nur Anmeldung testen (beim Einrichten). Wirft mit verständlicher Meldung.
  static Future<void> testLogin(MailAccount a) async {
    final s = MailSync(a, _NoDb.instance);
    final c = await s._connect();
    await _close(c);
  }

  static String specialUse(Mailbox m) {
    final f = m.flags;
    if (f.contains(MailboxFlag.inbox) || m.path.toUpperCase() == 'INBOX') return 'inbox';
    if (f.contains(MailboxFlag.sent)) return 'sent';
    if (f.contains(MailboxFlag.drafts)) return 'drafts';
    if (f.contains(MailboxFlag.trash)) return 'trash';
    if (f.contains(MailboxFlag.junk)) return 'junk';
    if (f.contains(MailboxFlag.archive)) return 'archive';
    return '';
  }

  /// Ordnerliste holen und speichern. Der gewählte Archivordner wird als „archive“ markiert.
  Future<List<MailFolder>> syncFolders() async {
    final c = await _connect();
    try {
      onProgress?.call('Ordner lesen …');
      final boxes = await c.listMailboxes(recursive: true);
      final folders = [
        for (final m in boxes)
          if (!m.flags.contains(MailboxFlag.noSelect))
            MailFolder(
              acc: account.id,
              path: m.path,
              name: m.name,
              flags: m.path == account.archivePath ? 'archive' : specialUse(m),
              sep: m.pathSeparator,
            ),
      ];
      db.replaceFolders(account.id, folders);
      return db.folders(account.id);
    } finally {
      await _close(c);
    }
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// IMAP-Datum für SEARCH SINCE (RFC 3501): 7-Dec-2026.
  static String imapDate(DateTime d) => '${d.day}-${_months[d.month - 1]}-${d.year}';

  static String _addr(List<MailAddress>? list) =>
      (list ?? const []).map((a) => (a.personalName?.isNotEmpty ?? false) ? '${a.personalName} <${a.email}>' : a.email).join(', ');

  MailHeader _header(String path, MimeMessage m) {
    final env = m.envelope;
    final from = (env?.from?.isNotEmpty ?? false) ? env!.from!.first : null;
    final flags = m.flags ?? const <String>[];
    bool has(String f) => flags.any((x) => x.toLowerCase() == f);
    return MailHeader(
      acc: account.id,
      path: path,
      uid: m.uid ?? 0,
      messageId: env?.messageId,
      date: env?.date ?? m.decodeDate() ?? DateTime.fromMillisecondsSinceEpoch(0),
      fromName: from?.personalName ?? '',
      fromAddr: from?.email ?? '',
      to: _addr(env?.to),
      subject: env?.subject ?? m.decodeSubject() ?? '',
      seen: has(r'\seen'),
      flagged: has(r'\flagged'),
      answered: has(r'\answered'),
      size: m.size ?? 0,
      hasAttachment: m.body == null ? null : _hasAttachment(m),
    );
  }

  /// Datum [months] Monate vor [now] (Monatsende wird gekürzt).
  static DateTime monthsAgo(DateTime now, int months) {
    final total = now.year * 12 + now.month - 1 - months;
    final y = total ~/ 12, m = total % 12 + 1;
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, now.day > last ? last : now.day);
  }

  /// Zeitraum eines Ordners erweitern ([addMonths] = 0: alles) und abgleichen.
  Future<void> loadOlder(String path, int addMonths) async {
    final current = db.folderMonths(account.id, path) ?? account.months;
    final next = addMonths <= 0 || current <= 0 ? 0 : current + addMonths;
    db.setFolderMonths(account.id, path, next);
    await syncHeaders(path);
  }

  /// Zeitraum eines Ordners fest auf [months] setzen (0 = alles) und abgleichen. Ein kleinerer Wert
  /// entfernt ältere Mails nur lokal; auf dem Server bleiben sie.
  Future<void> setMonths(String path, int months) async {
    db.setFolderMonths(account.id, path, months < 0 ? 0 : months);
    await syncHeaders(path);
  }

  /// Text für IMAP-SEARCH als Zeichenkette in Anführungszeichen.
  static String imapQuote(String s) =>
      '"${s.replaceAll(RegExp(r'[\r\n]'), ' ').replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  /// Suchkriterium für den Server: Absender, Empfänger, Betreff, optional Text.
  static String serverCriteria(String query, {bool fullText = false}) {
    final q = imapQuote(query.trim());
    final base = fullText ? 'TEXT $q' : 'OR OR FROM $q TO $q SUBJECT $q';
    final ascii = query.codeUnits.every((c) => c < 128);
    return ascii ? base : 'CHARSET UTF-8 $base';
  }

  /// Wie [serverCriteria], aber ohne CHARSET-Angabe (Rückfall für Server, die „CHARSET UTF-8“ ablehnen).
  static String serverCriteriaPlain(String query, {bool fullText = false}) {
    final q = imapQuote(query.trim());
    return fullText ? 'TEXT $q' : 'OR OR FROM $q TO $q SUBJECT $q';
  }

  /// Suche auf dem Server in mehreren Ordnern mit einer einzigen Verbindung. Ein Ordner, der einen
  /// Fehler meldet, bricht die Suche nicht ab; sein Ergebnis steht im Bericht. Liefert die neuesten
  /// [limit] Treffer insgesamt.
  static const perFolderTimeout = Duration(seconds: 40);

  Future<({List<MailHeader> headers, List<({String path, int count, String? error})> report})> serverSearchFolders(
    List<String> paths,
    String query, {
    bool fullText = false,
    int limit = 200,
  }) async {
    var c = await _connect();
    final all = <MailHeader>[];
    final report = <({String path, int count, String? error})>[];
    try {
      for (final path in paths) {
        try {
          await c.selectMailboxByPath(path);
          SearchImapResult res;
          try {
            res = await c.uidSearchMessages(searchCriteria: serverCriteria(query, fullText: fullText)).timeout(perFolderTimeout);
          } on TimeoutException {
            rethrow;
          } catch (_) {
            if (query.codeUnits.every((u) => u < 128)) rethrow;
            res = await c.uidSearchMessages(searchCriteria: serverCriteriaPlain(query, fullText: fullText)).timeout(perFolderTimeout);
          }
          final uids = (res.matchingSequence?.toList() ?? const <int>[])..sort((a, b) => b.compareTo(a));
          final take = uids.take(limit).toList();
          if (take.isEmpty) {
            report.add((path: path, count: 0, error: null));
            continue;
          }
          final r = await c.uidFetchMessages(MessageSequence.fromIds(take, isUid: true), '(UID FLAGS ENVELOPE RFC822.SIZE)');
          final list = [for (final m in r.messages) if (m.uid != null) _header(path, m)];
          all.addAll(list);
          report.add((path: path, count: list.length, error: null));
        } on TimeoutException {
          report.add((path: path, count: 0, error: 'Zeitüberschreitung (Server antwortet zu langsam)'));
          // Die Verbindung ist nach einer Zeitüberschreitung nicht mehr verlässlich: neu aufbauen.
          await _close(c);
          c = await _connect();
        } catch (e) {
          report.add((path: path, count: 0, error: e.toString().split('\n').first));
        }
      }
    } finally {
      await _close(c);
    }
    all.sort((a, b) => b.date.compareTo(a.date));
    return (headers: all.take(limit).toList(), report: report);
  }

  /// Suche auf dem Server im ganzen Ordner (auch ältere Mails). Liefert die
  /// neuesten [limit] Treffer; sie werden nicht in der Datenbank abgelegt.
  Future<List<MailHeader>> serverSearch(String path, String query, {bool fullText = false, int limit = 200}) async {
    final c = await _connect();
    try {
      await c.selectMailboxByPath(path);
      final res = await c.uidSearchMessages(searchCriteria: serverCriteria(query, fullText: fullText));
      final uids = (res.matchingSequence?.toList() ?? const <int>[])..sort((a, b) => b.compareTo(a));
      final take = uids.take(limit).toList();
      if (take.isEmpty) return const [];
      final r = await c.uidFetchMessages(MessageSequence.fromIds(take, isUid: true), '(UID FLAGS ENVELOPE RFC822.SIZE)');
      final list = [for (final m in r.messages) if (m.uid != null) _header(path, m)]..sort((a, b) => b.date.compareTo(a.date));
      return list;
    } finally {
      await _close(c);
    }
  }

  Future<Mailbox> _findBox(ImapClient c, String path) async {
    final boxes = await c.listMailboxes(recursive: true);
    final b = boxes.where((m) => m.path == path).firstOrNull;
    if (b == null) throw StateError('Ordner „$path“ gibt es auf dem Server nicht mehr.');
    return b;
  }

  /// Ordner anlegen, optional unter [parentPath]. Gibt den neuen Pfad zurück.
  Future<String> createFolder(String name, {String? parentPath}) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Name fehlt.');
    final c = await _connect();
    try {
      await c.listMailboxes();
      final sep = c.serverInfo.pathSeparator ?? '/';
      if (clean.contains(sep)) throw ArgumentError('Der Name darf kein „$sep“ enthalten.');
      final path = parentPath == null || parentPath.isEmpty ? clean : '$parentPath$sep$clean';
      final box = await c.createMailbox(path);
      try {
        await c.subscribeMailbox(box);
      } catch (_) {}
      return path;
    } finally {
      await _close(c);
    }
  }

  /// Ordner umbenennen (gleiche Ebene). Gibt den neuen Pfad zurück.
  Future<String> renameFolder(String path, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) throw ArgumentError('Name fehlt.');
    final c = await _connect();
    try {
      final box = await _findBox(c, path);
      final sep = c.serverInfo.pathSeparator ?? box.pathSeparator;
      if (clean.contains(sep)) throw ArgumentError('Der Name darf kein „$sep“ enthalten.');
      final i = path.lastIndexOf(sep);
      final target = i < 0 ? clean : '${path.substring(0, i + 1)}$clean';
      await c.renameMailbox(box, target);
      return target;
    } finally {
      await _close(c);
    }
  }

  /// Ordner samt Inhalt auf dem Server löschen.
  Future<void> deleteFolder(String path) async {
    final c = await _connect();
    try {
      final box = await _findBox(c, path);
      await c.deleteMailbox(box);
    } finally {
      await _close(c);
    }
  }

  /// Hintergrund: Posteingang abgleichen und neue, ungelesene Mails seit der
  /// letzten Meldung liefern (beim ersten Lauf nur merken, nichts melden).
  Future<List<MailHeader>> checkNewInInbox() async {
    var inbox = db.folders(account.id).where((f) => f.flags == 'inbox').firstOrNull;
    if (inbox == null) {
      await syncFolders();
      inbox = db.folders(account.id).where((f) => f.flags == 'inbox').firstOrNull;
      if (inbox == null) return const [];
    }
    await syncHeaders(inbox.path);
    List<MailHeader> due = const [];
    try {
      due = await releaseDueSnoozes();
    } catch (_) {}
    try {
      await prefetch(inbox.path, stows.mailPrefetch.value);
    } catch (_) {}
    final key = '${account.id}:notified';
    final before = int.tryParse(db.getValue(key) ?? '');
    final max = db.maxUid(account.id, inbox.path);
    if (max > (before ?? -1)) db.setValue(key, '$max');
    // Erster Abgleich eines Kontos: Stand merken, nicht den ganzen Bestand melden.
    if (before == null || max <= before) return due;
    return [...db.unseenInboxAfter(account.id, inbox.path, before), ...due];
  }

  /// Mails in einen anderen Ordner verschieben (MOVE auf dem Server).
  /// Ohne Netz wird das Verschieben vorgemerkt (die Mail verschwindet sofort aus der Liste).
  Future<void> move(String fromPath, List<int> uids, String toPath) async {
    if (uids.isEmpty || fromPath == toPath) return;
    await _orQueue(
      () => moveNow(fromPath, uids, toPath),
      () => _queue('mail.move', fromPath, uids, {'to': toPath}, () => db.removeUids(account.id, fromPath, uids)),
    );
  }

  Future<void> moveNow(String fromPath, List<int> uids, String toPath, {int? expectValidity}) async {
    if (uids.isEmpty || fromPath == toPath) return;
    final c = await _connect();
    try {
      _checkValidity(await c.selectMailboxByPath(fromPath), expectValidity);
      final seq = MessageSequence.fromIds(uids, isUid: true);
      if (c.serverInfo.supports('MOVE')) {
        await c.uidMove(seq, targetMailboxPath: toPath);
      } else {
        await c.uidCopy(seq, targetMailboxPath: toPath);
        await c.uidMarkDeleted(seq);
        await c.uidExpunge(seq);
      }
      db.removeUids(account.id, fromPath, uids);
    } finally {
      await _close(c);
    }
  }

  /// Mails in einen Ordner eines anderen Kontos verschieben: erst vom Server laden und drüben
  /// ablegen, erst danach hier löschen. Schlägt das Ablegen fehl, bleibt die Mail unverändert.
  /// Gibt die Zahl der verschobenen Mails zurück.
  Future<int> moveAcross(List<MailHeader> list, MailSync other, String toPath) async {
    if (list.isEmpty) return 0;
    final src = await _connect();
    ImapClient? dst;
    var done = 0;
    String? selected;
    try {
      dst = await other._connect();
      for (final h in list) {
        if (selected != h.path) {
          await src.selectMailboxByPath(h.path);
          selected = h.path;
        }
        final r = await src.uidFetchMessage(h.uid, 'BODY.PEEK[]');
        if (r.messages.isEmpty) continue;
        await dst.appendMessage(
          r.messages.first,
          flags: [if (h.seen) r'\Seen', if (h.flagged) r'\Flagged', if (h.answered) r'\Answered'],
          targetMailboxPath: toPath,
        );
        final seq = MessageSequence.fromId(h.uid, isUid: true);
        await src.uidMarkDeleted(seq);
        await src.uidExpunge(seq);
        db.removeUids(account.id, h.path, [h.uid]);
        done++;
      }
    } finally {
      await _close(src);
      if (dst != null) await _close(dst);
    }
    try {
      await other.syncHeaders(toPath);
    } catch (_) {}
    return done;
  }

  /// Zurückgestellte Mails dieses Kontos, deren Zeitpunkt erreicht ist, wieder als
  /// ungelesen zeigen. Gibt sie (als ungelesen) zurück, z. B. für eine Meldung.
  Future<List<MailHeader>> releaseDueSnoozes() async {
    final due = db.dueSnoozed(DateTime.now()).where((h) => h.acc == account.id).toList();
    for (final h in due) {
      db.unsnooze(h.acc, h.path, h.uid);
      try {
        await setFlags(h, seen: false);
      } catch (_) {
        // Offline: lokal ungelesen; der nächste Abgleich holt den Serverstand.
        db.setFlagged(h.acc, h.path, h.uid, seen: false);
      }
    }
    return [for (final h in due) db.headerAt(h.acc, h.path, h.uid) ?? h];
  }

  /// Endgültig löschen (ohne Papierkorb).
  Future<void> deleteForever(String path, List<int> uids) async {
    if (uids.isEmpty) return;
    await _orQueue(
      () => deleteForeverNow(path, uids),
      () => _queue('mail.delete', path, uids, const {}, () => db.removeUids(account.id, path, uids)),
    );
  }

  Future<void> deleteForeverNow(String path, List<int> uids, {int? expectValidity}) async {
    if (uids.isEmpty) return;
    final c = await _connect();
    try {
      _checkValidity(await c.selectMailboxByPath(path), expectValidity);
      final seq = MessageSequence.fromIds(uids, isUid: true);
      await c.uidMarkDeleted(seq);
      await c.uidExpunge(seq);
      db.removeUids(account.id, path, uids);
    } finally {
      await _close(c);
    }
  }

  /// Papierkorb leeren. Gibt die Zahl der gelöschten Mails zurück.
  Future<int> emptyFolder(String path) async {
    final c = await _connect();
    try {
      final box = await c.selectMailboxByPath(path);
      if (box.messagesExists == 0) return 0;
      final res = await c.uidSearchMessages(searchCriteria: 'ALL');
      final uids = res.matchingSequence?.toList() ?? const <int>[];
      if (uids.isEmpty) return 0;
      final seq = MessageSequence.fromIds(uids, isUid: true);
      await c.uidMarkDeleted(seq);
      await c.uidExpunge(seq);
      db.removeUids(account.id, path, db.uids(account.id, path));
      return uids.length;
    } finally {
      await _close(c);
    }
  }

  static bool _hasAttachment(MimeMessage m) {
    try {
      return m.hasAttachments();
    } catch (_) {
      return false;
    }
  }

  /// Markierung oder Gelesen-Status einer Mail auf dem Server setzen.
  Future<void> setFlags(MailHeader h, {bool? seen, bool? flagged}) => setFlagsBulk(h.path, [h.uid], seen: seen, flagged: flagged);

  /// Markierungen für mehrere Mails eines Ordners setzen.
  /// Ohne Netz wird die Änderung vorgemerkt und sofort in der lokalen Liste gezeigt.
  Future<void> setFlagsBulk(String path, List<int> uids, {bool? seen, bool? flagged}) async {
    if (uids.isEmpty) return;
    await _orQueue(
      () => setFlagsBulkNow(path, uids, seen: seen, flagged: flagged),
      () => _queue(
        'mail.flags',
        path,
        uids,
        {'seen': ?_bit(seen), 'flagged': ?_bit(flagged)},
        () {
          for (final u in uids) {
            db.setFlagged(account.id, path, u, seen: seen, flagged: flagged);
          }
        },
      ),
    );
  }

  static int? _bit(bool? b) => b == null ? null : (b ? 1 : 0);

  /// Alles in einem Ordner als gelesen markieren, auch Mails, die nicht geladen
  /// sind. Ohne Netz werden nur die geladenen ungelesenen vorgemerkt.
  Future<void> markAllRead(String path) async {
    final known = db.unseenUids(account.id, path);
    await _orQueue(
      () async {
        final c = await _connect();
        try {
          await c.selectMailboxByPath(path);
          final found = await c.uidSearchMessages(searchCriteria: 'UNSEEN');
          final uids = found.matchingSequence?.toList() ?? const <int>[];
          // In Portionen, damit kein Server eine zu lange Zeile ablehnt.
          for (var i = 0; i < uids.length; i += 500) {
            final end = i + 500 < uids.length ? i + 500 : uids.length;
            await c.uidMarkSeen(MessageSequence.fromIds(uids.sublist(i, end), isUid: true));
          }
          db.markAllSeen(account.id, path);
        } finally {
          await _close(c);
        }
      },
      () async {
        if (known.isEmpty) return;
        await _queue('mail.flags', path, known, {'seen': 1}, () {
          db.markAllSeen(account.id, path);
        });
      },
    );
  }

  Future<void> setFlagsBulkNow(String path, List<int> uids, {bool? seen, bool? flagged, int? expectValidity}) async {
    if (uids.isEmpty) return;
    final c = await _connect();
    try {
      _checkValidity(await c.selectMailboxByPath(path), expectValidity);
      final seq = MessageSequence.fromIds(uids, isUid: true);
      if (seen == true) await c.uidMarkSeen(seq);
      if (seen == false) await c.uidMarkUnseen(seq);
      if (flagged == true) await c.uidMarkFlagged(seq);
      if (flagged == false) await c.uidMarkUnflagged(seq);
      for (final u in uids) {
        db.setFlagged(account.id, path, u, seen: seen, flagged: flagged);
      }
    } finally {
      await _close(c);
    }
  }

  /// Die neuesten [count] Mails eines Ordners komplett in den verschlüsselten
  /// Zwischenspeicher laden (lesbar ohne Netz). Markiert nichts als gelesen.
  Future<int> prefetch(String path, int count) async {
    if (count <= 0) return 0;
    final maxCache = stows.mailCacheMb.value * 1024 * 1024;
    if (maxCache <= 0) return 0;
    final cache = await MailCache.instance();
    final validity = db.uidValidity(account.id, path);
    final want = <MailHeader>[];
    for (final h in db.headers(account.id, path, limit: count)) {
      if (h.size > MailCache.maxItemBytes) continue;
      if (await cache.has(MailCache.keyFor(account.id, path, validity, h.uid))) continue;
      want.add(h);
    }
    if (want.isEmpty) return 0;
    final c = await _connect();
    var n = 0;
    try {
      await c.selectMailboxByPath(path);
      for (final h in want) {
        onProgress?.call('Offline-Kopie ${n + 1} von ${want.length}');
        final r = await c.uidFetchMessage(h.uid, 'BODY.PEEK[]');
        if (r.messages.isEmpty) continue;
        await cache.write(MailCache.keyFor(account.id, path, validity, h.uid), utf8.encode(r.messages.first.renderMessage()), maxBytes: maxCache);
        n++;
      }
    } finally {
      await _close(c);
      onProgress?.call('');
    }
    return n;
  }

  /// Kopfzeilen eines Ordners für den gewählten Zeitraum abgleichen:
  /// neue holen, Markierungen aktualisieren, gelöschte entfernen.
  // ------------------------------------------------------------- Offline vormerken

  static void _checkValidity(Mailbox box, int? expected) {
    final now = box.uidValidity;
    if (expected != null && now != null && now != expected) {
      throw StateError('Der Ordner wurde auf dem Server neu aufgebaut. Die Mail lässt sich nicht mehr eindeutig zuordnen, deshalb wurde nichts geändert.');
    }
  }

  static bool _handlerSet = false;

  /// Meldet die Mail-Übertragung bei der Warteschlange an.
  static void ensureQueueHandlers() {
    if (_handlerSet) return;
    _handlerSet = true;
    OfflineQueue.instance.handlers['mail'] = _runQueued;
  }

  /// Überträgt wartende Mail-Änderungen; `true`, wenn danach nichts mehr wartet.
  static Future<bool> flushQueued() async {
    ensureQueueHandlers();
    final q = OfflineQueue.instance;
    try {
      if (await q.waiting(prefix: 'mail.') == 0) return true;
      if (NetErrors.recentlyOffline) return false;
      await q.flush(prefix: 'mail.').timeout(const Duration(seconds: 90));
      return await q.waiting(prefix: 'mail.') == 0;
    } on TimeoutException {
      NetErrors.markOffline();
      return false;
    } on Object {
      return false;
    }
  }

  /// Führt [now] aus. Fällt das Netz aus (oder warten schon ältere Änderungen, deren Reihenfolge gilt), wird [queue] vorgemerkt.
  Future<void> _orQueue(Future<void> Function() now, Future<void> Function() queue) async {
    ensureQueueHandlers();
    if (NetErrors.recentlyOffline) return queue();
    if (!await flushQueued()) return queue();
    try {
      await now();
      NetErrors.markOnline();
    } on Object catch (e) {
      if (!NetErrors.isOffline(e)) rethrow;
      NetErrors.markOffline();
      await queue();
    }
  }

  /// Merkt eine Mail-Änderung vor und wendet sie lokal an. Gleiche Markierungen derselben Mails werden zusammengefasst.
  Future<void> _queue(String kind, String path, List<int> uids, Map<String, Object> extra, void Function() applyLocal) async {
    final q = OfflineQueue.instance;
    final first = db.headerAt(account.id, path, uids.first);
    final label = uids.length > 1 ? '${uids.length} Mails' : ((first?.subject.isNotEmpty ?? false) ? first!.subject : (first?.fromLabel ?? 'Mail'));
    final data = <String, Object>{
      'acc': account.id,
      'path': path,
      'uids': uids,
      'label': label,
      'uv': ?db.uidValidity(account.id, path),
      ...extra,
    };
    if (kind == 'mail.flags') {
      // Frühere Markierungen derselben Mails: neuere Werte gelten, alles andere bleibt erhalten.
      final same = [
        for (final o in await q.ops(prefix: 'mail.flags'))
          if (!o.rejected && o.data['acc'] == account.id && o.data['path'] == path && '${o.data['uids']}' == '$uids') o,
      ];
      for (final o in same) {
        for (final k in const ['seen', 'flagged']) {
          if (!data.containsKey(k) && o.data[k] != null) data[k] = o.data[k] as Object;
        }
      }
      if (same.isNotEmpty) await q.removeWhere((o) => same.any((x) => x.id == o.id));
    }
    applyLocal();
    await q.enqueue(kind, data);
  }

  /// Wird von der Warteschlange aufgerufen: führt eine vorgemerkte Mail-Änderung wirklich aus.
  static Future<void> _runQueued(OfflineOp op) async {
    final d = op.data;
    final acc = (await MailAccounts.load()).where((a) => a.id == d['acc']).firstOrNull;
    if (acc == null) throw StateError('Das Postfach gibt es nicht mehr.');
    final s = MailSync(acc, await MailDb.instance());
    final path = d['path'] as String;
    final uids = [for (final u in d['uids'] as List) (u as num).toInt()];
    final v = (d['uv'] as num?)?.toInt();
    bool? flag(String k) => d[k] == null ? null : d[k] == 1;
    switch (op.kind) {
      case 'mail.flags':
        await s.setFlagsBulkNow(path, uids, seen: flag('seen'), flagged: flag('flagged'), expectValidity: v);
      case 'mail.move':
        await s.moveNow(path, uids, d['to'] as String, expectValidity: v);
      case 'mail.delete':
        await s.deleteForeverNow(path, uids, expectValidity: v);
    }
  }

  Future<void> syncHeaders(String path) async {
    // Wartende Änderungen zuerst übertragen, sonst taucht eine schon verschobene Mail wieder auf.
    await flushQueued();
    final toSort = <MailHeader>[];
    final c = await _connect();
    try {
      onProgress?.call('Ordner öffnen …');
      final box = await c.selectMailboxByPath(path);
      final validity = box.uidValidity;
      if (validity != null && db.uidValidity(account.id, path) != validity) {
        db.resetFolder(account.id, path, validity);
      }

      final months = db.folderMonths(account.id, path) ?? account.months;
      final since = months <= 0 ? null : monthsAgo(DateTime.now(), months);
      final List<int> serverUids;
      if (box.messagesExists == 0) {
        serverUids = const [];
      } else {
        onProgress?.call(since == null ? 'Suche alle Mails …' : 'Suche Mails seit ${since.day}.${since.month}.${since.year} …');
        final res = await c.uidSearchMessages(searchCriteria: since == null ? 'ALL' : 'SINCE ${imapDate(since)}');
        serverUids = res.matchingSequence?.toList() ?? const [];
      }
      final serverSet = serverUids.toSet();
      final known = db.uids(account.id, path);

      // Weg auf dem Server (oder älter als der Zeitraum): lokal entfernen.
      db.removeUids(account.id, path, known.difference(serverSet));

      // Neue Kopfzeilen in Blöcken, neueste zuerst.
      final isInbox = db.folders(account.id).any((f) => f.path == path && f.flags == 'inbox');
      final firstSync = known.isEmpty;
      final fresh = serverUids.where((u) => !known.contains(u)).toList()..sort((a, b) => b.compareTo(a));
      const block = 150;
      for (var i = 0; i < fresh.length; i += block) {
        final part = fresh.sublist(i, i + block > fresh.length ? fresh.length : i + block);
        onProgress?.call('Kopfzeilen ${i + part.length} von ${fresh.length}');
        final r = await c.uidFetchMessages(MessageSequence.fromIds(part, isUid: true), '(UID FLAGS ENVELOPE RFC822.SIZE BODYSTRUCTURE)');
        final headers = [for (final m in r.messages) if (m.uid != null) _header(path, m)];
        db.upsertHeaders(headers);
        // Sortierregeln gelten nur für neu eintreffende Mails, nicht für den ersten Gesamtabgleich.
        if (isInbox && !firstSync) toSort.addAll(headers);
      }

      // Einmalig nachholen: Anhang-Kennzeichen für Mails aus älteren Abgleichen.
      final unknown = db.uidsWithoutAttachInfo(account.id, path).where(serverSet.contains).toList();
      const attBlock = 200;
      for (var i = 0; i < unknown.length; i += attBlock) {
        final part = unknown.sublist(i, i + attBlock > unknown.length ? unknown.length : i + attBlock);
        onProgress?.call('Anhänge prüfen ${i + part.length} von ${unknown.length}');
        final r = await c.uidFetchMessages(MessageSequence.fromIds(part, isUid: true), '(UID BODYSTRUCTURE)');
        db.setAttach(account.id, path, {for (final m in r.messages) if (m.uid != null && m.body != null) m.uid!: _hasAttachment(m)});
      }

      // Markierungen der bereits bekannten Mails auffrischen.
      final old = serverUids.where(known.contains).toList();
      const flagBlock = 500;
      for (var i = 0; i < old.length; i += flagBlock) {
        final part = old.sublist(i, i + flagBlock > old.length ? old.length : i + flagBlock);
        onProgress?.call('Markierungen ${i + part.length} von ${old.length}');
        final r = await c.uidFetchMessages(MessageSequence.fromIds(part, isUid: true), '(UID FLAGS)');
        db.setFlags(account.id, path, {
          for (final m in r.messages)
            if (m.uid != null)
              m.uid!: (
                seen: m.isSeen,
                flagged: m.hasFlag(MessageFlags.flagged),
                answered: m.hasFlag(MessageFlags.answered),
              ),
        });
      }

      // Ungelesene laut Server (gesamter Ordner, nicht nur 180 Tage).
      try {
        final st = await c.statusMailbox(box, [StatusFlags.unseen]);
        db.setUnseen(account.id, path, st.messagesUnseen);
      } catch (_) {}
      db.markSynced(account.id, path);
      onProgress?.call('');
    } finally {
      await _close(c);
    }
    if (toSort.isNotEmpty) await MailRules.applyTo(this, toSort);
  }

  /// Ganze Mail lesen: zuerst aus dem verschlüsselten Zwischenspeicher, sonst vom
  /// Server (ohne dabei als gelesen zu markieren) und danach als gelesen setzen.
  Future<MailContent> read(MailHeader h) async {
    final cache = await MailCache.instance();
    final key = MailCache.keyFor(account.id, h.path, db.uidValidity(account.id, h.path), h.uid);
    MimeMessage? m;
    var fromCache = false;
    final cached = await cache.read(key);
    if (cached != null) {
      try {
        m = MimeMessage.parseFromText(utf8.decode(cached, allowMalformed: true));
        fromCache = true;
      } catch (_) {}
    }
    if (m == null || !h.seen) {
      if (m == null) NetPolicy.guard('Diese Mail', bytes: h.size);
      final c = await _connect();
      try {
        await c.selectMailboxByPath(h.path);
        if (m == null) {
          final r = await c.uidFetchMessage(h.uid, 'BODY.PEEK[]');
          if (r.messages.isEmpty) throw StateError('Die Mail ist auf dem Server nicht mehr vorhanden.');
          m = r.messages.first;
          try {
            await cache.write(key, utf8.encode(m.renderMessage()), maxBytes: stows.mailCacheMb.value * 1024 * 1024);
          } catch (_) {}
        }
        if (!h.seen) {
          try {
            await c.uidMarkSeen(MessageSequence.fromId(h.uid, isUid: true));
            db.setFlags(account.id, h.path, {h.uid: (seen: true, flagged: h.flagged, answered: h.answered)});
          } catch (_) {}
        }
      } on Object {
        // Offline, aber im Zwischenspeicher: trotzdem anzeigen.
        if (m == null) rethrow;
      } finally {
        await _close(c);
      }
    }
    return contentOf(h, m!, fromCache: fromCache);
  }

  /// Zerlegt eine Mail in Text, HTML, eingebettete Bilder und Anhänge.
  static MailContent contentOf(MailHeader h, MimeMessage m, {bool fromCache = false}) {
    final plain = m.decodeTextPlainPart()?.trim() ?? '';
    final html = m.decodeTextHtmlPart();
    final text = plain.isNotEmpty ? plain : (html != null ? htmlToText(html) : '');

    final cids = <String, String>{};
    var budget = 15 * 1024 * 1024;
    for (final p in m.allPartsFlat) {
      final cid = p.getHeaderValue('content-id');
      if (cid == null) continue;
      final type = p.mediaType;
      if (type.top != MediaToptype.image) continue;
      final bytes = p.decodeContentBinary();
      if (bytes == null || bytes.length > budget) continue;
      budget -= bytes.length;
      cids[cid.trim().replaceAll(RegExp('[<>]'), '')] = 'data:${type.text};base64,${base64.encode(bytes)}';
    }

    final attachments = <MailAttachment>[];
    try {
      for (final info in m.findContentInfo()) {
        attachments.add(MailAttachment(
          name: info.fileName ?? 'Anhang',
          mime: info.mediaType?.text ?? 'application/octet-stream',
          fetchId: info.fetchId,
          size: info.size,
        ));
      }
    } catch (_) {}

    return MailContent(
      header: h,
      from: _addr(m.from ?? m.envelope?.from),
      to: _addr(m.to ?? m.envelope?.to),
      cc: _addr(m.cc ?? m.envelope?.cc),
      text: text,
      html: html,
      cidImages: cids,
      attachments: attachments,
      message: m,
      fromCache: fromCache,
    );
  }

  /// Zahl am Reiter: Ungelesene in den Posteingängen aller Konten.
  static void updateBadge(MailDb db, List<MailAccount> accounts) {
    if (accounts.isEmpty) {
      MailBadge.unread.value = null;
      return;
    }
    unawaited(MailWidgetFeed.push(db, accounts));
    var n = 0;
    for (final a in accounts.where((a) => a.countBadge)) {
      for (final f in db.folders(a.id)) {
        if (f.flags == 'inbox') n += f.unseen;
      }
    }
    MailBadge.unread.value = n;
  }
}

/// Einfache, sichere HTML→Text-Umwandlung für Phase 1 (keine Darstellung, kein Laden externer Inhalte).
String htmlToText(String html) {
  var s = html;
  s = s.replaceAll(RegExp(r'<(script|style|head)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</(p|div|tr|h[1-6]|li|table|blockquote)>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  const entities = {'&nbsp;': ' ', '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'", '&apos;': "'", '&auml;': 'ä', '&ouml;': 'ö', '&uuml;': 'ü', '&Auml;': 'Ä', '&Ouml;': 'Ö', '&Uuml;': 'Ü', '&szlig;': 'ß', '&euro;': '€'};
  entities.forEach((k, v) => s = s.replaceAll(k, v));
  s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final c = int.tryParse(m[1]!);
    return c == null || c > 0x10FFFF ? '' : String.fromCharCode(c);
  });
  s = s.replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

/// Platzhalter, damit [MailSync.testLogin] ohne Datenbank auskommt.
class _NoDb implements MailDb {
  _NoDb._();
  static final instance = _NoDb._();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('keine Datenbank');
}
