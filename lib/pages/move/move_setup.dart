import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/wheel_picker.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';

/// Die Kalender für den Assistenten; in Tests ersetzbar.
Future<List<CalCalendar>> Function() moveCalendars = () async {
  await CalRepo.instance.load();
  return CalRepo.instance.allCalendars;
};

/// Die fünf Schritte der Einrichtung. Jeder lässt sich überspringen; geschrieben wird nur, was du änderst.
enum MoveStep {
  work('Arbeit', 'Arbeitszeit und Fahrzeit je Wochentag'),
  rest('Schlaf und Ruhe', 'Frühester Beginn und spätestes Ende für Bewegung'),
  family('Familie und Zeit für mich', 'Geschützte Zeiten und freie Abende'),
  calendars('Kalender', 'Was blockiert, was ist dienstlich, wohin wird eingetragen'),
  goals('Vorhaben', 'Was, wie oft, wie lange');

  const MoveStep(this.title, this.hint);
  final String title, hint;
}

Widget moveStepBody(MoveStep step, MoveRepo repo) => switch (step) {
  MoveStep.work => _WorkSection(repo),
  MoveStep.rest => _RestSection(repo),
  MoveStep.family => _FamilySection(repo),
  MoveStep.calendars => _CalendarSection(repo),
  MoveStep.goals => _GoalSection(repo),
};

/// Assistent mit höchstens fünf Schritten.
class MoveSetupPage extends StatefulWidget {
  const MoveSetupPage({super.key, required this.repo, this.first = MoveStep.work});

  final MoveRepo repo;
  final MoveStep first;

  @override
  State<MoveSetupPage> createState() => _MoveSetupPageState();
}

class _MoveSetupPageState extends State<MoveSetupPage> {
  late var _step = widget.first;

  void _go(int delta) {
    final next = _step.index + delta;
    if (next >= MoveStep.values.length) return Navigator.of(context).pop();
    setState(() => _step = MoveStep.values[next]);
  }

  @override
  Widget build(BuildContext context) {
    final last = _step.index == MoveStep.values.length - 1;
    return Scaffold(
      appBar: AppBar(title: Text('${_step.index + 1} von ${MoveStep.values.length}: ${_step.title}')),
      body: ListenableBuilder(
        listenable: widget.repo,
        builder: (_, _) => ListView(
          key: ValueKey(_step),
          padding: const EdgeInsets.all(12),
          children: [
            Text(_step.hint),
            if (widget.repo.error case final e?) Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            moveStepBody(_step, widget.repo),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (_step.index > 0) TextButton(key: const Key('move-back'), onPressed: () => _go(-1), child: const Text('Zurück')),
              const Spacer(),
              if (!last) TextButton(key: const Key('move-skip'), onPressed: () => _go(1), child: const Text('Überspringen')),
              const SizedBox(width: 8),
              FilledButton(key: const Key('move-next'), onPressed: () => _go(1), child: Text(last ? 'Fertig' : 'Weiter')),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Bausteine

Future<T?> _dialog<T>(BuildContext context, String title, List<Widget> Function(StateSetter set) content, T Function() result, {bool Function()? valid}) =>
    showDialog<T>(
      useRootNavigator: false,
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, set) => AlertDialog(
          title: Text(title),
          content: SizedBox(width: 420, child: ListView(shrinkWrap: true, children: content(set))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('move-dialog-ok'),
              onPressed: valid == null || valid() ? () => Navigator.pop(x, result()) : null,
              child: const Text('Übernehmen'),
            ),
          ],
        ),
      ),
    );

Widget _timeRow(BuildContext context, String label, int? minutes, void Function(int?) onChanged, {Key? key, bool clearable = false}) => ListTile(
  key: key,
  contentPadding: EdgeInsets.zero,
  title: Text(label),
  trailing: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(minutes == null ? 'offen' : moveClock(minutes)),
      if (clearable && minutes != null) IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => onChanged(null)),
    ],
  ),
  onTap: () async {
    final t = await wheelTime(context: context, initialTime: TimeOfDay(hour: (minutes ?? 480) ~/ 60, minute: (minutes ?? 480) % 60));
    if (t != null) onChanged(t.hour * 60 + t.minute);
  },
);

Widget _numberField(String key, String label, num? value, void Function(double?) onChanged) => TextFormField(
  key: Key(key),
  initialValue: value == null ? '' : moveNumber(value.toDouble()),
  keyboardType: const TextInputType.numberWithOptions(decimal: true),
  decoration: InputDecoration(labelText: label),
  onChanged: (s) {
    final v = double.tryParse(s.trim().replaceAll(',', '.'));
    onChanged(v == null || v < 0 || v > 1440 ? null : v);
  },
);

Widget _check(String label, bool value, void Function(bool) onChanged, {Key? key}) => CheckboxListTile(
  key: key,
  contentPadding: EdgeInsets.zero,
  title: Text(label),
  value: value,
  onChanged: (v) => onChanged(v ?? false),
);

// ------------------------------------------------------------------ Arbeit

Future<({MoveWorkDay day, bool weekdays})?> _editWork(BuildContext context, String title, MoveWorkDay d, {bool offerWeekdays = true}) {
  var free = d.free, home = d.home, start = d.start, end = d.end, to = d.toMin, back = d.backMin, weekdays = false;
  return _dialog(
    context,
    title,
    (set) => [
      SwitchListTile(
        key: const Key('move-work-free'),
        contentPadding: EdgeInsets.zero,
        title: const Text('frei'),
        value: free,
        onChanged: (v) => set(() => free = v),
      ),
      if (!free) ...[
        _timeRow(context, 'Beginn', start, (v) => set(() => start = v!)),
        _timeRow(context, 'Ende', end, (v) => set(() => end = v!)),
        _check('Homeoffice (keine Fahrzeit)', home, (v) => set(() => home = v), key: const Key('move-work-home')),
        if (!home) ...[
          _numberField('move-work-to', 'Fahrzeit hin (Minuten)', to, (v) => to = v?.round() ?? 0),
          _numberField('move-work-back', 'Fahrzeit zurück (Minuten)', back, (v) => back = v?.round() ?? 0),
        ],
      ],
      if (offerWeekdays) _check('Für Montag bis Freitag übernehmen', weekdays, (v) => set(() => weekdays = v), key: const Key('move-work-weekdays')),
    ],
    () => (day: MoveWorkDay(free: free, home: home, start: start, end: end, toMin: to, backMin: back), weekdays: weekdays),
    valid: () => free || end > start,
  );
}

class _WorkSection extends StatelessWidget {
  const _WorkSection(this.repo);
  final MoveRepo repo;

  @override
  Widget build(BuildContext context) {
    final s = repo.state;
    final today = moveDateKey(DateTime.now());
    final overrides = [for (final k in s.withPrefix('workday/').keys) if (k.compareTo(today) >= 0) k]..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 1; i <= 7; i++)
          ListTile(
            key: Key('move-work-$i'),
            title: Text(moveWeekdays[i - 1]),
            subtitle: Text(s.work(i)?.summary ?? 'noch nicht eingetragen'),
            onTap: () async {
              final r = await _editWork(context, moveWeekdays[i - 1], s.work(i) ?? const MoveWorkDay(free: false));
              if (r == null) return;
              await repo.setAll({for (final d in r.weekdays ? [1, 2, 3, 4, 5] : [i]) 'work/$d': r.day.toJson()});
            },
          ),
        for (final k in overrides)
          ListTile(
            title: Text('Abweichend am $k'),
            subtitle: Text(MoveWorkDay.fromJson(s.value('workday/$k'))?.summary ?? ''),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(repo.set('workday/$k', null))),
          ),
        TextButton.icon(
          key: const Key('move-work-override'),
          icon: const Icon(Icons.edit_calendar_outlined),
          label: const Text('Einzelnen Tag abweichend setzen'),
          onPressed: () async {
            final now = DateTime.now();
            final date = await wheelDate(context: context, initialDate: now, firstDate: now, lastDate: DateTime(now.year + 2, 12, 31));
            if (date == null || !context.mounted) return;
            final r = await _editWork(context, moveDateKey(date), s.workOn(date) ?? const MoveWorkDay(free: false), offerWeekdays: false);
            if (r != null) await repo.set('workday/${moveDateKey(date)}', r.day.toJson());
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Ruhe

class _RestSection extends StatelessWidget {
  const _RestSection(this.repo);
  final MoveRepo repo;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 1; i <= 7; i++)
        ListTile(
          key: Key('move-rest-$i'),
          title: Text(moveWeekdays[i - 1]),
          subtitle: Text('Bewegung zwischen ${repo.state.rest(i).summary}'),
          onTap: () async {
            final old = repo.state.rest(i);
            var a = old.earliest, z = old.latest, all = false;
            final ok = await _dialog(
              context,
              moveWeekdays[i - 1],
              (set) => [
                _timeRow(context, 'Frühestens ab', a, (v) => set(() => a = v!)),
                _timeRow(context, 'Spätestens bis', z, (v) => set(() => z = v!)),
                _check('Für alle Tage übernehmen', all, (v) => set(() => all = v), key: const Key('move-rest-all')),
              ],
              () => true,
              valid: () => z > a,
            );
            if (ok != true) return;
            await repo.setAll({for (final d in all ? [1, 2, 3, 4, 5, 6, 7] : [i]) 'rest/$d': MoveRest(earliest: a, latest: z).toJson()});
          },
        ),
    ],
  );
}

// ------------------------------------------------------------------ Familie und Me-Time

class _FamilySection extends StatelessWidget {
  const _FamilySection(this.repo);
  final MoveRepo repo;

  Future<void> _edit(BuildContext context, MoveBlock? old) async {
    var name = old?.name ?? '';
    final days = {...?old?.weekdays};
    var start = old?.start ?? 1080, end = old?.end ?? 1200;
    final ok = await _dialog(
      context,
      old == null ? 'Geschützte Zeit' : 'Geschützte Zeit ändern',
      (set) => [
        TextFormField(key: const Key('move-block-name'), initialValue: name, decoration: const InputDecoration(labelText: 'Name'), onChanged: (v) => set(() => name = v)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            for (var i = 1; i <= 7; i++)
              FilterChip(
                key: Key('move-block-day-$i'),
                label: Text(moveWeekdays[i - 1]),
                selected: days.contains(i),
                onSelected: (v) => set(() => v ? days.add(i) : days.remove(i)),
              ),
          ],
        ),
        _timeRow(context, 'Von', start, (v) => set(() => start = v!)),
        _timeRow(context, 'Bis', end, (v) => set(() => end = v!)),
      ],
      () => true,
      valid: () => name.trim().isNotEmpty && days.isNotEmpty && end > start,
    );
    if (ok != true) return;
    final id = old?.id ?? MoveRepo.newId();
    await repo.set('block/$id', MoveBlock(id: id, name: name.trim(), weekdays: days.toList()..sort(), start: start, end: end).toJson());
  }

  @override
  Widget build(BuildContext context) {
    final free = repo.state.freeEvenings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in repo.state.blocks)
          ListTile(
            title: Text(b.name),
            subtitle: Text(b.summary),
            onTap: () => unawaited(_edit(context, b)),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(repo.set('block/${b.id}', null))),
          ),
        TextButton.icon(key: const Key('move-block-add'), icon: const Icon(Icons.add), label: const Text('Geschützte Zeit hinzufügen'), onPressed: () => unawaited(_edit(context, null))),
        ListTile(
          title: const Text('Mindestens freie Abende pro Woche'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(key: const Key('move-evenings-less'), icon: const Icon(Icons.remove), onPressed: free <= 0 ? null : () => unawaited(repo.set('freeEvenings', free - 1))),
              Text('$free', key: const Key('move-evenings')),
              IconButton(key: const Key('move-evenings-more'), icon: const Icon(Icons.add), onPressed: free >= 7 ? null : () => unawaited(repo.set('freeEvenings', free + 1))),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Kalender

const _modeLabels = {MoveCalMode.block: 'blockiert', MoveCalMode.hint: 'nur Hinweis', MoveCalMode.ignore: 'ignorieren'};

class _CalendarSection extends StatefulWidget {
  const _CalendarSection(this.repo);
  final MoveRepo repo;

  @override
  State<_CalendarSection> createState() => _CalendarSectionState();
}

class _CalendarSectionState extends State<_CalendarSection> {
  final _calendars = moveCalendars();

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo;
    return FutureBuilder<List<CalCalendar>>(
      future: _calendars,
      builder: (_, snap) {
        if (snap.hasError) return const Text('Die Kalender lassen sich gerade nicht lesen.');
        final all = snap.data;
        if (all == null) return const Center(child: CircularProgressIndicator());
        final writable = [for (final c in all) if (!c.readOnly) c];
        final fitness = repo.state.fitnessCalendar;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('„Dienstlich“: An die KI gehen aus diesem Kalender nur Zeiten und höchstens der Ort.'),
            for (final c in all) ..._calendar(c),
            const Divider(),
            _numberField('move-buffer', 'Puffer um Termine (Minuten, Vorgabe 15)', repo.state.value('buffer') as num?, (v) => unawaited(repo.set('buffer', v?.round()))),
            _numberField('move-buffer-place', 'Puffer bei Terminen mit Ort (Minuten)', repo.state.value('bufferPlace') as num?, (v) => unawaited(repo.set('bufferPlace', v?.round()))),
            _numberField('move-share', 'Höchstens so viel Prozent der freien Zeit verplanen (Vorgabe 50)', repo.state.value('share') as num?, (v) => unawaited(repo.set('share', v == null || v > 100 ? null : v.round()))),
            DropdownButtonFormField<String>(
              key: const Key('move-fitness-calendar'),
              initialValue: writable.any((c) => c.url == fitness) ? fitness : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Fitnesskalender (hier wird Bewegung eingetragen)'),
              items: [for (final c in writable) DropdownMenuItem(value: c.url, child: Text(c.name, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => unawaited(repo.set('fitnessCal', v)),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _calendar(CalCalendar c) {
    final repo = widget.repo;
    final rule = repo.state.calRule(c.url);
    final mode = rule?.mode ?? defaultCalMode(c.url);
    final duty = rule?.duty ?? false;
    final location = rule?.location ?? true;
    Future<void> save({MoveCalMode? m, bool? d, bool? o}) => repo.set(
      'cal/${c.url}',
      MoveCalRule(m ?? mode ?? MoveCalMode.block, duty: d ?? duty, location: o ?? location).toJson(),
    );
    final released = !duty && repo.state.value(AiCalendarGuard.key(c.url)) == true;
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(c.name),
        subtitle: mode == null ? const Text('Abo: Ist das z. B. dein Dienstplan? Bitte wählen.') : null,
        trailing: DropdownButton<MoveCalMode>(
          key: Key('move-cal-${c.url}'),
          value: mode,
          hint: const Text('wählen'),
          items: [for (final m in MoveCalMode.values) DropdownMenuItem(value: m, child: Text(_modeLabels[m]!))],
          onChanged: (m) => unawaited(save(m: m)),
        ),
      ),
      // Auch ignorierte Kalender stehen im Briefing, deshalb gibt es die KI-Schalter immer.
      Wrap(
        spacing: 8,
        children: [
          FilterChip(
            key: Key('move-duty-${c.url}'),
            label: const Text('dienstlich'),
            selected: duty,
            onSelected: (v) async {
              // „Dienstlich“ nimmt eine frühere Freigabe zurück.
              if (v) await repo.set(AiCalendarGuard.key(c.url), false);
              await save(d: v);
            },
          ),
          if (duty) FilterChip(label: const Text('Ort mitgeben'), selected: location, onSelected: (v) => unawaited(save(o: v))),
          if (!duty)
            FilterChip(
              key: Key('move-ai-${c.url}'),
              label: const Text('Titel an KI'),
              selected: released,
              onSelected: (v) => unawaited(repo.set(AiCalendarGuard.key(c.url), v)),
            ),
        ],
      ),
    ];
  }
}

// ------------------------------------------------------------------ Vorhaben

const _slotLabels = {MoveSlot.morning: 'morgens', MoveSlot.noon: 'mittags', MoveSlot.evening: 'abends'};

class _GoalSection extends StatelessWidget {
  const _GoalSection(this.repo);
  final MoveRepo repo;

  Future<void> _edit(BuildContext context, MoveGoal g, {bool isNew = false}) async {
    var name = g.name;
    var per = g.perWeek, change = g.changeMin;
    var minutes = g.minutes, fromHome = g.wayFromHome, fromWork = g.wayFromWork, openFrom = g.openFrom, openTo = g.openTo;
    var km = g.distanceKm;
    var speed = g.speedKmh;
    final slots = {...g.slots};
    var outdoor = g.outdoor, daylight = g.daylight, onWayHome = g.onWayHome;
    final ok = await _dialog(
      context,
      isNew ? 'Neues Vorhaben' : 'Vorhaben ändern',
      (set) => [
        TextFormField(key: const Key('move-goal-name'), initialValue: name, decoration: const InputDecoration(labelText: 'Name'), onChanged: (v) => set(() => name = v)),
        _numberField('move-goal-per', 'Wie oft pro Woche', per, (v) => set(() => per = v?.round() ?? 0)),
        _numberField('move-goal-km', 'Strecke in km (sonst leer)', km, (v) => set(() => km = v)),
        if ((km ?? 0) > 0) ...[
          _numberField('move-goal-speed', 'Tempo in km/h', speed, (v) => set(() => speed = v ?? 0)),
          if (speed > 0) Text('Dauer: ${(km! / speed * 60).round()} Minuten'),
        ] else
          _numberField('move-goal-minutes', 'Dauer in Minuten', minutes, (v) => minutes = v?.round()),
        _numberField('move-goal-change', 'Umziehen und Duschen (Minuten)', change == 0 ? null : change, (v) => change = v?.round() ?? 0),
        _numberField('move-goal-way-home', 'Weg von zu Hause (Minuten)', fromHome, (v) => fromHome = v?.round()),
        _numberField('move-goal-way-work', 'Weg von der Arbeit (Minuten)', fromWork, (v) => fromWork = v?.round()),
        _timeRow(context, 'Geöffnet ab', openFrom, (v) => set(() => openFrom = v), clearable: true),
        _timeRow(context, 'Geöffnet bis', openTo, (v) => set(() => openTo = v), clearable: true),
        Wrap(
          spacing: 6,
          children: [
            for (final s in MoveSlot.values)
              FilterChip(label: Text('lieber ${_slotLabels[s]}'), selected: slots.contains(s), onSelected: (v) => set(() => v ? slots.add(s) : slots.remove(s))),
          ],
        ),
        _check('draußen', outdoor, (v) => set(() => outdoor = v)),
        _check('nur bei Tageslicht', daylight, (v) => set(() => daylight = v)),
        _check('auf dem Heimweg möglich', onWayHome, (v) => set(() => onWayHome = v)),
      ],
      () => true,
      valid: () => name.trim().isNotEmpty && per >= 1 && per <= 14,
    );
    if (ok != true) return;
    await repo.set(
      'goal/${g.id}',
      MoveGoal(
        id: g.id,
        name: name.trim(),
        perWeek: per,
        minutes: minutes,
        distanceKm: (km ?? 0) > 0 ? km : null,
        speedKmh: speed > 0 ? speed : 5,
        wayFromHome: fromHome,
        wayFromWork: fromWork,
        changeMin: change,
        openFrom: openFrom,
        openTo: openTo,
        slots: [for (final s in MoveSlot.values) if (slots.contains(s)) s],
        outdoor: outdoor,
        daylight: daylight,
        onWayHome: onWayHome,
      ).toJson(),
    );
  }

  @override
  Widget build(BuildContext context) {
    void add(MoveGoal Function(String id) make) => unawaited(_edit(context, make(MoveRepo.newId()), isNew: true));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in repo.state.goals)
          ListTile(
            title: Text(g.name),
            subtitle: Text(g.summary),
            onTap: () => unawaited(_edit(context, g)),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(repo.set('goal/${g.id}', null))),
          ),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              key: const Key('move-goal-walk'),
              avatar: const Icon(Icons.directions_walk, size: 18),
              label: const Text('Spazierrunde'),
              onPressed: () => add((id) => MoveGoal(id: id, name: 'Spazierrunde', outdoor: true, daylight: true)),
            ),
            ActionChip(
              key: const Key('move-goal-gym'),
              avatar: const Icon(Icons.fitness_center, size: 18),
              label: const Text('Gerätetraining'),
              onPressed: () => add((id) => MoveGoal(id: id, name: 'Gerätetraining', onWayHome: true)),
            ),
            ActionChip(key: const Key('move-goal-other'), avatar: const Icon(Icons.add, size: 18), label: const Text('Anderes'), onPressed: () => add((id) => MoveGoal(id: id, name: ''))),
          ],
        ),
      ],
    );
  }
}
