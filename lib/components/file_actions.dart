import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/presentations.dart';
import 'package:saber/components/folder_list.dart';
import 'package:saber/components/open_docs_bar.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/ablage_feder_ui.dart';

/// „Neu …“ aus dem Menüband: legt die Datei in der Ablage an und wechselt dorthin.
Future<void> newEditorFile(BuildContext context, {required bool sheet, required String path, bool pres = false}) async {
  var name = pres ? 'Neue Präsentation' : (sheet ? 'Neue Tabelle' : 'Neues Dokument');
  final ok = await showDialog<bool>(
    useRootNavigator: false,
    context: context,
    builder: (x) => AlertDialog(
      title: Text(name),
      content: TextFormField(
        key: const Key('new-file-name'),
        initialValue: name,
        autofocus: true,
        contextMenuBuilder: federContextMenu,
        onChanged: (v) => name = v,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Anlegen')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final folder = OpenDocs.files.where((f) => f.path == path && f.sheet == sheet && f.pres == pres).firstOrNull?.folder;
  try {
    final doc = await AblageDrop.add(
      pres ? FederKind.pres : (sheet ? FederKind.sheet : FederKind.doc),
      folder ?? (pres ? Presentations.rootName : (sheet ? 'Tabellen' : 'Dokumente')),
      name,
      pres ? PresCodec.encode(PresCodec.blank()) : (sheet ? Workbook().toJsonString() : FederDoc().toJsonString()),
    );
    if (!context.mounted) return;
    switchEditor(context, (c) => openAblageFile(c, doc), cover: true);
  } on Object catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Nicht angelegt: $e')));
  }
}

/// „Öffnen“ aus dem Menüband: Dateien derselben Art aus der Ablage zur Auswahl.
Future<void> openEditorFile(BuildContext context, {required bool sheet, bool pres = false}) async {
  try {
    final all = await AblageDrop.list(pres ? FederKind.pres : (sheet ? FederKind.sheet : FederKind.doc));
    if (!context.mounted) return;
    final doc = await pickInFolders<AblageDoc>(
      context,
      title: pres ? 'Präsentation öffnen' : (sheet ? 'Tabelle öffnen' : 'Dokument öffnen'),
      items: all,
      folder: (d) => d.folder,
      label: AblageDrop.label,
      icon: (_) => pres ? Icons.slideshow : (sheet ? Icons.table_chart_outlined : Icons.description_outlined),
    );
    if (doc == null || !context.mounted) return;
    switchEditor(context, (c) => openAblageFile(c, doc), cover: true);
  } on Object catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Ablage nicht lesbar: $e')));
  }
}
