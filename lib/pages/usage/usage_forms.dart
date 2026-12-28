/// Kleine Eingabefelder für Tarife und Rechnungen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

String plain(double? v) => v == null ? '' : usageNumber(v).replaceAll('.', '');

Widget textField(TextEditingController c, String label, {bool number = false, Key? key}) => TextField(
  key: key,
  controller: c,
  contextMenuBuilder: federContextMenu,
  keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
  decoration: InputDecoration(labelText: label),
);

class DayTile extends StatelessWidget {
  const DayTile({super.key, required this.label, required this.value, required this.onChanged, this.optional = true});
  final String label;
  final DateTime? value;
  final bool optional;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value == null ? 'nicht angegeben' : usageDate(value!)),
    trailing: optional && value != null ? IconButton(tooltip: 'Entfernen', icon: const Icon(Icons.close), onPressed: () => onChanged(null)) : const Icon(Icons.event),
    onTap: () async {
      final d = await showDatePicker(
        useRootNavigator: false,
        context: context,
        firstDate: DateTime(1990),
        lastDate: DateTime(2100),
        initialDate: value ?? DateTime.now(),
      );
      if (d != null) onChanged(dayOf(d));
    },
  );
}

/// Ein Wert mit „gültig ab“; `null`, wenn abgebrochen oder unlesbar.
Future<Change?> askChange(BuildContext context, String label, {Change? old, bool dated = true}) {
  final value = TextEditingController(text: plain(old?.value));
  var from = old?.from;
  return showDialog<Change>(
    useRootNavigator: false,
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(label),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            textField(value, label, number: true),
            if (dated) DayTile(label: 'Gültig ab (leer = von Anfang an)', value: from, onChanged: (x) => set(() => from = x)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              final v = parseReadingValue(value.text);
              Navigator.of(d).pop(v == null ? null : Change(from, v));
            },
            child: const Text('Übernehmen'),
          ),
        ],
      ),
    ),
  );
}

/// Liste von Werten mit „gültig ab“.
class ChangeList extends StatelessWidget {
  const ChangeList({super.key, required this.label, required this.suffix, required this.values, required this.onChanged, this.scale = 1});
  final String label, suffix;
  final List<Change> values;
  final ValueChanged<List<Change>> onChanged;

  /// Anzeige-Faktor (100 = Eingabe in Cent).
  final double scale;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          TextButton(
            onPressed: () async {
              final c = await askChange(context, '$label ($suffix)');
              if (c != null) onChanged([...values, Change(c.from, c.value / scale)]);
            },
            child: Text(values.isEmpty ? 'Eintragen' : 'Änderung ab …'),
          ),
        ],
      ),
      for (var i = 0; i < values.length; i++)
        Row(
          children: [
            Expanded(child: Text('${usageNumber(values[i].value * scale)} $suffix${values[i].from == null ? '' : ' ab ${usageDate(values[i].from!)}'}')),
            IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => onChanged([...values]..removeAt(i))),
          ],
        ),
    ],
  );
}
