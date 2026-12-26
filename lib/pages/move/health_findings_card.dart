import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/pages/move/lab_overview_page.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/pages/move/report_share.dart';
import 'package:saber/pages/move/health_charts.dart';

/// Karte „Befunde“: Ordner wählen, ansehen, neu beurteilen, löschen.
class HealthFindingsCard extends StatefulWidget {
  const HealthFindingsCard({super.key, this.now, this.repo});
  final DateTime? now;
  final MoveRepo? repo;

  /// Vorschau der ersten Seite; in Tests ersetzbar (kein PDF-Programm vorhanden).
  static Widget Function(Uint8List bytes) preview = (bytes) => PdfViewer.data(bytes, sourceName: 'befund-${bytes.length}-${identityHashCode(bytes)}');

  @override
  State<HealthFindingsCard> createState() => _HealthFindingsCardState();
}

class _HealthFindingsCardState extends State<HealthFindingsCard> {
  List<Finding> _all = const [];
  var _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    HealthFolders.changed.addListener(_reload);
    unawaited(_load());
  }

  @override
  void dispose() {
    HealthFolders.changed.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final all = await HealthFindings.list();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _choose(FindingKind kind) async {
    if (!await HealthFolders.choose(kind)) return;
    if (mounted) setState(() {});
    await _scan();
  }

  Future<void> _overview() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    var note = 'Das Gesamtbild steht oben unter „Coach“.';
    try {
      await HealthCoach.labOverview(widget.repo!, _all, widget.now ?? DateTime.now());
    } on AiException catch (e) {
      note = e.message;
    } on Object {
      note = 'Das Gesamtbild ist fehlgeschlagen.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = note;
      });
    }
  }

  Future<void> _scan() async {
    setState(() => _busy = true);
    var added = 0;
    try {
      added = await HealthFolders.scan();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = added == 0 ? 'Nichts Neues in den Ordnern.' : '$added neu übernommen.';
        });
      }
    }
    await _load();
  }

  Future<void> _show(Finding f) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (d) {
      var current = f;
      var working = false;
      String? error;
      return StatefulBuilder(
        builder: (d, set) => AlertDialog(
          key: const Key('finding-dialog'),
          title: Text(current.title),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (working) const LinearProgressIndicator(),
                  if (error != null) Text(error!),
                  if (current.text.isEmpty)
                    Text('Noch nicht beurteilt. Beim Beurteilen geht die ganze PDF an ${AiClient.provider.label}, auch Name und Geburtsdatum darin.')
                  else
                    SelectableText(current.text),
                  const SizedBox(height: 8),
                  for (final v in current.values) ...[
                    Text('${v.outside ? '⚠ ' : ''}${v.text}', style: v.outside ? const TextStyle(fontWeight: FontWeight.bold) : null),
                    TrendChart(title: v.name, series: HealthFindings.history(_all, v.name)),
                  ],
                  Text(HealthFindings.note, style: Theme.of(d).textTheme.bodySmall),
                ],
              ),
            ),
          ),
          actions: [
            if (current.text.isNotEmpty)
              reportPdfButton(d, current.title, () => HealthReportPdf.single(current.title, current.text, widget.now ?? DateTime.now(), values: current.values)),
            TextButton(
              onPressed: () async {
                final bytes = await HealthFindings.pdf(current.id);
                if (bytes == null) {
                  set(() => error = 'Die PDF ist auf diesem Gerät nicht lesbar.');
                  return;
                }
                if (!d.mounted) return;
                await showDialog<void>(
                  context: d,
                  useRootNavigator: false,
                  builder: (p) => Dialog.fullscreen(
                    child: Scaffold(appBar: AppBar(title: Text(current.title)), body: HealthFindingsCard.preview(bytes)),
                  ),
                );
              },
              child: const Text('Original'),
            ),
            FilledButton.tonal(
              key: const Key('finding-assess'),
              onPressed: working
                  ? null
                  : () async {
                      set(() {
                        working = true;
                        error = null;
                      });
                      try {
                        current = await HealthFindings.assess(current);
                        await _load();
                      } on AiException catch (e) {
                        error = e.message;
                      } on Object {
                        error = 'Die Beurteilung ist fehlgeschlagen.';
                      }
                      if (d.mounted) set(() => working = false);
                    },
              child: Text(current.text.isEmpty ? 'Von der KI beurteilen' : 'Neu beurteilen'),
            ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
          ],
        ),
      );
    },
  );

  Future<void> _delete(Finding f) async {
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: const Text('Befund löschen?'),
        content: Text('${f.title} wird samt PDF auf allen Geräten gelöscht.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('finding-delete-yes'), onPressed: () => Navigator.pop(d, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    await HealthFindings.delete(f.id);
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Befunde', style: Theme.of(context).textTheme.titleMedium),
          if (_busy) const LinearProgressIndicator(),
          Text(
            'Lege deine PDFs in die Ordner – Feder holt sie selbst ab, gleicht sie verschlüsselt ab und lässt sie von ${AiClient.provider.label} beurteilen '
            '(die ganze PDF, auch Name und Geburtsdatum darin). Die Dateien im Ordner bleiben unverändert und unverschlüsselt.',
          ),
          for (final k in FindingKind.values)
            ListTile(
              key: Key('folder-${k.name}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined),
              title: Text(k.folderLabel),
              subtitle: Text(HealthFolders.folder(k)?.name ?? 'Noch nicht gewählt'),
              onTap: () => unawaited(_choose(k)),
            ),
          if (_note != null) Text(_note!),
          ValueListenableBuilder(
            valueListenable: HealthFolders.problems,
            builder: (context, problems, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final p in problems) Text('⚠ $p')],
            ),
          ),
          if (_all.any((f) => f.values.isNotEmpty))
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('lab-compare'),
                  icon: const Icon(Icons.show_chart),
                  label: const Text('Blutwerte im Vergleich'),
                  onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LabOverviewPage(all: _all)))),
                ),
                if (widget.repo != null)
                  FilledButton.tonalIcon(
                    key: const Key('lab-overview'),
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Gesamtbild von der KI'),
                    onPressed: _busy ? null : () => unawaited(_overview()),
                  ),
              ],
            ),
          for (final f in _all)
            ListTile(
              key: Key('finding-${f.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (f.kind) {
                FindingKind.labor => Icons.bloodtype_outlined,
                FindingKind.ekg => Icons.monitor_heart_outlined,
                FindingKind.arzt => Icons.local_hospital_outlined,
              }),
              title: Text(f.title),
              subtitle: Text(f.text.isEmpty ? 'Noch nicht beurteilt' : 'Beurteilt'),
              onTap: () => unawaited(_show(f)),
              trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(_delete(f))),
            ),
          FilledButton.tonalIcon(
            key: const Key('finding-scan'),
            icon: const Icon(Icons.refresh),
            label: const Text('Ordner jetzt einlesen'),
            onPressed: _busy ? null : () => unawaited(_scan()),
          ),
        ],
      ),
    ),
  );
}
