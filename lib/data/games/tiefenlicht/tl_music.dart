import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/prefs.dart';

/// Eigene Musik für Tiefenlicht. Die Titel wählt der Spieler selbst aus; sie liegen verschlüsselt
/// in `/_Musik` und werden wie die Spielkarten über die Nextcloud abgeglichen.
/// Zuordnung: 1 Startmenü, 2 bis 9 die acht Level, 10 Endgegner, 11 Sieg.
class TlMusic {
  TlMusic({CardStore store = const FileManagerCardStore(folder)}) : _store = store;

  static const folder = '/_Musik';
  static const menu = 1, boss = 10, victory = 11, count = 11;
  static int level(int stage) => stage + 2;

  static const _channel = MethodChannel('de.luckykvd.feder/tlmusic');

  static String slotName(int n) => switch (n) {
    menu => 'Startmenü',
    boss => 'Endgegner',
    victory => 'Sieg',
    _ => 'Level ${n - 1}',
  };

  static String fileOf(int n) => 'tl${n.toString().padLeft(2, '0')}.img';

  /// „Titel 3 Tiefenlicht.mp3“ → 3; alles andere passt nicht.
  static int? numberFrom(String name) {
    final m = RegExp(r'titel[\s_\-]*0*(\d{1,2})(?!\d)', caseSensitive: false).firstMatch(name.split('/').last);
    final n = m == null ? null : int.parse(m.group(1)!);
    return n != null && n >= 1 && n <= count ? n : null;
  }

  /// Der Titel für den Platz [want]; fehlt er, läuft ein anderer vorhandener.
  static int? pick(Set<int> have, int want) {
    if (have.contains(want)) return want;
    if (have.isEmpty) return null;
    final sorted = have.toList()..sort();
    return sorted[(want - 1) % sorted.length];
  }

  final CardStore _store;

  /// Vorhandene Titelnummern.
  final have = <int>{};
  final _ready = <int, String>{};
  int? _playing;
  int? _wanted;
  var _paused = false;

  Future<void> load() async {
    try {
      final files = (await _store.list()).toSet();
      have
        ..clear()
        ..addAll([for (var n = 1; n <= count; n++) if (files.contains(fileOf(n))) n]);
      // Ein Abgleich kann Titel ersetzt haben.
      _ready.clear();
      if (_playing == null) _wanted = null;
    } catch (_) {
      // Ordner noch nicht da: keine Musik.
    }
  }

  /// Übernimmt ausgewählte Dateien; die Originale werden nur gelesen.
  Future<({int added, int skipped})> add(List<(String name, String path)> files) async {
    var added = 0, skipped = 0;
    await stop();
    for (final (name, path) in files) {
      final n = numberFrom(name);
      if (n == null) {
        skipped++;
        continue;
      }
      try {
        await _store.write(fileOf(n), await File(path).readAsBytes());
        _ready.remove(n);
        have.add(n);
        added++;
      } catch (_) {
        skipped++;
      }
    }
    return (added: added, skipped: skipped);
  }

  /// Entfernt die Titel auf allen Geräten.
  Future<void> removeAll() async {
    await stop();
    await _store.deleteAll();
    have.clear();
    _ready.clear();
  }

  /// Entschlüsselte Arbeitskopie für den Abspieler.
  Future<String?> _copy(int n) async {
    final done = _ready[n];
    if (done != null) return done;
    final Uint8List? bytes = await _store.read(fileOf(n));
    if (bytes == null || bytes.isEmpty) return null;
    final dir = Directory('${(await getTemporaryDirectory()).path}/tl_music');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${fileOf(n)}');
    await file.writeAsBytes(bytes, flush: true);
    return _ready[n] = file.path;
  }

  /// Sorgt dafür, dass der Titel für [want] läuft; wird in jedem Bild gerufen und tut nur bei Änderungen etwas.
  Future<void> show(int want, {required bool paused}) async {
    final n = stows.tlMusic.value ? pick(have, want) : null;
    if (n == null) {
      if (_wanted != null || _playing != null) await stop();
      return;
    }
    if (paused != _paused) {
      _paused = paused;
      await _send(paused ? 'pause' : 'resume');
    }
    if (paused || n == _playing || n == _wanted) return;
    _wanted = n;
    try {
      final path = await _copy(n);
      // Inzwischen kann ein anderer Titel verlangt sein.
      if (path == null || _wanted != n) return;
      await _send('play', {'path': path, 'volume': stows.tlMusicVol.value, 'fade': (stows.tlFade.value * 1000).round()});
      _playing = n;
    } catch (_) {
      // Datei nicht lesbar: es bleibt still.
    }
  }

  Future<void> settings() => _send('settings', {'volume': stows.tlMusicVol.value, 'fade': (stows.tlFade.value * 1000).round()});

  Future<void> stop() async {
    _playing = null;
    _wanted = null;
    _paused = false;
    await _send('stop');
  }

  static Future<void> _send(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      // nur auf Android
    } on PlatformException {
      // ignorieren
    }
  }
}
