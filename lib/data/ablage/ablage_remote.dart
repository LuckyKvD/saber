import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:saber/data/ablage/ablage_store.dart' show AblageException;
import 'package:saber/data/nextcloud/nextcloud_client_extension.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

class RemoteFile {
  const RemoteFile(this.name, this.size);
  final String name;
  final int size;
}

/// Der Server-Ordner der Ablage: flach, nur verschlüsselte, unveränderliche Dateien.
abstract class AblageRemote {
  /// Legt den Ordner an, falls er fehlt.
  Future<void> ensure();

  Future<List<RemoteFile>> list();

  Future<Uint8List> read(String name, int offset, int length);

  /// Lädt eine neue Datei hoch (nie überschreiben). [reader] liefert Bereiche der lokalen Datei.
  /// Große Dateien in Teilen mit Wiederaufnahme; fertig ist sie erst, wenn der Server sie zusammengesetzt hat.
  Future<void> upload(String name, int size, Future<Uint8List> Function(int offset, int length) reader, {void Function(int done, int total)? onProgress, bool Function()? cancelled});

  Future<void> delete(String name);
}

/// Nextcloud über WebDAV (eigener Unterordner `Feder-Ablage` im Dateibereich des Nutzers).
class NcRemote implements AblageRemote {
  NcRemote({this.folder = 'Feder-Ablage', this.chunkSize = 8 * 1024 * 1024, this.singleLimit = 16 * 1024 * 1024});
  final String folder;
  final int chunkSize;
  final int singleLimit;

  String? _uid;

  /// Nutzerkennung, einmal je Lauf; ohne Antwort nach 20 Sekunden gilt der Anmeldename.
  Future<String> _user() async {
    if (_uid != null) return _uid!;
    try {
      _uid = await NextcloudDav.davUserId().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      _uid = stows.username.value;
    }
    return _uid!;
  }

  Future<Uri> _file(String name) async => NextcloudDav.davUri('/remote.php/dav/files/${Uri.encodeComponent(await _user())}/$folder/$name');

  Future<http.Response> _send(String method, Uri url, {Map<String, String> headers = const {}, List<int>? body, Duration timeout = const Duration(seconds: 60)}) async {
    final why = NextcloudDav.notReadyReason();
    if (why != null) throw AblageException(why);
    final client = NextcloudClientExtension.newHttpClient();
    try {
      final r = http.Request(method, url)
        ..headers['Authorization'] = NextcloudDav.davAuthHeader
        ..headers.addAll(headers);
      if (body != null) r.bodyBytes = body;
      return await Future<http.Response>(() async => http.Response.fromStream(await client.send(r))).timeout(timeout);
    } on TimeoutException {
      throw AblageException('Der Server antwortet nicht (${url.path.split('/').where((e) => e.isNotEmpty).lastOrNull ?? 'Anfrage'}, nach ${timeout.inSeconds} Sekunden aufgegeben).');
    } finally {
      client.close();
    }
  }

  @override
  Future<void> ensure() async {
    NetPolicy.guard('Der Ablage-Abgleich');
    final uid = Uri.encodeComponent(await _user());
    final r = await _send('MKCOL', NextcloudDav.davUri('/remote.php/dav/files/$uid/$folder/'));
    // 201 angelegt, 405 gibt es schon
    if (r.statusCode != 201 && r.statusCode != 405) throw AblageException('Server-Ordner nicht anlegbar (Status ${r.statusCode}).');
  }

  @override
  Future<List<RemoteFile>> list() async {
    NetPolicy.guard('Der Ablage-Abgleich');
    final uid = Uri.encodeComponent(await _user());
    final r = await _send(
      'PROPFIND',
      NextcloudDav.davUri('/remote.php/dav/files/$uid/$folder/'),
      headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
      body: utf8.encode('<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>'),
    );
    if (r.statusCode != 207) throw AblageException('Server-Ordner nicht lesbar (Status ${r.statusCode}).');
    return parsePropfind(utf8.decode(r.bodyBytes, allowMalformed: true));
  }

  /// Liest die Antwort eines PROPFIND (Dateien mit Größe; Ordner und der Ordner selbst entfallen).
  static List<RemoteFile> parsePropfind(String xml) {
    final out = <RemoteFile>[];
    for (final m in RegExp(r'<(?:[A-Za-z0-9]+:)?response[ >].*?</(?:[A-Za-z0-9]+:)?response>', dotAll: true).allMatches(xml)) {
      final block = m.group(0)!;
      if (RegExp(r'<(?:[A-Za-z0-9]+:)?collection\s*/>').hasMatch(block)) continue;
      final href = RegExp(r'<(?:[A-Za-z0-9]+:)?href>(.*?)</(?:[A-Za-z0-9]+:)?href>', dotAll: true).firstMatch(block)?.group(1);
      final len = RegExp(r'<(?:[A-Za-z0-9]+:)?getcontentlength>(\d+)<').firstMatch(block)?.group(1);
      if (href == null || len == null) continue;
      final name = Uri.decodeComponent(href.trim()).split('/').where((e) => e.isNotEmpty).lastOrNull;
      if (name != null) out.add(RemoteFile(name, int.parse(len)));
    }
    return out;
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    NetPolicy.guard('Der Ablage-Abgleich', bytes: length);
    final r = await _send('GET', await _file(name), headers: {'Range': 'bytes=$offset-${offset + length - 1}'}, timeout: const Duration(minutes: 5));
    if (r.statusCode == 206) return r.bodyBytes;
    // Server ohne Bereichsabruf liefert alles (200): dann den Bereich herausschneiden
    if (r.statusCode == 200) {
      final b = r.bodyBytes;
      if (offset >= b.length) return Uint8List(0);
      return Uint8List.sublistView(b, offset, (offset + length) > b.length ? b.length : offset + length);
    }
    if (r.statusCode == 416) return Uint8List(0);
    throw AblageException('Download fehlgeschlagen (Status ${r.statusCode}).');
  }

  @override
  Future<void> upload(String name, int size, Future<Uint8List> Function(int offset, int length) reader, {void Function(int done, int total)? onProgress, bool Function()? cancelled}) async {
    final url = await _file(name);
    if (size <= singleLimit) {
      NetPolicy.guard('Der Ablage-Abgleich', bytes: size);
      final data = size == 0 ? Uint8List(0) : await reader(0, size);
      if (data.length != size) throw const AblageException('Lokale Datei kürzer als erwartet.');
      final r = await _send('PUT', url, headers: {'If-None-Match': '*', 'Content-Type': 'application/octet-stream'}, body: data, timeout: const Duration(minutes: 10));
      if (r.statusCode != 200 && r.statusCode != 201 && r.statusCode != 204) throw AblageException('Upload fehlgeschlagen (Status ${r.statusCode}).');
      onProgress?.call(size, size);
      return;
    }
    // Große Datei: Nextcloud-Teile-Upload. Feste Kennung je Datei und Größe → nach Abbruch wird fortgesetzt.
    final uid = Uri.encodeComponent(await _user());
    final up = 'feder-${name.split('.').first}-$size';
    final base = '/remote.php/dav/uploads/$uid/$up';
    final dest = {'Destination': url.toString(), 'OC-Total-Length': '$size'};
    var r = await _send('MKCOL', NextcloudDav.davUri(base), headers: dest);
    if (r.statusCode != 201 && r.statusCode != 405) throw AblageException('Teile-Upload nicht möglich (Status ${r.statusCode}).');
    final have = <int, int>{};
    if (r.statusCode == 405) {
      final l = await _send('PROPFIND', NextcloudDav.davUri('$base/'), headers: {'Depth': '1'});
      if (l.statusCode == 207) {
        for (final f in parsePropfind(utf8.decode(l.bodyBytes, allowMalformed: true))) {
          final n = int.tryParse(f.name);
          if (n != null) have[n] = f.size;
        }
      }
    }
    final chunks = (size + chunkSize - 1) ~/ chunkSize;
    for (var i = 0; i < chunks; i++) {
      if (cancelled?.call() ?? false) throw const AblageException('Abgebrochen.');
      final from = i * chunkSize;
      final len = (size - from) < chunkSize ? size - from : chunkSize;
      if (have[i + 1] == len) {
        onProgress?.call(from + len, size);
        continue;
      }
      NetPolicy.guard('Der Ablage-Abgleich', bytes: len);
      final part = await reader(from, len);
      if (part.length != len) throw const AblageException('Lokale Datei kürzer als erwartet.');
      r = await _send('PUT', NextcloudDav.davUri('$base/${(i + 1).toString().padLeft(5, '0')}'), headers: {...dest, 'Content-Type': 'application/octet-stream'}, body: part, timeout: const Duration(minutes: 10));
      if (r.statusCode != 200 && r.statusCode != 201 && r.statusCode != 204) throw AblageException('Teil ${i + 1} von $chunks fehlgeschlagen (Status ${r.statusCode}).');
      onProgress?.call(from + len, size);
    }
    r = await _send('MOVE', NextcloudDav.davUri('$base/.file'), headers: {...dest, 'Overwrite': 'F'});
    if (r.statusCode != 200 && r.statusCode != 201 && r.statusCode != 204) throw AblageException('Zusammensetzen auf dem Server fehlgeschlagen (Status ${r.statusCode}).');
  }

  @override
  Future<void> delete(String name) async {
    NetPolicy.guard('Der Ablage-Abgleich');
    final r = await _send('DELETE', await _file(name));
    if (r.statusCode != 204 && r.statusCode != 200 && r.statusCode != 404) throw AblageException('Löschen auf dem Server fehlgeschlagen (Status ${r.statusCode}).');
  }
}
