import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/nextcloud/propfind_stream.dart';

String entry(int i) =>
    '<d:response><d:href>/remote.php/dav/files/u/Feder/f$i.bin</d:href>'
    '<d:propstat><d:prop><d:getlastmodified>Fri, 01 Jan 2027 10:00:00 GMT</d:getlastmodified>'
    '<d:getcontentlength>$i</d:getcontentlength></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';

String listing(int n) =>
    '<?xml version="1.0"?>\n<d:multistatus xmlns:d="DAV:" xmlns:s="http://sabredav.org/ns">'
    '${List.generate(n, entry).join()}</d:multistatus>\n';

Stream<String> pieces(String s, int size) => Stream.fromIterable([
  for (var i = 0; i < s.length; i += size) s.substring(i, i + size > s.length ? s.length : i + size),
]);

void main() {
  test('Zerstückelte Antwort ergibt alle Einträge mit Größe und Zeit', () async {
    final files = await readFileList(pieces(listing(503), 37), batch: 50);
    expect(files.length, 503);
    expect(files.first.path.path, 'Feder/f0.bin');
    expect(files.last.size, 502);
    expect(files.last.lastModified!.toUtc().hour, 10);
  });

  test('Leerer Ordner', () async {
    expect(await readFileList(pieces(listing(0), 10)), isEmpty);
  });

  test('Abgeschnittene Antwort gilt nicht als Liste', () async {
    final full = listing(20);
    await expectLater(
      readFileList(pieces(full.substring(0, full.length - 40), 64)),
      throwsFormatException,
    );
  });
}
