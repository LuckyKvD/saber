import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/news/news_to_doc.dart';
import 'package:saber/pages/ablage_feder_ui.dart';

/// Artikeltexte landen in der Ablage, neue Dokumente im Ordner „News“.
class AblageDocSink implements NewsDocSink {
  @override
  Future<List<({String id, String label})>> listDocs() async => [
    for (final d in await AblageDrop.list(FederKind.doc))
      (id: d.id, label: d.folder.isEmpty ? AblageDrop.label(d) : '${d.folder}/${AblageDrop.label(d)}'),
  ];

  @override
  Future<void> append(String id, List<dynamic> delta) => AblageDrop.update(id, (old) {
    final doc = FederDoc.fromJsonString(old);
    doc.delta = appendDelta(doc.delta, delta);
    return doc.toJsonString();
  });

  @override
  Future<String> create(String name, List<dynamic> delta) async =>
      (await AblageDrop.add(FederKind.doc, AblageFolders.news, name, FederDoc(delta: delta).toJsonString())).id;

  @override
  Future<void> open(BuildContext context, String id) async {
    final d = (await AblageDrop.list(FederKind.doc)).where((x) => x.id == id).firstOrNull;
    if (d != null && context.mounted) await openAblageFile(context, d);
  }
}
