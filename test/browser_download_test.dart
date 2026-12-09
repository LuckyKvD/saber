import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/data/browser/browser_download.dart';

void main() {
  test('Download-Links erkennen', () {
    expect(BrowserDownload.looksLikeDownload(Uri.parse('https://a.de/x/app-release.apk')), isTrue);
    expect(BrowserDownload.looksLikeDownload(Uri.parse('https://a.de/Bericht.PDF?x=1')), isTrue);
    expect(BrowserDownload.looksLikeDownload(Uri.parse('https://a.de/seite.html')), isFalse);
    expect(BrowserDownload.looksLikeDownload(Uri.parse('https://a.de/dir.v2/')), isFalse);
    expect(BrowserDownload.looksLikeDownload(Uri.parse('ftp://a.de/x.zip')), isFalse);
  });

  test('Dateiname aus Content-Disposition und Adresse', () {
    expect(BrowserDownload.dispositionName('attachment; filename="a b.zip"'), 'a b.zip');
    expect(BrowserDownload.dispositionName("attachment; filename*=UTF-8''%C3%9Cbersicht.pdf"), 'Übersicht.pdf');
    expect(BrowserDownload.fileName(Uri.parse('https://a.de/p/x%20y.zip')), 'x y.zip');
    expect(BrowserDownload.fileName(Uri.parse('https://a.de/'), disposition: 'attachment; filename=../../evil.sh'), '.._.._evil.sh');
    expect(BrowserDownload.fileName(Uri.parse('https://a.de/')), 'download');
  });

  test('freier Dateiname im Ordner', () {
    final d = Directory.systemTemp.createTempSync('dl_test_');
    try {
      File('${d.path}/a.zip').writeAsStringSync('x');
      expect(BrowserDownload.uniqueIn(d, 'a.zip').path, '${d.path}/a (1).zip');
      expect(BrowserDownload.uniqueIn(d, 'b.zip').path, '${d.path}/b.zip');
    } finally {
      d.deleteSync(recursive: true);
    }
  });

  group('fetch', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('dl_fetch_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('lädt Datei, nutzt Kopfzeilen und Dateinamen', () async {
      http.BaseRequest? seen;
      final c = MockClient.streaming((req, body) async {
        seen = req;
        return http.StreamedResponse(
          Stream.value([1, 2, 3, 4]),
          200,
          headers: {'content-type': 'application/zip', 'content-disposition': 'attachment; filename="paket.zip"'},
          contentLength: 4,
        );
      });
      final progress = <int>[];
      final r = await BrowserDownload.fetch(
        Uri.parse('https://a.de/dl?id=1'),
        headers: {'Cookie': 'a=b'},
        client: c,
        tempDir: tmp,
        onProgress: (g, t) => progress.add(g),
      );
      expect(r.name, 'paket.zip');
      expect(r.file.readAsBytesSync(), [1, 2, 3, 4]);
      expect(seen!.headers['Cookie'], 'a=b');
      expect(progress.last, 4);
    });

    test('Webseite statt Datei: sprechender Fehler', () async {
      final c = MockClient.streaming((req, body) async => http.StreamedResponse(
        Stream.value([60]),
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      ));
      expect(
        () => BrowserDownload.fetch(Uri.parse('https://a.de/x.zip'), client: c, tempDir: tmp),
        throwsA(isA<BrowserDownloadException>().having((e) => e.message, 'message', contains('Anmeldung'))),
      );
    });

    test('403 wird als Anmeldeproblem gemeldet', () async {
      final c = MockClient.streaming((req, body) async => http.StreamedResponse(const Stream.empty(), 403));
      expect(
        () => BrowserDownload.fetch(Uri.parse('https://a.de/x.zip'), client: c, tempDir: tmp),
        throwsA(isA<BrowserDownloadException>().having((e) => e.message, 'message', contains('403'))),
      );
    });
  });
}
