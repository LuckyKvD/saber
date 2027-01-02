import 'package:nextcloud/webdav.dart';
import 'package:xml/xml.dart';

/// Feder: Liest eine WebDAV-Dateiliste häppchenweise. Das Paket `nextcloud` sammelt erst die
/// ganze Antwort und baut daraus einen einzigen XML-Baum; bei zehntausenden Dateien reicht dafür
/// der Arbeitsspeicher kleiner Tablets nicht. Hier wird je [batch] Einträge ein kleiner Baum
/// gebaut und sofort in [WebDavFile]s umgewandelt.
///
/// Wirft eine [FormatException], wenn die Antwort nicht vollständig ist: Eine abgeschnittene
/// Liste darf nie als ganze gelten.
Future<List<WebDavFile>> readFileList(Stream<String> xml, {int batch = 200, void Function(int)? onCount}) async {
  final rootStart = RegExp(r'<(?:([A-Za-z_][\w.-]*):)?multistatus\b[^>]*>');
  final files = <WebDavFile>[];
  final pending = StringBuffer();
  var count = 0;
  var rest = '';
  String? root;
  var endTag = '';
  var rootEnd = '';

  void flush() {
    if (count == 0) return;
    final document = XmlDocument.parse('$root$pending$rootEnd');
    files.addAll(WebDavMultistatus.fromXmlElement(document.rootElement).toWebDavFiles());
    pending.clear();
    count = 0;
    onCount?.call(files.length);
  }

  await for (final part in xml) {
    rest += part;
    if (root == null) {
      final match = rootStart.firstMatch(rest);
      if (match == null) continue;
      final prefix = match.group(1) == null ? '' : '${match.group(1)}:';
      root = match.group(0);
      endTag = '</${prefix}response>';
      rootEnd = '</${prefix}multistatus>';
      rest = rest.substring(match.end);
    }
    var start = 0;
    for (var i = rest.indexOf(endTag, start); i >= 0; i = rest.indexOf(endTag, start)) {
      pending.write(rest.substring(start, i + endTag.length));
      start = i + endTag.length;
      if (++count >= batch) flush();
    }
    if (start > 0) rest = rest.substring(start);
  }

  final complete = root != null && (rest.trim() == rootEnd || root.endsWith('/>'));
  if (!complete) throw const FormatException('Dateiliste des Servers ist unvollständig');
  flush();
  return files;
}
