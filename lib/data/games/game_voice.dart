import 'dart:math';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Sprachausgabe der Spiele über die Android-Sprachsynthese (keine eigenen Aufnahmen).
/// Fehlt die Synthese oder ein deutsches Sprachpaket, passiert nichts.
abstract class GameVoice {
  const GameVoice._();

  static const _ch = MethodChannel('de.luckykvd.feder/gamevoice');

  /// In Tests austauschbar.
  static Future<Object?> Function(String method, Map<String, Object?> args) invoke = (m, a) => _ch.invokeMethod<Object?>(m, a);

  /// Tonhöhe je Sitz (Spieler 1, 2, 3): so klingen die drei verschieden, auch mit nur einer Systemstimme.
  static const pitches = [1.0, 0.78, 1.28];

  static Future<void> speak(String text, {int seat = -1}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    try {
      await invoke('speak', {'text': t, 'pitch': seat >= 0 && seat < pitches.length ? pitches[seat] : 1.0, 'rate': 1.0});
    } on Object {
      // keine Sprachausgabe verfügbar
    }
  }

  static Future<void> stop() async {
    try {
      await invoke('stop', const {});
    } on Object {
      // egal
    }
  }

  // ---- Skat -----------------------------------------------------------------------------------

  /// Sprechtext zu einer Zeile aus dem Spielprotokoll, oder null, wenn nichts gesagt werden soll.
  static String? skatLine(String line, List<String> names) {
    if (line == 'Spiel beendet' || line == 'Ramsch beendet') return null;
    final m = RegExp(r'^(.+): (\d+)$').firstMatch(line);
    if (m != null) return '${_first(m.group(1)!, names)} sagt ${m.group(2)}';
    final j = RegExp(r'^(.+): ja$').firstMatch(line);
    if (j != null) return '${_first(j.group(1)!, names)}: Ja';
    final w = RegExp(r'^(.+): weg$').firstMatch(line);
    if (w != null) return '${_first(w.group(1)!, names)} passt';
    final k = RegExp(r'^(.+): (Kontra|Re)!$').firstMatch(line);
    if (k != null) return '${_first(k.group(1)!, names)}: ${k.group(2)}!';
    return line;
  }

  static String _first(String name, List<String> names) => names.contains(name) ? name.split(' ').first : name;

  /// Sitz des Sprechers aus der Zeile (Name am Anfang) oder -1.
  static int skatSeat(String line, List<String> names) {
    for (var i = 0; i < names.length; i++) {
      if (line.startsWith('${names[i]}:') || line.startsWith('${names[i]} ')) return i;
    }
    return -1;
  }

  /// Ein kurzer Spruch zu einem Ereignis; nicht jedes Mal ([chance] 0..1), damit es nicht nervt.
  static String? skatQuip(String event, Random rnd, {double chance = 0.5}) {
    final list = _quips[event];
    if (list == null || list.isEmpty || rnd.nextDouble() >= chance) return null;
    return list[rnd.nextInt(list.length)];
  }

  static const Map<String, List<String>> _quips = {
    'schneider': ['Mutig, mutig!', 'Schneider angesagt, na dann.', 'Da hat einer Hunger.'],
    'schwarz': ['Schwarz angesagt, das wird eng.', 'Alles oder nichts.'],
    'grand': ['Grand, da wird es ernst.', 'Die Buben haben das Wort.'],
    'null': ['Null, jetzt bloß keinen Stich.', 'Ganz leise spielen.'],
    'ramsch': ['Ramsch, jeder für sich.', 'Wer sammelt die meisten Augen?'],
    'kontra': ['Kontra, jetzt wird es teuer.', 'Da hat jemand Mut.'],
    'won': ['Sauber gespielt.', 'So macht das Spaß.', 'Das war ein Gemüse.'],
    'lost': ['Das war knapp.', 'Beim nächsten Mal.', 'Pech im Spiel.'],
    'passedOut': ['Alle weg, Einpassen.'],
  };
}
