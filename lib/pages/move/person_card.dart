import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_repo.dart';

/// Karte „Über dich“: Geburtsdatum, Größe und Geschlecht, dazu Alter und BMI.
class PersonCard extends StatefulWidget {
  const PersonCard({super.key, required this.repo, required this.now});
  final MoveRepo repo;
  final DateTime now;

  @override
  State<PersonCard> createState() => _PersonCardState();
}

class _PersonCardState extends State<PersonCard> {
  Future<void> _edit() async {
    final old = HealthPerson.of(widget.repo.state);
    final b = old.birth;
    final birth = TextEditingController(text: b == null ? '' : '${b.day}.${b.month}.${b.year}');
    final height = TextEditingController(text: old.height == null ? '' : '${old.height}');
    var sex = old.sex;
    final history = TextEditingController(text: old.history);
    String? error;
    final next = await showDialog<HealthPerson>(
      context: context,
      useRootNavigator: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Über dich'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(key: const Key('person-birth'), controller: birth, keyboardType: TextInputType.datetime, decoration: InputDecoration(labelText: 'Geburtsdatum (TT.MM.JJJJ)', errorText: error)),
                  TextField(key: const Key('person-height'), controller: height, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Körpergröße in cm')),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final s in const ['männlich', 'weiblich', ''])
                        ChoiceChip(label: Text(s.isEmpty ? 'keine Angabe' : s), selected: sex == s, onSelected: (_) => set(() => sex = s)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('person-history'),
                    controller: history,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 2000,
                    decoration: const InputDecoration(labelText: 'Meine Gesundheitsgeschichte', helperText: 'Erkrankungen, Operationen, Allergien. Geht mit jeder Beurteilung an die KI.', helperMaxLines: 2, border: OutlineInputBorder()),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('person-save'),
              onPressed: () {
                final date = HealthPerson.parseBirth(birth.text, widget.now);
                final cm = int.tryParse(height.text.trim());
                if (birth.text.trim().isNotEmpty && date == null) {
                  set(() => error = 'Bitte als TT.MM.JJJJ');
                  return;
                }
                Navigator.pop(d, HealthPerson(birth: date, height: cm != null && cm >= 100 && cm <= 250 ? cm : null, sex: sex, history: history.text.trim()));
              },
              child: const Text('Speichern'),
            ),
          ],
        ),
      ),
    );
    if (next == null) return;
    await widget.repo.set(HealthPerson.key, next.toJson());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = HealthPerson.of(widget.repo.state);
    final bmi = p.bmi(healthWeight(MoveHealth(widget.repo.state), widget.now));
    final facts = [
      if (p.age(widget.now) != null) '${p.age(widget.now)} Jahre',
      if (p.height != null) '${p.height} cm',
      if (p.sex.isNotEmpty) p.sex,
      if (bmi != null) 'BMI ${bmi.toStringAsFixed(1).replaceAll('.', ',')}',
    ];
    return Card(
      child: ListTile(
        key: const Key('person-edit'),
        leading: const Icon(Icons.person_outline),
        title: const Text('Über dich'),
        subtitle: Text(
          '${p.complete ? facts.join(' · ') : '😊 Magst du kurz Geburtsdatum und Größe ergänzen? Dann kann ich deine Werte viel besser einordnen.'}'
          '${p.history.isEmpty ? '' : '\n${p.history}'}',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () => unawaited(_edit()),
      ),
    );
  }
}
