import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_repo.dart';

/// Karte „Medikamente“: bis zu zehn Einträge und der Plan je Wochentag.
class MedicationCard extends StatefulWidget {
  const MedicationCard({super.key, required this.repo, required this.now});
  final MoveRepo repo;
  final DateTime now;

  @override
  State<MedicationCard> createState() => _MedicationCardState();
}

class _MedicationCardState extends State<MedicationCard> {
  late var _day = widget.now.weekday;

  List<Medication> get _all => Medication.of(widget.repo.state);

  Future<void> _store(List<Medication> list) async {
    await widget.repo.set(Medication.key, [for (final m in list) m.toJson()]);
    if (mounted) setState(() {});
  }

  Future<void> _edit(int? index) async {
    final old = index == null ? null : _all[index];
    final name = TextEditingController(text: old?.name ?? '');
    final split = Medication.splitDose(old?.dose ?? '');
    final dose = TextEditingController(text: split.$1);
    var unit = old == null ? 'mg' : split.$2;
    final reason = TextEditingController(text: old?.reason ?? '');
    final days = {...old?.days ?? const {1, 2, 3, 4, 5, 6, 7}};
    final times = {...old?.times ?? const {'morgens'}};
    final result = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(old == null ? 'Medikament eintragen' : 'Medikament ändern'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(key: const Key('med-name'), controller: name, decoration: const InputDecoration(labelText: 'Name')),
                  TextField(key: const Key('med-dose'), controller: dose, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Menge')),
                  TextField(key: const Key('med-reason'), controller: reason, decoration: const InputDecoration(labelText: 'Wofür (optional)')),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final u in Medication.units) ChoiceChip(key: Key('med-unit-$u'), label: Text(u), selected: unit == u, onSelected: (on) => set(() => unit = on ? u : '')),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (var i = 1; i <= 7; i++)
                        FilterChip(key: Key('med-day-$i'), label: Text(medDays[i - 1]), selected: days.contains(i), onSelected: (on) => set(() => on ? days.add(i) : days.remove(i))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final t in medTimes)
                        FilterChip(key: Key('med-time-$t'), label: Text(t), selected: times.contains(t), onSelected: (on) => set(() => on ? times.add(t) : times.remove(t))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (old != null) TextButton(key: const Key('med-delete'), onPressed: () => Navigator.pop(d, 'delete'), child: const Text('Entfernen')),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('med-save'),
              onPressed: () {
                if (name.text.trim().isNotEmpty && days.isNotEmpty && times.isNotEmpty) Navigator.pop(d, 'save');
              },
              child: const Text('Speichern'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final list = [..._all];
    if (result == 'delete') {
      list.removeAt(index!);
    } else {
      final m = Medication(name: name.text.trim(), dose: dose.text.trim().isEmpty ? '' : '${dose.text.trim()} $unit'.trim(), days: days, times: times, reason: reason.text.trim());
      index == null ? list.add(m) : list[index] = m;
    }
    await _store(list);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = _all;
    final plan = Medication.plan(all, _day);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Medikamente (${all.length} von ${Medication.max})', style: theme.textTheme.titleMedium),
            const Text('Sie fließen in jede Beurteilung durch die KI ein.'),
            for (var i = 0; i < all.length; i++)
              ListTile(
                key: Key('med-$i'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.medication_outlined),
                title: Text(all[i].label),
                subtitle: Text('${all[i].dayText} · ${all[i].timeText}'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => unawaited(_edit(i)),
              ),
            if (all.length < Medication.max)
              FilledButton.tonalIcon(key: const Key('med-add'), icon: const Icon(Icons.add), label: const Text('Medikament eintragen'), onPressed: () => unawaited(_edit(null))),
            if (all.isNotEmpty) ...[
              const Divider(height: 24),
              Text('Wochenplan', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                children: [
                  for (var i = 1; i <= 7; i++)
                    ChoiceChip(
                      key: Key('plan-day-$i'),
                      label: Text(i == widget.now.weekday ? '${medDays[i - 1]} · heute' : medDays[i - 1]),
                      selected: _day == i,
                      onSelected: (_) => setState(() => _day = i),
                    ),
                ],
              ),
              if (plan.isEmpty) const Text('An diesem Tag nichts eingetragen.'),
              for (final e in plan.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${e.key}: ${e.value.map((m) => m.label).join(', ')}', key: Key('plan-${e.key}')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
