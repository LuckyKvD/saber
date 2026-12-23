import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/pages/home/doc_templates.dart';

/// Feder-Dokumente: Liste der Textdokumente mit Ordnern.
class DocumentsPage extends StatefulWidget {
  const new({super.key});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  String dir = Documents.root;
  var folders = <String>[];
  var docs = <String>[];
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
    final l = Documents.list(dir);
    if (!mounted) return;
    setState(() {
      // Der Vorlagen-Ordner hat eine eigene Verwaltung.
      folders = [
        for (final f in l.folders)
          if (dir != Documents.root || f != Documents.templatesName) f,
      ];
      docs = l.docs;
    });
  }

  void _snack(String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _askText(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Fragt bei vorhandenen Vorlagen, ob leer oder aus einer Vorlage.
  Future<void> _newDocChooser() async {
    final templates = Documents.list(Documents.templatesDir).docs;
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Neues Dokument')),
              ListTile(
                key: const Key('new-doc-empty'),
                leading: const Icon(Icons.note_add),
                title: const Text('Leeres Dokument'),
                onTap: () => Navigator.of(c).pop(''),
              ),
              ListTile(
                key: const Key('new-doc-docx'),
                leading: const Icon(Icons.upload_file),
                title: const Text('Word-Datei (.docx) importieren'),
                onTap: () => Navigator.of(c).pop('\u0000docx'),
              ),
              ListTile(
                key: const Key('new-doc-odt'),
                leading: const Icon(Icons.upload_file),
                title: const Text('OpenDocument-Datei (.odt) importieren'),
                onTap: () => Navigator.of(c).pop('\u0000odt'),
              ),
              for (final t in templates)
                ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: Text('Aus Vorlage: $t'),
                  onTap: () => Navigator.of(c).pop(t),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == '\u0000docx') return _importDocx();
    if (choice == '\u0000odt') return _importDocx(odt: true);
    if (choice.isEmpty) return _newDoc();
    await _newDoc(template: choice);
  }

  Future<void> _newDoc({String? template}) async {
    final name = await _askText('Name des Dokuments', template ?? 'Neues Dokument');
    if (name == null || name.isEmpty) return;
    if (FileManager.validateFilename(name) != null) {
      _snack('Der Name enthält ungültige Zeichen.');
      return;
    }
    final path = Documents.uniquePath(dir, name);
    final tpl = template == null
        ? FederDoc()
        : (await Documents.load('${Documents.templatesDir}/$template')).instantiate();
    await Documents.save(path, tpl);
    if (!mounted) return;
    await context.push(RoutePaths.docPath(path));
    _reload();
  }

  static DocxImportResult _fromOdt(Uint8List bytes) {
    final r = OdtImport.parse(bytes);
    return DocxImportResult(r.doc, r.notes);
  }

  /// Word-Datei (.docx) oder OpenDocument-Datei (.odt) als neues Feder-Dokument einlesen.
  Future<void> _importDocx({bool odt = false}) async {
    try {
      final ext = odt ? 'odt' : 'docx';
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: [ext]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final result = odt ? _fromOdt(bytes) : DocxImport.parse(bytes);
      var base = file.name;
      if (base.toLowerCase().endsWith('.$ext')) base = base.substring(0, base.length - ext.length - 1);
      if (!mounted) return;
      final name = await _askText('Name des Dokuments', base);
      if (name == null || name.isEmpty) return;
      if (FileManager.validateFilename(name) != null) {
        _snack('Der Name enthält ungültige Zeichen.');
        return;
      }
      final path = Documents.uniquePath(dir, name);
      await Documents.save(path, result.doc);
      if (!mounted) return;
      if (result.notes.isNotEmpty) {
        await showDialog<void>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Import abgeschlossen'),
            content: Text('Nicht alles ließ sich übernehmen:\n\n${result.notes.map((n) => '• $n').join('\n')}'),
            actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK'))],
          ),
        );
        if (!mounted) return;
      }
      await context.push(RoutePaths.docPath(path));
      _reload();
    } on DocxImportException catch (e) {
      _snack(e.message);
    } on OdfException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Der Import ist fehlgeschlagen: $e');
    }
  }

  Future<void> _newFolder() async {
    final name = await _askText('Name des Ordners', '');
    if (name == null || name.isEmpty) return;
    if (FileManager.validateFilename(name) != null) {
      _snack('Der Name enthält ungültige Zeichen.');
      return;
    }
    await FileManager.createFolder('$dir/$name');
    _reload();
  }

  /// Zielordner wählen (Ordner antippen = hinein, dann „Hierher verschieben“).
  Future<String?> _pickFolder() {
    var cur = Documents.root;
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final inner = Documents.list(cur).folders;
          return AlertDialog(
            title: Text(
              cur == Documents.root ? 'Dokumente' : cur.substring(Documents.root.length + 1),
            ),
            content: SizedBox(
              width: 360,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (cur != Documents.root)
                    ListTile(
                      leading: const Icon(Icons.arrow_upward),
                      title: const Text('Eine Ebene höher'),
                      onTap: () => set(() => cur = cur.substring(0, cur.lastIndexOf('/'))),
                    ),
                  for (final f in inner)
                    ListTile(
                      leading: const Icon(Icons.folder),
                      title: Text(f),
                      onTap: () => set(() => cur = '$cur/$f'),
                    ),
                  if (inner.isEmpty) const ListTile(title: Text('Keine Unterordner')),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
              TextButton(onPressed: () => Navigator.of(c).pop(cur), child: const Text('Hierher verschieben')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _docMenu(String name) async {
    final path = '$dir/$name';
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(name, style: Theme.of(c).textTheme.titleMedium)),
            ListTile(
              leading: Icon(Favorites.instance.isFav(path) ? Icons.star : Icons.star_border),
              title: Text(Favorites.instance.isFav(path) ? 'Aus Favoriten nehmen' : 'Zu Favoriten'),
              onTap: () => Navigator.of(c).pop('fav'),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Umbenennen'),
              onTap: () => Navigator.of(c).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outlined),
              title: const Text('In Ordner verschieben'),
              onTap: () => Navigator.of(c).pop('move'),
            ),
            ListTile(
              key: const Key('to-ablage'),
              leading: const Icon(Icons.folder_copy_outlined),
              title: const Text('In die Ablage verschieben'),
              onTap: () => Navigator.of(c).pop('ablage'),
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
    switch (choice) {
      case 'fav':
        await Favorites.instance.toggle(path);
      case 'ablage':
        await moveFederFileToAblage(context, kind: FederKind.doc, path: path);
      case 'move':
        final target = await _pickFolder();
        if (target == null || !mounted) return;
        if (target == dir) {
          _snack('Das Dokument liegt schon in diesem Ordner.');
          return;
        }
        await Documents.move(path, '$target/$name');
        Favorites.instance.moved(path, '$target/$name');
        _snack('„$name“ verschoben nach ${target == Documents.root ? 'Dokumente' : target.substring(Documents.root.length + 1)}.');
      case 'rename':
        final newName = await _askText('Umbenennen', name);
        if (newName == null || newName.isEmpty || newName == name) return;
        if (FileManager.validateFilename(newName) != null) {
          _snack('Der Name enthält ungültige Zeichen.');
          return;
        }
        await Documents.move(path, '$dir/$newName');
        Favorites.instance.moved(path, '$dir/$newName');
      case 'delete':
        final ok = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Dokument löschen?'),
            content: Text('„$name“ wird gelöscht (nur über eine Sicherung wiederherstellbar).'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('Abbrechen'),
              ),
              TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('Löschen'),
              ),
            ],
          ),
        );
        if (ok == true) await Documents.delete(path);
    }
    _reload();
  }

  Future<void> _folderMenu(String name) async {
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(name, style: Theme.of(c).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Ordner umbenennen'),
              onTap: () => Navigator.of(c).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever),
              title: const Text('Ordner löschen (nur wenn leer)'),
              onTap: () => Navigator.of(c).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final path = '$dir/$name';
    if (choice == 'rename') {
      final newName = await _askText('Ordner umbenennen', name);
      if (newName == null || newName.isEmpty || newName == name) return;
      if (FileManager.validateFilename(newName) != null) {
        _snack('Der Name enthält ungültige Zeichen.');
        return;
      }
      await FileManager.renameDirectory(path, newName);
    } else {
      final inner = Documents.list(path);
      if (inner.folders.isNotEmpty || inner.docs.isNotEmpty) {
        _snack('Der Ordner ist nicht leer.');
        return;
      }
      await FileManager.deleteDirectory(path);
    }
    _reload();
  }

  /// Testdokument mit rund 100 Seiten Text.
  Future<void> _testDoc() async {
    const sentence =
        'Der schnelle braune Fuchs springt über den faulen Hund, während die '
        'Sonne langsam hinter den Hügeln untergeht und ein leichter Wind durch '
        'die Bäume weht. ';
    final ops = <Map<String, dynamic>>[];
    for (var chapter = 1; chapter <= 200; chapter++) {
      ops
        ..add({'insert': 'Kapitel $chapter'})
        ..add({'insert': '\n', 'attributes': {'header': 1}})
        ..add({'insert': List.filled(14, sentence).join() })
        ..add({'insert': '\n', 'attributes': {'align': 'justify'}});
    }
    ops.add({'insert': '\n'});
    final path = Documents.uniquePath(dir, 'Test 100 Seiten');
    await Documents.save(path, FederDoc(delta: ops));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final atRoot = dir == Documents.root;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newDocChooser,
        icon: const Icon(Icons.note_add),
        label: const Text('Neues Dokument'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  if (!atRoot)
                    IconButton(
                      tooltip: 'Zurück',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () {
                        dir = dir.substring(0, dir.lastIndexOf('/'));
                        _reload();
                      },
                    ),
                  Expanded(
                    child: Text(
                      atRoot
                          ? 'Dokumente'
                          : dir.substring(Documents.root.length + 1),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Vorlagen',
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    onPressed: () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const DocTemplatesPage(targetFolder: 'Dokumente')),
                      );
                      _reload();
                    },
                  ),
                  IconButton(
                    tooltip: 'Neuer Ordner',
                    icon: const Icon(Icons.create_new_folder),
                    onPressed: _newFolder,
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'test') _testDoc();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'test',
                        child: Text('Testdokument (100 Seiten) erzeugen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (folders.isEmpty && docs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Noch keine Dokumente.')),
              ),
            for (final f in folders)
              ListTile(
                leading: Icon(Icons.folder, color: cs.primary),
                title: Text(f),
                onTap: () {
                  dir = '$dir/$f';
                  _reload();
                },
                onLongPress: () => _folderMenu(f),
              ),
            for (final d in docs)
              ListTile(
                leading: const Icon(Icons.description),
                title: Text(d),
                subtitle: Text(_modified('$dir/$d')),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _docMenu(d),
                ),
                onTap: () async {
                  await context.push(RoutePaths.docPath('$dir/$d'));
                  _reload();
                },
                onLongPress: () => _docMenu(d),
              ),
          ],
        ),
      ),
    );
  }

  static String _modified(String path) {
    try {
      final t = FileManager.lastModified('$path${Documents.extension}');
      String two(int n) => n.toString().padLeft(2, '0');
      return 'geändert ${two(t.day)}.${two(t.month)}.${t.year} '
          '${two(t.hour)}:${two(t.minute)}';
    } catch (_) {
      return '';
    }
  }
}
