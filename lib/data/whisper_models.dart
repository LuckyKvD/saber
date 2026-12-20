import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/data_saver.dart';
import 'package:saber/data/nextcloud/nc_http_overrides.dart';
import 'package:path_provider/path_provider.dart';

/// Modellgrößen der Offline-Spracherkennung (Whisper, MIT-Lizenz; Modelle quantisiert, q5_1).
enum WhisperSize { base, small }

/// Verwaltung der Whisper-Modelle: Laden auf Wunsch, Prüfen, Löschen.
/// Die Modelle liegen nicht im Repo und nicht in der Sicherung, sondern nur lokal im App-Speicher.
abstract class WhisperModels {
  static const _host = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main';

  static String fileOf(WhisperSize s) => 'ggml-${s.name}-q5_1.bin';
  static String urlOf(WhisperSize s) => '$_host/${fileOf(s)}';

  /// Mindestgröße einer vollständigen Datei (Schutz gegen abgebrochene Downloads).
  static int minBytes(WhisperSize s) => s == WhisperSize.base ? 55 * 1000 * 1000 : 180 * 1000 * 1000;

  static String label(WhisperSize s) => s == WhisperSize.base ? 'Whisper base (ca. 60 MB, schneller)' : 'Whisper small (ca. 190 MB, genauer)';

  /// Engine-Kennung in den Einstellungen → Größe (null = Android-Dienst).
  static WhisperSize? sizeOfEngine(String engine) {
    for (final s in WhisperSize.values) {
      if (engine == 'whisper-${s.name}') return s;
    }
    return null;
  }

  static String engineOf(WhisperSize s) => 'whisper-${s.name}';

  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/whisper').create(recursive: true);
  }

  /// Pfad der Modelldatei, wenn sie vollständig vorhanden ist.
  static Future<String?> pathIfReady(WhisperSize s) async {
    final f = File('${(await _dir()).path}/${fileOf(s)}');
    if (!f.existsSync()) return null;
    if (f.lengthSync() < minBytes(s)) return null;
    return f.path;
  }

  static Future<void> delete(WhisperSize s) async {
    final d = await _dir();
    for (final n in [fileOf(s), '${fileOf(s)}.part']) {
      final f = File('${d.path}/$n');
      if (f.existsSync()) await f.delete();
    }
  }

  /// Lädt das Modell (einmalig, auf Wunsch). Bei Abbruch ([cancelled] liefert true) bleibt nichts zurück.
  /// Wirft [StateError] mit lesbarer Meldung.
  static Future<void> download(
    WhisperSize s, {
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
    http.Client? client,
  }) async {
    final hold = DataSaver.blockMessage('Das Laden des Modells');
    if (hold != null) throw StateError(hold);
    final net = await NetPolicy.gate('Das Laden des Modells');
    if (net != null) throw StateError(net);
    final c = client ?? http.Client();
    final d = await _dir();
    final part = File('${d.path}/${fileOf(s)}.part');
    final target = File('${d.path}/${fileOf(s)}');
    IOSink? sink;
    try {
      final resp = await c.send(http.Request('GET', Uri.parse(urlOf(s)))).timeout(NcHttpOverrides.responseTimeout);
      if (resp.statusCode != 200) throw StateError('Download nicht möglich (Serverantwort ${resp.statusCode}).');
      final total = resp.contentLength ?? 0;
      var got = 0;
      sink = part.openWrite();
      await for (final chunk in resp.stream.timeout(NcHttpOverrides.stallTimeout)) {
        if (cancelled?.call() ?? false) throw StateError('Abgebrochen.');
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(got, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (part.lengthSync() < minBytes(s)) throw StateError('Der Download war unvollständig. Bitte noch einmal versuchen.');
      if (target.existsSync()) await target.delete();
      await part.rename(target.path);
    } on SocketException {
      throw StateError('Keine Verbindung zum Server. Bitte Internet prüfen und erneut laden.');
    } on TimeoutException {
      throw StateError('Das Netz ist zu langsam oder hängt. Bitte später noch einmal versuchen.');
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      if (part.existsSync()) {
        try {
          await part.delete();
        } catch (_) {}
      }
      if (client == null) c.close();
    }
  }
}
