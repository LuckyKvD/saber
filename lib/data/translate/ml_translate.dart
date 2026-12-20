import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:saber/data/translate/translator.dart';

/// Übersetzen auf dem Gerät (ML Kit). Kein Schlüssel, kein Kontingent, der Text bleibt auf dem Gerät.
/// Nur die Sprachpakete werden einmalig je Sprache aus dem Internet geladen.
class MlTranslate {
  MlTranslate._();

  static const _channel = MethodChannel('de.luckykvd.feder/mltranslate');

  /// Aktueller Schritt für die Anzeige (null = nichts läuft): 'detect', 'download', 'translate'.
  static final status = ValueNotifier<String?>(null);

  static bool _listening = false;

  /// Klartext zum Schritt.
  static String statusText(String? s) => switch (s) {
        'detect' => 'Sprache wird erkannt …',
        'download' => 'Sprachpaket wird geladen (einmalig, braucht Internet) …',
        'translate' => 'Übersetze auf dem Gerät …',
        _ => 'Übersetze auf dem Gerät …',
      };

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state' && call.arguments is String) status.value = call.arguments as String;
      return null;
    });
  }

  /// Nur unter Android vorhanden.
  static bool get available => Platform.isAndroid;

  /// ML-Kit-Sprachcode aus dem Zielcode der Einstellungen („EN-GB“ → „en“, „PT-PT“ → „pt“).
  static String code(String target) => target.split('-').first.toLowerCase();

  /// Teilt Texte in einzelne Zeilen (ML Kit übersetzt kurze Stücke zuverlässiger als lange Texte).
  /// Liefert die Zeilen und je Text die Zahl seiner Zeilen.
  static (List<String>, List<int>) split(List<String> texts) {
    final lines = <String>[];
    final counts = <int>[];
    for (final t in texts) {
      final parts = t.split('\n');
      lines.addAll(parts);
      counts.add(parts.length);
    }
    return (lines, counts);
  }

  /// Gegenstück zu [split].
  static List<String> join(List<String> lines, List<int> counts) {
    final out = <String>[];
    var at = 0;
    for (final c in counts) {
      out.add(lines.sublist(at, at + c).join('\n'));
      at += c;
    }
    return out;
  }

  static Future<List<String>> translateAll(List<String> texts, String target) async {
    if (texts.isEmpty) return const [];
    if (!available) throw const TranslateException('Übersetzen auf dem Gerät gibt es nur unter Android.');
    final (lines, counts) = split(texts);
    _listen();
    status.value = 'detect';
    try {
      final r = await _channel.invokeListMethod<String>('translate', {'texts': lines, 'target': code(target)});
      if (r == null || r.length != lines.length) {
        throw const TranslateException('Übersetzen auf dem Gerät: Antwort nicht lesbar.');
      }
      return join(r, counts);
    } on PlatformException catch (e) {
      throw TranslateException(e.message ?? 'Übersetzen auf dem Gerät fehlgeschlagen.');
    } on MissingPluginException {
      throw const TranslateException('Übersetzen auf dem Gerät ist hier nicht verfügbar.');
    } finally {
      status.value = null;
    }
  }
}
