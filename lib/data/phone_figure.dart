import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/animation_packs.dart';
import 'package:saber/data/prefs.dart';

/// Gibt die gewählte Animationsfigur an den Anrufbildschirm weiter. Der läuft in Kotlin in einem eigenen
/// Prozess und liest die Bilder aus den Dateien der App. Es gibt keine eingebaute Figur: ohne gewählte
/// Figur (Platz 0 = Drache) wird die Datei gelöscht und der Anrufbildschirm zeigt keine Figur.
/// Die Quelle bleibt die verschlüsselte Nextcloud-Ablage unter `/_Animationen`.
abstract class PhoneFigure {
  static const sheetName = 'phone_figure.img';
  static const metaName = 'phone_figure.json';
  static var _started = false;

  static Future<String> _dir() async => (await getApplicationSupportDirectory()).path;

  static Future<void> start() async {
    if (_started) return;
    _started = true;
    stows.dragonFigure.addListener(() => unawaited(sync()));
    AnimationPacks.instance.addListener(() => unawaited(sync()));
    await AnimationPacks.instance.load();
    await sync();
  }

  static Future<void> sync() async {
    try {
      final dir = await _dir();
      final sheet = File('$dir/$sheetName');
      final meta = File('$dir/$metaName');
      final slot = stows.dragonFigure.value;
      final pack = slot == 0 ? null : AnimationPacks.instance.pack(slot);
      final Uint8List? bytes = pack == null ? null : await AnimationPacks.instance.readPhoneSheet(slot);
      if (pack == null || bytes == null || bytes.isEmpty) {
        if (sheet.existsSync()) await sheet.delete();
        if (meta.existsSync()) await meta.delete();
        return;
      }
      await sheet.writeAsBytes(bytes, flush: true);
      await meta.writeAsString(jsonEncode({'left': pack.facesLeft}), flush: true);
    } on Object {
      // Ohne Figur bleibt der Anrufbildschirm einfach ohne Männchen.
    }
  }
}
