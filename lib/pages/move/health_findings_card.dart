import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/pages/move/health_charts.dart';

/// Karte „Befunde“: PDF einlegen, ansehen, beurteilen lassen, löschen.
class HealthFindingsCard extends StatefulWidget {
  const HealthFindingsCard({super.key, this.now});
  final DateTime? now;

  /// Dateiauswahl; in Tests ersetzbar.
  static Future<Uint8List?> Function() pick = () async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
    final path = picked == null || picked.isEmpty ? null : picked.first.path;
    return path == null ? null : File(path).readAsBytes();
  };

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
    unawaited(_load());
  }

  Future<void> _load() async {
    final all = await HealthFindings.list();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _add() async {
    final bytes = await HealthFindingsCard.pick();
    if (bytes == null || !mounted) return;
    final problem = HealthFindings.check(bytes);
    if (problem != null) {
      setState(() => _note = problem);
      return;
    }
    var kind = FindingKind.labor;
    var date = widget.now ?? DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Ist die PDF lesbar?'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<FindingKind>(
                  segments: [for (final k in FindingKind.values) ButtonSegment(value: k, label: Text(k.label))],
                  selected: {kind},
                  onSelectionChanged: (s) => set(() => kind = s.first),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text('Untersucht am ${date.day}.${date.month}.${date.year}'),
                  onPressed: () async {
                    final now = widget.now ?? DateTime.now();
                    final p = await showDatePicker(context: d, initialDate: date, firstDate: DateTime(now.year - 20), lastDate: now);
                    if (p != null) set(() => date = p);
                  },
                ),
                Flexible(child: SizedBox(height: 320, child: HealthFindingsCard.preview(bytes))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('finding-save'), onPressed: () => Navigator.pop(d, true), child: const Text('Ablegen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final f = await HealthFindings.add(kind, date, bytes);
    await _load();
    if (mounted) await _show(f);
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
              child: const Text('PDF'),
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
          if (_note != null) Text(_note!),
          for (final f in _all)
            ListTile(
              key: Key('finding-${f.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(f.kind == FindingKind.ekg ? Icons.monitor_heart_outlined : Icons.bloodtype_outlined),
              title: Text(f.title),
              subtitle: Text(f.text.isEmpty ? 'Noch nicht beurteilt' : 'Beurteilt'),
              onTap: () => unawaited(_show(f)),
              trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(_delete(f))),
            ),
          FilledButton.tonalIcon(
            key: const Key('finding-add'),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('PDF einlegen'),
            onPressed: () => unawaited(_add()),
          ),
        ],
      ),
    ),
  );
}
