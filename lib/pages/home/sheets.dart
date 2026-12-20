import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';

/// Feder-Tabellen: Liste mit Ordnern.
class SheetsPage extends StatefulWidget {
  const SheetsPage({super.key});

  @override
  State<SheetsPage> createState() => _SheetsPageState();
}

class _SheetsPageState extends State<SheetsPage> {
  String dir = Sheets.root;
  var folders = <String>[];
  var files = <String>[];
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
    final l = Sheets.list(dir);
    if (!mounted) return;
    setState(() {
      folders = l.folders;
      files = l.files;
    });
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
          TextButton(
            onPressed: () => Navigator.of(c).pop(controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// „Neue Tabelle“: leer anlegen oder eine Excel-Datei importieren.
  Future<void> _newSheetChooser() async {
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Neue Tabelle')),
            ListTile(
              key: const Key('new-sheet-empty'),
              leading: const Icon(Icons.add_chart),
              title: const Text('Leere Tabelle'),
              onTap: () => Navigator.of(c).pop('new'),
            ),
            ListTile(
              key: const Key('new-sheet-xlsx'),
              leading: const Icon(Icons.upload_file),
              title: const Text('Excel-Datei (.xlsx) importieren'),
              onTap: () => Navigator.of(c).pop('xlsx'),
            ),
            ListTile(
              key: const Key('new-sheet-ods'),
              leading: const Icon(Icons.upload_file),
              title: const Text('OpenDocument-Datei (.ods) importieren'),
              onTap: () => Navigator.of(c).pop('ods'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'xlsx') return _importXlsx();
    if (choice == 'ods') return _importXlsx(ods: true);
    await _newSheet();
  }

  Future<void> _newSheet() async {
    final name = await _askText('Name der Tabelle', 'Neue Tabelle');
    if (name == null || name.isEmpty) return;
    if (FileManager.validateFilename(name) != null) {
      _snack('Der Name enthält ungültige Zeichen.');
      return;
    }
    final path = Sheets.uniquePath(dir, name);
    await Sheets.save(path, Workbook());
    if (!mounted) return;
    await context.push(RoutePaths.sheetPath(path));
    _reload();
  }

  /// Excel-Datei (.xlsx) oder OpenDocument-Datei (.ods) als neue Tabelle einlesen.
  Future<void> _importXlsx({bool ods = false}) async {
    try {
      final ext = ods ? 'ods' : 'xlsx';
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: [ext]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final result = ods ? OdsImport.parse(bytes) : XlsxImport.parse(bytes);
      var base = file.name;
      if (base.toLowerCase().endsWith('.$ext')) base = base.substring(0, base.length - ext.length - 1);
      if (!mounted) return;
      final name = await _askText('Name der Tabelle', base);
      if (name == null || name.isEmpty) return;
      if (FileManager.validateFilename(name) != null) {
        _snack('Der Name enthält ungültige Zeichen.');
        return;
      }
      final path = Sheets.uniquePath(dir, name);
      await Sheets.save(path, result.workbook);
      if (!mounted) return;
      await showDialog<void>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Import abgeschlossen'),
          content: Text(
            '${result.summary}'
            '${result.notes.isEmpty ? '' : '\n\nNicht alles ließ sich übernehmen:\n${result.notes.map((n) => '• $n').join('\n')}'}',
          ),
          actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK'))],
        ),
      );
      if (!mounted) return;
      await context.push(RoutePaths.sheetPath(path));
      _reload();
    } on XlsxException catch (e) {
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

  Future<String?> _pickFolder() {
    var cur = Sheets.root;
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final inner = Sheets.list(cur).folders;
          return AlertDialog(
            title: Text(cur == Sheets.root ? 'Tabellen' : cur.substring(Sheets.root.length + 1)),
            content: SizedBox(
              width: 360,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (cur != Sheets.root)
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
              TextButton(
                onPressed: () => Navigator.of(c).pop(cur),
                child: const Text('Hierher verschieben'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _fileMenu(String name) async {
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
        await moveFederFileToAblage(context, kind: FederKind.sheet, path: path);
      case 'move':
        final target = await _pickFolder();
        if (target == null || !mounted) return;
        if (target == dir) {
          _snack('Die Tabelle liegt schon in diesem Ordner.');
          return;
        }
        await Sheets.move(path, '$target/$name');
        Favorites.instance.moved(path, '$target/$name');
      case 'rename':
        final newName = await _askText('Umbenennen', name);
        if (newName == null || newName.isEmpty || newName == name) return;
        if (FileManager.validateFilename(newName) != null) {
          _snack('Der Name enthält ungültige Zeichen.');
          return;
        }
        await Sheets.move(path, '$dir/$newName');
        Favorites.instance.moved(path, '$dir/$newName');
      case 'delete':
        final ok = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Tabelle löschen?'),
            content: Text('„$name“ wird gelöscht (nur über eine Sicherung wiederherstellbar).'),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
              TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Löschen')),
            ],
          ),
        );
        if (ok == true) await Sheets.delete(path);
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
      final inner = Sheets.list(path);
      if (inner.folders.isNotEmpty || inner.files.isNotEmpty) {
        _snack('Der Ordner ist nicht leer.');
        return;
      }
      await FileManager.deleteDirectory(path);
    }
    _reload();
  }

  static String _modified(String path) {
    try {
      final t = FileManager.lastModified('$path${Sheets.extension}');
      String two(int n) => n.toString().padLeft(2, '0');
      return 'geändert ${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final atRoot = dir == Sheets.root;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newSheetChooser,
        icon: const Icon(Icons.add_chart),
        label: const Text('Neue Tabelle'),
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
                      atRoot ? 'Tabellen' : dir.substring(Sheets.root.length + 1),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Neuer Ordner',
                    icon: const Icon(Icons.create_new_folder),
                    onPressed: _newFolder,
                  ),
                ],
              ),
            ),
            if (folders.isEmpty && files.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Noch keine Tabellen.')),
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
            for (final d in files)
              ListTile(
                leading: const Icon(Icons.table_chart),
                title: Text(d),
                subtitle: Text(_modified('$dir/$d')),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _fileMenu(d),
                ),
                onTap: () async {
                  await context.push(RoutePaths.sheetPath('$dir/$d'));
                  _reload();
                },
                onLongPress: () => _fileMenu(d),
              ),
          ],
        ),
      ),
    );
  }
}
