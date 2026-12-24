import 'dart:convert';

import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/prefs.dart';

/// Unterordner der Ablage für Dinge, die Feder selbst anlegt.
abstract class AblageFolders {
  static const tapes = 'Tippstreifen';
  static const news = 'News';
  static const mails = 'Mails';
  static const attachments = 'Anhänge';
}

/// Neue Feder-Dateien direkt in der Ablage anlegen (und vorhandene ergänzen).
abstract class AblageDrop {
  static Future<(AblageStore, List<AblageDoc>)> _scan() async {
    final store = await AblageService.open();
    return (store, (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs);
  }

  /// Legt [name] (ohne Endung) in [folder] ab; der Ordner entsteht dabei.
  static Future<AblageDoc> add(FederKind kind, String folder, String name, String content) async {
    final (store, docs) = await _scan();
    final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').trim();
    final r = await AblageFeder.put(
      store,
      name: '${clean.isEmpty ? 'Ohne Namen' : clean}${kind.extension}',
      bytes: utf8.encode(content),
      folder: folder,
      existing: docs,
    );
    AblageAuto.requestSoon();
    return r.native;
  }

  /// Alle Dateien der Art [kind], wahlweise nur in [folder] (mit Unterordnern).
  static Future<List<AblageDoc>> list(FederKind kind, {String? folder}) async {
    final (_, docs) = await _scan();
    return [
      for (final d in docs)
        if (d.deleted == 0 && !d.conflictCopy && FederKind.ofName(d.name) == kind && (folder == null || d.folder == folder || d.folder.startsWith('$folder/'))) d,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Ändert den Inhalt einer vorhandenen Datei als neue Fassung (die alte bleibt erhalten).
  static Future<AblageDoc> update(String id, String Function(String content) change) async {
    final (store, docs) = await _scan();
    final doc = docs.where((d) => d.id == id && d.deleted == 0 && !d.conflictCopy).firstOrNull;
    if (doc == null) throw const AblageException('Die Datei ist nicht mehr in der Ablage.');
    if (docs.any((d) => d.id == id && d.conflictCopy)) throw const AblageException('Zu dieser Datei gibt es zwei Fassungen. Bitte zuerst in der Ablage den Konflikt lösen.');
    final next = change(FederPack.text(await store.readAll(doc)));
    final saved = await store.replaceContent(doc, BytesSource(utf8.encode(next)), modified: DateTime.now().millisecondsSinceEpoch);
    AblageAuto.requestSoon();
    return saved;
  }

  /// `Name` ohne Endung.
  static String label(AblageDoc d) {
    final ext = FederKind.ofName(d.name)?.extension ?? '';
    return d.name.substring(0, d.name.length - ext.length);
  }
}
