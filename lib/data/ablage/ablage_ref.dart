
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';

/// Verweis auf ein Feder-Dokument oder eine -Tabelle in der Ablage:
/// `ablage:<Kennung>/<Dateiname>`. Der Name dient nur der Anzeige.
abstract class AblageRef {
  static const prefix = 'ablage:';

  static bool isRef(String s) => s.startsWith(prefix);

  static String of(AblageDoc d) => '$prefix${d.id}/${d.name}';

  static String id(String ref) {
    final rest = ref.substring(prefix.length);
    final slash = rest.indexOf('/');
    return slash < 0 ? rest : rest.substring(0, slash);
  }

  static String title(String ref) {
    final name = ref.substring(ref.lastIndexOf('/') + 1);
    final kind = FederKind.ofName(name);
    return kind == null ? name : name.substring(0, name.length - kind.extension.length);
  }

  /// Alle Dokumente bzw. Tabellen der Ablage, nach Name sortiert.
  static Future<List<AblageDoc>> list(FederKind kind) async {
    try {
      final store = await AblageService.open();
      return [
        for (final d in (await store.scan(cloudOnlyOk: true)).docs)
          if (d.deleted == 0 && !d.conflictCopy && FederKind.ofName(d.name) == kind) d,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } on Object {
      return const [];
    }
  }

  static Future<AblageDoc?> find(String ref) async {
    final store = await AblageService.open();
    final docId = id(ref);
    return (await store.scan(cloudOnlyOk: true)).docs.where((d) => d.id == docId && d.deleted == 0 && !d.conflictCopy).firstOrNull;
  }

  /// Inhalt als Text oder null, wenn die Datei fehlt oder nur in der Cloud liegt.
  static Future<String?> read(String ref) async {
    if (!isRef(ref)) return null;
    final store = await AblageService.open();
    final scan = await store.scan(cloudOnlyOk: true);
    final docId = id(ref);
    final doc = scan.docs.where((d) => d.id == docId && d.deleted == 0 && !d.conflictCopy).firstOrNull;
    if (doc == null || !scan.isLocal(doc)) return null;
    return FederPack.text(await store.readAll(doc));
  }
}
