import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_draft.dart';
import 'package:saber/data/usage/usage_model.dart';

/// Lücken nachtragen: je Zeile ein Monat, je Spalte ein Zähler. Auf dem Handy je Zähler eine Liste.
class UsageTablePage extends StatefulWidget {
  const UsageTablePage({super.key, required this.repo});
  final MoveRepo repo;

  @override
  State<UsageTablePage> createState() => _UsageTablePageState();
}

class _UsageTablePageState extends State<UsageTablePage> {
  var _year = DateTime.now().year;
  var _meter = UsageMeter.gas;
  final _text = <String, TextEditingController>{};
  final _nodes = <String, FocusNode>{};

  /// Abweichendes Datum oder Uhrzeit je Zelle.
  final _days = <String, String>{};
  final _minutes = <String, int>{};
  var _saving = false;

  String _cell(int month, UsageMeter m) => '$_year-$month-${m.name}';

  TextEditingController _controller(String key) => _text.putIfAbsent(key, TextEditingController.new);

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _restore() async {
    final draft = await UsageDrafts.read('table');
    if (!mounted) return;
    setState(() {
      for (final e in draft.entries) {
        if (e.value case final Map v) {
          _controller(e.key).text = '${v['v'] ?? ''}';
          if (v['d'] is String) _days[e.key] = v['d'] as String;
          if (v['t'] is num) _minutes[e.key] = (v['t'] as num).toInt();
        }
      }
    });
  }

  void _remember() {
    unawaited(
      UsageDrafts.write('table', {
        for (final e in _text.entries)
          if (e.value.text.isNotEmpty) e.key: {'v': e.value.text, 'd': ?_days[e.key], 't': ?_minutes[e.key]},
      }),
    );
  }

  DateTime _default(int month) {
    final last = usageDay(_year, month, lastDayOfMonth(_year, month));
    final today = dayOf(DateTime.now());
    return last.isAfter(today) ? today : last;
  }

  DateTime _dayFor(String key, int month) => parseDayKey(_days[key]) ?? _default(month);

  Future<void> _pick(String key, int month) async {
    final now = DateTime.now();
    final day = _dayFor(key, month);
    final d = await showDatePicker(
      useRootNavigator: false,
      context: context,
      initialDate: DateTime(day.year, day.month, day.day),
      firstDate: DateTime(1970),
      lastDate: now,
      helpText: 'Datum der Ablesung',
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      useRootNavigator: false,
      context: context,
      initialTime: const TimeOfDay(hour: 12, minute: 0),
      helpText: 'Uhrzeit (Abbrechen = keine)',
    );
    setState(() {
      _days[key] = dayKey(dayOf(d));
      t == null ? _minutes.remove(key) : _minutes[key] = t.hour * 60 + t.minute;
    });
    _remember();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final problems = <String>[];
    var saved = 0;
    try {
      final entries = <(String, UsageMeter, DateTime, int?, double)>[];
      final today = dayOf(DateTime.now());
      for (final e in _text.entries) {
        if (e.value.text.trim().isEmpty) continue;
        final parts = e.key.split('-');
        final month = int.parse(parts[1]);
        final m = UsageMeter.byName(parts[2])!;
        final day = parseDayKey(_days[e.key]) ?? usageDay(int.parse(parts[0]), month, lastDayOfMonth(int.parse(parts[0]), month));
        final v = parseReadingValue(e.value.text);
        if (v == null) {
          problems.add('${m.label} ${usageDate(day)}: keine Zahl.');
        } else if (day.isAfter(today)) {
          problems.add('${m.label} ${usageDate(day)}: liegt in der Zukunft.');
        } else {
          entries.add((e.key, m, day, _minutes[e.key], v));
        }
      }
      entries.sort((a, b) => usageTime(a.$3, a.$4).compareTo(usageTime(b.$3, b.$4)));
      for (final (key, m, day, minute, value) in entries) {
        final series = widget.repo.state.series(m);
        final t = usageTime(day, minute);
        final number = series.readings.isEmpty ? '' : series.readings.lastWhere((r) => r.time <= t, orElse: () => series.readings.first).number;
        if (series.readings.any((r) => r.day == day)) {
          problems.add('${m.label} ${usageDate(day)}: Für diesen Tag gibt es schon eine Ablesung.');
          continue;
        }
        final problem = series.check(day: day, minute: minute, value: value, number: number);
        if (problem != null) {
          problems.add('${m.label} ${usageDate(day)}: $problem');
          continue;
        }
        if (!await widget.repo.saveReadings([Reading(id: MoveRepo.newId(), meter: m, day: day, minute: minute, value: value, number: number)])) break;
        saved++;
        _text[key]!.clear();
        _days.remove(key);
        _minutes.remove(key);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    _remember();
    if (!mounted) return;
    await showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (d) => AlertDialog(
        title: Text('$saved gespeichert'),
        content: problems.isEmpty ? null : SingleChildScrollView(child: Text('Nicht gespeichert:\n\n${problems.join('\n\n')}')),
        actions: [TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('OK'))],
      ),
    );
  }

  Widget _field(int month, UsageMeter m) {
    final key = _cell(month, m);
    final day = _dayFor(key, month);
    final node = _nodes.putIfAbsent(key, FocusNode.new);
    final taken = widget.repo.state.readings.where((r) => r.meter == m && r.day.year == _year && r.day.month == month).lastOrNull;
    final time = _minutes[key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: Key('usage-cell-$month-${m.name}'),
          controller: _controller(key),
          focusNode: node,
          contextMenuBuilder: federContextMenu,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            isDense: true,
            hintText: taken == null ? '' : 'erfasst: ${usageNumber(taken.value)}',
          ),
          onChanged: (_) => _remember(),
          // „Weiter“ springt in dieselbe Spalte des nächsten Monats.
          onEditingComplete: () => _nodes[_cell(month + 1, m)]?.requestFocus(),
        ),
        InkWell(
          onTap: () => _pick(key, month),
          child: Text(
            '${usageDate(day)}${time == null ? '' : ' ${(time ~/ 60).toString().padLeft(2, '0')}:${(time % 60).toString().padLeft(2, '0')}'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final months = _year == now.year ? now.month : 12;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final meters = wide ? UsageMeter.values : [_meter];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nacherfassen'),
        actions: [TextButton(onPressed: _saving ? null : _save, child: const Text('Speichern'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<int>(
                value: _year,
                items: [for (var y = now.year; y >= now.year - 25; y--) DropdownMenuItem(value: y, child: Text('$y'))],
                onChanged: (v) => setState(() => _year = v ?? _year),
              ),
              if (!wide)
                DropdownButton<UsageMeter>(
                  value: _meter,
                  items: [for (final m in UsageMeter.values) DropdownMenuItem(value: m, child: Text('${m.label} (${m.unit})'))],
                  onChanged: (v) => setState(() => _meter = v ?? _meter),
                ),
            ],
          ),
          if (wide)
            Row(
              children: [
                const SizedBox(width: 48),
                for (final m in meters) Expanded(child: Padding(padding: const EdgeInsets.only(left: 8), child: Text('${m.label} (${m.unit})'))),
              ],
            ),
          for (var month = 1; month <= months; month++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 48, child: Padding(padding: const EdgeInsets.only(top: 8), child: Text(const ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'][month - 1]))),
                  for (final m in meters) Expanded(child: Padding(padding: const EdgeInsets.only(left: 8), child: _field(month, m))),
                ],
              ),
            ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
