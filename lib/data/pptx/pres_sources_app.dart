import 'dart:convert';

import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/sheets.dart';

/// Quellen aus den Bereichen „Dokumente“ und „Tabellen“ und aus der Ablage.
class AppPresSources implements PresSources {
  const AppPresSources();

  @override
  Future<List<PresLink>> list({required bool sheet}) async {
    final out = <PresLink>[];
    void walk(String dir, int depth) {
      final (folders, names) = sheet
          ? (Sheets.list(dir).folders, Sheets.list(dir).files)
          : (Documents.list(dir).folders, Documents.list(dir).docs);
      for (final n in names) {
        out.add(PresLink(sheet: sheet, source: 'file:$dir/$n', name: n));
      }
      if (depth < 6) {
        for (final f in folders) {
          walk('$dir/$f', depth + 1);
        }
      }
    }

    walk(sheet ? Sheets.root : Documents.root, 0);
    try {
      final store = await AblageService.open();
      final kind = sheet ? FederKind.sheet : FederKind.doc;
      for (final d in (await store.scan(cloudOnlyOk: true)).docs) {
        if (d.deleted != 0 || d.conflictCopy || FederKind.ofName(d.name) != kind) continue;
        out.add(PresLink(sheet: sheet, source: 'ablage:${d.id}', name: d.name.substring(0, d.name.length - kind.extension.length)));
      }
    } on Object {
      // Ablage nicht verfügbar: dann nur die lokalen Bereiche.
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  @override
  Future<String?> read(PresLink link) async {
    if (link.source.startsWith('file:')) {
      final path = '${link.source.substring(5)}${link.sheet ? Sheets.extension : Documents.extension}';
      if (!FileManager.doesFileExist(path)) return null;
      final bytes = await FileManager.readBytes(FileManager.getFile(path));
      return bytes.isEmpty ? null : utf8.decode(bytes);
    }
    final id = link.source.substring('ablage:'.length);
    final store = await AblageService.open();
    final scan = await store.scan(cloudOnlyOk: true);
    final doc = scan.docs.where((d) => d.id == id && d.deleted == 0 && !d.conflictCopy).firstOrNull;
    if (doc == null) return null;
    // Nur in der Cloud liegende Quellen werden nicht von selbst geladen.
    if (!scan.isLocal(doc)) return null;
    return utf8.decode(await store.readAll(doc));
  }
}
