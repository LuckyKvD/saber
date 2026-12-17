import 'package:material_ui/material_ui.dart';
import 'package:saber/data/notify/notices.dart';

/// Antwort im Erinnerungsfenster.
sealed class DueChoice {
  const DueChoice();
}

class DueOk extends DueChoice {
  const DueOk();
}

class DueDone extends DueChoice {
  const DueDone();
}

class DueSnooze extends DueChoice {
  const DueSnooze(this.by);
  final Duration by;
}

/// Wie lange „Morgen früh“ (8:00 Uhr) von [now] aus ist.
Duration untilTomorrowMorning(DateTime now) {
  final t = DateTime(now.year, now.month, now.day + 1, 8);
  return t.difference(now);
}

/// Fenster in der Mitte des Bildschirms: Termin oder Aufgabe ist fällig.
/// Nur über die Schaltflächen zu schließen, damit nichts versehentlich verschwindet.
Future<DueChoice?> showDueDialog(BuildContext context, DueItem item, {DateTime? now}) {
  return showDialog<DueChoice>(useRootNavigator: false, 
    context: context,
    barrierDismissible: false,
    builder: (_) => DueDialog(item: item, now: now ?? DateTime.now()),
  );
}

class DueDialog extends StatefulWidget {
  const DueDialog({super.key, required this.item, required this.now});

  final DueItem item;
  final DateTime now;

  @override
  State<DueDialog> createState() => _DueDialogState();
}

class _DueDialogState extends State<DueDialog> {
  var _pickingSnooze = false;

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final cs = Theme.of(context).colorScheme;
    String two(int n) => n.toString().padLeft(2, '0');
    final at = '${two(it.at.hour)}:${two(it.at.minute)}';
    return AlertDialog(
      key: const Key('due-dialog'),
      icon: Icon(it.isTask ? Icons.task_alt : Icons.event, color: cs.primary, size: 32),
      title: Text(it.title.isEmpty ? (it.isTask ? 'Aufgabe fällig' : 'Termin') : it.title, textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (it.body.isNotEmpty) Text(it.body, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            it.snoozed ? 'Wieder da (Erinnerung $at)' : (it.isTask ? 'Fällig · $at' : 'Erinnerung · $at'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_pickingSnooze) ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in <(String, Key, Duration)>[
                  ('10 Min.', const Key('due-snooze-10'), const Duration(minutes: 10)),
                  ('30 Min.', const Key('due-snooze-30'), const Duration(minutes: 30)),
                  ('1 Std.', const Key('due-snooze-60'), const Duration(hours: 1)),
                  ('Morgen früh', const Key('due-snooze-morning'), untilTomorrowMorning(widget.now)),
                ])
                  ActionChip(key: o.$2, label: Text(o.$1), onPressed: () => Navigator.of(context).pop(DueSnooze(o.$3))),
              ],
            ),
          ],
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          key: const Key('due-snooze'),
          onPressed: () => setState(() => _pickingSnooze = !_pickingSnooze),
          child: const Text('Verschieben'),
        ),
        if (it.isTask) FilledButton(key: const Key('due-done'), onPressed: () => Navigator.of(context).pop(const DueDone()), child: const Text('Erledigt')),
        if (it.isTask)
          TextButton(key: const Key('due-ok'), onPressed: () => Navigator.of(context).pop(const DueOk()), child: const Text('OK'))
        else
          FilledButton(key: const Key('due-ok'), onPressed: () => Navigator.of(context).pop(const DueOk()), child: const Text('OK')),
      ],
    );
  }
}
