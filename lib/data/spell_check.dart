import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/spell/hunspell.dart';

/// Ein gefundener Rechtschreibfehler.
class SpellIssue {
  const SpellIssue(this.start, this.length, this.word);
  final int start, length;
  final String word;
}

/// Rechtschreibprüfung mit eigenem Hunspell-Wörterbuch (Deutsch, de_DE_frami).
abstract final class SpellCheck {
  static Hunspell? _hs;
  static Future<Hunspell>? _loading;

  static Future<Hunspell> get engine => _loading ??= _load();

  static Future<Hunspell> _load() async {
    final aff = await rootBundle.loadString('assets/dict/de_DE_frami.aff');
    final dic = await rootBundle.loadString('assets/dict/de_DE_frami.dic');
    return _hs = await Hunspell.parseAsync(aff, dic);
  }

  static final _token = RegExp(r'\p{L}+(?:[-’\x27]\p{L}+)*', unicode: true);

  /// Ergebnisse je Wort: Wörter wiederholen sich stark, das spart bei langen Texten viel Zeit.
  static final _memo = <String, bool>{};

  static bool _ok(Hunspell hs, String w) => _memo[w] ??= hs.check(w);

  /// Fehler im [text]; Teile mit Bindestrich werden einzeln geprüft.
  /// Wörter aus dem Benutzerwörterbuch und aus [ignore] gelten als richtig.
  static Future<List<SpellIssue>> check(String text, {Set<String> ignore = const {}}) async {
    final hs = await engine;
    await UserDictionary.load();
    return _scan(hs, text, 0, ignore);
  }

  static List<SpellIssue> _scan(Hunspell hs, String text, int base, Set<String> ignore) {
    final out = <SpellIssue>[];
    for (final m in _token.allMatches(text)) {
      final w = m.group(0)!;
      var offset = m.start;
      for (final part in w.split(RegExp(r'[-’\x27]'))) {
        final len = part.length;
        if (len > 1 &&
            !_acronym(part) &&
            !ignore.contains(part) &&
            !UserDictionary.has(part) &&
            !_ok(hs, part)) {
          out.add(SpellIssue(base + offset, len, part));
        }
        offset += len + 1;
      }
    }
    return out;
  }

  /// Wie [check], aber in Häppchen (Absatzgrenzen), damit die Oberfläche flüssig
  /// bleibt. Bricht ab (leere Liste), sobald [cancelled] wahr wird.
  static Future<List<SpellIssue>?> checkChunked(
    String text, {
    Set<String> ignore = const {},
    bool Function()? cancelled,
  }) async {
    final hs = await engine;
    await UserDictionary.load();
    final out = <SpellIssue>[];
    var pos = 0;
    const chunk = 20000;
    while (pos < text.length) {
      if (cancelled?.call() ?? false) return null;
      var end = math.min(text.length, pos + chunk);
      if (end < text.length) {
        final nl = text.indexOf('\n', end);
        end = nl < 0 ? text.length : nl;
      }
      out.addAll(_scan(hs, text.substring(pos, end), pos, ignore));
      pos = end;
      await Future<void>.delayed(Duration.zero);
    }
    return out;
  }

  static bool _acronym(String w) => w.length <= 5 && w == w.toUpperCase() && w != w.toLowerCase();

  static Future<List<String>> suggest(String word) async => (await engine).suggest(word);
}

/// Eigene Wörter des Benutzers (`/Benutzerwoerterbuch.fdict`). Die Datei liegt im
/// normalen Datenordner: lokal verschlüsselt, mit Nextcloud synchronisiert, in
/// der Sicherung.
abstract final class UserDictionary {
  static const path = '/Benutzerwoerterbuch.fdict';
  static final words = <String>{};
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!FileManager.doesFileExist(path)) return;
      final bytes = await FileManager.readBytes(FileManager.getFile(path));
      if (bytes.isEmpty) return;
      final list = jsonDecode(utf8.decode(bytes));
      if (list is List) words.addAll(list.whereType<String>());
    } catch (_) {
      // unlesbar: ohne Benutzerwörter weiterarbeiten, Datei bleibt unverändert
      _loaded = false;
    }
  }

  /// Ist [w] ein eigenes Wort? Kleingeschriebene Einträge gelten auch groß geschrieben.
  static bool has(String w) => words.contains(w) || words.contains(w.toLowerCase());

  static Future<void> _save() async {
    final list = words.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    await FileManager.writeFile(path, utf8.encode(jsonEncode(list)), awaitWrite: true);
  }

  static Future<void> add(String w) async {
    await load();
    if (!words.add(w)) return;
    await _save();
  }

  static Future<void> remove(String w) async {
    await load();
    if (!words.remove(w)) return;
    await _save();
  }

  static bool get isEncryptedLocally => LocalCrypto.isEncryptablePath(path);
}
