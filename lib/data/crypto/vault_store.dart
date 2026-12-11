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
    return VaultSnapshot(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>, r.headers['etag']);
  }

  @override
  Future<void> writeIfMatch(Map<String, dynamic> vault, String etag) async {
    final r = await NextcloudDav.davSend(
      'PUT',
      await _url(),
      headers: {'If-Match': etag, 'Content-Type': 'application/json'},
      body: jsonEncode(vault),
    );
    if (r.statusCode == 412) throw const VaultConflictException();
    if (r.statusCode != 200 && r.statusCode != 201 && r.statusCode != 204) {
      throw StateError('Tresor nicht gespeichert (Status ${r.statusCode}).');
    }
  }
}
