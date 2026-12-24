import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/data_saver.dart';
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class BrowserDownloadException implements Exception {
  const BrowserDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Dateien aus dem Feder-Browser laden (der WebView selbst lädt auf Android nichts herunter).
abstract class BrowserDownload {
  /// Dateiendungen, bei denen ein Link als Download behandelt wird.
  static const extensions = {
    'pdf', 'zip', 'apk', 'aab', '7z', 'rar', 'gz', 'tgz', 'bz2', 'xz', 'tar', 'iso', 'exe', 'msi', 'dmg', 'deb', 'rpm',
    'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'ods', 'odp', 'csv', 'epub', 'mobi', 'mp3', 'flac', 'wav', 'ogg',
    'm4a', 'mkv', 'avi', 'mov', 'torrent', 'ics', 'vcf', 'vcs', 'pkpass', 'pkpasses',
  };

  static bool looksLikeDownload(Uri u) {
    if (u.scheme != 'http' && u.scheme != 'https') return false;
    final p = u.path.toLowerCase();
    final dot = p.lastIndexOf('.');
    if (dot < 0 || dot < p.lastIndexOf('/')) return false;
    return extensions.contains(p.substring(dot + 1));
  }

  /// Dateiname aus `Content-Disposition` (auch `filename*=UTF-8''…`).
  static String? dispositionName(String? header) {
    if (header == null) return null;
    final star = RegExp(r"filename\*\s*=\s*[^']*'[^']*'([^;]+)", caseSensitive: false).firstMatch(header);
    if (star != null) {
      try {
        return Uri.decodeComponent(star.group(1)!.trim());
      } catch (_) {}
    }
    final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?', caseSensitive: false).firstMatch(header);
    return plain?.group(1)?.trim();
  }

  static String sanitize(String name) {
    final n = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    return n.isEmpty || n == '.' || n == '..' ? 'download' : n;
  }

  static String fileName(Uri u, {String? disposition}) {
    final d = dispositionName(disposition);
    if (d != null && d.isNotEmpty) return sanitize(d);
    final last = u.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
    if (last != null) {
      try {
        return sanitize(Uri.decodeComponent(last));
      } catch (_) {
        return sanitize(last);
      }
    }
    return 'download';
  }

  /// Freier Dateiname im Ordner: „name.zip“, „name (1).zip“, …
  static File uniqueIn(Directory dir, String name) {
    var f = File('${dir.path}/$name');
    if (!f.existsSync()) return f;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; i < 1000; i++) {
      f = File('${dir.path}/$base ($i)$ext');
      if (!f.existsSync()) return f;
    }
    return f;
  }

  /// Lädt [url] in eine Temporärdatei. [headers] (Cookie, Referer, User-Agent) stammen aus dem Browser.
  static Future<({File file, String name})> fetch(
    Uri url, {
    Map<String, String> headers = const {},
    void Function(int got, int? total)? onProgress,
    http.Client? client,
    Directory? tempDir,
  }) async {
    final hold = DataSaver.blockMessage('Der Download');
    if (hold != null) throw BrowserDownloadException(hold);
    final net = await NetPolicy.gate('Der Download');
    if (net != null) throw BrowserDownloadException(net);
    final c = client ?? http.Client();
    try {
      final req = http.Request('GET', url)..headers.addAll(headers);
      final http.StreamedResponse r;
      try {
        r = await c.send(req).timeout(const Duration(seconds: 30));
      } on TimeoutException {
        throw const BrowserDownloadException('Der Server antwortet nicht (Zeitüberschreitung).');
      } on http.ClientException catch (e) {
        throw BrowserDownloadException('Nicht erreichbar: ${e.message}');
      }
      if (r.statusCode == 401 || r.statusCode == 403) {
        throw BrowserDownloadException('Zugriff verweigert (${r.statusCode}). Vermutlich ist eine Anmeldung nötig.');
      }
      if (r.statusCode >= 400) throw BrowserDownloadException('Download fehlgeschlagen (${r.statusCode}).');
      final type = (r.headers['content-type'] ?? '').toLowerCase();
      final name = fileName(url, disposition: r.headers['content-disposition']);
      // Eine Webseite statt der Datei: meist eine Anmeldeseite
      if (type.startsWith('text/html') && !name.toLowerCase().endsWith('.html')) {
        throw const BrowserDownloadException(
          'Der Server liefert eine Webseite statt der Datei (Anmeldung nötig?). Im externen Browser öffnen versuchen.',
        );
      }
      final dir = tempDir ?? await getTemporaryDirectory();
      final file = File('${dir.path}/feder_dl_${DateTime.now().microsecondsSinceEpoch}');
      final sink = file.openWrite();
      var got = 0;
      try {
        await for (final chunk in r.stream.timeout(const Duration(seconds: 45))) {
          sink.add(chunk);
          got += chunk.length;
          onProgress?.call(got, r.contentLength);
        }
      } on TimeoutException {
        throw const BrowserDownloadException('Das Netz ist zu langsam oder hängt. Bitte später noch einmal versuchen.');
      } finally {
        await sink.close();
      }
      return (file: file, name: name);
    } finally {
      if (client == null) c.close();
    }
  }
}
