
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/pptx/pres_links.dart';

/// Quellen aus der Ablage.
class AppPresSources implements PresSources {
  const AppPresSources();

  @override
  Future<List<PresLink>> list({required bool sheet}) async {
    final out = <PresLink>[];
    try {
      final store = await AblageService.open();
      final kind = sheet ? FederKind.sheet : FederKind.doc;
      for (final d in (await store.scan(cloudOnlyOk: true)).docs) {
        if (d.deleted != 0 || d.conflictCopy || FederKind.ofName(d.name) != kind) continue;
        out.add(PresLink(sheet: sheet, source: 'ablage:${d.id}', name: d.name.substring(0, d.name.length - kind.extension.length), folder: d.folder));
      }
    } on Object {
      // Ablage nicht verfügbar: dann gibt es nichts zur Auswahl.
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  @override
  Future<String?> read(PresLink link) async {
    if (!link.source.startsWith('ablage:')) return null;
    final id = link.source.substring('ablage:'.length);
    final store = await AblageService.open();
    final scan = await store.scan(cloudOnlyOk: true);
    final doc = scan.docs.where((d) => d.id == id && d.deleted == 0 && !d.conflictCopy).firstOrNull;
    if (doc == null) return null;
    // Nur in der Cloud liegende Quellen werden nicht von selbst geladen.
    if (!scan.isLocal(doc)) return null;
    return FederPack.text(await store.readAll(doc));
  }
}
