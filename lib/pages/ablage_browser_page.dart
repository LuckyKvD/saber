import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:saber/pages/import/open_special.dart';
import 'package:file_picker/file_picker.dart';
import 'package:crypto/crypto.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/pages/archive/archive_page.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_office.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/ablage/ablage_open.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_share.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/net/net_blocked.dart';
import 'package:saber/data/odf/odp_io.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/presentations.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/pages/ablage_use_ui.dart';
import 'package:saber/pages/pptx/pres_export_ui.dart';
import 'package:saber/pages/ablage_page.dart';
import 'package:saber/pages/home/doc_templates.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Die Ablage als Dateimanager (Office → Ablage): Ordner, Sortieren, Suchen, Auswählen, Verschieben, Öffnen.
class AblageBrowserPage extends StatefulWidget {
  const AblageBrowserPage({super.key, this.initialQuery = ''});

  /// Öffnet die Ablage gleich mit diesem Suchtext (aus der Gesamtsuche).
  final String initialQuery;

  @override
  State<AblageBrowserPage> createState() => _AblageBrowserPageState();
}

class _AblageBrowserPageState extends State<AblageBrowserPage> {
  // Bleibt beim Wechsel zwischen den Office-Reitern erhalten.
  static var _lastFolder = '';
  static var _lastSort = AblageSort.name;
  static var _lastAsc = true;

  AblageScan? _scan;
  String? _error;
  var _busy = false;
  var _folder = _lastFolder;
  var _sort = _lastSort;
  var _asc = _lastAsc;
  var _searching = false;
  var _query = '';
  Map<String, AblageSearchHit> _hits = {};
  Timer? _searchTimer;
  var _indexNote = '';
  var _indexing = false;
  final _selected = <String>{};
  final _searchCtl = TextEditingController();

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isNotEmpty) {
      _searching = true;
      _query = widget.initialQuery;
      _searchCtl.text = widget.initialQuery;
      unawaited(_runSearch(widget.initialQuery));
    }
    AblageService.running.addListener(_onSync);
    Favorites.instance.addListener(_onFavorites);
    unawaited(_load());
    unawaited(_purgeCache());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(resolveAblageEdits(context));
    });
  }

  @override
  void dispose() {
    AblageService.running.removeListener(_onSync);
    Favorites.instance.removeListener(_onFavorites);
    _searchTimer?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onFavorites() {
    if (mounted) setState(() {});
  }

  void _onSync() {
    if (!AblageService.running.value && mounted) unawaited(_load(quiet: true));
  }

  Future<void> _purgeCache() async {
    try {
      AblageOpen.purge(await AblageService.openCache());
    } on Object {
      // Aufräumen ist nur Kosmetik
    }
  }

  Future<void> _load({bool quiet = false}) async {
    if (!AblageService.unlocked || !AblageService.hasLocation) {
      if (mounted) setState(() => _scan = null);
      return;
    }
    if (!quiet && mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final store = await AblageService.open();
      final scan = await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value);
      if (!mounted) return;
      setState(() {
        _scan = scan;
        _error = null;
        final folders = AblageBrowse.allFolders(scan.docs);
        while (_folder.isNotEmpty && !folders.contains(_folder)) {
          _folder = AblageBrowse.parentOf(_folder);
        }
        _lastFolder = _folder;
        final keys = {for (final d in scan.docs) d.metaFile};
        _selected.removeWhere((k) => !keys.contains(k));
      });
      unawaited(_updateIndex(store, scan));
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  static String _size(int b) => b >= 1024 * 1024 * 1024
      ? '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB'
      : b >= 1024 * 1024
      ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB'
      : b >= 1024
      ? '${(b / 1024).toStringAsFixed(0)} KB'
      : '$b B';

  static String _date(int ms) {
    if (ms <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year}';
  }

  static IconData _icon(String name) => switch (AblageBrowse.typeLabel(name)) {
    'PDF' => Icons.picture_as_pdf_outlined,
    'Bild' => Icons.image_outlined,
    'Textdokument' || 'Feder-Dokument' => Icons.description_outlined,
    'Tabelle' || 'Feder-Tabelle' => Icons.table_chart_outlined,
    'Präsentation' || 'Feder-Präsentation' => Icons.slideshow_outlined,
    'Audio' => Icons.audiotrack_outlined,
    'Video' => Icons.movie_outlined,
    'Archiv' => Icons.folder_zip_outlined,
    'Text' => Icons.article_outlined,
    'Notiz' => Icons.edit_note,
    'E-Book' => Icons.menu_book_outlined,
    _ => Icons.insert_drive_file_outlined,
  };

  // ---- Navigation ------------------------------------------------------------------------------

  void _enter(String folder) {
    setState(() {
      _folder = folder;
      _lastFolder = folder;
      _selected.clear();
      _searching = false;
      _query = '';
      _searchCtl.clear();
    });
  }

  /// Zurück: erst Auswahl, dann Suche, dann eine Ordnerebene. Gibt `true` zurück, wenn etwas geschlossen wurde.
  bool _back() {
    if (_selecting) {
      setState(_selected.clear);
      return true;
    }
    if (_searching) {
      setState(() {
        _searching = false;
        _query = '';
        _searchCtl.clear();
      });
      return true;
    }
    if (_folder.isNotEmpty) {
      _enter(AblageBrowse.parentOf(_folder));
      return true;
    }
    return false;
  }

  Future<void> _openSetup() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const AblagePage()));
    if (mounted) await _load();
  }

  // ---- Dialoge ---------------------------------------------------------------------------------

  Future<String?> _askText(String title, String initial, {String? hint}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true, decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(x, v.trim())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(x, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<bool> _confirm(String title, String text, String ok) async {
    final r = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(x, true), child: Text(ok)),
        ],
      ),
    );
    return r ?? false;
  }

  /// Zielordner wählen: durch die Ordner gehen, oder einen neuen anlegen. [exclude] sind Ordner, die nicht in Frage kommen.
  Future<String?> _pickFolder({required String start, bool Function(String path)? allowed}) {
    final docs = _scan?.docs ?? const <AblageDoc>[];
    final extra = <String>{};
    var cur = start;
    return showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final all = {...AblageBrowse.allFolders(docs), ...extra};
          final inner = AblageBrowse.list([for (final f in all) AblageDoc(id: '', rev: 0, name: '', folder: f, size: 0, modified: 0, sha256: '', created: 0)], cur).folders;
          final ok = allowed?.call(cur) ?? true;
          return AlertDialog(
            title: Text(cur.isEmpty ? 'Ablage' : cur, maxLines: 2, overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 360,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (cur.isNotEmpty)
                    ListTile(leading: const Icon(Icons.arrow_upward), title: const Text('Eine Ebene höher'), onTap: () => set(() => cur = AblageBrowse.parentOf(cur))),
                  for (final f in inner) ListTile(leading: const Icon(Icons.folder_outlined), title: Text(f.name), onTap: () => set(() => cur = f.path)),
                  ListTile(
                    key: const Key('ablage-new-folder'),
                    leading: const Icon(Icons.create_new_folder_outlined),
                    title: const Text('Neuer Ordner hier …'),
                    onTap: () async {
                      final n = AblageBrowse.cleanFolderName(await _askText('Neuer Ordner', '') ?? '');
                      if (n == null) return;
                      final path = AblageBrowse.join(cur, n);
                      extra.add(path);
                      set(() => cur = path);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
              TextButton(onPressed: ok ? () => Navigator.of(c).pop(cur) : null, child: Text(cur.isEmpty ? 'In die Ablage' : 'Hierher')),
            ],
          );
        },
      ),
    );
  }

  // ---- Aktionen --------------------------------------------------------------------------------

  Future<T?> _working<T>(String text, Future<T> Function(ValueNotifier<String> msg) job) async {
    final msg = ValueNotifier<String>(text);
    unawaited(
      showDialog<void>(
        useRootNavigator: false,
        barrierDismissible: false,
        context: context,
        builder: (x) => AlertDialog(
          content: ValueListenableBuilder<String>(
            valueListenable: msg,
            builder: (_, v, _) => Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text(v))]),
          ),
        ),
      ),
    );
    try {
      return await job(msg);
    } finally {
      if (mounted) Navigator.of(context).pop();
      msg.dispose();
    }
  }

  Future<void> _rename(AblageDoc d) async {
    final raw = await _askText('Umbenennen', d.name);
    final name = raw == null ? null : AblageBrowse.cleanFileName(raw);
    if (name == null || name == d.name) return;
    if ((_scan?.docs ?? const []).any((x) => x.folder == d.folder && x.name.toLowerCase() == name.toLowerCase() && x.id != d.id)) {
      _snack('Im Ordner gibt es schon „$name“.');
      return;
    }
    try {
      final store = await AblageService.open();
      await store.rename(d, name);
      AblageAuto.requestSoon();
      await _load(quiet: true);
    } on Object catch (e) {
      _snack('Umbenennen hat nicht geklappt: $e');
    }
  }

  Future<void> _moveDocs(List<AblageDoc> docs) async {
    if (docs.isEmpty) return;
    final target = await _pickFolder(start: docs.length == 1 ? docs.first.folder : _folder);
    if (target == null || !mounted) return;
    final existing = _scan?.docs ?? const <AblageDoc>[];
    final taken = [for (final x in existing) if (x.folder == target) x.name];
    var moved = 0;
    try {
      final store = await AblageService.open();
      await _working('Verschiebe …', (msg) async {
        for (final d in docs) {
          if (d.folder == target) continue;
          msg.value = 'Verschiebe ${++moved} von ${docs.length} …';
          final name = AblageBrowse.uniqueName(taken, d.name);
          taken.add(name);
          var cur = d;
          if (name != d.name) cur = await store.rename(cur, name);
          await store.move(cur, target);
        }
      });
      AblageAuto.requestSoon();
      setState(_selected.clear);
      await _load(quiet: true);
      _snack(target.isEmpty ? 'Verschoben in die Ablage.' : 'Verschoben nach „$target“.');
    } on Object catch (e) {
      _snack('Verschieben hat nicht geklappt: $e');
      await _load(quiet: true);
    }
  }

  Future<void> _trashDocs(List<AblageDoc> docs, {String? what}) async {
    if (docs.isEmpty) return;
    final days = stows.ablageTrashDays.value;
    final real = docs.where((d) => !AblageBrowse.isMarker(d)).length;
    final text = docs.length == 1 && what == null
        ? '„${docs.first.name}“ liegt $days Tage im Papierkorb und lässt sich zurückholen.'
        : '${what ?? '$real Dateien'} ($real ${real == 1 ? 'Datei' : 'Dateien'}) ${real == 1 ? 'liegt' : 'liegen'} $days Tage im Papierkorb und lassen sich zurückholen.';
    if (!await _confirm('In den Papierkorb?', text, 'In den Papierkorb')) return;
    try {
      final store = await AblageService.open();
      var n = 0;
      await _working('Lege in den Papierkorb …', (msg) async {
        for (final d in docs) {
          msg.value = 'Papierkorb: ${++n} von ${docs.length} …';
          await store.trash(d);
        }
      });
      AblageAuto.requestSoon();
      setState(_selected.clear);
      await _load(quiet: true);
      _snack('${docs.length == 1 ? 'Eine Datei' : '${docs.length} Dateien'} im Papierkorb.');
    } on Object catch (e) {
      await _problem('Das hat nicht geklappt', '$e');
      await _load(quiet: true);
    }
  }

  Future<void> _renameFolder(AblageFolderEntry f) async {
    final raw = await _askText('Ordner umbenennen', f.name);
    final name = raw == null ? null : AblageBrowse.cleanFolderName(raw);
    if (name == null || name == f.name) return;
    final to = AblageBrowse.join(AblageBrowse.parentOf(f.path), name);
    await _rebaseFolder(f.path, to, 'Benenne um');
  }

  Future<void> _moveFolder(AblageFolderEntry f) async {
    final target = await _pickFolder(start: AblageBrowse.parentOf(f.path), allowed: (t) => AblageBrowse.canMoveFolder(f.path, t));
    if (target == null || !mounted) return;
    await _rebaseFolder(f.path, AblageBrowse.join(target, f.name), 'Verschiebe');
  }

  /// Ändert den Ordnerpfad aller Dokumente darin (jedes Dokument bekommt eine neue Meta-Fassung).
  Future<void> _rebaseFolder(String from, String to, String verb) async {
    final docs = AblageBrowse.docsUnder(_scan?.docs ?? const [], from);
    if (docs.isEmpty || from == to) return;
    try {
      final store = await AblageService.open();
      var n = 0;
      await _working('$verb …', (msg) async {
        for (final d in docs) {
          msg.value = '$verb: ${++n} von ${docs.length} …';
          await store.move(d, AblageBrowse.rebase(d.folder, from, to));
        }
      });
      Favorites.instance.ablageFolderMoved(from, to);
      AblageAuto.requestSoon();
      if (_folder == from || _folder.startsWith('$from/')) _enter(AblageBrowse.rebase(_folder, from, to));
      await _load(quiet: true);
    } on Object catch (e) {
      await _problem('Das hat nicht geklappt', '$e');
      await _load(quiet: true);
    }
  }

  Future<void> _folderMenu(AblageFolderEntry f) async {
    if (f.path == AblageBrowse.inbox) {
      _snack('„Eingang“ ist der feste Ordner für Dateien, die du mit Feder teilst.');
      return;
    }
    final c = await showModalBottomSheet<String>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(f.name, style: Theme.of(x).textTheme.titleMedium), subtitle: Text('${f.count} Dateien')),
            ListTile(leading: const Icon(Icons.edit), title: const Text('Umbenennen'), onTap: () => Navigator.pop(x, 'rename')),
            ListTile(leading: const Icon(Icons.drive_file_move_outlined), title: const Text('Verschieben'), onTap: () => Navigator.pop(x, 'move')),
            ListTile(leading: const Icon(Icons.delete_outline), title: const Text('In den Papierkorb'), onTap: () => Navigator.pop(x, 'trash')),
          ],
        ),
      ),
    );
    if (!mounted || c == null) return;
    switch (c) {
      case 'rename':
        await _renameFolder(f);
      case 'move':
        await _moveFolder(f);
      case 'trash':
        await _trashDocs(AblageBrowse.docsUnder(_scan?.docs ?? const [], f.path), what: 'Ordner „${f.name}“');
    }
  }

  /// Die anderen Fassungen desselben Dokuments, wenn es im Konflikt steht.
  List<AblageDoc> _conflictsOf(AblageDoc d) {
    final all = _scan?.docs ?? const <AblageDoc>[];
    if (!d.conflictCopy && !all.any((x) => x.id == d.id && x.conflictCopy)) return const [];
    return [for (final x in all) if (x.id == d.id && x.metaFile != d.metaFile) x];
  }

  Future<void> _resolve(AblageDoc d) async {
    final others = _conflictsOf(d);
    if (others.isEmpty) return;
    final ok = await _confirm(
      'Konflikt lösen?',
      'Die gewählte Fassung (${d.conflictCopy ? 'Konflikt-Kopie' : 'Hauptfassung'}) wird die gültige. Die andere${others.length > 1 ? 'n' : ''} bleibt als frühere Fassung erhalten und wird nicht sofort gelöscht.',
      'Übernehmen',
    );
    if (!ok) return;
    try {
      final store = await AblageService.open();
      await _working('Löse Konflikt …', (msg) async {
        await store.resolveConflict(d, others);
      });
      AblageAuto.requestSoon();
      await _load(quiet: true);
      _snack('Konflikt gelöst. Die andere Fassung ist als frühere Fassung gesichert.');
    } on Object catch (e) {
      await _problem('Das hat nicht geklappt', '$e');
      await _load(quiet: true);
    }
  }

  Future<void> _docMenu(AblageDoc d) async {
    final c = await showModalBottomSheet<String>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(d.name, style: Theme.of(x).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
            ListTile(leading: const Icon(Icons.open_in_new), title: const Text('Öffnen'), onTap: () => Navigator.pop(x, 'open')),
            ListTile(key: const Key('ablage-use'), leading: const Icon(Icons.send_and_archive_outlined), title: const Text('Verwenden in …'), subtitle: const Text('E-Mail, Dokument, Tabelle, Aufgabe, Termin'), onTap: () => Navigator.pop(x, 'use')),
            if (_conflictsOf(d).isNotEmpty)
              ListTile(
                key: const Key('ablage-resolve'),
                leading: const Icon(Icons.call_merge),
                title: const Text('Diese Fassung übernehmen'),
                subtitle: const Text('Die andere Fassung kommt in die früheren Fassungen.'),
                onTap: () => Navigator.pop(x, 'resolve'),
              ),
            if (!d.conflictCopy && FederKind.ofName(d.name) != null) ...[
              ListTile(key: const Key('ablage-export-office'), leading: const Icon(Icons.file_present_outlined), title: Text(switch (FederKind.ofName(d.name)!) { FederKind.doc => 'Als Word-Kopie ablegen', FederKind.sheet => 'Als Excel-Kopie ablegen', FederKind.pres => 'Als .pptx-Kopie ablegen' }), onTap: () => Navigator.pop(x, 'office')),
              ListTile(key: const Key('ablage-export-odf'), leading: const Icon(Icons.file_present_outlined), title: Text(switch (FederKind.ofName(d.name)!) { FederKind.doc => 'Als OpenOffice-Kopie (.odt) ablegen', FederKind.sheet => 'Als OpenOffice-Kopie (.ods) ablegen', FederKind.pres => 'Als OpenOffice-Kopie (.odp) ablegen' }), onTap: () => Navigator.pop(x, 'odf')),
              if (FederKind.ofName(d.name) == FederKind.pres) ListTile(key: const Key('ablage-export-pdf'), leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Als PDF-Kopie ablegen'), onTap: () => Navigator.pop(x, 'pdfcopy')),
            ],
            if (!d.conflictCopy && _importable.contains(AblageBrowse.extOf(d.name)))
              ListTile(key: const Key('ablage-import-feder'), leading: const Icon(Icons.transform), title: Text(AblageBrowse.extOf(d.name) == 'pdf' ? 'Als Präsentation übernehmen (Kopie)' : 'In Feder-Format umwandeln (Kopie)'), subtitle: const Text('Das Original bleibt unverändert daneben.'), onTap: () => Navigator.pop(x, 'import')),
            if (!d.conflictCopy) ...[
              ListTile(leading: const Icon(Icons.edit), title: const Text('Umbenennen'), onTap: () => Navigator.pop(x, 'rename')),
              ListTile(leading: const Icon(Icons.drive_file_move_outlined), title: const Text('Verschieben'), onTap: () => Navigator.pop(x, 'move')),
              ListTile(leading: const Icon(Icons.delete_outline), title: const Text('In den Papierkorb'), onTap: () => Navigator.pop(x, 'trash')),
            ],
            ListTile(leading: const Icon(Icons.info_outline), title: const Text('Eigenschaften'), onTap: () => Navigator.pop(x, 'info')),
          ],
        ),
      ),
    );
    if (!mounted || c == null) return;
    switch (c) {
      case 'open':
        await _open(d);
      case 'use':
        await _use([d]);
      case 'resolve':
        await _resolve(d);
      case 'office':
        await _exportCopy(d, odf: false);
      case 'odf':
        await _exportCopy(d, odf: true);
      case 'pdfcopy':
        await _exportCopy(d, odf: false, pdf: true);
      case 'import':
        await _importCopy(d);
      case 'rename':
        await _rename(d);
      case 'move':
        await _moveDocs([d]);
      case 'trash':
        await _trashDocs([d]);
      case 'info':
        await _info(d);
    }
  }

  Future<void> _use(List<AblageDoc> docs) async {
    if (docs.isEmpty) return;
    final target = await askAblageUse(context, [for (final d in docs) d.name]);
    if (target == null) return;
    final files = <UseFile>[];
    for (final d in docs) {
      final bytes = await _bytesOf(d);
      if (bytes == null || !mounted) return;
      files.add((name: d.name, bytes: bytes));
    }
    if (!mounted) return;
    setState(_selected.clear);
    await useAblageFiles(context, target, files);
    if (mounted) await _load(quiet: true);
  }

  Future<void> _info(AblageDoc d) {
    final local = _scan?.isLocal(d) ?? true;
    return showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: Text(
          [
            'Ordner: ${d.folder.isEmpty ? 'Ablage (oberste Ebene)' : d.folder}',
            'Typ: ${AblageBrowse.typeLabel(d.name)}',
            'Größe: ${_size(d.size)}',
            if (d.modified > 0) 'Geändert (Original): ${_date(d.modified)}',
            'Abgelegt am: ${_date(d.addedAt)}',
            if (d.device.isNotEmpty) 'Zuletzt geändert auf: ${d.device}',
            local ? 'Inhalt liegt auf diesem Gerät.' : 'Inhalt liegt nur auf dem Server und wird beim Öffnen geladen.',
            if (d.conflictCopy) 'Konflikt-Kopie: auf zwei Geräten gleichzeitig geändert, beide Fassungen sind erhalten.',
          ].join('\n'),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('Schließen'))],
      ),
    );
  }

  Future<void> _editFeder(AblageDoc d) async {
    final scan = _scan;
    if (scan != null && !scan.isLocal(d)) {
      var cancel = false;
      final msg = ValueNotifier<String>('Lade „${d.name}“ vom Server …');
      unawaited(
        showDialog<void>(
          useRootNavigator: false,
          barrierDismissible: false,
          context: context,
          builder: (x) => AlertDialog(
            content: ValueListenableBuilder<String>(
              valueListenable: msg,
              builder: (_, v, _) => Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text(v))]),
            ),
            actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
          ),
        ),
      );
      String? fail;
      try {
        await AblageService.fetchContent(d, cancelled: () => cancel, onProgress: (a, t) => msg.value = 'Lade „${d.name}“ vom Server … ${_size(a)} von ${_size(t)}');
      } on NetBlockedException catch (e) {
        fail = e.message;
      } on Object catch (e) {
        fail = cancel ? null : '$e';
      } finally {
        if (mounted) Navigator.of(context).pop();
        msg.dispose();
      }
      if (fail != null) _snack(fail);
      if (fail != null || cancel || !mounted) return;
    }
    await editAblageDoc(
      context,
      d,
      openEditor: (path) => openFederEditor(context, d.name, path),
    );
    if (mounted) unawaited(_load(quiet: true));
  }

  /// Liest neue und geänderte Dokumente in den lokalen Suchindex (im Hintergrund, nur auf diesem Gerät).
  Future<void> _updateIndex(AblageStore store, AblageScan scan) async {
    if (_indexing) return;
    _indexing = true;
    try {
      if (mounted) setState(() => _indexNote = 'Suchindex wird aktualisiert …');
      final r = await AblageService.updateSearchIndex(
        store,
        scan,
        onProgress: (d, t) {
          if (mounted && d % 10 == 0) setState(() => _indexNote = 'Suchindex: $d von $t …');
        },
        cancelled: () => !mounted,
      );
      if (mounted) {
        setState(() => _indexNote = 'Suchindex: ${r.summary()}');
        if (_query.isNotEmpty) unawaited(_runSearch(_query));
      }
    } on Object catch (e) {
      if (mounted) setState(() => _indexNote = 'Suchindex nicht aktualisiert: $e');
    } finally {
      _indexing = false;
    }
  }

  void _onQuery(String v) {
    setState(() => _query = v);
    _searchTimer?.cancel();
    if (v.trim().isEmpty) {
      setState(() => _hits = {});
      return;
    }
    _searchTimer = Timer(const Duration(milliseconds: 250), () => unawaited(_runSearch(v)));
  }

  Future<void> _runSearch(String q) async {
    try {
      final store = await AblageService.open();
      final idx = await AblageService.searchIndex(store);
      final hits = await idx.search(q);
      if (mounted && q == _query) setState(() => _hits = {for (final h in hits) h.docId: h});
    } on Object {
      // ohne Index bleibt die Namenssuche
    }
  }

  /// Dateien zur Suche: Namenstreffer plus Inhaltstreffer, die besten zuerst.
  List<AblageDoc> _searchFiles(AblageScan scan, AblageListing byName) {
    if (_query.trim().isEmpty || _hits.isEmpty) return byName.files;
    final byKey = {for (final d in byName.files) d.metaFile: d};
    for (final d in scan.docs) {
      if (!d.conflictCopy && _hits.containsKey(d.id) && !AblageBrowse.isMarker(d)) byKey[d.metaFile] = d;
    }
    final l = byKey.values.toList()..sort((a, b) => (_hits[b.id]?.score ?? 0).compareTo(_hits[a.id]?.score ?? 0));
    return l;
  }

  Future<void> _open(AblageDoc d) async {
    final ext = AblageBrowse.extOf(d.name);
    if (FederKind.ofName(d.name) != null || AblageOffice.kindOf(d.name) != null) {
      await _editFeder(d);
      return;
    }
    final scan = _scan;
    var cancel = false;
    final msg = ValueNotifier<String>('Öffne „${d.name}“ …');
    unawaited(
      showDialog<void>(
        useRootNavigator: false,
        barrierDismissible: false,
        context: context,
        builder: (x) => AlertDialog(
          content: ValueListenableBuilder<String>(
            valueListenable: msg,
            builder: (_, v, _) => Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text(v))]),
          ),
          actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
        ),
      ),
    );
    File? file;
    String? fail;
    try {
      if (scan != null && !scan.isLocal(d)) {
        msg.value = 'Lade „${d.name}“ vom Server …';
        await AblageService.fetchContent(d, cancelled: () => cancel, onProgress: (a, t) => msg.value = 'Lade „${d.name}“ vom Server … ${_size(a)} von ${_size(t)}');
        unawaited(_load(quiet: true));
      }
      msg.value = 'Entschlüssele und prüfe …';
      final store = await AblageService.open();
      file = await AblageOpen.materialize(
        store,
        d,
        await AblageService.openCache(),
        cancelled: () => cancel,
        onProgress: (a, t) => msg.value = 'Entschlüssele und prüfe … ${_size(a)} von ${_size(t)}',
      );
    } on NetBlockedException catch (e) {
      fail = e.message;
    } on Object catch (e) {
      fail = cancel ? null : '$e';
    } finally {
      if (mounted) Navigator.of(context).pop();
      msg.dispose();
    }
    if (!mounted) return;
    if (fail != null) {
      _snack(fail);
      return;
    }
    if (file == null) return;
    final opened = file;
    Future<void> external() async {
      final r = await OpenFile.open(opened.path);
      if (r.type != ResultType.done) _snack(r.message.isEmpty ? 'Keine App zum Öffnen gefunden.' : r.message);
    }

    final type = attachmentTypeOf(d.name);
    if ((type != AttachmentType.other || SpecialFiles.handles(d.name) || const {'pptx', 'odp'}.contains(AblageBrowse.extOf(d.name))) && d.size <= 64 * 1024 * 1024) {
      await openAttachmentBytes(context, d.name, await opened.readAsBytes(), openExternal: external);
    } else {
      await external();
    }
  }

  /// Entschlüsselter, geprüfter Inhalt (lädt bei Bedarf vom Server).
  Future<Uint8List?> _bytesOf(AblageDoc d) {
    final scan = _scan;
    return _working<Uint8List>('Lese „${d.name}“ …', (msg) async {
      if (scan != null && !scan.isLocal(d)) {
        msg.value = 'Lade „${d.name}“ vom Server …';
        await AblageService.fetchContent(d);
      }
      final store = await AblageService.open();
      final b = await store.readAll(d);
      if (b.length != d.size || sha256.convert(b).toString() != d.sha256) {
        throw const AblageException('Der entschlüsselte Inhalt passt nicht zur Prüfsumme.');
      }
      return b;
    });
  }

  static const _importable = {'docx', 'odt', 'xlsx', 'ods', 'pptx', 'odp', 'pdf'};

  /// Legt aus einem Feder-Dokument/einer -Tabelle eine Word-/Excel- bzw. OpenDocument-Kopie daneben (das Original bleibt).
  Future<void> _exportCopy(AblageDoc d, {required bool odf, bool pdf = false}) async {
    final kind = FederKind.ofName(d.name);
    if (kind == null) return;
    try {
      final bytes = await _bytesOf(d);
      if (bytes == null || !mounted) return;
      final Uint8List out;
      final String ext;
      if (kind == FederKind.pres) {
        final deck = PresCodec.decodeBytes(bytes);
        if (pdf) {
          final choice = await PresFiles.askSlides(context, deck, action: 'Exportieren');
          if (choice == null || !mounted) return;
          final built = await PresFiles.buildChosenPdf(context, deck, choice);
          if (built == null) return;
          out = built;
          ext = '.pdf';
        } else {
          out = odf ? OdpExport.build(deck) : PptxExport.build(deck);
          ext = odf ? '.odp' : '.pptx';
        }
      } else if (kind == FederKind.doc) {
        final doc = FederDoc.fromBytes(bytes);
        out = odf ? OdtExport.build(doc) : DocxExport.bytes(doc);
        ext = odf ? '.odt' : '.docx';
      } else {
        final wb = Workbook.fromJsonString(utf8.decode(bytes));
        out = odf ? OdsExport.build(wb) : XlsxExport.build(wb);
        ext = odf ? '.ods' : '.xlsx';
      }
      final store = await AblageService.open();
      final base = d.name.substring(0, d.name.length - kind.extension.length);
      final r = await AblageFeder.put(store, name: '$base$ext', bytes: out, folder: d.folder, existing: _scan?.docs ?? const [], modified: DateTime.now().millisecondsSinceEpoch);
      AblageAuto.requestSoon();
      await _load(quiet: true);
      _snack('Kopie „${r.native.name}“ liegt daneben. Das Original ist unverändert.');
    } on Object catch (e) {
      await _problem('Nicht umgewandelt', '$e');
    }
  }

  /// Wandelt eine Word-/Excel-/OpenDocument-Datei in ein Feder-Dokument bzw. eine -Tabelle um (als Kopie daneben).
  Future<void> _importCopy(AblageDoc d) async {
    final ext = AblageBrowse.extOf(d.name);
    try {
      final bytes = await _bytesOf(d);
      if (bytes == null || !mounted) return;
      final List<String> notes;
      final Uint8List out;
      final String newExt;
      switch (ext) {
        case 'docx':
          final r = DocxImport.parse(bytes);
          out = r.doc.toBytes();
          notes = r.notes;
          newExt = FederKind.doc.extension;
        case 'pptx':
          final deck = PptxImport.parse(bytes);
          out = PresCodec.encodeBytes(deck);
          notes = [...deck.notes, 'Animationen, Videos und Folienvorlagen werden nicht übernommen; Übergänge werden vereinfacht.'];
          newExt = FederKind.pres.extension;
        case 'odp':
          final deck = OdpImport.parse(bytes);
          out = PresCodec.encodeBytes(deck);
          notes = [...deck.notes, 'Animationen, Videos und Folienvorlagen werden nicht übernommen; Übergänge werden vereinfacht.'];
          newExt = FederKind.pres.extension;
        case 'pdf':
          final deck = await PresFiles.fromPdf(bytes);
          out = PresCodec.encodeBytes(deck);
          notes = [...deck.notes, 'Jede Seite ist jetzt eine Folie mit Seitenbild; der Text ist nicht bearbeitbar.'];
          newExt = FederKind.pres.extension;
        case 'odt':
          final r = OdtImport.parse(bytes);
          out = r.doc.toBytes();
          notes = r.notes;
          newExt = FederKind.doc.extension;
        case 'xlsx':
          final r = XlsxImport.parse(bytes);
          out = Uint8List.fromList(utf8.encode(r.workbook.toJsonString()));
          notes = r.notes;
          newExt = FederKind.sheet.extension;
        default:
          final r = OdsImport.parse(bytes);
          out = Uint8List.fromList(utf8.encode(r.workbook.toJsonString()));
          notes = r.notes;
          newExt = FederKind.sheet.extension;
      }
      final store = await AblageService.open();
      final base = d.name.substring(0, d.name.lastIndexOf('.'));
      final r = await AblageFeder.put(store, name: '$base$newExt', bytes: out, folder: d.folder, existing: _scan?.docs ?? const [], modified: DateTime.now().millisecondsSinceEpoch);
      AblageAuto.requestSoon();
      await _load(quiet: true);
      // Nachsehen, ob die neue Datei wirklich in der Liste steht.
      if (!(_scan?.docs.any((x) => x.id == r.native.id) ?? false)) {
        await _problem('Nicht gefunden', '„${r.native.name}“ wurde geschrieben, steht aber nicht in der Ablage. Bitte melde diesen Text. Das Original ist unverändert.');
        return;
      }
      final where = d.folder.isEmpty ? 'Ablage' : 'Ablage → ${d.folder.replaceAll('/', ' → ')}';
      if (notes.isNotEmpty) {
        await _problem('Umgewandelt, mit Hinweisen', '„${r.native.name}“ liegt in „$where“ neben dem Original. Nicht alles ließ sich übernehmen:\n\n${notes.take(8).join('\n')}${notes.length > 8 ? '\n… und ${notes.length - 8} weitere' : ''}');
      } else {
        _snack('„${r.native.name}“ liegt in „$where“ neben dem Original. Das Original ist unverändert.');
      }
    } on Object catch (e) {
      await _problem('Nicht umgewandelt', '$e');
    }
  }

  /// Die Vorlagen als eigene Seite.
  Future<void> _pushOld(String title, Widget page) {
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: page)));
  }

  Future<void> _syncNow() async {
    try {
      await AblageService.syncNow();
    } on Object catch (e) {
      await _problem('Abgleich nicht möglich', '$e');
    }
  }

  /// Legt einen leeren Ordner im aktuellen Ordner an (über eine unsichtbare Markierungsdatei, damit er den Abgleich übersteht).
  Future<void> _newFolder() async {
    final raw = await _askText('Neuer Ordner', '');
    final name = raw == null ? null : AblageBrowse.cleanFolderName(raw);
    if (name == null) return;
    final path = AblageBrowse.join(_folder, name);
    if (AblageBrowse.allFolders(_scan?.docs ?? const []).contains(path)) {
      _snack('Den Ordner „$name“ gibt es hier schon.');
      return;
    }
    try {
      final store = await AblageService.open();
      await store.add(name: AblageBrowse.folderMarker, folder: path, source: BytesSource(Uint8List(0)), modified: DateTime.now().millisecondsSinceEpoch);
      AblageAuto.requestSoon();
      await _load(quiet: true);
      _snack('Ordner „$name“ angelegt.');
    } on Object catch (e) {
      await _problem('Ordner nicht angelegt', '$e');
    }
  }

  Future<void> _addMenu() async {
    final c = await showModalBottomSheet<String>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(_folder.isEmpty ? 'Hinzufügen zu: Ablage' : 'Hinzufügen zu: $_folder', style: Theme.of(x).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ListTile(key: const Key('ablage-add-folder'), leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Neuer Ordner'), onTap: () => Navigator.pop(x, 'folder')),
            ListTile(key: const Key('ablage-add-extern'), leading: const Icon(Icons.upload_file), title: const Text('Externe Dateien hinzufügen'), onTap: () => Navigator.pop(x, 'files')),
            ListTile(key: const Key('ablage-add-doc'), leading: const Icon(Icons.description_outlined), title: const Text('Neues Dokument'), onTap: () => Navigator.pop(x, 'doc')),
            ListTile(key: const Key('ablage-add-sheet'), leading: const Icon(Icons.table_chart_outlined), title: const Text('Neue Tabelle'), onTap: () => Navigator.pop(x, 'sheet')),
            ListTile(key: const Key('ablage-add-pres'), leading: const Icon(Icons.slideshow), title: const Text('Neue Präsentation'), onTap: () => Navigator.pop(x, 'pres')),
          ],
        ),
      ),
    );
    if (!mounted || c == null) return;
    switch (c) {
      case 'folder':
        await _newFolder();
      case 'files':
        await _addFiles();
      case 'doc':
        await _newFeder(FederKind.doc);
      case 'sheet':
        await _newFeder(FederKind.sheet);
      case 'pres':
        await _newFeder(FederKind.pres);
    }
  }

  /// Neues leeres Feder-Dokument bzw. neue Tabelle direkt im aktuellen Ablage-Ordner anlegen und öffnen.
  Future<void> _newFeder(FederKind kind) async {
    // Vorlagen: dieselben wie unter „Dokumente“ (Ordner „Vorlagen“); leer bleibt die erste Wahl.
    String? template;
    if (kind == FederKind.doc) {
      final names = Documents.list(Documents.templatesDir).docs;
      if (names.isNotEmpty) {
        final pick = await showModalBottomSheet<String>(
          useRootNavigator: false,
          context: context,
          builder: (x) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: Text('Neues Dokument aus …')),
                ListTile(key: const Key('ablage-tpl-empty'), leading: const Icon(Icons.insert_drive_file_outlined), title: const Text('Leerem Dokument'), onTap: () => Navigator.pop(x, '')),
                for (final n in names) ListTile(key: Key('ablage-tpl-$n'), leading: const Icon(Icons.article_outlined), title: Text(n), onTap: () => Navigator.pop(x, n)),
              ],
            ),
          ),
        );
        if (pick == null || !mounted) return;
        if (pick.isNotEmpty) template = pick;
      }
    }
    if (kind == FederKind.pres && Presentations.templates().isNotEmpty) {
      final pick = await _pickPresTemplate();
      if (pick == null || !mounted) return;
      if (pick.isNotEmpty) template = pick;
    }
    final title = switch (kind) { FederKind.doc => 'Neues Dokument', FederKind.sheet => 'Neue Tabelle', FederKind.pres => 'Neue Präsentation' };
    final raw = await _askText(title, title);
    final base = raw == null ? null : AblageBrowse.cleanFileName(raw);
    if (base == null) return;
    final name = base.toLowerCase().endsWith(kind.extension) ? base : '$base${kind.extension}';
    try {
      final store = await AblageService.open();
      final FederDoc fresh = template == null || kind != FederKind.doc ? FederDoc() : (await Documents.load('${Documents.templatesDir}/$template')).instantiate();
      final deck = template == null || kind != FederKind.pres ? PresCodec.blank() : await Presentations.load('${Presentations.templatesDir}/$template');
      final bytes = switch (kind) { FederKind.doc => fresh.toBytes(), FederKind.sheet => Uint8List.fromList(utf8.encode(Workbook().toJsonString())), FederKind.pres => PresCodec.encodeBytes(deck) };
      final r = await AblageFeder.put(store, name: name, bytes: bytes, folder: _folder, existing: _scan?.docs ?? const []);
      AblageAuto.requestSoon();
      await _load(quiet: true);
      if (!mounted) return;
      final d = _scan?.docs.where((x) => x.metaFile == r.native.metaFile).firstOrNull ?? r.native;
      await _editFeder(d);
    } on Object catch (e) {
      await _problem('Nicht angelegt', '$title: Anlegen ist nicht gelungen. $e');
    }
  }

  /// `''` = leer, sonst der Name der Vorlage, `null` = abgebrochen.
  Future<String?> _pickPresTemplate() => showModalBottomSheet<String>(
    useRootNavigator: false,
    context: context,
    builder: (x) {
      var names = Presentations.templates();
      return SafeArea(
        child: StatefulBuilder(
          builder: (x, refresh) => ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Neue Präsentation aus …')),
              ListTile(key: const Key('ablage-pres-empty'), leading: const Icon(Icons.insert_drive_file_outlined), title: const Text('Leerer Präsentation'), onTap: () => Navigator.pop(x, '')),
              for (final n in names)
                ListTile(
                  key: Key('ablage-pres-tpl-$n'),
                  leading: const Icon(Icons.slideshow_outlined),
                  title: Text(n),
                  onTap: () => Navigator.pop(x, n),
                  trailing: IconButton(
                    tooltip: 'Vorlage löschen',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final yes = await showDialog<bool>(
                        useRootNavigator: false,
                        context: x,
                        builder: (c) => AlertDialog(
                          title: Text('Vorlage „$n“ löschen?'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
                          ],
                        ),
                      );
                      if (yes != true) return;
                      await Presentations.deleteTemplate(n);
                      if (x.mounted) refresh(() => names = Presentations.templates());
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  /// Mittelfenster für Dinge, die man nicht übersehen darf (Fehler, Konflikte).
  Future<void> _problem(String title, String text) {
    if (!mounted) return Future.value();
    return showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(title: Text(title), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('OK'))]),
    );
  }

  Future<void> _addFiles() async {
    final folder = _folder;
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked == null || picked.isEmpty || !mounted) return;
      final paths = [for (final f in picked) if (f.path != null) f.path!];
      if (paths.isEmpty) return;
      final tmp = (await getTemporaryDirectory()).path;
      final store = await AblageService.open();
      final existing = _scan?.docs ?? const <AblageDoc>[];
      var cancel = false;
      final msg = ValueNotifier<String>('Lege ab …');
      unawaited(
        showDialog<void>(
          useRootNavigator: false,
          barrierDismissible: false,
          context: context,
          builder: (x) => AlertDialog(
            title: const Text('Dateien hinzufügen'),
            content: ValueListenableBuilder<String>(valueListenable: msg, builder: (_, v, _) => Text(v)),
            actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
          ),
        ),
      );
      ImportReport? report;
      String? fail;
      try {
        report = await AblageShare.addFiles(
          store,
          paths,
          folder: folder,
          existing: existing,
          deleteTemp: (p) => p.startsWith(tmp),
          cancelled: () => cancel,
          onProgress: (i, n, path, done, size) => msg.value = 'Datei ${i + 1} von $n\n${path.split('/').last}\n${_size(done)} von ${_size(size)}',
        );
      } on Object catch (e) {
        fail = '$e';
      } finally {
        if (mounted) Navigator.of(context).pop();
        msg.dispose();
      }
      AblageAuto.requestSoon();
      await _load(quiet: true);
      if (fail != null) {
        _snack('Das hat nicht geklappt: $fail');
      } else if (report != null) {
        final ok = report.entries.where((e) => e.status == ImportStatus.ok).length;
        final bad = report.entries.where((e) => e.status == ImportStatus.failed).toList();
        _snack(
          bad.isEmpty
              ? (report.cancelled ? '$ok abgelegt, Rest abgebrochen.' : (ok == 1 ? 'Eine Datei geprüft abgelegt.' : '$ok Dateien geprüft abgelegt.'))
              : '$ok abgelegt, ${bad.length} fehlgeschlagen: ${bad.first.error}',
        );
      }
    } on Object catch (e) {
      _snack('Auswahl hat nicht geklappt: $e');
    }
  }

  Future<void> _trashPage() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => AblageTrashPage(scan: _scan!)));
    if (mounted) await _load(quiet: true);
  }

  // ---- Aufbau ----------------------------------------------------------------------------------

  Widget _info2(IconData icon, String title, String text, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );

  Widget _crumbs() {
    final parts = _folder.isEmpty ? <String>[] : _folder.split('/');
    final chips = <Widget>[
      InkWell(onTap: _folder.isEmpty ? null : () => _enter(''), child: const Padding(padding: EdgeInsets.all(6), child: Text('Ablage'))),
    ];
    for (var i = 0; i < parts.length; i++) {
      final path = parts.sublist(0, i + 1).join('/');
      chips
        ..add(const Icon(Icons.chevron_right, size: 16))
        ..add(InkWell(onTap: path == _folder ? null : () => _enter(path), child: Padding(padding: const EdgeInsets.all(6), child: Text(parts[i]))));
    }
    return SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: Row(children: chips));
  }

  PreferredSizeWidget? _bar(AblageScan? scan) {
    if (_selecting && scan != null) {
      final docs = [for (final d in scan.docs) if (_selected.contains(d.metaFile)) d];
      return AppBar(
        leading: IconButton(tooltip: 'Auswahl beenden', icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear)),
        title: Text('${_selected.length} ausgewählt'),
        actions: [
          IconButton(
            tooltip: 'Alle in diesem Ordner',
            icon: const Icon(Icons.select_all),
            onPressed: () {
              final l = AblageBrowse.list(scan.docs, _folder, query: _query);
              setState(() => _selected.addAll([for (final d in l.files) d.metaFile]));
            },
          ),
          IconButton(key: const Key('ablage-sel-use'), tooltip: 'Verwenden in …', icon: const Icon(Icons.send_and_archive_outlined), onPressed: () => _use([for (final d in docs) if (!d.conflictCopy) d])),
          IconButton(key: const Key('ablage-sel-move'), tooltip: 'Verschieben', icon: const Icon(Icons.drive_file_move_outlined), onPressed: () => _moveDocs([for (final d in docs) if (!d.conflictCopy) d])),
          IconButton(key: const Key('ablage-sel-trash'), tooltip: 'In den Papierkorb', icon: const Icon(Icons.delete_outline), onPressed: () => _trashDocs([for (final d in docs) if (!d.conflictCopy) d])),
        ],
      );
    }
    if (_searching) {
      return AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: _back),
        title: TextField(contextMenuBuilder: federContextMenu, 
          key: const Key('ablage-search'),
          controller: _searchCtl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'In Namen und Inhalten suchen', border: InputBorder.none),
          onChanged: _onQuery,
        ),
      );
    }
    return AppBar(
      automaticallyImplyLeading: false,
      leading: _folder.isEmpty ? null : IconButton(tooltip: 'Eine Ebene höher', icon: const Icon(Icons.arrow_back), onPressed: _back),
      title: Text(_folder.isEmpty ? 'Ablage' : _folder.split('/').last),
      actions: [
        IconButton(key: const Key('ablage-search-btn'), tooltip: 'Suchen', icon: const Icon(Icons.search), onPressed: scan == null ? null : () => setState(() => _searching = true)),
        IconButton(
          key: const Key('ablage-new-folder-btn'),
          tooltip: 'Neuer Ordner',
          icon: const Icon(Icons.create_new_folder_outlined),
          onPressed: _newFolder,
        ),
        if (stows.ablageSync.value)
          ValueListenableBuilder<bool>(
            valueListenable: AblageService.running,
            builder: (_, running, _) => running
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(key: const Key('ablage-sync-btn'), tooltip: 'Jetzt mit Nextcloud abgleichen', icon: const Icon(Icons.sync), onPressed: _syncNow),
          ),
        PopupMenuButton<Object>(
          key: const Key('ablage-sort-menu'),
          tooltip: 'Sortieren',
          icon: const Icon(Icons.sort),
          onSelected: (v) {
            setState(() {
              if (v is AblageSort) {
                if (_sort == v) {
                  _asc = !_asc;
                } else {
                  _sort = v;
                  _asc = v == AblageSort.name || v == AblageSort.type;
                }
              } else {
                _asc = !_asc;
              }
              _lastSort = _sort;
              _lastAsc = _asc;
            });
          },
          itemBuilder: (_) => [
            for (final s in AblageSort.values)
              CheckedPopupMenuItem<Object>(
                value: s,
                checked: _sort == s,
                child: Text(s.label),
              ),
            const PopupMenuDivider(),
            PopupMenuItem<Object>(value: 'dir', child: Text(_asc ? 'Aufsteigend (zum Umdrehen tippen)' : 'Absteigend (zum Umdrehen tippen)')),
          ],
        ),
        PopupMenuButton<String>(
          key: const Key('ablage-more'),
          onSelected: (v) async {
            switch (v) {
              case 'setup':
                await _openSetup();
              case 'trash':
                await _trashPage();
              case 'reload':
                await _load();
              case 'sync':
                await AblageService.syncNow();
              case 'templates':
                await _pushOld('Vorlagen', DocTemplatesPage(targetFolder: _folder.isEmpty ? FederKind.doc.root : _folder));
                await _load(quiet: true);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'trash', child: Text('Papierkorb')),
            if (stows.ablageSync.value) const PopupMenuItem(value: 'sync', child: Text('Jetzt abgleichen')),
            const PopupMenuItem(value: 'reload', child: Text('Neu einlesen')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'templates', child: Text('Dokument-Vorlagen verwalten')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'setup', child: Text('Speicherort, Abgleich, Prüfung …')),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!AblageService.unlocked) {
      return _info2(Icons.lock_outline, 'Verschlüsselung nicht aktiv', 'Die Ablage braucht den Feder-Schlüssel. Bitte erst die Verschlüsselung einrichten und entsperren.');
    }
    if (!AblageService.hasLocation) {
      return _info2(
        Icons.folder_open,
        'Noch kein Speicherort gewählt',
        'Wähle einen Ordner, am besten auf der SD-Karte. Dort liegen die Dateien verschlüsselt.',
        action: FilledButton(key: const Key('ablage-setup'), onPressed: _openSetup, child: const Text('Ablage einrichten')),
      );
    }
    final scan = _scan;
    var listing = scan == null ? null : AblageBrowse.list(scan.docs, _folder, sort: _sort, ascending: _asc, query: _query);
    if (scan != null && listing != null && _query.trim().isNotEmpty) {
      listing = AblageListing(folders: const [], files: _searchFiles(scan, listing));
    }
    return PopScope(
      canPop: _folder.isEmpty && !_selecting && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: _bar(scan),
        floatingActionButton: scan == null || _selecting
            ? null
            : FloatingActionButton.extended(key: const Key('ablage-add'), onPressed: _addMenu, icon: const Icon(Icons.note_add_outlined), label: const Text('Hinzufügen')),
        body: Column(
          children: [
            if (_folder.isEmpty && !_searching && !_selecting)
              ListTile(
                key: const Key('ablage-archive'),
                leading: const Icon(Icons.lock_outline),
                title: const Text('Archiv'),
                subtitle: const Text('Eigener Schlüssel, nur auf diesem Gerät, ohne Abgleich'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ArchivePage())),
              ),
            ListenableBuilder(
              listenable: Listenable.merge([AblageService.running, AblageService.status, AblageService.progress]),
              builder: (_, _) {
                if (!AblageService.running.value) return const SizedBox.shrink();
                final p = AblageService.progress.value;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(value: p != null && p.$2 > 0 ? p.$1 / p.$2 : null),
                    Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(AblageService.status.value.isEmpty ? 'Abgleich läuft …' : AblageService.status.value, style: Theme.of(context).textTheme.bodySmall)),
                  ],
                );
              },
            ),
            if (!_searching && !_selecting) Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: _crumbs()),
            if (_busy) const LinearProgressIndicator(),
            if (_searching && _indexNote.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 4), child: Text(_indexNote, key: const Key('ablage-index-note'), style: Theme.of(context).textTheme.bodySmall)),
            if (_error != null)
              ListTile(key: const Key('ablage-error'), leading: const Icon(Icons.error_outline), title: Text(_error!), trailing: TextButton(onPressed: _load, child: const Text('Nochmal'))),
            Expanded(
              child: listing == null
                  ? (_busy || _error != null ? const SizedBox.shrink() : const Center(child: CircularProgressIndicator()))
                  : _list(listing, scan!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _subtitle(AblageDoc d, bool showAdded) {
    final info = Text(
      [
        if (_query.isNotEmpty && d.folder.isNotEmpty) d.folder,
        AblageBrowse.typeLabel(d.name),
        _size(d.size),
        if (showAdded) 'abgelegt ${_date(d.addedAt)}' else if (d.modified > 0) _date(d.modified),
        if (d.conflictCopy) 'Konflikt-Kopie',
      ].join(' · '),
    );
    final snip = _query.isEmpty ? '' : (_hits[d.id]?.snippet ?? '');
    if (snip.isEmpty) return info;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        info,
        Text(snip, key: Key('ablage-snippet-${d.metaFile}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  static var _favOpen = true;

  /// Die Favoriten, die es (noch) gibt, nach Namen.
  List<AblageDoc> _favorites(AblageScan scan) {
    final fav = Favorites.instance;
    return [for (final d in scan.docs) if (!d.conflictCopy && fav.isAblageFav(d.id)) d]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<AblageFolderEntry> _favoriteFolders(AblageScan scan) {
    final out = <AblageFolderEntry>[
      for (final p in Favorites.instance.ablageFolders)
        for (final f in AblageBrowse.list(scan.docs, AblageBrowse.parentOf(p)).folders)
          if (f.path == p) f,
    ];
    return out..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Widget _list(AblageListing l, AblageScan scan) {
    // Nur auf der obersten Ebene, nicht beim Suchen oder Auswählen.
    final favs = _folder.isEmpty && !_searching && !_selecting ? _favorites(scan) : const <AblageDoc>[];
    final favDirs = _folder.isEmpty && !_searching && !_selecting ? _favoriteFolders(scan) : const <AblageFolderEntry>[];
    final favCount = favDirs.length + favs.length;
    if (l.folders.isEmpty && l.files.isEmpty && favCount == 0) {
      return _info2(
        _query.isEmpty ? Icons.inbox_outlined : Icons.search_off,
        _query.isEmpty ? 'Hier ist nichts.' : 'Keine Treffer.',
        _query.isEmpty ? 'Mit „Dateien hinzufügen“ legst du Dateien hier ab.' : 'Gesucht wird in Namen und Inhalten. Bilder und gescannte PDF ohne Textebene findest du nur über den Namen.',
      );
    }
    final showAdded = _sort == AblageSort.added;
    final head = favCount == 0 ? 0 : 2 + (_favOpen ? favCount : 0);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: head + l.folders.length + l.files.length,
      itemBuilder: (context, index) {
        if (index < head) {
          if (index == 0) {
            return ListTile(
              key: const Key('ablage-fav-head'),
              dense: true,
              leading: const Icon(Icons.star, color: Colors.amber),
              title: Text('Favoriten ($favCount)', style: Theme.of(context).textTheme.titleSmall),
              trailing: Icon(_favOpen ? Icons.expand_less : Icons.expand_more),
              onTap: () => setState(() => _favOpen = !_favOpen),
            );
          }
          if (index == head - 1) return const Divider();
          final n = index - 1;
          return n < favDirs.length ? _folderTile(favDirs[n], favorite: true) : _fileTile(favs[n - favDirs.length], scan, favorite: true);
        }
        final i = index - head;
        if (i < l.folders.length) return _folderTile(l.folders[i]);
        return _fileTile(l.files[i - l.folders.length], scan, showAdded: showAdded);
      },
    );
  }

  /// Ein Ordner; [favorite]: die Zeile oben im Favoritenblock (mit Ortsangabe).
  Widget _folderTile(AblageFolderEntry f, {bool favorite = false}) {
    final isInbox = f.path == AblageBrowse.inbox;
    final on = Favorites.instance.isAblageFolderFav(f.path);
    final count = '${f.count} ${f.count == 1 ? 'Datei' : 'Dateien'}';
    final parent = AblageBrowse.parentOf(f.path);
    return ListTile(
      key: Key(favorite ? 'ablage-fav-folder-${f.path}' : 'ablage-folder-${f.path}'),
      leading: Icon(isInbox ? Icons.inbox_outlined : Icons.folder_outlined, color: Theme.of(context).colorScheme.primary),
      title: Text(f.name),
      subtitle: Text(
        favorite
            ? '${parent.isEmpty ? 'Ablage' : parent} · $count'
            : isInbox && f.count == 0
            ? 'leer · hierher kommt, was du mit Feder teilst'
            : '$count${isInbox ? ' · Eingang: später in die richtigen Ordner verschieben' : ''}',
      ),
      trailing: _selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key(favorite ? 'ablage-fav-folder-star-${f.path}' : 'ablage-folder-star-${f.path}'),
                  icon: Icon(on ? Icons.star : Icons.star_border, color: on ? Colors.amber : null),
                  tooltip: on ? 'Aus den Favoriten nehmen' : 'Zu den Favoriten',
                  onPressed: () => unawaited(Favorites.instance.toggleAblageFolder(f.path)),
                ),
                if (!isInbox) IconButton(key: Key(favorite ? 'ablage-fav-folder-menu-${f.path}' : 'ablage-folder-menu-${f.path}'), icon: const Icon(Icons.more_vert), tooltip: 'Ordner-Menü', onPressed: () => _folderMenu(f)),
              ],
            ),
      onTap: _selecting ? null : () => _enter(f.path),
      onLongPress: _selecting ? null : () => _folderMenu(f),
    );
  }

  /// Eine Datei; [favorite]: die Zeile oben im Favoritenblock (mit Ordnerangabe).
  Widget _fileTile(AblageDoc d, AblageScan scan, {bool favorite = false, bool showAdded = false}) {
        final sel = _selected.contains(d.metaFile);
        final local = scan.isLocal(d);
        return ListTile(
          key: Key(favorite ? 'ablage-fav-${d.metaFile}' : 'ablage-file-${d.metaFile}'),
          selected: sel,
          leading: _selecting
              ? Checkbox(value: sel, onChanged: (_) => _toggle(d))
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(_icon(d.name)),
                    if (!local) const Positioned(right: -6, bottom: -4, child: Icon(Icons.cloud_outlined, size: 14)),
                  ],
                ),
          title: Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: favorite ? Text('${d.folder.isEmpty ? 'Ablage' : d.folder} · ${_size(d.size)}') : _subtitle(d, showAdded),
          isThreeLine: _query.isNotEmpty && (_hits[d.id]?.snippet.isNotEmpty ?? false),
          trailing: _selecting
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!d.conflictCopy)
                      IconButton(
                        key: Key(favorite ? 'ablage-fav-star-${d.metaFile}' : 'ablage-star-${d.metaFile}'),
                        icon: Icon(Favorites.instance.isAblageFav(d.id) ? Icons.star : Icons.star_border, color: Favorites.instance.isAblageFav(d.id) ? Colors.amber : null),
                        tooltip: Favorites.instance.isAblageFav(d.id) ? 'Aus den Favoriten nehmen' : 'Zu den Favoriten',
                        onPressed: () => unawaited(Favorites.instance.toggleAblage(d.id)),
                      ),
                    IconButton(icon: const Icon(Icons.more_vert), tooltip: 'Menü', onPressed: () => _docMenu(d)),
                  ],
                ),
          onTap: _selecting ? () => _toggle(d) : () => _open(d),
          // Im Favoritenblock öffnet langes Drücken das Menü; ausgewählt wird in der Liste darunter.
          onLongPress: favorite ? () => _docMenu(d) : () => _toggle(d),
        );
  }

  void _toggle(AblageDoc d) {
    setState(() {
      if (!_selected.remove(d.metaFile)) _selected.add(d.metaFile);
    });
  }
}
