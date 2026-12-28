import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/archive/archive_mirror_page.dart';
import 'package:saber/pages/archive/archive_folders.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_inbox.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/pages/archive/archive_backup_ui.dart';
import 'package:saber/pages/archive/archive_delete.dart';
import 'package:saber/pages/archive/archive_import_page.dart';
import 'package:saber/pages/archive/archive_overview_page.dart';
import 'package:saber/pages/archive/archive_release.dart';
import 'package:saber/pages/archive/archive_search_page.dart';
import 'package:saber/pages/archive/archive_viewer_page.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Eingang zum Archiv: Einrichtung, Sperrbildschirm oder Inhalt.
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key, this.session});

  /// In Tests vorgegeben.
  final ArchiveSession? session;

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  ArchiveSession? _session;
  var _folder = '';

  /// Ausgewählte Dokumente und Ordner (langes Antippen).
  final _docs = <String>{};
  final _folders = <String>{};
  String? _error;
  var _busy = false;
  var _wasOpen = false;

  @override
  void initState() {
    super.initState();
    // Im Archiv sind Bildschirmfotos und die Vorschau in der App-Übersicht immer gesperrt.
    unawaited(holdSecure(true));
    ArchiveInbox.openPages++;
    ArchiveInbox.files.addListener(_arrived);
    _init();
  }

  Future<void> _init() async {
    final s = widget.session ?? await ArchiveSession.instance();
    if (!mounted) return;
    s.addListener(_changed);
    if ((s.vault.config?.lockAfter ?? 1) == 0) s.lock();
    setState(() {
      _session = s;
      _wasOpen = s.unlocked;
    });
    if (s.unlocked) {
      _warmUp();
      _arrived();
    }
  }

  @override
  void dispose() {
    final s = _session;
    s?.removeListener(_changed);
    ArchiveInbox.openPages--;
    ArchiveInbox.files.removeListener(_arrived);
    if (s != null && (s.vault.config?.lockAfter ?? 1) == 0) s.lock();
    unawaited(holdSecure(false));
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  var _asking = false;

  /// Geteilte PDFs: erst den Zielort wählen, dann Vorschau und Import.
  Future<void> _importShared() async {
    final s = _session!;
    if (_asking) return;
    _asking = true;
    try {
      final target = await pickArchiveFolder(context, s, start: _folder);
      if (target == null || !mounted || !s.unlocked) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ArchiveImportPage(session: s, shared: ArchiveInbox.files.value, target: target)),
      );
    } finally {
      _asking = false;
      if (mounted) setState(() {});
    }
  }

  /// Etwas wurde geteilt (oder wartete beim Entsperren): gleich fragen, wohin.
  void _arrived() {
    _refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = _session;
      if (!mounted || s == null || !s.unlocked || s.importing || ArchiveInbox.files.value.isEmpty) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) unawaited(_importShared());
    });
  }

  void _changed() {
    if (!mounted) return;
    final open = _session!.unlocked;
    if (_wasOpen && !open) {
      // Alle Seiten und Fenster über dem Eingang schließen.
      final own = ModalRoute.of(context);
      if (own != null) Navigator.of(context).popUntil((r) => r == own);
      _folder = '';
      _docs.clear();
      _folders.clear();
    }
    if (!_wasOpen && open) {
      _warmUp();
      _arrived();
    }
    _wasOpen = open;
    setState(() {});
  }

  /// Startet die Suche schon beim Entsperren, damit die erste Eingabe sofort trifft.
  void _warmUp() => unawaited(_session!.searcher().then((_) {}, onError: (Object _) {}));

  Future<void> _search() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveSearchPage(session: _session!)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ArchiveLocked catch (e) {
      _error = e.message;
    } on KeystoreCancelled catch (e) {
      _error = e.message;
    } on KeystoreInvalidated {
      _error = 'Android hat den Geräteschlüssel verworfen (z. B. neuer Fingerabdruck). Deine Dokumente sind unversehrt: Öffne das Archiv mit dem Wiederherstellungsschlüssel.';
    } on Object catch (e) {
      _error = 'Das hat nicht geklappt (${e.runtimeType}).';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setup() => _run(() async {
    final s = _session!;
    final problem = await AndroidArchiveKeystore.biometricProblem();
    if (problem != null) throw ArchiveLocked(problem);
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Speicherort wählen'),
        content: const Text('Wähle gleich einen Ordner auf der SD-Karte oder im Gerätespeicher. Feder legt darin „Feder-Archiv“ an, alles verschlüsselt.\n\nNimm keinen Ordner, den eine Cloud-App automatisch hochlädt, und nicht den Ordner „Feder-Ablage“.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ordner wählen')),
        ],
      ),
    );
    if (go != true) return;
    final tree = await s.external(PdfLabNative.pickTree);
    if (tree == null || !mounted) return;
    if (Uri.decodeFull(tree.uri).contains('Feder-Ablage')) throw const ArchiveLocked('Dieser Ordner gehört zur Ablage. Bitte einen anderen wählen.');
    final pin = await askNewPin(context);
    if (pin == null || !mounted) return;
    final recovery = await confirmRecoveryKey(context);
    if (recovery == null) return;
    final key = await s.external(
      () => s.vault.create(
        tree: tree.uri,
        treeName: tree.name,
        pin: pin,
        recoveryBytes: recovery,
        files: ArchiveSession.safFiles(tree.uri),
      ),
    );
    await s.unlock(key);
  });

  Future<void> _unlock() => _run(() async {
    await unlockArchive(context, _session!);
  });

  Future<void> _recover() => _run(() async {
    final s = _session!;
    final c = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mit Wiederherstellungsschlüssel öffnen'),
        content: TextField(
          key: const Key('archive-recover-key'),
          controller: c,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Wiederherstellungsschlüssel des Archivs'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(key: const Key('archive-recover-ok'), onPressed: () => Navigator.pop(context, c.text), child: const Text('Weiter')),
        ],
      ),
    );
    if (key == null || !mounted) return;
    final pin = await askNewPin(context);
    if (pin == null) return;
    final k = await s.external(() => s.vault.recover(key, pin));
    await s.unlock(k);
  });

  Widget _gate() {
    final s = _session!;
    final setup = s.vault.config == null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 56),
              const SizedBox(height: 12),
              Text(
                setup
                    ? 'Das Archiv hat einen eigenen Schlüssel. Es wird nie mit der Nextcloud abgeglichen und steckt in keiner Sicherung der App. Geöffnet wird mit Fingerabdruck und eigener PIN.'
                    : s.importing
                    ? 'Gesperrt. Eine Arbeit läuft im Hintergrund weiter.'
                    : ArchiveInbox.files.value.isNotEmpty
                    ? 'Das Archiv ist gesperrt. Geteilte PDFs warten: ${ArchiveInbox.files.value.length}. Entsperre, um sie abzulegen.'
                    : 'Das Archiv ist gesperrt.',
                textAlign: TextAlign.center,
              ),
              ArchiveImportProgress(session: s),
              const SizedBox(height: 20),
              if (_busy)
                const CircularProgressIndicator()
              else ...[
                FilledButton.icon(
                  key: Key(setup ? 'archive-setup' : 'archive-unlock'),
                  onPressed: setup ? _setup : _unlock,
                  icon: Icon(setup ? Icons.add : Icons.fingerprint),
                  label: Text(setup ? 'Archiv einrichten' : 'Entsperren'),
                ),
                if (!setup) TextButton(key: const Key('archive-recover'), onPressed: _recover, child: const Text('PIN vergessen oder Fingerabdruck neu?')),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _newPin() => _run(() async {
    final s = _session!;
    final pin = await askNewPin(context);
    if (pin == null || !s.unlocked) return;
    await s.external(() => s.vault.changePin(s.key, pin));
    _note('Neue PIN gespeichert.');
  });

  Future<void> _newRecovery() => _run(() async {
    final s = _session!;
    final bytes = await confirmRecoveryKey(context);
    if (bytes == null || !s.unlocked) return;
    await s.vault.renewRecovery(s.key, bytes, s.files);
    _note('Neuer Wiederherstellungsschlüssel gilt. Den alten kannst du vernichten.');
  });

  void _note(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _lockTime() async {
    final s = _session!;
    const choices = {0: 'Bei jedem Öffnen', 60: 'Nach 1 Minute', 300: 'Nach 5 Minuten', 900: 'Nach 15 Minuten'};
    final pick = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Sperren ohne Bedienung'),
        children: [
          for (final e in choices.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, e.key),
              child: Text('${s.vault.config!.lockAfter == e.key ? '● ' : '○ '}${e.value}'),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text('Bildschirm aus oder Feder verlassen sperrt immer sofort.'),
          ),
        ],
      ),
    );
    if (pick == null || !s.unlocked) return;
    s.vault.save(s.vault.config!.copyWith(lockAfter: pick));
    s.touch();
  }

  static List<String> _failuresFirst(List<String> lines) => [
    for (final l in lines)
      if (l.startsWith('FEHLER')) l,
    for (final l in lines)
      if (!l.startsWith('FEHLER')) l,
  ];

  Future<void> _reports() async {
    final reports = _session!.catalog.reports;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Importberichte')),
          body: reports.isEmpty
              ? const Center(child: Text('Noch kein Import.'))
              : ListView(
                  children: [
                    for (final r in reports)
                      ExpansionTile(
                        title: Text(DateTime.fromMillisecondsSinceEpoch(r.at).toString().substring(0, 16)),
                        subtitle: Text(r.title),
                        children: [Padding(padding: const EdgeInsets.all(12), child: SelectableText(_failuresFirst(const LineSplitter().convert(r.body)).take(500).join('\n')))],
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _mirror() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveMirrorPage(session: _session!, target: _folder)));
    if (mounted) setState(() {});
  }

  Future<void> _import({required bool folder}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArchiveImportPage(session: _session!, pickFolder: folder, target: _folder),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _open(ArchiveDoc d) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveViewerPage(session: _session!, doc: d)));
  }

  bool get _selecting => _docs.isNotEmpty || _folders.isNotEmpty;

  String _path(String name) => _folder.isEmpty ? name : '$_folder/$name';

  void _toggle(Set<String> set, String value) {
    _session!.touch();
    setState(() => set.contains(value) ? set.remove(value) : set.add(value));
  }

  void _clearSelection() => setState(() {
    _docs.clear();
    _folders.clear();
  });

  /// Die Auswahl samt Inhalt gewählter Ordner, jedes Dokument einmal.
  List<ArchiveDoc> _selected() {
    if (!_session!.unlocked) return const [];
    final c = _session!.catalog;
    return {
      for (final id in _docs) id: ?c.byId(id),
      for (final f in _folders)
        for (final d in c.under(f)) d.id: d,
    }.values.toList();
  }

  Future<void> _release(ArchiveAction action, {bool everything = false}) async {
    final docs = everything ? _session!.catalog.under('') : _selected();
    await releaseDocuments(context, _session!, action, docs);
    if (mounted) _clearSelection();
  }

  /// Ändert den Katalog; nicht während eines Imports oder Exports.
  Future<bool> _edit(void Function(ArchiveCatalog c) change) async {
    final s = _session!;
    if (!s.unlocked) return false;
    if (s.importing) {
      _note('Bitte warte, bis die laufende Arbeit fertig ist.');
      return false;
    }
    await s.runJob((c, _, _) async => change(c));
    s.touch();
    if (mounted) setState(() {});
    return true;
  }

  Future<void> _newFolder() async {
    final name = await askArchiveName(context, 'Neuer Ordner');
    if (name != null) await _edit((c) => c.createFolder(_path(name)));
  }

  Future<void> _rename() async {
    final s = _session!;
    if (_folders.length == 1) {
      final from = _folders.single;
      final at = from.lastIndexOf('/');
      final name = await askArchiveName(context, 'Ordner umbenennen', from.substring(at + 1));
      if (name == null || !s.unlocked) return;
      final to = at < 0 ? name : '${from.substring(0, at)}/$name';
      if (to == from) return;
      if (s.catalog.hasFolder(to)) return _note('Diesen Ordner gibt es schon.');
      if (await _edit((c) => c.moveFolder(from, to))) _clearSelection();
    } else {
      final d = s.catalog.byId(_docs.single);
      if (d == null) return;
      var name = await askArchiveName(context, 'Dokument umbenennen', d.name);
      if (name == null) return;
      if (!name.toLowerCase().endsWith('.pdf')) name = '$name.pdf';
      if (await _edit((c) => c.renameDoc(d.id, name!))) _clearSelection();
    }
  }

  Future<void> _move() async {
    final s = _session!;
    final folders = _folders.toList();
    final docs = _docs.toList();
    final target = await pickArchiveFolder(context, s, blocked: folders.toSet());
    if (target == null || !s.unlocked) return;
    String newPath(String from) {
      final name = from.substring(from.lastIndexOf('/') + 1);
      return target.isEmpty ? name : '$target/$name';
    }

    if (folders.any((f) => newPath(f) != f && s.catalog.hasFolder(newPath(f)))) return _note('Im Ziel gibt es schon einen Ordner mit diesem Namen.');
    final done = await _edit((c) {
      c.moveDocs(docs, target);
      for (final f in folders) {
        if (newPath(f) != f) c.moveFolder(f, newPath(f));
      }
    });
    if (done) _clearSelection();
  }

  Future<void> _delete() async {
    final s = _session!;
    final folders = _folders.toList();
    final docs = _selected();
    if (docs.isNotEmpty) {
      if (!await trashDocuments(context, s, docs)) return;
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Leere Ordner löschen?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('archive-folder-delete-ok'), onPressed: () => Navigator.pop(context, true), child: const Text('Löschen')),
          ],
        ),
      );
      if (ok != true) return;
    }
    final done = await _edit((c) {
      for (final f in folders) {
        c.removeFolder(f);
      }
    });
    if (done && mounted) _clearSelection();
  }

  Widget _home() {
    final s = _session!;
    final l = s.catalog.list(_folder);
    final job = s.catalog.job;
    return ListView(
      children: [
        if (_busy) const LinearProgressIndicator(),
        ArchiveImportProgress(session: s),
        if (ArchiveInbox.files.value.isNotEmpty && !s.importing)
          ListTile(
            key: const Key('archive-shared'),
            leading: const Icon(Icons.move_to_inbox),
            title: Text('Geteilte PDFs ins Archiv legen (${ArchiveInbox.files.value.length})'),
            onTap: () => unawaited(_importShared()),
          ),
        if (_error != null) ListTile(title: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const ListTile(
          dense: true,
          leading: Icon(Icons.info_outline),
          title: Text('Lass die Originale liegen, bis du Export und Zurückholen selbst geprüft hast.'),
        ),
        if (_folder.isEmpty && s.catalog.lastExport != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.enhanced_encryption),
            title: Text(
              'Letzter vollständiger Export: ${DateTime.fromMillisecondsSinceEpoch(s.catalog.lastExport!).toString().substring(0, 16)} · '
              'seitdem neu: ${s.catalog.addedSince(s.catalog.lastExport!)}',
            ),
          ),
        if (job != null && !s.importing)
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: const Text('Unterbrochenen Import fortsetzen'),
            subtitle: Text(job.label),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveImportPage(session: s, resume: true)));
              if (mounted) setState(() {});
            },
          ),
        for (final f in l.folders)
          ListTile(
            leading: Icon(_folders.contains(_path(f.name)) ? Icons.check_circle : Icons.folder_outlined),
            selected: _folders.contains(_path(f.name)),
            title: Text(f.name),
            trailing: Text('${f.count}'),
            onTap: () => _selecting ? _toggle(_folders, _path(f.name)) : setState(() => _folder = _path(f.name)),
            onLongPress: () => _toggle(_folders, _path(f.name)),
          ),
        for (final d in l.docs)
          ListTile(
            leading: Icon(_docs.contains(d.id) ? Icons.check_circle : Icons.picture_as_pdf_outlined),
            selected: _docs.contains(d.id),
            title: Text(d.name),
            subtitle: Text('${archiveSize(d.size)} · ${d.pages} Seiten${d.version > 1 ? ' · Fassung ${d.version}' : ''}'),
            onTap: () => _selecting ? _toggle(_docs, d.id) : _open(d),
            onLongPress: () => _toggle(_docs, d.id),
          ),
        if (l.folders.isEmpty && l.docs.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Hier ist noch nichts. Über „Importieren“ kommen PDFs dazu.'))),
        const SizedBox(height: 96),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final open = s != null && s.unlocked;
    return Listener(
      onPointerDown: (_) => s?.touch(),
      child: PopScope(
        canPop: !open || (_folder.isEmpty && !_selecting),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_selecting) {
            _clearSelection();
          } else {
            setState(() => _folder = _folder.contains('/') ? _folder.substring(0, _folder.lastIndexOf('/')) : '');
          }
        },
        child: Scaffold(
          appBar: AppBar(
            leading: open && _selecting ? IconButton(tooltip: 'Auswahl aufheben', onPressed: _clearSelection, icon: const Icon(Icons.close)) : null,
            title: Text(open && _selecting ? '${_docs.length + _folders.length} gewählt' : (!open || _folder.isEmpty ? 'Archiv' : _folder)),
            actions: [
              if (open && _selecting) ...[
                if (_docs.length + _folders.length == 1)
                  IconButton(key: const Key('archive-rename'), tooltip: 'Umbenennen', onPressed: () => unawaited(_rename()), icon: const Icon(Icons.drive_file_rename_outline)),
                IconButton(key: const Key('archive-move'), tooltip: 'Verschieben', onPressed: () => unawaited(_move()), icon: const Icon(Icons.drive_file_move_outline)),
                // Auf schmalen Bildschirmen passen nicht alle Symbole nebeneinander.
                for (final a in ArchiveAction.values)
                  if (MediaQuery.sizeOf(context).width >= 600 || a == ArchiveAction.share || a == ArchiveAction.delete)
                    IconButton(key: Key('archive-action-${a.name}'), tooltip: a.label, onPressed: () => unawaited(a == ArchiveAction.delete ? _delete() : _release(a)), icon: Icon(a.icon)),
                if (MediaQuery.sizeOf(context).width < 600)
                  PopupMenuButton<ArchiveAction>(
                    key: const Key('archive-selection-menu'),
                    onSelected: (a) => unawaited(_release(a)),
                    itemBuilder: (context) => [
                      for (final a in ArchiveAction.values)
                        if (a != ArchiveAction.share && a != ArchiveAction.delete) PopupMenuItem(value: a, child: Text(a.label)),
                    ],
                  ),
              ],
              if (open && !_selecting) ...[
                IconButton(key: const Key('archive-search'), tooltip: 'Suchen', onPressed: _search, icon: const Icon(Icons.search)),
                IconButton(key: const Key('archive-lock'), tooltip: 'Jetzt sperren', onPressed: s.lock, icon: const Icon(Icons.lock)),
                PopupMenuButton<VoidCallback>(
                  key: const Key('archive-menu'),
                  onSelected: (f) => f(),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: () => unawaited(exportEncrypted(context, s, s.catalog.under(''), everything: true).then((_) => _refresh())),
                      child: const Text('Alles exportieren (verschlüsselt)'),
                    ),
                    PopupMenuItem(value: () => unawaited(restoreEncrypted(context, s).then((_) => _refresh())), child: const Text('Aus Export zurückholen')),
                    PopupMenuItem(value: () => unawaited(_release(ArchiveAction.export, everything: true)), child: const Text('Alles exportieren (unverschlüsselt)')),
                    PopupMenuItem(value: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveOverviewPage(session: s))), child: const Text('PDFs ohne Text')),
                    PopupMenuItem(value: () => unawaited(_reports()), child: const Text('Importberichte')),
                    PopupMenuItem(
                      value: () => unawaited(
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => ArchiveTrashPage(session: s)))
                            .then((_) => _refresh()),
                      ),
                      child: const Text('Papierkorb'),
                    ),
                    PopupMenuItem(value: () => unawaited(_newPin()), child: const Text('PIN ändern')),
                    PopupMenuItem(value: () => unawaited(_newRecovery()), child: const Text('Neuer Wiederherstellungsschlüssel')),
                    PopupMenuItem(value: () => unawaited(_lockTime()), child: const Text('Sperrzeit')),
                    CheckedPopupMenuItem(
                      checked: s.vault.config!.namesInSearch,
                      value: () => unawaited(s.setNamesInSearch(!s.vault.config!.namesInSearch)),
                      child: const Text('Dateinamen in der Gesamtsuche, auch gesperrt'),
                    ),
                    PopupMenuItem(value: () => unawaited(wipeArchive(context, s)), child: const Text('Archiv leeren')),
                  ],
                ),
              ],
            ],
          ),
          floatingActionButton: !open || _selecting
              ? null
              : FloatingActionButton.extended(
                  key: const Key('archive-import'),
                  onPressed: () async {
                    if (s.importing) {
                      _note('Es läuft schon ein Import. Bitte warte, bis er fertig ist.');
                      return;
                    }
                    final folder = await showModalBottomSheet<bool>(
                      context: context,
                      builder: (context) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              key: const Key('archive-new-folder'),
                              leading: const Icon(Icons.create_new_folder_outlined),
                              title: const Text('Neuer Ordner'),
                              onTap: () {
                                Navigator.pop(context);
                                unawaited(_newFolder());
                              },
                            ),
                            ListTile(leading: const Icon(Icons.folder_outlined), title: const Text('Ordner mit Unterordnern'), onTap: () => Navigator.pop(context, true)),
                            ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Einzelne PDFs'), onTap: () => Navigator.pop(context, false)),
                            ListTile(
                              key: const Key('archive-mirror'),
                              leading: const Icon(Icons.sync_outlined),
                              title: const Text('Ordner abgleichen'),
                              subtitle: const Text('Neues und Geändertes übernehmen, nichts doppelt'),
                              onTap: () {
                                Navigator.pop(context);
                                unawaited(_mirror());
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                    if (folder != null && mounted && s.unlocked) await _import(folder: folder);
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Neu / Import'),
                ),
          body: s == null ? const Center(child: CircularProgressIndicator()) : (open ? _home() : _gate()),
        ),
      ),
    );
  }
}
