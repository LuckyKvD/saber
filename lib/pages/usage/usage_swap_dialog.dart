import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/usage/usage_model.dart';

/// Angaben zum Zählerwechsel; jedes Feld darf leer bleiben („Weiß ich nicht“).
Future<({MeterSwap swap, String number})?> showSwapDialog(
  BuildContext context,
  UsageMeter meter, {
  MeterSwap current = const MeterSwap(),
  DateTime? day,
  bool askNumber = false,
}) => showDialog<({MeterSwap swap, String number})>(
  useRootNavigator: false,
  context: context,
  builder: (_) => _SwapDialog(meter: meter, current: current, day: day, askNumber: askNumber),
);

class _SwapDialog extends StatefulWidget {
  const _SwapDialog({required this.meter, required this.current, required this.day, required this.askNumber});
  final UsageMeter meter;
  final MeterSwap current;
  final DateTime? day;
  final bool askNumber;

  @override
  State<_SwapDialog> createState() => _SwapDialogState();
}

class _SwapDialogState extends State<_SwapDialog> {
  late DateTime? _day = widget.current.day ?? widget.day;
  late final _end = TextEditingController(text: widget.current.end == null ? '' : usageNumber(widget.current.end!).replaceAll('.', ''));
  late final _start = TextEditingController(text: widget.current.start == null ? '' : usageNumber(widget.current.start!).replaceAll('.', ''));
  final _number = TextEditingController();

  @override
  void dispose() {
    _end.dispose();
    _start.dispose();
    _number.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String label) => TextField(
    controller: c,
    contextMenuBuilder: federContextMenu,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, hintText: 'Weiß ich nicht', suffixText: widget.meter.unit),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.meter.label}: Zählerwechsel'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_day == null ? 'Wechseldatum: Weiß ich nicht' : 'Wechseldatum: ${usageDate(_day!)}')),
              IconButton(
                tooltip: 'Datum wählen',
                icon: const Icon(Icons.event),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    useRootNavigator: false,
                    context: context,
                    initialDate: _day == null ? now : DateTime(_day!.year, _day!.month, _day!.day),
                    firstDate: DateTime(1970),
                    lastDate: now,
                  );
                  if (d != null) setState(() => _day = dayOf(d));
                },
              ),
              if (_day != null) IconButton(tooltip: 'Weiß ich nicht', icon: const Icon(Icons.close), onPressed: () => setState(() => _day = null)),
            ],
          ),
          _field(_end, 'Endstand alter Zähler'),
          _field(_start, 'Anfangsstand neuer Zähler'),
          if (widget.askNumber)
            TextField(controller: _number, contextMenuBuilder: federContextMenu, decoration: const InputDecoration(labelText: 'Neue Zählernummer (freiwillig)')),
          const SizedBox(height: 8),
          const Text('Fehlt etwas, bleibt dieser Zeitraum eine gekennzeichnete Lücke. Du kannst es später nachtragen.'),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      FilledButton(
        onPressed: () => Navigator.of(context).pop((
          swap: MeterSwap(day: _day, end: parseReadingValue(_end.text), start: parseReadingValue(_start.text)),
          number: _number.text.trim(),
        )),
        child: const Text('Übernehmen'),
      ),
    ],
  );
}
