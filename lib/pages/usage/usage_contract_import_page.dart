import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_contract_csv.dart';

/// Vorschau der Vertragsdaten; gespeichert wird erst bei „Übernehmen“.
class UsageContractImportPage extends StatefulWidget {
  const UsageContractImportPage({super.key, required this.repo, required this.plan});
  final MoveRepo repo;
  final ContractPlan plan;

  static Future<void> open(BuildContext context, MoveRepo repo, Uint8List bytes) async {
    final messenger = ScaffoldMessenger.of(context);
    final ContractPlan plan;
    try {
      plan = ContractPlan.of(bytes, repo.state, newId: MoveRepo.newId, importId: MoveRepo.newId());
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import nicht möglich: ${e.message}')));
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => UsageContractImportPage(repo: repo, plan: plan)));
  }

  static Future<void> undo(BuildContext context, MoveRepo repo) async {
    final messenger = ScaffoldMessenger.of(context);
    final (values, kept) = ContractPlan.undo(repo.state);
    if (values.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Es gibt keinen Vertragsimport zum Zurücknehmen.')));
      return;
    }
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Letzten Vertragsimport zurücknehmen?'),
        content: Text(
          '${values.length - 1} Einträge werden auf den Stand davor gesetzt.'
          '${kept > 0 ? ' $kept seither geänderte Einträge bleiben, wie sie sind.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Zurücknehmen')),
        ],
      ),
    );
    if (ok != true) return;
    await repo.setAll(values);
  }

  @override
  State<UsageContractImportPage> createState() => _UsageContractImportPageState();
}

class _UsageContractImportPageState extends State<UsageContractImportPage> {
  /// Abweichungen, die aus der Datei übernommen werden sollen.
  final _take = <int>{};
  var _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final plan = widget.plan;
    for (final i in _take) {
      plan.conflicts[i].apply();
    }
    final values = plan.finish();
    final ok = values.isEmpty || await widget.repo.setAll(values);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text(ok ? '${plan.addedTotal} Angaben neu, ${_take.length} ersetzt.' : (widget.repo.error ?? 'Speichern ist fehlgeschlagen.'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = widget.plan;
    final nothing = plan.addedTotal == 0 && _take.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vertragsdaten prüfen'),
        actions: [
          TextButton(
            key: const Key('usage-contract-apply'),
            onPressed: _busy || nothing ? null : _apply,
            child: const Text('Übernehmen'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
        children: [
          for (final name in plan.contracts)
            ListTile(
              title: Text(name),
              subtitle: Text('${plan.added[name] ?? 0} neu, ${plan.same[name] ?? 0} schon vorhanden'),
            ),
          if (plan.notes.isNotEmpty) ...[
            Text('Hinweise', style: theme.textTheme.titleMedium),
            for (final note in plan.notes) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note)),
          ],
          if (plan.conflicts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Abweichungen: angehakt gilt die Datei, sonst bleibt Feder', style: theme.textTheme.titleMedium),
            for (var i = 0; i < plan.conflicts.length; i++)
              CheckboxListTile(
                title: Text(plan.conflicts[i].contract),
                subtitle: Text(plan.conflicts[i].what),
                value: _take.contains(i),
                onChanged: (v) => setState(() => v == true ? _take.add(i) : _take.remove(i)),
              ),
          ],
          if (plan.problems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Nicht übernommen', style: theme.textTheme.titleMedium),
            for (final problem in plan.problems) Padding(padding: const EdgeInsets.only(top: 4), child: Text(problem)),
          ],
        ],
      ),
    );
  }
}
