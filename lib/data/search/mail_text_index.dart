import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:saber/data/search/global_query.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart' show htmlToText;
import 'package:saber/data/search/index_location.dart';
import 'package:saber/data/text_find.dart';

/// Ein Treffer im Mailtext.
class MailTextHit {
  const MailTextHit({required this.acc, required this.path, required this.uid, required this.snippet, required this.score, this.fuzzy = false});
  final String acc, path;
  final int uid;
  final String snippet;
  final int score;
  final bool fuzzy;
}

class _MEntry {
  _MEntry(this.acc, this.path, this.uid, this.text);
  final String acc, path;
  final int uid;
  final String text;
  String? _fold;
  String get fold => _fold ??= TextFind.fold(text).text;
}

/// Lokaler, verschlüsselter Volltextindex über den Text der Mails, die schon im Mail-Zwischenspeicher liegen (ohne Anhänge).
/// Reiner Lesezugriff auf lokale Dateien: es wird nichts vom Server geholt und nichts hochgeladen.
class MailTextIndex {
  MailTextIndex(this._file, {Future<List<int>> Function(List<int>)? encrypt, Future<List<int>> Function(List<int>)? decrypt})
    : _enc = encrypt ?? LocalCrypto.encrypt,
      _dec = decrypt ?? LocalCrypto.decrypt;

  final Future<List<int>> Function(List<int>) _enc, _dec;

  /// Index im aktuell gewählten Ordner (intern oder SD-Karte).
  static Future<MailTextIndex> open() async => MailTextIndex(File('${(await IndexLocation.dir()).path}/mailtext.fai'));

  final File _file;
  Map<String, _MEntry>? _entries;
  static const maxChars = 12000;
  static const _magic = 'FMTI1';

  Future<Map<String, _MEntry>> _load() async {
    final cur = _entries;
    if (cur != null) return cur;
    final out = <String, _MEntry>{};
    try {
      if (await _file.exists()) {
        final plain = await _dec(await _file.readAsBytes());
        final j = jsonDecode(utf8.decode(plain));
        if (j is Map && j['m'] == _magic) {
          for (final e in (j['e'] as List)) {
            final l = e as List;
            out[l[0] as String] = _MEntry(l[1] as String, l[2] as String, l[3] as int, l[4] as String);
          }
        }
      }
    } on Object {
      out.clear(); // beschädigt oder anderer Schlüssel: neu aufbauen
    }
    return _entries = out;
  }

  Future<void> _save() async {
    final e = _entries;
    if (e == null) return;
    final data = utf8.encode(jsonEncode({'m': _magic, 'e': [for (final x in e.entries) [x.key, x.value.acc, x.value.path, x.value.uid, x.value.text]]}));
    final enc = await _enc(data);
    final tmp = File('${_file.path}.tmp');
    await _file.parent.create(recursive: true);
    await tmp.writeAsBytes(enc, flush: true);
    await tmp.rename(_file.path);
  }

  /// Nimmt einen Text direkt auf (für Tests und den Aufbau). Speichern mit [save].
  Future<void> put(String key, String acc, String path, int uid, String text) async {
    (await _load())[key] = _MEntry(acc, path, uid, text.length > maxChars ? text.substring(0, maxChars) : text);
  }

  Future<void> save() => _save();

  Future<int> size() async => (await _load()).length;

  Future<void> clear() async {
    _entries = {};
    try {
      if (await _file.exists()) await _file.delete();
    } on Object {
      // egal
    }
  }

  /// Text einer Mail (nur Nachrichtentext).
  static String textOf(String raw) {
    final m = MimeMessage.parseFromText(raw);
    final plain = m.decodeTextPlainPart()?.trim() ?? '';
    final text = plain.isNotEmpty ? plain : (m.decodeTextHtmlPart() != null ? htmlToText(m.decodeTextHtmlPart()!) : '');
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > maxChars ? t.substring(0, maxChars) : t;
  }

  /// Nimmt neue Mails aus dem Zwischenspeicher auf und wirft Einträge gelöschter Mails raus.
  /// Hört nach [budget] oder [maxNew] neuen Mails auf (der nächste Lauf macht weiter). Gibt die Zahl der neuen Einträge zurück.
  Future<int> update(MailDb db, MailCache cache, {Duration budget = const Duration(seconds: 20), int maxNew = 1500, bool Function()? cancelled}) async {
    final e = await _load();
    final headers = db.allHeaders();
    final validity = <String, int?>{};
    final live = <String>{};
    final sw = Stopwatch()..start();
    var added = 0;
    for (final h in headers) {
      final vk = '${h.acc}|${h.path}';
      final v = validity.putIfAbsent(vk, () => db.uidValidity(h.acc, h.path));
      final key = MailCache.keyFor(h.acc, h.path, v, h.uid);
      live.add(key);
      if (e.containsKey(key)) continue;
      if (added >= maxNew || sw.elapsed > budget || (cancelled?.call() ?? false)) continue;
      try {
        final raw = await cache.read(key);
        if (raw == null) continue;
        final text = textOf(utf8.decode(raw, allowMalformed: true));
        e[key] = _MEntry(h.acc, h.path, h.uid, text);
        added++;
      } on Object {
        // Mail nicht lesbar: später nochmal
      }
    }
    var removed = 0;
    if (headers.isNotEmpty && !(cancelled?.call() ?? false)) {
      for (final k in e.keys.toList()) {
        if (!live.contains(k)) {
          e.remove(k);
          removed++;
        }
      }
    }
    if (added > 0 || removed > 0) await _save();
    return added;
  }

  /// Sucht alle Wörter (UND) im Mailtext. Mit [fuzzy] sind Tippfehler erlaubt (ab 5 Buchstaben je Wort).
  Future<List<MailTextHit>> search(String query, {bool fuzzy = false, int limit = 2000}) async {
    final alternatives = GlobalQuery.parse(query, (s) => TextFind.fold(s).text);
    if (alternatives.isEmpty) return const [];
    final e = await _load();
    final out = <MailTextHit>[];
    for (final en in e.values) {
      final f = en.fold;
      // ODER: die erste Alternative, die passt (sonst die erste, für die Tippfehlersuche).
      final open = [for (final q in alternatives) if (!q.without.any(f.contains)) q];
      if (open.isEmpty) continue;
      final terms = (open.where((q) => q.terms.every(f.contains)).firstOrNull ?? open.first).terms;
      if (!fuzzy) {
        if (terms.every(f.contains)) out.add(_hit(en, terms, 0));
      } else {
        if (terms.every(f.contains)) continue; // schon in der genauen Runde
        final words = f.split(AblageSearchIndex.splitter);
        var ok = true;
        for (final t in terms) {
          if (f.contains(t)) continue;
          final max = AblageSearchIndex.allowedTypos(t.length);
          if (max == 0 || !words.any((w) => (w.length - t.length).abs() <= max && AblageSearchIndex.distance(t, w, max) <= max)) {
            ok = false;
            break;
          }
        }
        if (ok) out.add(_hit(en, terms, 0, fuzzy: true));
      }
      if (out.length >= limit) break;
    }
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  MailTextHit _hit(_MEntry en, List<String> terms, int score, {bool fuzzy = false}) {
    var at = -1;
    for (final t in terms) {
      final h = TextFind.find(en.text, t);
      if (h.isNotEmpty) {
        at = h.first.start;
        break;
      }
    }
    var snip = '';
    if (at >= 0) {
      final s = (at - 40).clamp(0, en.text.length);
      final end = (at + 100).clamp(0, en.text.length);
      snip = '${s > 0 ? '…' : ''}${en.text.substring(s, end)}${end < en.text.length ? '…' : ''}';
    } else {
      snip = en.text.length > 140 ? '${en.text.substring(0, 140)}…' : en.text;
    }
    return MailTextHit(acc: en.acc, path: en.path, uid: en.uid, snippet: snip, score: 20 + score, fuzzy: fuzzy);
  }
}
