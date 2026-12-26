import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/move_repo.dart';

/// Karte „Gesundheitsakte“: Notfalldaten, Diagnosen, Operationen, Impfungen, Vorsorge.
class RecordsCard extends StatefulWidget {
  const RecordsCard({super.key, required this.repo, this.now});
  final MoveRepo repo;
  final DateTime? now;

  @override
  State<RecordsCard> createState() => _RecordsCardState();
}

class _RecordsCardState extends State<RecordsCard> {
  List<Finding> _findings = const [];
  MoveRepo get repo => widget.repo;
  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    HealthFolders.changed.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    HealthFolders.changed.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(
    HealthFindings.list().then((l) {
      if (mounted) setState(() => _findings = l);
    }),
  );

  /// Formular über [fields]; `null` bei Abbruch, leere Werte bei „Löschen“.
  Future<HealthRecord?> _form(String title, Map<String, String> fields, HealthRecord old, {bool canDelete = false}) {
    final c = {for (final f in fields.keys) f: TextEditingController(text: old[f] ?? '')};
    return showDialog<HealthRecord>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [for (final f in fields.entries) TextField(key: Key('rec-${f.key}'), controller: c[f.key], minLines: 1, maxLines: 3, decoration: InputDecoration(labelText: f.value))],
            ),
          ),
        ),
        actions: [
          if (canDelete) TextButton(key: const Key('rec-delete'), onPressed: () => Navigator.pop(d, <String, String>{}), child: const Text('Löschen')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          FilledButton(key: const Key('rec-save'), onPressed: () => Navigator.pop(d, {for (final e in c.entries) if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()}), child: const Text('Speichern')),
        ],
      ),
    );
  }

  Future<void> _emergency() async {
    final r = await _form('Notfalldaten', HealthRecords.emergencyFields, HealthRecords.emergency(repo.state));
    if (r == null) return;
    await repo.set(HealthRecords.emergencyKey, r);
    if (mounted) setState(() {});
  }

  Future<void> _edit(RecordKind k, [int? index]) async {
    final list = HealthRecords.of(repo.state, k);
    final r = await _form(k.single, k.fields, index == null ? {} : list[index], canDelete: index != null);
    if (r == null || (index == null && r.isEmpty)) return;
    if (index == null) {
      list.add(r);
    } else if (r.isEmpty) {
      list.removeAt(index);
    } else {
      list[index] = r;
    }
    await repo.set(k.key, list);
    if (mounted) setState(() {});
  }

  Future<void> _review() async {
    final all = HealthRecords.suggestions(repo.state, _findings);
    final chosen = {for (final s in all) s.id};
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Aus deinen Befunden gelesen'),
          content: SizedBox(
            width: 480,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text('Bitte prüfen: Die KI kann sich verlesen, besonders bei Handschrift. Ohne Haken wird der Vorschlag verworfen.'),
                for (final s in all)
                  CheckboxListTile(
                    value: chosen.contains(s.id),
                    title: Text(s.text),
                    subtitle: Text(s.from),
                    onChanged: (v) => set(() => v! ? chosen.add(s.id) : chosen.remove(s.id)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Später')),
            FilledButton(key: const Key('rec-accept'), onPressed: () => Navigator.pop(d, true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await repo.setAll(HealthRecords.accept(repo.state, [for (final s in all) if (chosen.contains(s.id)) s], [for (final s in all) if (!chosen.contains(s.id)) s]));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final open = HealthRecords.suggestions(repo.state, _findings).length;
    final emergency = HealthRecords.emergency(repo.state);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gesundheitsakte', style: Theme.of(context).textTheme.titleMedium),
            if (open > 0)
              FilledButton.tonalIcon(key: const Key('rec-review'), icon: const Icon(Icons.fact_check_outlined), label: Text('$open Vorschläge aus Befunden prüfen'), onPressed: () => unawaited(_review())),
            ListTile(
              key: const Key('rec-emergency'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.emergency_outlined),
              title: const Text('Notfalldaten'),
              subtitle: Text(emergency['allergies'] == null ? '${emergency.length} Angaben' : 'Allergien: ${emergency['allergies']}'),
              onTap: () => unawaited(_emergency()),
            ),
            for (final k in RecordKind.values)
              ExpansionTile(
                key: Key('rec-kind-${k.id}'),
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.folder_shared_outlined),
                title: Text('${k.label} (${HealthRecords.of(repo.state, k).length})'),
                children: [
                  for (final (i, r) in HealthRecords.of(repo.state, k).indexed)
                    ListTile(
                      title: Text(r['name'] ?? k.single),
                      subtitle: Text([
                        for (final f in k.fields.keys)
                          if (f != 'name' && r[f] != null) '${k.fields[f]!.split(' (').first}: ${r[f]}',
                        if (k == RecordKind.checkup) HealthRecords.status(HealthRecords.due(r), _now),
                      ].join(' · ')),
                      onTap: () => unawaited(_edit(k, i)),
                    ),
                  TextButton.icon(key: Key('rec-add-${k.id}'), icon: const Icon(Icons.add), label: Text('${k.single} eintragen'), onPressed: () => unawaited(_edit(k))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
