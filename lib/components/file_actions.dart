import 'package:material_ui/material_ui.dart';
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
Future<void> newEditorFile(BuildContext context, {required bool sheet, required String path}) async {
  var name = sheet ? 'Neue Tabelle' : 'Neues Dokument';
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
  final folder = OpenDocs.files.where((f) => f.path == path && f.sheet == sheet).firstOrNull?.folder;
  try {
    final doc = await AblageDrop.add(
      sheet ? FederKind.sheet : FederKind.doc,
      folder ?? (sheet ? 'Tabellen' : 'Dokumente'),
      name,
      sheet ? Workbook().toJsonString() : FederDoc().toJsonString(),
    );
    if (!context.mounted) return;
    switchEditor(context, (c) => openAblageFile(c, doc));
  } on Object catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Nicht angelegt: $e')));
  }
}

/// „Öffnen“ aus dem Menüband: Dokumente bzw. Tabellen der Ablage zur Auswahl.
Future<void> openEditorFile(BuildContext context, {required bool sheet}) async {
  try {
    final all = await AblageDrop.list(sheet ? FederKind.sheet : FederKind.doc);
    if (!context.mounted) return;
    final doc = await showDialog<AblageDoc>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SimpleDialog(
        title: Text(sheet ? 'Tabelle öffnen' : 'Dokument öffnen'),
        children: [
          if (all.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Die Ablage enthält noch keine.')),
          for (final d in all)
            ListTile(
              dense: true,
              title: Text(d.name),
              subtitle: d.folder.isEmpty ? null : Text(d.folder),
              onTap: () => Navigator.pop(x, d),
            ),
        ],
      ),
    );
    if (doc == null || !context.mounted) return;
    switchEditor(context, (c) => openAblageFile(c, doc));
  } on Object catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Ablage nicht lesbar: $e')));
  }
}
