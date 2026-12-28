import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_draft.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_photos.dart';
import 'package:saber/pages/usage/meter_camera_page.dart';
import 'package:saber/pages/usage/usage_swap_dialog.dart';
import 'package:saber/pages/usage/usage_widgets.dart';

/// Sammelerfassung aller Zähler mit gemeinsamem Datum, oder (mit [edit]) eine Ablesung ändern.
class UsageEntryPage extends StatefulWidget {
  const UsageEntryPage({super.key, required this.repo, this.edit, this.only, this.today, this.month});

  /// Monat der Erinnerung (`2030-01`): dort kann je Zähler übersprungen werden.
  final String? month;

  final MoveRepo repo;
  final Reading? edit;

  /// Nur diese Zähler anbieten (aus der Erinnerung).
  final Set<UsageMeter>? only;

  /// Für Tests.
  final DateTime? today;

  static Future<void> open(BuildContext context, MoveRepo repo, {Reading? edit, Set<UsageMeter>? only}) => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => UsageEntryPage(repo: repo, edit: edit, only: only)),
  );

  @override
  State<UsageEntryPage> createState() => _UsageEntryPageState();
}

class _UsageEntryPageState extends State<UsageEntryPage> {
  late final DateTime _today = dayOf(widget.today ?? DateTime.now());
  late DateTime _day = widget.edit?.day ?? _today;
  late int? _minute = widget.edit?.minute;
  late final List<UsageMeter> _meters = widget.edit != null
      ? [widget.edit!.meter]
      : [for (final m in UsageMeter.values) if (widget.only?.contains(m) ?? true) m];
  late final _values = {for (final m in _meters) m: TextEditingController()};
  late final _notes = {for (final m in _meters) m: TextEditingController()};
  late final Map<UsageMeter, List<String>> _photos = {for (final m in _meters) m: [...?widget.edit?.photos]};
  var _saving = false;

  /// Fotos, die beim Speichern zum Löschen vorgemerkt werden.
  final _removed = <String>[];

  @override
  void initState() {
    super.initState();
    final edit = widget.edit;
    if (edit != null) {
      _values[edit.meter]!.text = usageNumber(edit.value).replaceAll('.', '');
      _notes[edit.meter]!.text = edit.note;
    } else {
      unawaited(_restore());
    }
  }

  @override
  void dispose() {
    for (final c in [..._values.values, ..._notes.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _restore() async {
    final draft = await UsageDrafts.read('entry');
    if (!mounted || draft.isEmpty) return;
    setState(() {
      _day = parseDayKey(draft['d']) ?? _day;
      if (_day.isAfter(_today)) _day = _today;
      _minute = draft['t'] is num ? (draft['t'] as num).toInt() : null;
      for (final m in _meters) {
        if (draft[m.name] case final Map d) {
          _values[m]!.text = '${d['v'] ?? ''}';
          _notes[m]!.text = '${d['n'] ?? ''}';
          _photos[m] = [for (final p in (d['p'] as List?) ?? const []) '$p'];
        }
      }
    });
  }

  void _remember() {
    if (widget.edit != null) return;
    final draft = <String, Object?>{};
    for (final m in _meters) {
      if (_values[m]!.text.isNotEmpty || _notes[m]!.text.isNotEmpty || _photos[m]!.isNotEmpty) {
        draft[m.name] = {'v': _values[m]!.text, 'n': _notes[m]!.text, 'p': _photos[m]};
      }
    }
    if (draft.isNotEmpty) {
      draft['d'] = dayKey(_day);
      if (_minute != null) draft['t'] = _minute;
    }
    // Zähler, die hier gerade nicht angeboten werden, behalten ihren Entwurf.
    unawaited(
      UsageDrafts.read('entry').then((old) {
        for (final m in UsageMeter.values) {
          if (!_meters.contains(m) && old[m.name] != null) draft[m.name] = old[m.name];
        }
        return UsageDrafts.write('entry', draft);
      }),
    );
  }

  Future<void> _camera(UsageMeter m) async {
    _remember();
    final path = await MeterCameraPage.open(context);
    if (path == null) return;
    final name = await UsagePhotos.addFile(path);
    _addPhoto(m, name);
  }

  Future<void> _gallery(UsageMeter m) async {
    _remember();
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return;
    final name = await UsagePhotos.add(await file.readAsBytes());
    _addPhoto(m, name);
  }

  void _addPhoto(UsageMeter m, String? name) {
    if (!mounted) return;
    if (name == null) {
      _snack('Das Bild ist nicht lesbar.');
      return;
    }
    setState(() => _photos[m]!.add(name));
    _remember();
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      useRootNavigator: false,
      context: context,
      initialDate: DateTime(_day.year, _day.month, _day.day),
      firstDate: DateTime(1970),
      lastDate: DateTime(_today.year, _today.month, _today.day),
    );
    if (d == null) return;
    setState(() => _day = dayOf(d));
    _remember();
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      useRootNavigator: false,
      context: context,
      initialTime: _minute == null ? TimeOfDay.now() : TimeOfDay(hour: _minute! ~/ 60, minute: _minute! % 60),
    );
    if (t == null) return;
    setState(() => _minute = t.hour * 60 + t.minute);
    _remember();
  }

  Future<String?> _ask(String title, String text, List<(String, String)> options) => showDialog<String>(
    useRootNavigator: false,
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [for (final o in options) TextButton(onPressed: () => Navigator.of(d).pop(o.$1), child: Text(o.$2))],
    ),
  );

  /// Prüft eine Eingabe; liefert die zu speichernde Ablesung oder `null` (dann wird nichts gespeichert).
  Future<Reading?> _checked(UsageMeter m, double value) async {
    final state = widget.repo.state;
    var series = state.series(m);
    final edit = widget.edit;
    var number = edit?.number ?? '';
    if (edit == null && series.readings.isNotEmpty) {
      // Die Nummer der zeitlich nächsten Ablesung davor (beim Nacherfassen der passende Zähler).
      final t = usageTime(_day, _minute);
      number = series.readings.lastWhere((r) => r.time <= t, orElse: () => series.readings.first).number;
    }
    var over = edit?.over ?? false;
    var id = edit?.id ?? MoveRepo.newId();
    var photos = _photos[m]!;

    final same = series.readings.where((r) => r.day == _day && r.id != id).firstOrNull;
    if (same != null && edit == null) {
      final way = await _ask(
        '${m.label}: ${usageDate(_day)} gibt es schon',
        'Bisher: ${usageNumber(same.value)} ${m.unit}\nNeu: ${usageNumber(value)} ${m.unit}',
        [('old', 'Bisherigen behalten'), ('new', 'Neuen nehmen')],
      );
      if (way != 'new') return null;
      id = same.id;
      number = same.number;
      photos = [...same.photos, ...photos];
      if (photos.length > 3) photos = photos.sublist(photos.length - 3);
    }

    final problem = series.check(day: _day, minute: _minute, value: value, number: number, over: over, skip: id);
    if (problem != null) {
      final way = await _ask('${m.label}: Stand passt nicht', problem, [('fix', 'Korrigieren'), ('swap', 'Zähler wurde gewechselt'), ('over', 'Zähler ist übergelaufen')]);
      if (!mounted) return null;
      if (way == 'over') {
        over = true;
        if (series.settings.digits == 0) {
          final before = series.readings.lastWhere((r) => r.number == number && r.day.isBefore(_day), orElse: () => series.readings.first);
          await widget.repo.saveMeterSettings(
            m,
            MeterSettings(digits: before.value.floor().toString().length, yellow: series.settings.yellow, red: series.settings.red, trivial: series.settings.trivial),
          );
        }
      } else if (way == 'swap') {
        final swap = await showSwapDialog(context, m, day: _day, askNumber: true);
        if (swap == null) return null;
        number = swap.number.isEmpty ? 'Zähler ${state.swaps(m).length + 2}' : swap.number;
        await widget.repo.saveSwap(m, number, swap.swap);
      } else {
        return null;
      }
    } else if (series.suspicious(day: _day, minute: _minute, value: value, number: number)) {
      final way = await _ask(
        'Stimmt der Stand?',
        '${m.label}: ${usageNumber(value)} ${m.unit} bedeutet mehr als den dreifachen Verbrauch je Tag im Vergleich.',
        [('fix', 'Korrigieren'), ('yes', 'Stimmt so')],
      );
      if (way != 'yes') return null;
    }
    return Reading(
      id: id,
      meter: m,
      day: _day,
      minute: _minute,
      value: value,
      note: _notes[m]!.text.trim(),
      number: number,
      photos: photos,
      over: over,
      imported: edit?.imported,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final wanted = <UsageMeter, double>{};
    for (final m in _meters) {
      final text = _values[m]!.text.trim();
      if (text.isEmpty) continue;
      final v = parseReadingValue(text);
      if (v == null) {
        _snack('${m.label}: „$text“ ist keine Zahl.');
        return;
      }
      wanted[m] = v;
    }
    if (wanted.isEmpty) {
      _snack('Trage mindestens einen Stand ein.');
      return;
    }
    setState(() => _saving = true);
    final saved = <Reading>[];
    try {
      for (final e in wanted.entries) {
        final reading = await _checked(e.key, e.value);
        if (!mounted) return;
        if (reading == null) continue;
        if (!await widget.repo.saveReadings([reading])) {
          _snack(widget.repo.error ?? 'Speichern ist fehlgeschlagen.');
          return;
        }
        saved.add(reading);
      }
      if (saved.isEmpty) return;
      if (_removed.isNotEmpty) {
        await widget.repo.setAll({for (final p in _removed) 'trash/$p': DateTime.now().millisecondsSinceEpoch});
      }
      // Was gespeichert ist, verschwindet aus dem Entwurf.
      for (final r in saved) {
        _values[r.meter]!.clear();
        _notes[r.meter]!.clear();
        _photos[r.meter] = [];
      }
      _remember();
      await _showResults(saved);
      if (mounted && saved.length == wanted.length) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showResults(List<Reading> saved) async {
    final state = widget.repo.state;
    final items = <(UsageMeter, UsageResult?)>[];
    for (final r in saved) {
      final series = state.series(r.meter);
      items.add((r.meter, series.result(series.readings.indexWhere((x) => x.id == r.id))));
    }
    if (!mounted) return;
    await showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Gespeichert'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (m, result) in items) ...[
                  Text(m.label, style: Theme.of(d).textTheme.titleMedium),
                  result == null ? const Text('Erster Stand: ab dem nächsten gibt es eine Auswertung.') : ResultView(m, result),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
        actions: [FilledButton(key: const Key('usage-results-ok'), onPressed: () => Navigator.of(d).pop(), child: const Text('OK'))],
      ),
    );
  }

  Widget _meter(UsageMeter m) {
    final last = widget.repo.state.series(m).readings.lastOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.label, style: Theme.of(context).textTheme.titleMedium),
            if (last != null && widget.edit == null) Text('Letzter Stand: ${usageNumber(last.value)} ${m.unit} am ${usageDate(last.day)}'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('usage-value-${m.name}'),
                    controller: _values[m],
                    contextMenuBuilder: federContextMenu,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(fontSize: 24),
                    decoration: InputDecoration(labelText: 'Zählerstand', suffixText: m.unit),
                    onChanged: (_) => _remember(),
                  ),
                ),
                IconButton(tooltip: 'Foto aufnehmen', icon: const Icon(Icons.photo_camera_outlined), onPressed: _photos[m]!.length >= 3 ? null : () => _camera(m)),
                IconButton(tooltip: 'Bild wählen', icon: const Icon(Icons.image_outlined), onPressed: _photos[m]!.length >= 3 ? null : () => _gallery(m)),
              ],
            ),
            if (_photos[m]!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final p in _photos[m]!)
                      MeterPhoto(
                        p,
                        key: Key('photo-$p'),
                        size: _values[m]!.text.isEmpty ? 160 : 72,
                        onRemove: () {
                          setState(() {
                            _photos[m]!.remove(p);
                            _removed.add(p);
                          });
                          _remember();
                        },
                      ),
                  ],
                ),
              ),
            TextField(
              controller: _notes[m],
              contextMenuBuilder: federContextMenu,
              decoration: const InputDecoration(labelText: 'Notiz (freiwillig)'),
              onChanged: (_) => _remember(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.edit == null ? 'Ablesung erfassen' : 'Ablesung ändern'),
      actions: [TextButton(key: const Key('usage-save'), onPressed: _saving ? null : _save, child: const Text('Speichern'))],
    ),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(icon: const Icon(Icons.event), label: Text(usageDate(_day)), onPressed: _pickDay),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_minute == null ? 'Uhrzeit (freiwillig)' : '${(_minute! ~/ 60).toString().padLeft(2, '0')}:${(_minute! % 60).toString().padLeft(2, '0')}'),
              onPressed: _pickTime,
            ),
            if (_minute != null)
              IconButton(
                tooltip: 'Uhrzeit entfernen',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() => _minute = null);
                  _remember();
                },
              ),
          ],
        ),
        for (final m in _meters) _meter(m),
        const SizedBox(height: 12),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Speichern')),
        if (widget.month case final month? when month.isNotEmpty)
          for (final m in [..._meters])
            TextButton(
              onPressed: () async {
                await widget.repo.set('skip/$month/${m.name}', true);
                if (!context.mounted) return;
                setState(() => _meters.remove(m));
                if (_meters.isEmpty) Navigator.of(context).pop();
              },
              child: Text('Diesen Monat überspringen: ${m.label}'),
            ),
        const SizedBox(height: 80),
      ],
    ),
  );
}
