import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:saber/data/speech_assembler.dart';
import 'package:saber/data/voice_notes.dart';

/// Feder: Sprache zu Text (Android-Spracherkennung, siehe `SpeechChannel.kt`).
abstract class Speech {
  static const _ch = MethodChannel('de.luckykvd.feder/speech');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static void Function(String text)? _onPartial;
  static void Function(int done, int total)? _onProgress;
  static var _wired = false;

  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'partial') _onPartial?.call(tidy(call.arguments as String));
      if (call.method == 'tprogress') {
        final m = call.arguments as Map;
        _onProgress?.call(m['done'] as int, m['total'] as int);
      }
    });
  }

  static Future<bool> available() async {
    if (!supported) return false;
    try {
      return (await _ch.invokeMethod<bool>('available')) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Hört zu, bis eine Sprechpause erkannt wird, und liefert den Text.
  /// Wirft [StateError] mit lesbarer Meldung bei Fehlern (z. B. nichts verstanden).
  static Future<String> listen({void Function(String partial)? onPartial, String lang = 'de-DE'}) async {
    if (!supported) throw StateError('Spracherkennung gibt es nur auf Android.');
    if (!await VoiceNotes.ensurePermission()) throw StateError('Ohne Mikrofon-Berechtigung geht es nicht.');
    _wire();
    final text = SpeechAssembler();
    _onPartial = (p) => onPartial?.call(text.partial(p));
    try {
      return tidy(text.finish((await _ch.invokeMethod<String>('listen', {'lang': lang})) ?? ''));
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Spracherkennung fehlgeschlagen.');
    } finally {
      _onPartial = null;
    }
  }

  static final _titles = RegExp(r'(?<![\p{L}\p{N}])(dr|prof)(?= \p{L})', caseSensitive: false, unicode: true);

  /// Diktierten Text glätten: Leerzeichen bereinigen, Satzanfänge großschreiben.
  /// Echte Rechtschreibkorrektur (Hauptwörter, Kommas) kann Feder nicht; das hängt an der Spracherkennung des Geräts.
  static String tidy(String raw) {
    var t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return t;
    // Titel ohne Punkt ergänzen: „dr Meier“ → „Dr. Meier“ (nur, wenn noch ein Wort folgt).
    t = t.replaceAllMapped(_titles, (m) => '${m[1]!.toLowerCase() == 'dr' ? 'Dr' : 'Prof'}.');
    final b = StringBuffer();
    var up = true;
    for (final r in t.runes) {
      final ch = String.fromCharCode(r);
      if (up && RegExp(r'\p{L}', unicode: true).hasMatch(ch)) {
        b.write(ch.toUpperCase());
        up = false;
      } else {
        b.write(ch);
        if (up && RegExp(r'[#@\d]').hasMatch(ch)) up = false; // #Tags und Zahlen nicht verändern
      }
      if (ch == '.' || ch == '!' || ch == '?') up = true;
    }
    return b.toString();
  }

  /// Schreibt eine (entschlüsselte) Aufnahmedatei ab. Braucht Android 13 oder neuer.
  /// Lange Aufnahmen werden in Abschnitte von etwa 30 Sekunden geteilt (höchstens 20 Minuten).
  static Future<String> transcribe(String path, {String lang = 'de-DE', void Function(int done, int total)? onProgress}) async {
    if (!supported) throw StateError('Abschreiben gibt es nur auf Android.');
    _wire();
    _onProgress = onProgress;
    try {
      return tidy((await _ch.invokeMethod<String>('transcribe', {'path': path, 'lang': lang})) ?? '');
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Abschreiben fehlgeschlagen.');
    } finally {
      _onProgress = null;
    }
  }

  /// Offline-Abschrift mit Whisper (kein Google, keine Netzverbindung). [model] ist der Pfad der Modelldatei.
  static Future<String> transcribeWhisper(String path, String model, {String lang = 'de', void Function(int done, int total)? onProgress}) async {
    if (!supported) throw StateError('Abschreiben gibt es nur auf Android.');
    _wire();
    _onProgress = onProgress;
    try {
      return tidy((await _ch.invokeMethod<String>('whisper', {'path': path, 'model': model, 'lang': lang})) ?? '');
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Offline-Abschrift fehlgeschlagen.');
    } finally {
      _onProgress = null;
    }
  }

  /// Länge einer Audiodatei in Millisekunden (null, wenn sie sich nicht lesen lässt).
  static Future<int?> durationMs(String path) async {
    if (!supported) return null;
    try {
      return (await _ch.invokeMethod<num>('duration', {'path': path}))?.toInt();
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancelTranscribe() async {
    try {
      await _ch.invokeMethod<void>('transcribeCancel');
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }

  static Future<void> cancel() async {
    try {
      await _ch.invokeMethod<void>('cancel');
    } catch (_) {}
  }
}
