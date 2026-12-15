import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:material_ui/material_ui.dart';

/// Datums- und Zeitauswahl mit Drehrädern (Tag/Monat/Jahr, Stunde/Minute).
/// Tag, Monat, Stunde und Minute laufen im Kreis (nach 31. kommt 1.); das Jahr nicht.
/// Ersetzt überall `showDatePicker`/`showTimePicker`; über das Tastatur-Symbol
/// bleibt die Direkteingabe des Standarddialogs erreichbar.
const _monthNames = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

int wheelDaysIn(int year, int month) => DateTime(year, month + 1, 0).day;

/// Begrenzt [d] auf den Bereich [first]..[last] (nur Datum).
DateTime wheelClampDate(DateTime d, DateTime first, DateTime last) {
  final day = DateTime(d.year, d.month, d.day);
  final f = DateTime(first.year, first.month, first.day);
  final l = DateTime(last.year, last.month, last.day);
  if (day.isBefore(f)) return f;
  if (day.isAfter(l)) return l;
  return day;
}

Future<DateTime?> wheelDate({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
  Object? initialEntryMode,
  Widget Function(BuildContext, Widget?)? builder,
}) {
  return showDialog<DateTime>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _WheelDateDialog(initial: initialDate, first: firstDate, last: lastDate, title: helpText ?? 'Datum wählen'),
  );
}

Future<TimeOfDay?> wheelTime({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? helpText,
  Object? initialEntryMode,
  Widget Function(BuildContext, Widget?)? builder,
}) {
  return showDialog<TimeOfDay>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _WheelTimeDialog(initial: initialTime, title: helpText ?? 'Uhrzeit wählen'),
  );
}

Widget _wheel({
  required BuildContext context,
  required Key key,
  required FixedExtentScrollController controller,
  required List<String> labels,
  required ValueChanged<int> onChanged,
  bool loop = true,
}) {
  final style = Theme.of(context).textTheme.titleMedium;
  return CupertinoPicker(
    key: key,
    scrollController: controller,
    itemExtent: 38,
    squeeze: 1.1,
    useMagnifier: true,
    magnification: 1.1,
    looping: loop,
    // Im Kreis laufende Räder melden je nach Version den laufenden Index: auf den Bereich zurückrechnen.
    onSelectedItemChanged: (i) => onChanged(loop ? i % labels.length : i),
    children: [for (final l in labels) Center(child: Text(l, style: style))],
  );
}

class _WheelDateDialog extends StatefulWidget {
  const _WheelDateDialog({required this.initial, required this.first, required this.last, required this.title});
  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final String title;

  @override
  State<_WheelDateDialog> createState() => _WheelDateDialogState();
}

class _WheelDateDialogState extends State<_WheelDateDialog> {
  late int _y;
  late int _m;
  late int _d;
  late final FixedExtentScrollController _cd;
  late final FixedExtentScrollController _cm;
  late final FixedExtentScrollController _cy;

  @override
  void initState() {
    super.initState();
    final s = wheelClampDate(widget.initial, widget.first, widget.last);
    _y = s.year;
    _m = s.month;
    _d = s.day;
    _cd = FixedExtentScrollController(initialItem: _d - 1);
    _cm = FixedExtentScrollController(initialItem: _m - 1);
    _cy = FixedExtentScrollController(initialItem: _y - widget.first.year);
  }

  @override
  void dispose() {
    _cd.dispose();
    _cm.dispose();
    _cy.dispose();
    super.dispose();
  }

  /// Tag an die Monatslänge anpassen (31. → 28. beim Monatswechsel).
  void _fix() {
    final n = wheelDaysIn(_y, _m);
    if (_d > n) {
      _d = n;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_cd.hasClients) _cd.jumpToItem(_d - 1);
      });
    }
  }

  DateTime get _value => wheelClampDate(DateTime(_y, _m, _d), widget.first, widget.last);

  Future<void> _keyboard() async {
    final r = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: _value,
      firstDate: widget.first,
      lastDate: widget.last,
      initialEntryMode: DatePickerEntryMode.input,
      helpText: widget.title,
    );
    if (r != null && mounted) Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final days = wheelDaysIn(_y, _m);
    final years = [for (var y = widget.first.year; y <= widget.last.year; y++) y];
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.title)),
          IconButton(key: const Key('wheel-keyboard'), tooltip: 'Per Tastatur eingeben', icon: const Icon(Icons.keyboard_outlined), onPressed: _keyboard),
        ],
      ),
      content: SizedBox(
        width: 340,
        height: 190,
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: _wheel(
                context: context,
                key: ValueKey('wheel-day-$days'),
                controller: _cd,
                labels: [for (var i = 1; i <= days; i++) '$i.'],
                onChanged: (i) => _d = i + 1,
              ),
            ),
            Expanded(
              flex: 4,
              child: _wheel(
                context: context,
                key: const Key('wheel-month'),
                controller: _cm,
                labels: _monthNames,
                onChanged: (i) => setState(() {
                  _m = i + 1;
                  _fix();
                }),
              ),
            ),
            Expanded(
              flex: 3,
              child: _wheel(
                context: context,
                key: const Key('wheel-year'),
                controller: _cy,
                labels: [for (final y in years) '$y'],
                loop: false,
                onChanged: (i) => setState(() {
                  _y = years[i];
                  _fix();
                }),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        TextButton(key: const Key('wheel-ok'), onPressed: () => Navigator.of(context).pop(_value), child: const Text('OK')),
      ],
    );
  }
}

class _WheelTimeDialog extends StatefulWidget {
  const _WheelTimeDialog({required this.initial, required this.title});
  final TimeOfDay initial;
  final String title;

  @override
  State<_WheelTimeDialog> createState() => _WheelTimeDialogState();
}

class _WheelTimeDialogState extends State<_WheelTimeDialog> {
  late int _h = widget.initial.hour;
  late int _min = widget.initial.minute;
  late final FixedExtentScrollController _ch = FixedExtentScrollController(initialItem: _h);
  late final FixedExtentScrollController _cm = FixedExtentScrollController(initialItem: _min);

  @override
  void dispose() {
    _ch.dispose();
    _cm.dispose();
    super.dispose();
  }

  Future<void> _keyboard() async {
    final r = await showTimePicker(
      context: context,
      useRootNavigator: false,
      initialTime: TimeOfDay(hour: _h, minute: _min),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: widget.title,
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (r != null && mounted) Navigator.of(context).pop(r);
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.title)),
          IconButton(key: const Key('wheel-keyboard'), tooltip: 'Per Tastatur eingeben', icon: const Icon(Icons.keyboard_outlined), onPressed: _keyboard),
        ],
      ),
      content: SizedBox(
        width: 260,
        height: 190,
        child: Row(
          children: [
            Expanded(
              child: _wheel(
                context: context,
                key: const Key('wheel-hour'),
                controller: _ch,
                labels: [for (var i = 0; i < 24; i++) _two(i)],
                onChanged: (i) => _h = i,
              ),
            ),
            Text(':', style: Theme.of(context).textTheme.headlineSmall),
            Expanded(
              child: _wheel(
                context: context,
                key: const Key('wheel-minute'),
                controller: _cm,
                labels: [for (var i = 0; i < 60; i++) _two(i)],
                onChanged: (i) => _min = i,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        TextButton(key: const Key('wheel-ok'), onPressed: () => Navigator.of(context).pop(TimeOfDay(hour: _h, minute: _min)), child: const Text('OK')),
      ],
    );
  }
}
