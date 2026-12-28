import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_contract_csv.dart';
import 'package:saber/data/usage/usage_csv.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/pages/usage/usage_contract_import_page.dart';
import 'package:saber/pages/usage/usage_swap_dialog.dart';

/// Vorschau des CSV-Imports; gespeichert wird erst bei „Übernehmen“.
class UsageImportPage extends StatefulWidget {
  const UsageImportPage({super.key, required this.repo, required this.file});
  final MoveRepo repo;
  final CsvFile file;

  static Future<void> pick(BuildContext context, MoveRepo repo) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.pickFile(type: FileType.any);
    if (picked == null) return;
    final CsvFile file;
    try {
      final bytes = await picked.readAsBytes();
      if (isContractCsv(bytes)) {
        if (context.mounted) await UsageContractImportPage.open(context, repo, bytes);
        return;
      }
      file = CsvFile.parse(bytes);
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import nicht möglich: ${e.message}')));
      return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => UsageImportPage(repo: repo, file: file)));
  }

  @override
  State<UsageImportPage> createState() => _UsageImportPageState();
}

class _UsageImportPageState extends State<UsageImportPage> {
  late final Map<String, UsageMeter?> _mapping = {for (final m in widget.file.meters) m.id: m.kind};

  /// Zählerwechsel in der Datei: (alt, neu).
  late final _changes = [
    for (final old in widget.file.meters)
      for (final next in widget.file.meters)
        if (old.successor == next.id) (old, next),
  ];
  final _swaps = <String, MeterSwap>{};
  var _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final importId = MoveRepo.newId();
    final plan = ImportPlan.of(widget.file, _mapping, widget.repo.state.readings, importId: importId, newId: MoveRepo.newId);
    var replace = false;
    if (plan.conflicts.isNotEmpty) {
      final (old, incoming) = plan.conflicts.first;
      final way = await showDialog<bool>(
        useRootNavigator: false,
        context: context,
        builder: (d) => AlertDialog(
          title: Text('${plan.conflicts.length} abweichende Stände'),
          content: Text(
            'Zum Beispiel ${old.meter.label} am ${usageDate(old.day)}: in Feder ${usageNumber(old.value)}, in der Datei ${usageNumber(incoming.value)}.\n\nWelche sollen gelten?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Die in Feder')),
            TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Die aus der Datei')),
          ],
        ),
      );
      if (way == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      replace = way;
    }
    final values = <String, Object?>{for (final r in plan.add) 'r/${r.id}': r.toJson()};
    if (replace) {
      for (final (old, incoming) in plan.conflicts) {
        values['r/${old.id}'] = old.copyWith(value: incoming.value, number: incoming.number).toJson();
      }
    }
    for (final (old, next) in _changes) {
      final target = _mapping[next.id];
      final swap = _swaps[next.id];
      if (target != null && _mapping[old.id] == target && swap != null) values['swap/${target.name}/${next.number}'] = swap.toJson();
    }
    if (plan.add.isNotEmpty) values['import/last'] = importId;
    final ok = await widget.repo.setAll(values);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text(ok ? '${plan.add.length} Ablesungen übernommen, ${plan.same} waren schon da.' : (widget.repo.error ?? 'Speichern ist fehlgeschlagen.'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Import prüfen')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final p in widget.file.problems) Text(p, style: TextStyle(color: theme.colorScheme.error)),
          for (final m in widget.file.meters)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Zähler ${m.number}', style: theme.textTheme.titleMedium),
                    Text('${m.rows.length} Ablesungen · ${m.gaps} Lücke(n) über 75 Tage'),
                    Text('Erster Stand: ${usageNumber(m.rows.first.value)} ${m.unit} am ${usageDate(m.rows.first.day)}'),
                    Text('Letzter Stand: ${usageNumber(m.rows.last.value)} ${m.unit} am ${usageDate(m.rows.last.day)}'),
                    if (m.unitAdded) Text('Die Einheit fehlt in der Datei und wurde ergänzt: ${m.unit}.'),
                    DropdownButton<UsageMeter?>(
                      isExpanded: true,
                      value: _mapping[m.id],
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Nicht importieren')),
                        for (final u in UsageMeter.values) DropdownMenuItem(value: u, child: Text(u.label)),
                      ],
                      onChanged: (v) => setState(() => _mapping[m.id] = v),
                    ),
                  ],
                ),
              ),
            ),
          for (final (old, next) in _changes)
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text('Wechsel von ${old.number} auf ${next.number}'),
              subtitle: Text(_swaps[next.id] == null ? 'Antippen: Datum und Stände angeben (freiwillig)' : 'Angaben erfasst'),
              onTap: () async {
                final r = await showSwapDialog(context, _mapping[next.id] ?? UsageMeter.gas, current: _swaps[next.id] ?? const MeterSwap());
                if (r != null) setState(() => _swaps[next.id] = r.swap);
              },
            ),
          const SizedBox(height: 12),
          FilledButton(key: const Key('usage-import-apply'), onPressed: _busy ? null : _apply, child: const Text('Übernehmen')),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
