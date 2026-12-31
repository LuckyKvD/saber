import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/translate/ml_translate.dart';

/// Fehler beim Übersetzen, Meldung wird direkt angezeigt.
class TranslateException implements Exception {
  const TranslateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// DeepL-Kontingent aufgebraucht (456): die Oberfläche kann dann anbieten, per KI zu übersetzen.
class TranslateQuotaException extends TranslateException {
  const TranslateQuotaException() : super('DeepL: Zeichenkontingent aufgebraucht (456).');
}

/// Übersetzt Text nach Deutsch (oder in eine andere Zielsprache).
/// Bevorzugt DeepL (falls ein Schlüssel hinterlegt ist), sonst die KI.
/// Wird nur auf Befehl bzw. bei eingeschalteter Automatik aufgerufen.
class Translator {
  Translator._();

  /// Zielsprachen (DeepL-Code → Name).
  static const languages = <String, String>{
    'DE': 'Deutsch',
    'EN-GB': 'Englisch (britisch)',
    'EN-US': 'Englisch (amerikanisch)',
    'FR': 'Französisch',
    'ES': 'Spanisch',
    'IT': 'Italienisch',
    'NL': 'Niederländisch',
    'PL': 'Polnisch',
    'PT-PT': 'Portugiesisch',
    'TR': 'Türkisch',
    'JA': 'Japanisch',
    'ZH': 'Chinesisch',
  };

  static String get target => languages.containsKey(stows.translateTarget.value) ? stows.translateTarget.value : 'DE';

  static bool get deeplConfigured => stows.deeplKey.value.trim().isNotEmpty;

  static bool get available => deeplConfigured || AiClient.configured || MlTranslate.available;

  /// Anbieter-Name für die Anzeige.
  static String get providerLabel => deeplConfigured ? 'DeepL' : (AiClient.configured ? 'KI' : 'Gerät');

  /// Server abhängig vom Schlüssel: `:fx` = kostenloser Tarif.
  static Uri deeplUri(String key) => Uri.parse(
        key.trim().endsWith(':fx')
            ? 'https://api-free.deepl.com/v2/translate'
            : 'https://api.deepl.com/v2/translate',
      );

  /// Baut den DeepL-Request (zum Testen getrennt).
  static Map<String, dynamic> deeplBody(List<String> texts, String target, {bool html = false}) => {
        'text': texts,
        'target_lang': target.toUpperCase(),
        if (html) 'tag_handling': 'html',
      };

  /// Übersetzt [texts] (Reihenfolge bleibt). Max. 50 Texte je DeepL-Anfrage.
  static Future<List<String>> translateAll(
    List<String> texts, {
    String? target,
    bool html = false,
    http.Client? client,
    String? deeplKeyOverride,
    bool forceAi = false,
    bool forceMl = false,
  }) async {
    if (texts.isEmpty) return const [];
    final tgt = target ?? Translator.target;
    if (forceMl) return MlTranslate.translateAll(texts, tgt);
    final key = forceAi ? '' : (deeplKeyOverride ?? stows.deeplKey.value).trim();
    if (key.isNotEmpty) return _deepl(texts, key, tgt, html, client);
    if (!AiClient.configured) {
      if (!forceAi && MlTranslate.available) return MlTranslate.translateAll(texts, tgt);
      throw const TranslateException(
        'Kein Übersetzer eingerichtet. In den Einstellungen einen DeepL-Schlüssel oder eine KI hinterlegen.',
      );
    }
    return _viaAi(texts, tgt, html);
  }

  static Future<String> translate(
    String text, {
    String? target,
    bool html = false,
    http.Client? client,
    String? deeplKeyOverride,
  }) async =>
      (await translateAll([text], target: target, html: html, client: client, deeplKeyOverride: deeplKeyOverride)).first;

  static Future<List<String>> _deepl(
    List<String> texts,
    String key,
    String target,
    bool html,
    http.Client? client,
  ) async {
    final c = client ?? http.Client();
    final out = <String>[];
    try {
      for (var i = 0; i < texts.length; i += 50) {
        final chunk = texts.sublist(i, (i + 50).clamp(0, texts.length));
        final http.Response r;
        try {
          r = await c
              .post(
                deeplUri(key),
                headers: {
                  'Authorization': 'DeepL-Auth-Key ${key.trim()}',
                  'Content-Type': 'application/json',
                },
                body: jsonEncode(deeplBody(chunk, target, html: html)),
              )
              .timeout(const Duration(seconds: 60));
        } on TimeoutException {
          throw const TranslateException('DeepL antwortet nicht (Zeitüberschreitung).');
        } on http.ClientException catch (e) {
          throw TranslateException('DeepL nicht erreichbar: ${e.message}');
        }
        out.addAll(parseDeepl(r.statusCode, r.body, chunk.length));
      }
    } finally {
      if (client == null) c.close();
    }
    return out;
  }

  /// Wertet eine DeepL-Antwort aus; wirft sprechende Fehler.
  static List<String> parseDeepl(int status, String body, int expected) {
    if (status == 403) {
      throw const TranslateException(
        'DeepL lehnt den Schlüssel ab (403). Ein Translator-Pro-Abo allein enthält keinen API-Schlüssel – er kommt aus dem Tarif „DeepL API“.',
      );
    }
    if (status == 456) {
      throw const TranslateQuotaException();
    }
    if (status == 429) {
      throw const TranslateException('DeepL: zu viele Anfragen (429). Bitte kurz warten.');
    }
    if (status != 200) {
      throw TranslateException('DeepL-Fehler $status.');
    }
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final l = (j['translations'] as List).map((e) => (e as Map)['text'] as String).toList();
      if (l.length != expected) throw const FormatException('Anzahl');
      return l;
    } on FormatException {
      throw const TranslateException('DeepL: Antwort nicht lesbar.');
    } on TypeError {
      throw const TranslateException('DeepL: Antwort nicht lesbar.');
    }
  }

  /// Höchstens so viele Texte bzw. Zeichen je KI-Anfrage (sonst bricht die Antwort ab).
  static const _aiMaxItems = 25;
  static const _aiMaxChars = 6000;

  static Future<List<String>> _viaAi(List<String> texts, String target, bool html) async {
    final out = List<String>.of(texts); // nicht übersetzte Stellen bleiben im Original
    final ranges = <(int, int)>[];
    var from = 0;
    while (from < texts.length) {
      var to = from;
      var chars = 0;
      while (to < texts.length && to - from < _aiMaxItems && (to == from || chars + texts[to].length <= _aiMaxChars)) {
        chars += texts[to].length;
        to++;
      }
      ranges.add((from, to));
      from = to;
    }
    // Drei Pakete gleichzeitig: sonst dauert eine lange Seite Minuten.
    for (var i = 0; i < ranges.length; i += 3) {
      final group = ranges.sublist(i, (i + 3).clamp(0, ranges.length));
      final results = await Future.wait([for (final r in group) _aiChunk(texts.sublist(r.$1, r.$2), target, html)]);
      for (var g = 0; g < group.length; g++) {
        for (var k = 0; k < results[g].length; k++) {
          final v = results[g][k];
          if (v != null) out[group[g].$1 + k] = v;
        }
      }
    }
    return out;
  }

  /// Nummerierte Marken `[[3]]` überstehen die Antwort der KI besser als Trennzeilen.
  static Future<List<String?>> _aiChunk(List<String> texts, String target, bool html) async {
    final buf = StringBuffer();
    for (var i = 0; i < texts.length; i++) {
      buf.write('[[$i]]\n${texts[i]}\n');
    }
    try {
      final r = await AiClient.complete(
        area: AiArea.translate,
        system: 'Du übersetzt Texte nach ${languages[target.toUpperCase()] ?? target}. '
            'Jeder Text beginnt mit einer Marke wie [[0]]. Gib jeden Text übersetzt zurück, '
            'mit derselben Marke davor, in derselben Reihenfolge. Marken nie ändern oder weglassen. '
            '${html ? 'HTML-Tags und Attribute unverändert lassen, nur Text übersetzen. ' : ''}'
            'Keine Erklärungen, nichts hinzufügen.',
        user: buf.toString(),
      );
      return parseAiChunk(r, texts.length);
    } on AiException catch (e) {
      throw TranslateException(e.message);
    }
  }

  /// Zerlegt die Antwort anhand der Marken; fehlende Stellen bleiben null.
  static List<String?> parseAiChunk(String r, int n) {
    final out = List<String?>.filled(n, null);
    final marks = RegExp(r'\[\[(\d+)\]\]').allMatches(r).toList();
    for (var k = 0; k < marks.length; k++) {
      final idx = int.parse(marks[k].group(1)!);
      final end = k + 1 < marks.length ? marks[k + 1].start : r.length;
      if (idx < n) out[idx] = r.substring(marks[k].end, end).trim();
    }
    if (marks.isEmpty) throw const TranslateException('Die KI hat die Übersetzung nicht im erwarteten Format geliefert. Bitte nochmal versuchen.');
    return out;
  }

  /// Grobe Erkennung „schon Deutsch?“ für die Automatik (ohne Netzzugriff).
  static bool looksGerman(String text) {
    final w = RegExp(r'[a-zäöüß]+', caseSensitive: false)
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .take(400)
        .toList();
    if (w.length < 8) return true;
    const de = {'der', 'die', 'das', 'und', 'ist', 'nicht', 'ich', 'sie', 'mit', 'für', 'ein', 'eine', 'auf', 'den', 'zu', 'von', 'wir', 'bitte', 'vielen', 'dank', 'hallo', 'grüße', 'sehr', 'geehrte'};
    const other = {'the', 'and', 'is', 'you', 'for', 'with', 'this', 'that', 'are', 'please', 'thank', 'regards', 'dear', 'le', 'la', 'les', 'et', 'est', 'pour', 'el', 'los', 'las', 'que', 'por', 'il', 'di', 'che', 'per'};
    var d = 0, o = 0;
    for (final x in w) {
      if (de.contains(x)) d++;
      if (other.contains(x)) o++;
    }
    return d >= o;
  }
}
