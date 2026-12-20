import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/prefs.dart';

/// Feder-Ablage: verschlüsselte Dokumentenablage im gewählten Ordner (Phase 2: Speicherort, Import, Prüfung).
class AblagePage extends StatefulWidget {
  const AblagePage({super.key});

  @override
  State<AblagePage> createState() => _AblagePageState();
}

class _AblagePageState extends State<AblagePage> {
  AblageScan? _scan;
  String? _error;
  var _busy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!AblageService.unlocked || !AblageService.hasLocation) {
      setState(() => _scan = null);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = 'Lese die Ablage …';
    });
    try {
      final store = await AblageService.open();
      final scan = await store.scan();
      if (mounted) setState(() => _scan = scan);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickLocation() async {
    final r = await PdfLabNative.pickTree();
    if (r == null) return;
    stows.ablageTree.value = r.uri;
    stows.ablageTreeName.value = r.name;
    await _load();
  }

  static String _size(int b) => b >= 1024 * 1024 * 1024
      ? '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB'
      : b >= 1024 * 1024
      ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(b / 1024).toStringAsFixed(1)} KB';

  Future<void> _import() async {
    final src = await PdfLabNative.pickTree();
    if (src == null) return;
    if (src.uri == stows.ablageTree.value) {
      _snack('Der Quellordner darf nicht der Ablage-Ordner sein.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Lese den Quellordner …';
    });
    List<ImportCandidate> items;
    try {
      items = await AblageImporter.walk(src.uri);
    } on Object catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('Quellordner nicht lesbar: $e');
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final folders = {for (final i in items) i.folder}.length;
    final total = items.fold<int>(0, (a, i) => a + (i.size < 0 ? 0 : i.size));
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('ablage-import-overview'),
        title: const Text('Import – Übersicht'),
        content: Text(
          '${items.length} Dateien in $folders Ordnern, zusammen ${_size(total)}.\n\n'
          'Feder verschlüsselt jede Datei, liest sie danach zurück und prüft sie mit einer Prüfsumme. '
          'Die Quelldateien bleiben unverändert. Gelöscht wird nur, wenn du es nach dem Bericht ausdrücklich bestätigst.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('ablage-import-go'), onPressed: items.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Importieren')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await _runImport(items);
  }

  Future<void> _runImport(List<ImportCandidate> items) async {
    final progress = ValueNotifier<String>('Starte …');
    var cancel = false;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Import läuft'),
          content: ValueListenableBuilder<String>(valueListenable: progress, builder: (context, v, child) => Text(v)),
          actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
        ),
      ),
    );
    ImportReport? report;
    String? fail;
    try {
      final store = await AblageService.open();
      final scan = await store.scan();
      report = await AblageImporter(store).run(
        items,
        existing: scan.docs,
        cancelled: () => cancel,
        onProgress: (i, n, path, done, size) => progress.value = 'Datei ${i + 1} von $n\n$path\n${_size(done)} von ${_size(size)}',
      );
    } on Object catch (e) {
      fail = '$e';
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    await _load();
    if (!mounted) return;
    if (report == null) {
      _snack('Import nicht möglich: $fail');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AblageReportPage(report: report!)));
    if (mounted) await _load();
  }

  Future<void> _verifyAll() async {
    final scan = _scan;
    if (scan == null) return;
    final progress = ValueNotifier<String>('Starte …');
    var cancel = false;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Prüfung läuft'),
          content: ValueListenableBuilder<String>(valueListenable: progress, builder: (context, v, child) => Text(v)),
          actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
        ),
      ),
    );
    final bad = <String>[];
    var checked = 0;
    try {
      final store = await AblageService.open();
      for (final d in scan.docs) {
        if (cancel) break;
        progress.value = 'Prüfe ${checked + 1} von ${scan.docs.length}\n${d.path}';
        try {
          final m = await store.measure(d);
          if (m.size != d.size || m.sha256 != d.sha256) bad.add('${d.path}: Inhalt weicht ab');
        } on Object catch (e) {
          bad.add('${d.path}: $e');
        }
        checked++;
      }
    } on Object catch (e) {
      bad.add('$e');
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('ablage-verify-result'),
        title: Text(bad.isEmpty ? 'Alles in Ordnung' : 'Probleme gefunden'),
        content: SingleChildScrollView(child: Text(bad.isEmpty ? '$checked Dokumente entschlüsselt und mit ihrer Prüfsumme verglichen. Keine Abweichung.' : 'Geprüft: $checked\n\n${bad.join('\n')}')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _cleanOrphans() async {
    final scan = _scan;
    if (scan == null || scan.orphans.isEmpty) return;
    final store = await AblageService.open();
    final n = await store.removeOrphans(scan);
    _snack('$n unvollständige Reste gelöscht.');
    await _load();
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final scan = _scan;
    final hasLoc = AblageService.hasLocation;
    return Scaffold(
      appBar: AppBar(title: const Text('Ablage')),
      body: ListView(
        children: [
          if (!AblageService.unlocked)
            const ListTile(
              key: Key('ablage-locked'),
              leading: Icon(Icons.lock_outline),
              title: Text('Verschlüsselung nicht aktiv'),
              subtitle: Text('Die Ablage braucht den Feder-Schlüssel. Bitte erst die Verschlüsselung einrichten und entsperren.'),
            )
          else ...[
            ListTile(
              key: const Key('ablage-location'),
              leading: const Icon(Icons.sd_storage_outlined),
              title: Text(hasLoc ? stows.ablageTreeName.value : 'Kein Speicherort gewählt'),
              subtitle: Text(
                hasLoc
                    ? 'Die Ablage liegt im Unterordner „Feder-Ablage“. Nur verschlüsselte Dateien mit Zufallsnamen. Ein neuer Ordner verschiebt nichts.'
                    : 'Wähle einen Ordner, am besten auf der SD-Karte (nicht der Ordner „Android/data“ der App). Er gilt nur für dieses Gerät.',
              ),
              trailing: TextButton(key: const Key('ablage-pick'), onPressed: _busy ? null : _pickLocation, child: Text(hasLoc ? 'Ändern' : 'Wählen')),
            ),
            if (_busy) ListTile(leading: const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), title: Text(_status)),
            if (_error != null) ListTile(key: const Key('ablage-error'), leading: const Icon(Icons.error_outline), title: Text(_error!)),
            if (hasLoc && scan != null) ...[
              ListTile(
                key: const Key('ablage-summary'),
                leading: const Icon(Icons.folder_zip_outlined),
                title: Text('${scan.docs.length} Dokumente, ${_size(scan.docs.fold<int>(0, (a, d) => a + d.size))}'),
                subtitle: Text(
                  [
                    if (scan.orphans.isNotEmpty) '${scan.orphans.length} unvollständige Reste',
                    if (scan.broken.isNotEmpty) '${scan.broken.length} beschädigte oder fremde Meta-Dateien',
                    if (scan.unknown.isNotEmpty) '${scan.unknown.length} fremde Dateien im Ordner',
                  ].join(' · '),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(key: const Key('ablage-import'), onPressed: _busy ? null : _import, icon: const Icon(Icons.upload_file), label: const Text('Ordner importieren')),
                    OutlinedButton.icon(key: const Key('ablage-verify'), onPressed: _busy || scan.docs.isEmpty ? null : _verifyAll, icon: const Icon(Icons.verified_outlined), label: const Text('Alles prüfen')),
                    if (scan.orphans.isNotEmpty) OutlinedButton(key: const Key('ablage-orphans'), onPressed: _busy ? null : _cleanOrphans, child: const Text('Reste löschen')),
                  ],
                ),
              ),
              if (scan.broken.isNotEmpty)
                ExpansionTile(
                  title: const Text('Auffälligkeiten'),
                  children: [for (final b in scan.broken) ListTile(dense: true, title: Text(b, style: const TextStyle(fontSize: 12)))],
                ),
              const Divider(),
              for (final d in scan.docs)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: Text(d.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_size(d.size)),
                ),
              if (scan.docs.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Noch nichts in der Ablage.', textAlign: TextAlign.center)),
            ],
          ],
        ],
      ),
    );
  }
}

/// Importbericht mit der Möglichkeit, geprüft kopierte Quellen nach ausdrücklicher Bestätigung zu löschen.
class AblageReportPage extends StatefulWidget {
  const AblageReportPage({super.key, required this.report});
  final ImportReport report;

  @override
  State<AblageReportPage> createState() => _AblageReportPageState();
}

class _AblageReportPageState extends State<AblageReportPage> {
  var _deleted = 0;
  var _deleting = false;
  String? _note;

  Future<void> _deleteSources() async {
    final r = widget.report;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('ablage-delete-confirm'),
        title: const Text('Quelldateien löschen?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${r.deletable.length} Dateien werden im Quellordner gelöscht. Sie sind verschlüsselt in der Ablage und mit Prüfsumme geprüft. Das Löschen im Quellordner lässt sich nicht rückgängig machen.\n\nTippe zur Bestätigung LÖSCHEN:'),
            TextField(key: const Key('ablage-delete-field'), controller: ctrl, autofocus: true),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim() == 'LÖSCHEN'), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _deleting = true);
    var n = 0;
    final errors = <String>[];
    for (final e in r.deletable) {
      try {
        await e.candidate!.deleteSource();
        n++;
      } on Object catch (x) {
        errors.add('${e.path}: $x');
      }
    }
    if (mounted) {
      setState(() {
        _deleting = false;
        _deleted = n;
        _note = errors.isEmpty ? '$n Quelldateien gelöscht. Leere Ordner bleiben stehen.' : '$n gelöscht, ${errors.length} nicht:\n${errors.join('\n')}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return Scaffold(
      appBar: AppBar(title: const Text('Importbericht')),
      body: ListView(
        children: [
          ListTile(
            key: const Key('ablage-report-summary'),
            leading: Icon(r.failed == 0 ? Icons.check_circle_outline : Icons.warning_amber_outlined),
            title: Text('${r.ok} importiert und geprüft · ${r.skipped} schon vorhanden · ${r.failed} fehlgeschlagen'),
            subtitle: Text(r.cancelled ? 'Abgebrochen. Ein erneuter Import setzt fort (schon Importiertes wird übersprungen).' : 'Alle importierten Dateien wurden zurückgelesen und mit ihrer Prüfsumme verglichen.'),
          ),
          if (_note != null) ListTile(key: const Key('ablage-report-note'), title: Text(_note!)),
          if (r.deletable.isNotEmpty && _deleted == 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('ablage-delete-sources'),
                  onPressed: _deleting ? null : _deleteSources,
                  icon: const Icon(Icons.delete_outline),
                  label: Text('${r.deletable.length} Quelldateien löschen …'),
                ),
              ),
            ),
          const Divider(),
          for (final e in r.entries)
            ListTile(
              dense: true,
              leading: Icon(switch (e.status) {
                ImportStatus.ok => Icons.check,
                ImportStatus.skipped => Icons.skip_next,
                ImportStatus.failed => Icons.error_outline,
              }),
              title: Text(e.path, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(switch (e.status) {
                ImportStatus.ok => 'SHA-256 ${e.sha256!.substring(0, 16)}…',
                ImportStatus.skipped => 'schon vorhanden',
                ImportStatus.failed => 'Fehler: ${e.error}',
              }),
            ),
        ],
      ),
    );
  }
}
