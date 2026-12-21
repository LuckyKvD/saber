import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/ablage_targets_page.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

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
      final scan = await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value);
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

  Future<void> _cleanOld() async {
    setState(() {
      _busy = true;
      _status = 'Suche alte Fassungen …';
    });
    List<AblageOldVersion> items;
    try {
      items = await AblageService.oldVersions();
    } on Object catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('Konnte nicht prüfen: $e');
      return;
    }
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    if (items.isEmpty) {
      _snack('Keine alten Fassungen, die älter als ${AblageStore.oldVersionDays} Tage sind.');
      return;
    }
    final total = items.fold<int>(0, (a, i) => a + i.size);
    final docs = {for (final i in items) i.docId}.length;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('ablage-old-dialog'),
        title: const Text('Alte Fassungen löschen?'),
        content: Text(
          '${items.length} alte Fassungen von $docs Dokumenten (zusammen ${_size(total)}) sind seit mehr als ${AblageStore.oldVersionDays} Tagen ersetzt.\n\n'
          'Sie werden endgültig gelöscht, auf dem Server und auf allen Geräten, sobald diese abgleichen. Die aktuellen Dokumente und der Papierkorb bleiben unberührt.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('ablage-old-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Endgültig löschen')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'Lösche alte Fassungen …';
    });
    final text = await AblageService.cleanOldVersions(items);
    if (mounted) setState(() => _busy = false);
    _snack(text);
    await _load();
  }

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
    AblageAuto.requestSoon();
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
      final have = {for (final f in await store.backend.list()) f.name};
      for (final d in scan.docs) {
        if (cancel) break;
        if (!have.contains('${d.blob}.fab')) continue; // „Nur bei Bedarf laden“: noch nicht auf diesem Gerät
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

  Future<void> _sync({bool confirm = false}) async {
    final r = await AblageService.syncNow(confirmDeletes: confirm);
    if (!mounted) return;
    await _load();
    if (r == null) {
      _snack(stows.ablageLastSyncText.value.isEmpty ? 'Abgleich nicht gestartet.' : stows.ablageLastSyncText.value);
    } else if (r.needsConfirm > 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          key: const Key('ablage-sync-confirm'),
          title: const Text('Viele Dateien fehlen auf dem Server'),
          content: Text(
            '${r.needsConfirm} Dateien, die beim letzten Abgleich auf dem Server waren, sind dort jetzt weg. '
            'Das passiert normal, wenn der Papierkorb auf einem anderen Gerät aufgeräumt wurde – es kann aber auch bedeuten, dass der Server-Ordner versehentlich geleert wurde. '
            'Wenn du sie hier löschst, ist die Kopie auf diesem Gerät weg. Nichts löschen, wenn du unsicher bist.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nichts löschen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hier auch löschen')),
          ],
        ),
      );
      if (go == true) await _sync(confirm: true);
    } else {
      _snack(r.summary());
    }
  }

  Future<void> _deviceName() async {
    final c = TextEditingController(text: stows.ablageDevice.value.isEmpty ? AblageService.deviceName : stows.ablageDevice.value);
    final n = await showDialog<String>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Name dieses Geräts'),
        content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true, decoration: const InputDecoration(helperText: 'Erscheint in Konflikt-Kopien, z. B. „Tablet“ oder „Handy“.')),
        actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')), FilledButton(onPressed: () => Navigator.pop(x, c.text.trim()), child: const Text('OK'))],
      ),
    );
    if (n != null) {
      stows.ablageDevice.value = n;
      if (mounted) setState(() {});
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Widget _syncSection() {
    return ValueListenableBuilder<bool>(
      valueListenable: AblageService.running,
      builder: (context, running, _) {
        String when() {
          final t = stows.ablageLastSync.value;
          if (t == 0) return 'Noch nie abgeglichen.';
          final d = DateTime.fromMillisecondsSinceEpoch(t);
          String two(int v) => v.toString().padLeft(2, '0');
          return 'Zuletzt ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)} – ${stows.ablageLastSyncText.value}';
        }

        return Column(
          children: [
            const Divider(),
            SwitchListTile(
              key: const Key('ablage-sync-switch'),
              secondary: const Icon(Icons.cloud_sync_outlined),
              title: const Text('Mit Nextcloud abgleichen'),
              subtitle: const Text('Läuft von selbst (Start, Rückkehr in die App, nach Änderungen, alle 5 Minuten). Nur verschlüsselte Dateien mit Zufallsnamen im Server-Ordner „Feder-Ablage“.'),
              value: stows.ablageSync.value,
              onChanged: (v) {
                setState(() => stows.ablageSync.value = v);
                if (v) AblageAuto.requestSoon();
              },
            ),
            if (stows.ablageSync.value) ...[
              RadioGroup<bool>(
                groupValue: stows.ablageKeepLocal.value,
                onChanged: (v) => setState(() => stows.ablageKeepLocal.value = v ?? true),
                child: const Column(
                  children: [
                    RadioListTile<bool>(key: Key('ablage-keep-all'), value: true, title: Text('Alles lokal vorhalten'), subtitle: Text('Alle Dokumente liegen auf diesem Gerät (belegt Platz).')),
                    RadioListTile<bool>(key: Key('ablage-on-demand'), value: false, title: Text('Nur bei Bedarf laden'), subtitle: Text('Nur die Liste liegt hier; Inhalte kommen erst beim Öffnen.')),
                  ],
                ),
              ),
              ListTile(
                key: const Key('ablage-device'),
                leading: const Icon(Icons.devices_outlined),
                title: const Text('Name dieses Geräts'),
                subtitle: Text(AblageService.deviceName),
                onTap: _deviceName,
              ),
              ListenableBuilder(
                listenable: Listenable.merge([AblageService.status, AblageService.progress]),
                builder: (context, _) {
                  final p = AblageService.progress.value;
                  String mb(int b) => b >= 1024 * 1024 * 1024 ? '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB' : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
                  return ListTile(
                    key: const Key('ablage-sync-state'),
                    leading: running ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.history),
                    title: Text(running ? (AblageService.status.value.isEmpty ? 'Gleiche ab …' : AblageService.status.value) : when()),
                    subtitle: running
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: p == null || p.$2 == 0 ? null : (p.$1 / p.$2).clamp(0.0, 1.0)),
                              if (p != null && p.$2 > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${mb(p.$1)} von ${mb(p.$2)} (${(p.$1 * 100 ~/ p.$2).clamp(0, 100)} %)')),
                            ],
                          )
                        : null,
                  );
                },
              ),
              if (!running && stows.ablageLastErrors.value.isNotEmpty)
                ExpansionTile(
                  key: const Key('ablage-sync-errors'),
                  leading: const Icon(Icons.error_outline),
                  title: const Text('Fehler des letzten Abgleichs'),
                  children: [
                    ListTile(dense: true, title: Text(stows.ablageLastErrors.value, style: const TextStyle(fontSize: 12))),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TextButton.icon(
                          key: const Key('ablage-errors-copy'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: stows.ablageLastErrors.value));
                            _snack('Fehlertexte kopiert.');
                          },
                          icon: const Icon(Icons.copy),
                          label: const Text('Fehler kopieren'),
                        ),
                      ),
                    ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (!running) FilledButton.icon(key: const Key('ablage-sync-now'), onPressed: _busy ? null : _sync, icon: const Icon(Icons.sync), label: const Text('Jetzt abgleichen')),
                    if (running) OutlinedButton(key: const Key('ablage-sync-cancel'), onPressed: AblageService.cancel, child: const Text('Abbrechen')),
                    OutlinedButton.icon(
                      key: const Key('ablage-trash-open'),
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AblageTrashPage(scan: _scan)));
                        await _load();
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: Text('Papierkorb${_scan == null || _scan!.trashed.isEmpty ? '' : ' (${_scan!.trashed.length})'}'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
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
            if (hasLoc)
              SwitchListTile(
                key: const Key('ablage-office-copy'),
                secondary: const Icon(Icons.file_copy_outlined),
                title: const Text('Beim Ablegen Word/Excel-Kopie dazulegen'),
                subtitle: const Text('Feder-Dokumente und -Tabellen kommen immer unverändert in die Ablage. Mit diesem Schalter liegt zusätzlich eine .docx- bzw. .xlsx-Kopie daneben (Standard: aus).'),
                value: stows.ablageOfficeCopy.value,
                onChanged: (v) => setState(() => stows.ablageOfficeCopy.value = v),
              ),
            if (hasLoc) _syncSection(),
            if (hasLoc)
              ListTile(
                key: const Key('ablage-targets'),
                leading: const Icon(Icons.usb),
                title: const Text('Sicherung auf SD / USB'),
                subtitle: Text('${AblageService.targets().length} Ziele · verschlüsselt oder unverschlüsselt, mit Zurückholen'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push<void>(MaterialPageRoute(builder: (c) => const AblageTargetsPage()));
                  if (mounted) setState(() {});
                },
              ),
            if (hasLoc)
              ListTile(
                key: const Key('ablage-old-versions'),
                leading: const Icon(Icons.history),
                title: const Text('Alte Fassungen aufräumen'),
                subtitle: const Text('Früher gespeicherte Fassungen, die seit mehr als ${AblageStore.oldVersionDays} Tagen ersetzt sind. Gelöscht wird erst nach deiner Bestätigung.'),
                onTap: _busy ? null : _cleanOld,
              ),
            if (_busy) ListTile(leading: const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), title: Text(_status)),
            if (_error != null) ListTile(key: const Key('ablage-error'), leading: const Icon(Icons.error_outline), title: Text(_error!)),
            if (hasLoc && scan != null) ...[
              ListTile(
                key: const Key('ablage-summary'),
                leading: const Icon(Icons.folder_zip_outlined),
                title: Text('${scan.docs.where((d) => !AblageBrowse.isMarker(d)).length} Dokumente, ${_size(scan.docs.fold<int>(0, (a, d) => a + d.size))}'),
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
              ListTile(
                key: const Key('ablage-open-browser'),
                leading: const Icon(Icons.folder_open),
                title: const Text('Dateien ansehen und ordnen'),
                subtitle: const Text('Die Ablage steht jetzt unter Office → Ablage (Ordner, Sortieren, Suchen, Öffnen).'),
                onTap: () {
                  final path = HomeRoutes.routes.firstWhere((r) => r.destination.label == 'Office').path;
                  context.go(path);
                },
              ),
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
            TextField(contextMenuBuilder: federContextMenu, key: const Key('ablage-delete-field'), controller: ctrl, autofocus: true),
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

/// Papierkorb der Ablage: wiederherstellen oder endgültig löschen. Nach der eingestellten Zeit löscht der Abgleich selbst.
class AblageTrashPage extends StatefulWidget {
  const AblageTrashPage({super.key, required this.scan});
  final AblageScan? scan;

  @override
  State<AblageTrashPage> createState() => _AblageTrashPageState();
}

class _AblageTrashPageState extends State<AblageTrashPage> {
  late List<AblageDoc> _items = [for (final d in widget.scan?.trashed ?? const <AblageDoc>[]) if (!AblageBrowse.isMarker(d)) d];

  String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  Future<void> _restore(AblageDoc d) async {
    final store = await AblageService.open();
    await store.restore(d);
    AblageAuto.requestSoon();
    setState(() => _items = [for (final x in _items) if (x.id != d.id) x]);
  }

  Future<void> _purge(AblageDoc d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Endgültig löschen?'),
        content: Text('„${d.name}“ wird auf diesem Gerät gelöscht; beim nächsten Abgleich auch auf dem Server. Das lässt sich nicht rückgängig machen.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen'))],
      ),
    );
    if (ok != true) return;
    final store = await AblageService.open();
    await store.purgeNow(d);
    AblageAuto.requestSoon();
    setState(() => _items = [for (final x in _items) if (x.id != d.id) x]);
  }

  bool _emptying = false;

  Future<void> _emptyAll() async {
    final n = _items.length;
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (c) => AlertDialog(
        key: const Key('ablage-trash-empty-dialog'),
        title: const Text('Papierkorb leeren?'),
        content: Text('$n Dokumente werden endgültig gelöscht, auf diesem Gerät sofort, auf dem Server beim nächsten Abgleich. Das lässt sich nicht rückgängig machen. Nur eine vorher angelegte Sicherung auf SD/USB kann sie zurückbringen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('ablage-trash-empty-go'), onPressed: () => Navigator.pop(c, true), child: Text('$n löschen')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _emptying = true);
    final failed = <String>[];
    try {
      final store = await AblageService.open();
      for (final d in List.of(_items)) {
        try {
          await store.purgeNow(d);
          if (mounted) setState(() => _items = [for (final x in _items) if (x.id != d.id) x]);
        } on Object catch (e) {
          failed.add('${d.name}: $e');
        }
      }
      AblageAuto.requestSoon();
    } on Object catch (e) {
      failed.add('$e');
    }
    if (!mounted) return;
    setState(() => _emptying = false);
    if (failed.isNotEmpty) {
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (c) => AlertDialog(
          title: const Text('Nicht alles gelöscht'),
          content: Text(failed.take(8).join('\n')),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ablage-Papierkorb'),
        actions: [
          if (_emptying) const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          if (!_emptying && _items.isNotEmpty) TextButton.icon(key: const Key('ablage-trash-empty'), onPressed: _emptyAll, icon: const Icon(Icons.delete_sweep_outlined), label: const Text('Alles leeren')),
        ],
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Gelöschte Dokumente bleiben ${stows.ablageTrashDays.value} Tage hier. Danach löscht der Abgleich sie endgültig (auch auf dem Server).'),
          ),
          for (final d in _items)
            ListTile(
              key: Key('ablage-trash-${d.id}'),
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: Text(d.path, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('gelöscht am ${_date(d.deleted)}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(tooltip: 'Wiederherstellen', icon: const Icon(Icons.restore), onPressed: () => _restore(d)),
                  IconButton(tooltip: 'Endgültig löschen', icon: const Icon(Icons.delete_forever_outlined), onPressed: () => _purge(d)),
                ],
              ),
            ),
          if (_items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Der Papierkorb ist leer.', textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
