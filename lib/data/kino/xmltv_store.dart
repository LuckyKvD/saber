import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/kino/xmltv.dart';
import 'package:saber/data/net/net_policy.dart';

/// Fehler mit einem Text für die Oberfläche (ohne Adressen).
class XmltvException implements Exception {
  XmltvException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Quelle, Senderwahl und geladene Programmdateien. Alles bleibt in diesem Gerät.
class XmltvStore {
  XmltvStore({this.directory, this.client});

  static XmltvStore instance = XmltvStore();

  /// Für Tests.
  final Directory? directory;
  final http.Client? client;

  static const maxBytes = 120 * 1024 * 1024;
  static const staleAfter = Duration(hours: 12);
  static const days = 7;

  /// Vom Nutzer eingetragene Adressen; in der App ist keine hinterlegt.
  List<String> addresses = [];
  Set<String> chosen = {};
  DateTime? updated;

  Future<Directory> _dir() async {
    final d = directory ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'programm'));
    await d.create(recursive: true);
    return d;
  }

  Future<void> load() async {
    final f = File(p.join((await _dir()).path, 'einstellungen.json'));
    if (!f.existsSync()) return;
    try {
      final j = jsonDecode(await f.readAsString()) as Map;
      addresses = [for (final a in (j['addresses'] as List? ?? [])) '$a'];
      chosen = {for (final a in (j['channels'] as List? ?? [])) '$a'};
      updated = DateTime.tryParse('${j['updated']}');
    } on Object {
      // Kaputte Einstellungen: neu eintragen.
    }
  }

  Future<void> save() async {
    final f = File(p.join((await _dir()).path, 'einstellungen.json'));
    await f.writeAsString(jsonEncode({'addresses': addresses, 'channels': chosen.toList(), 'updated': updated?.toIso8601String()}), flush: true);
  }

  Future<List<File>> files() async {
    final l = [
      await for (final e in (await _dir()).list())
        if (e is File && p.basename(e.path).startsWith('datei-') && !e.path.endsWith('.tmp')) e,
    ];
    return l..sort((a, b) => a.path.compareTo(b.path));
  }

  bool stale(DateTime now) => addresses.isNotEmpty && (updated == null || now.difference(updated!) > staleAfter);

  static List<String> parseAddresses(String text) => [
    for (final line in text.split(RegExp(r'\s+')))
      if (line.startsWith('https://') && Uri.tryParse(line)?.host.isNotEmpty == true) line,
  ];

  Future<void> _clear() async {
    for (final f in await files()) {
      await f.delete();
    }
  }

  /// Lädt alle Adressen neu; erst wenn alles da ist, ersetzt es den alten Stand.
  Future<void> refresh({DateTime? now}) async {
    if (addresses.isEmpty) return;
    final blocked = await NetPolicy.gate('Das Programm');
    if (blocked != null) throw XmltvException(blocked);
    final dir = await _dir();
    final c = client ?? http.Client();
    final parts = <File>[];
    try {
      for (final (i, address) in addresses.indexed) {
        final res = await c.send(http.Request('GET', Uri.parse(address))).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) throw XmltvException('Adresse ${i + 1}: der Server antwortet mit ${res.statusCode}.');
        final tmp = File(p.join(dir.path, 'datei-$i.tmp'));
        parts.add(tmp);
        final out = tmp.openWrite();
        var size = 0;
        try {
          await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
            size += chunk.length;
            if (size > maxBytes) throw XmltvException('Adresse ${i + 1}: die Datei ist zu groß.');
            out.add(chunk);
          }
        } finally {
          await out.close();
        }
      }
      await _clear();
      for (final (i, tmp) in parts.indexed) {
        await tmp.rename(p.join(dir.path, 'datei-$i'));
      }
      updated = now ?? DateTime.now();
      await save();
    } on XmltvException {
      rethrow;
    } on Object {
      throw XmltvException('Das Programm konnte nicht geladen werden.');
    } finally {
      for (final t in parts) {
        if (t.existsSync()) t.deleteSync();
      }
      if (client == null) c.close();
    }
  }

  /// Eine selbst gewählte Datei übernehmen; die Adressen fallen dann weg.
  Future<void> importFile(File source, {DateTime? now}) async {
    if (await source.length() > maxBytes) throw XmltvException('Die Datei ist zu groß.');
    await _clear();
    await source.copy(p.join((await _dir()).path, 'datei-0'));
    addresses = [];
    updated = now ?? DateTime.now();
    await save();
  }

  /// Programm ab gestern Abend für die nächsten Tage.
  Future<TvProgram> program({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final list = await files();
    if (list.isEmpty) return const TvProgram();
    try {
      return await Xmltv.parseInBackground(
        [for (final f in list) f.path],
        chosen: chosen,
        from: t.subtract(const Duration(hours: 3)),
        to: DateTime(t.year, t.month, t.day + days),
      );
    } on Object {
      throw XmltvException('Die Programmdatei ist nicht lesbar (erwartet wird XMLTV, auch gepackt als .gz).');
    }
  }
}
