import 'dart:convert';

import 'package:saber/data/nextcloud/nextcloud_client_extension.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Tresor und die Version (ETag), die gelesen wurde.
class VaultSnapshot {
  const VaultSnapshot(this.vault, this.etag);
  final Map<String, dynamic> vault;

  /// Kennung des gelesenen Stands; ohne sie lässt sich nicht atomar schreiben.
  final String? etag;
}

/// Ein anderes Gerät hat den Tresor geändert, seit er gelesen wurde.
class VaultConflictException implements Exception {
  const VaultConflictException();
  @override
  String toString() => 'Der Tresor wurde inzwischen auf einem anderen Gerät geändert. Nichts wurde überschrieben.';
}

/// Ablage des Tresors (`feder-vault.json`) mit atomarem Schreiben.
abstract class VaultStore {
  /// `null`, wenn es keinen Tresor gibt.
  Future<VaultSnapshot?> read();

  /// Schreibt nur, wenn der Tresor noch den Stand [etag] hat, sonst [VaultConflictException].
  Future<void> writeIfMatch(Map<String, dynamic> vault, String etag);
}

/// Vereinheitlicht eine ETag für `If-Match`: ohne `W/`, ohne Anführungszeichen-Entitäten, ohne `-gzip`-Zusatz,
/// den Webserver beim Ausliefern anhängen können; wieder in Anführungszeichen.
String normalizeEtag(String raw) {
  var e = raw.trim().replaceAll('&quot;', '"');
  if (e.startsWith('W/')) e = e.substring(2);
  e = e.replaceAll('"', '');
  if (e.endsWith('-gzip')) e = e.substring(0, e.length - 5);
  if (e.endsWith('-br')) e = e.substring(0, e.length - 3);
  return '"$e"';
}

/// Liest `getetag` aus einer PROPFIND-Antwort (beliebiges Namensraum-Präfix), `null` wenn nicht vorhanden.
String? etagFromPropfind(String xml) {
  final m = RegExp(r'<[^>]*getetag[^>]*>([^<]+)<', caseSensitive: false).firstMatch(xml);
  final v = m?.group(1)?.trim();
  return v == null || v.isEmpty ? null : normalizeEtag(v);
}

/// Tresor in der Nextcloud (`Feder/feder-vault.json`), `If-Match` mit der ETag des gelesenen Stands.
class NextcloudVaultStore implements VaultStore {
  Future<Uri> _url() async {
    final user = Uri.encodeComponent(await NextcloudDav.davUserId());
    return NextcloudDav.davUri(
      '/remote.php/dav/files/$user/${NextcloudClientExtension.appRootDirectoryPrefix}/${NextcloudClientExtension.vaultFileName}',
    );
  }

  @override
  Future<VaultSnapshot?> read() async {
    final r = await NextcloudDav.davSend('GET', await _url());
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw StateError('Tresor nicht lesbar (Status ${r.statusCode}).');
    final vault = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return VaultSnapshot(vault, await _etag() ?? (r.headers['etag'] == null ? null : normalizeEtag(r.headers['etag']!)));
  }

  /// Die ETag, wie der Server sie beim Schreiben erwartet (PROPFIND liefert sie ohne Auslieferungs-Zusätze).
  Future<String?> _etag() async {
    final r = await NextcloudDav.davSend(
      'PROPFIND',
      await _url(),
      headers: {'Depth': '0', 'Content-Type': 'application/xml'},
      body: '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>',
    );
    if (r.statusCode != 207) return null;
    return etagFromPropfind(utf8.decode(r.bodyBytes));
  }

  @override
  Future<void> writeIfMatch(Map<String, dynamic> vault, String etag) async {
    final r = await NextcloudDav.davSend(
      'PUT',
      await _url(),
      headers: {'If-Match': normalizeEtag(etag), 'Content-Type': 'application/json'},
      body: jsonEncode(vault),
    );
    if (r.statusCode == 412) {
      // Echter Konflikt nur, wenn der Tresor jetzt wirklich eine andere ETag hat; sonst war es ein Formatproblem.
      final now = await _etag();
      if (now != null && now != normalizeEtag(etag)) throw const VaultConflictException();
      throw StateError('Der Server lehnt die Versionskennung ab (Status 412), obwohl der Tresor unverändert ist.');
    }
    if (r.statusCode != 200 && r.statusCode != 201 && r.statusCode != 204) {
      throw StateError('Tresor nicht gespeichert (Status ${r.statusCode}).');
    }
  }
}
