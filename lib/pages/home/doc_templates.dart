import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';

/// Verwaltung der Dokument-Vorlagen: neues Dokument daraus anlegen,
/// Vorlage bearbeiten, umbenennen, löschen. Die Vorlagen liegen verschlüsselt
/// im Dokumentenbereich (Ordner „Vorlagen“) und werden synchronisiert und
/// gesichert wie alle anderen Dokumente.
class DocTemplatesPage extends StatefulWidget {
  const new({super.key, required this.targetFolder});

  /// Ordner der Ablage, in dem neue Dokumente angelegt werden.
  final String targetFolder;

  @override
  State<DocTemplatesPage> createState() => _DocTemplatesPageState();
}

class _DocTemplatesPageState extends State<DocTemplatesPage> {
  var names = <String>[];
  StreamSubscription<FileOperation>? _sub;

  @override
  void initState() {
    super.initState();
    _reload();
    _sub = FileManager.fileWriteStream.stream.listen((_) => _reload());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _reload() {
    final l = Documents.list(Documents.templatesDir);
    if (mounted) setState(() => names = l.docs);
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _askText(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(controller.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _use(String name) async {
    final docName = await _askText('Name des neuen Dokuments', name);
    if (docName == null || docName.isEmpty) return;
    if (FileManager.validateFilename(docName) != null) {
      _snack('Der Name enthält ungültige Zeichen.');
      return;
    }
    final tpl = await Documents.load('${Documents.templatesDir}/$name');
    try {
      final doc = await AblageDrop.add(FederKind.doc, widget.targetFolder, docName, tpl.instantiate().toJsonString());
      if (!mounted) return;
      await openAblageFile(context, doc);
    } on Object catch (e) {
      if (mounted) _snack('Nicht angelegt: $e');
    }
  }

  Future<void> _menu(String name) async {
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(name, style: Theme.of(c).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.edit_document),
              title: const Text('Vorlage bearbeiten'),
              onTap: () => Navigator.of(c).pop('edit'),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Umbenennen'),
              onTap: () => Navigator.of(c).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever),
              title: const Text('Löschen'),
              onTap: () => Navigator.of(c).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final path = '${Documents.templatesDir}/$name';
    switch (choice) {
      case 'edit':
        await context.push(RoutePaths.docPath(path));
      case 'rename':
        final n = await _askText('Umbenennen', name);
        if (n == null || n.isEmpty || n == name) return;
        if (FileManager.validateFilename(n) != null) {
          _snack('Der Name enthält ungültige Zeichen.');
          return;
        }
        await Documents.move(path, '${Documents.templatesDir}/$n');
      case 'delete':
        final ok = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Vorlage löschen?'),
            content: Text('„$name“ wird gelöscht. Bereits angelegte Dokumente bleiben unverändert.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
              TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Löschen')),
            ],
          ),
        );
        if (ok == true) await Documents.delete(path);
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vorlagen')),
      body: names.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Noch keine Vorlagen.\n\nÖffne ein Dokument und wähle oben im Menü '
                  '„Mehr“ den Punkt „Als Vorlage speichern“. Ränder, Kopf- und '
                  'Fußzeilen, Bilder und Text werden übernommen. {Datum} im Text '
                  'wird beim Anlegen durch das heutige Datum ersetzt.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                for (final n in names)
                  ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: Text(n),
                    subtitle: const Text('Antippen: neues Dokument daraus anlegen'),
                    trailing: IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(n)),
                    onTap: () => _use(n),
                    onLongPress: () => _menu(n),
                  ),
              ],
            ),
    );
  }
}
