import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Minuten bis zur gewählten Uhrzeit; liegt sie heute schon zurück, gilt morgen.
Duration untilClock(DateTime now, int hour, int minute) {
  var at = DateTime(now.year, now.month, now.day, hour, minute);
  if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, hour, minute);
  return at.difference(now);
}

/// „Später“: wann soll das Fenster wiederkommen? `null` = abgebrochen.
Future<Duration?> showLaterDialog(BuildContext context) => showDialog<Duration>(context: context, useRootNavigator: false, builder: (_) => const _LaterDialog());

class _LaterDialog extends StatefulWidget {
  const _LaterDialog();

  @override
  State<_LaterDialog> createState() => _LaterDialogState();
}

class _LaterDialogState extends State<_LaterDialog> {
  final _minutes = TextEditingController();

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  void _typed() {
    final m = int.tryParse(_minutes.text.trim());
    if (m != null && m > 0 && m <= 24 * 60) Navigator.pop(context, Duration(minutes: m));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('later-dialog'),
    title: const Text('Wann noch einmal?'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in const [30, 60, 100])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: FilledButton.tonal(key: Key('later-$m'), onPressed: () => Navigator.pop(context, Duration(minutes: m)), child: Text('In $m Minuten')),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('later-minutes'),
                controller: _minutes,
                contextMenuBuilder: federContextMenu,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Eigene Minuten'),
                onSubmitted: (_) => _typed(),
              ),
            ),
            IconButton(key: const Key('later-ok'), icon: const Icon(Icons.check), onPressed: _typed),
          ],
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const Key('later-clock'),
          icon: const Icon(Icons.schedule),
          label: const Text('Um eine Uhrzeit'),
          onPressed: () async {
            final navigator = Navigator.of(context);
            final t = await showTimePicker(context: context, initialTime: TimeOfDay.now(), initialEntryMode: TimePickerEntryMode.input);
            if (t != null && mounted) navigator.pop(untilClock(DateTime.now(), t.hour, t.minute));
          },
        ),
      ],
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
  );
}
