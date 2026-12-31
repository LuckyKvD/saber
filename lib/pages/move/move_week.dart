import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/health_rest.dart';
import 'package:saber/data/move/calendar_busy.dart';
import 'package:saber/data/move/gap_finder.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_report.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/move/move_setup.dart';

/// Alles, was die Wochenansicht von außen braucht; in Tests ersetzbar.
class MoveSources {
  const MoveSources();

  DateTime now() => DateTime.now();

  Future<List<CalOccurrence>> occurrences(DateTime from, DateTime to) async {
    await CalRepo.instance.load();
    return CalRepo.instance.allEventOccurrences(from, to);
  }

  Future<List<CalCalendar>> calendars() async {
    await CalRepo.instance.load();
    return CalRepo.instance.calendars;
  }

  Future<Set<String>> myAddresses() async {
    try {
      final a = await NextcloudDav.userAddress().timeout(const Duration(seconds: 3));
      return {?a};
    } on Object {
      return {};
    }
  }

  /// Legt den Termin an (geht auch ohne Netz) und gibt seine Kennung zurück.
  Future<String> createEvent(CalCalendar cal, String title, DateTime start, DateTime end) async =>
      (await CalRepo.instance.create(cal, EventEdit(title: title, start: start, end: end, allDay: false))).uid;

  /// Verschiebt den Termin; Titel und alles Weitere bleiben.
  Future<void> moveEvent(String uid, DateTime start, DateTime end) async {
    await CalRepo.instance.load();
    final found = CalRepo.instance.allEventOccurrences(start.subtract(const Duration(days: 14)), start.add(const Duration(days: 14))).where((o) => o.event.uid == uid).firstOrNull;
    if (found == null) throw StateError('Termin nicht gefunden');
    final e = found.event;
    await CalRepo.instance.update(e, EventEdit(title: e.title, start: start, end: end, allDay: false, location: e.location, description: e.description, status: e.status));
  }

  Future<void> createTask(String title) async {
    final lists = await NextcloudDav.fetchCollections(NcKind.task);
    if (lists.isEmpty) throw StateError('keine Aufgabenliste');
    final wanted = DefaultTargets.taskList();
    final list = lists.firstWhere((l) => l.url.toString() == wanted, orElse: () => lists.first);
    await NextcloudDav.createTask(list: list, summary: title, due: now(), dueHasTime: false, noDue: true);
  }

  Future<({int steps, int goal})?> steps() async {
    final s = await HealthSteps.status();
    return s == null || s.total <= 0 ? null : (steps: s.total, goal: s.goal);
  }

  bool? dry(DateTime start, DateTime end) {
    final f = Weather.instance.home;
    final p = f?.at(start);
    return p == null ? null : p.rain < 40;
  }
}

/// Liest Kalender, Haken und Grunddaten und berechnet die laufende Woche.
Future<MoveSnapshot> readMoveWeek(MoveRepo repo, MoveSources src) async {
  final now = src.now();
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final end = DateTime(monday.year, monday.month, monday.day + 7);
  final state = repo.state;
  final view = readMoveCalendar(state: state, occurrences: await src.occurrences(monday, end), from: monday, to: end, myAddresses: await src.myAddresses());
  final week = moveDateKey(monday);
  final health = MoveHealth(state);
  final tracked = health.stepsOn(now);
  final counted = await src.steps();
  final input = MoveInput(
    now: now,
    config: state,
    busy: view.busy,
    planned: [for (final p in view.planned) MovePlanned(p.goal, p.start, p.end)],
    done: moveAllDone(state, monday, end),
    skipped: {for (final g in state.goals) if (state.value('skip/$week/${g.id}') == true) g.id},
    holidays: view.holidays,
    vacation: view.vacation,
    dry: src.dry,
  );
  // Die Schrittzahl der gewählten Quelle gilt; das Ziel bleibt das des Schritte-Widgets.
  final steps = tracked == null ? counted : (steps: tracked, goal: counted?.goal ?? 10000);
  return MoveSnapshot(input, view, planWeek(input), steps, ask: health.recognize(monday, end).ask);
}

class MoveSnapshot {
  MoveSnapshot(this.input, this.view, this.plans, this.steps, {this.ask = const []});

  /// Unsichere Runden: (Vorhaben, Runde).
  final List<(String, MoveWalk)> ask;

  final MoveInput input;
  final MoveCalendarView view;
  final List<MoveGoalPlan> plans;
  final ({int steps, int goal})? steps;
}

/// Wochenansicht: oben der Stand, darunter die Woche mit Vorschlägen, Geplantem und geschützten Zeiten.
class MoveWeekView extends StatefulWidget {
  const MoveWeekView({super.key, required this.repo, this.sources = const MoveSources()});

  final MoveRepo repo;
  final MoveSources sources;

  @override
  State<MoveWeekView> createState() => _MoveWeekViewState();
}

class _MoveWeekViewState extends State<MoveWeekView> {
  MoveSnapshot? _data;
  String? _error;
  var _busy = false;
  var _generation = 0;

  MoveRepo get repo => widget.repo;

  @override
  void initState() {
    super.initState();
    repo.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    repo.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final turn = ++_generation;
    try {
      final data = await _read();
      if (!mounted || turn != _generation) return;
      setState(() {
        _data = data;
        _error = null;
      });
    } on Object {
      if (mounted && turn == _generation) setState(() => _error = 'Die Woche lässt sich gerade nicht berechnen (Kalender nicht lesbar).');
    }
  }

  Future<MoveSnapshot> _read() => readMoveWeek(repo, widget.sources);

  void _say(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // ----------------------------------------------------------------- Übernehmen

  Future<CalCalendar?> _fitness() async {
    Future<CalCalendar?> find() async =>
        (await widget.sources.calendars()).where((c) => c.url == repo.state.fitnessCalendar && !c.readOnly).firstOrNull;
    final found = await find();
    if (found != null || !mounted) return found;
    _say('Bitte zuerst einen beschreibbaren Fitnesskalender wählen.');
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoveSetupPage(repo: repo, first: MoveStep.calendars)));
    return find();
  }

  Future<void> _take(MoveGoal goal, MoveSuggestion s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final cal = await _fitness();
      if (cal == null) return;
      // Vor dem Eintragen mit frischen Daten prüfen, ob die Zeit noch frei ist.
      final fresh = await _read();
      final day = DateTime(s.start.year, s.start.month, s.start.day);
      final still = moveCandidates(fresh.input, day, goal).any((c) => c.start == s.start && c.end == s.end);
      if (!still) {
        _say('Die Zeit ist inzwischen nicht mehr frei. Die Vorschläge sind neu berechnet.');
        if (mounted) setState(() => _data = fresh);
        return;
      }
      final uid = await widget.sources.createEvent(cal, goal.name, s.start, s.end);
      await repo.set(
        'planned/${MoveRepo.newId()}',
        MovePlan(id: '', goal: goal.id, start: s.start, end: s.end, uid: uid, made: widget.sources.now().millisecondsSinceEpoch).toJson(),
      );
      _say('Eingetragen in „${cal.name}“.');
    } on Object {
      _say('Eintragen ist fehlgeschlagen.');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _asTask(MoveGoal goal) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.sources.createTask(goal.name);
      final now = widget.sources.now();
      await repo.set('planned/${MoveRepo.newId()}', MovePlan(id: '', goal: goal.id, task: true, made: now.millisecondsSinceEpoch).toJson());
      // Als Aufgabe geplant: diese Woche keine weiteren Vorschläge für dieses Vorhaben.
      await repo.set('skip/${moveDateKey(DateTime(now.year, now.month, now.day - (now.weekday - 1)))}/${goal.id}', true);
      _say('Als Aufgabe ohne Uhrzeit angelegt.');
    } on Object {
      _say('Die Aufgabe konnte nicht angelegt werden.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _otherTime(MoveGoalPlan plan, MoveSuggestion current) async {
    final input = _data!.input;
    final day = DateTime(current.start.year, current.start.month, current.start.day);
    final options = [
      for (final c in moveCandidates(input, day, plan.goal).where((c) => (c.start.difference(current.start).inMinutes).abs() >= 60).take(3)) c,
      ...plan.alternatives.take(5),
    ];
    final pick = await showModalBottomSheet<MoveSuggestion>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Andere Zeit')),
            if (options.isEmpty) const ListTile(title: Text('Keine weitere freie Zeit in dieser Woche.')),
            for (var i = 0; i < options.length; i++)
              ListTile(key: Key('move-other-$i'), title: Text(options[i].reason), subtitle: Text('${options[i].start.day}.${options[i].start.month}.'), onTap: () => Navigator.pop(x, options[i])),
          ],
        ),
      ),
    );
    if (pick != null && mounted) await _take(plan.goal, pick);
  }

  // ----------------------------------------------------------------- Haken und Ersatzzeit

  /// Abhaken, auch rückwirkend für sieben Tage.
  Future<void> _tick(MoveGoal goal) async {
    final now = widget.sources.now();
    final day = await showDialog<DateTime>(
      useRootNavigator: false,
      context: context,
      builder: (x) => SimpleDialog(
        title: Text('${goal.name}: erledigt am'),
        children: [
          for (var i = 0; i <= 7; i++)
            () {
              final d = DateTime(now.year, now.month, now.day - i);
              final ticked = repo.state.value('done/${goal.id}/${moveDateKey(d)}') == true;
              return SimpleDialogOption(
                key: Key('move-done-day-$i'),
                onPressed: () => Navigator.pop(x, d),
                child: Text('${i == 0 ? 'Heute' : '${moveWeekdays[d.weekday - 1]} ${d.day}.${d.month}.'}${ticked ? '  ✓ (antippen entfernt den Haken)' : ''}'),
              );
            }(),
        ],
      ),
    );
    if (day == null) return;
    final key = 'done/${goal.id}/${moveDateKey(day)}';
    await repo.set(key, repo.state.value(key) == true ? null : true);
  }

  /// Erste freie Ersatzzeit ab heute für eine Bewegung, in die ein Termin gefallen ist.
  MoveSuggestion? _replacement(MoveSnapshot data, MoveEntry entry) {
    final goal = repo.state.goals.where((g) => g.id == entry.goal).firstOrNull;
    if (goal == null) return null;
    final input = data.input.without(entry.start, entry.end);
    for (final day in input.week) {
      final c = moveCandidates(input, day, goal).firstOrNull;
      if (c != null) return c;
    }
    return null;
  }

  Future<void> _replace(MoveEntry entry, MoveSuggestion to) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.sources.moveEvent(entry.uid, to.start, to.end);
      _say('Verschoben.');
    } on Object {
      _say('Verschieben ist fehlgeschlagen.');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  // ----------------------------------------------------------------- Ansicht

  String _range(DateTime a, DateTime b) => '${moveClock(a.hour * 60 + a.minute)}–${moveClock(b.hour * 60 + b.minute)}';

  String _goalName(String id) => repo.state.goals.where((g) => g.id == id).firstOrNull?.name ?? 'Bewegung';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (_error case final e?) return Card(child: ListTile(leading: const Icon(Icons.error_outline), title: Text(e)));
    if (data == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in data.plans)
              ActionChip(
                key: Key('move-status-${p.goal.id}'),
                avatar: Icon(p.done >= p.goal.perWeek ? Icons.check_circle : Icons.check_circle_outline, size: 18),
                label: Text('${p.goal.name}: ${p.done} von ${p.goal.perWeek}${p.planned > 0 ? ' · ${p.planned} geplant' : ''}'),
                tooltip: 'Abhaken',
                onPressed: () => unawaited(_tick(p.goal)),
              ),
            if (data.steps case final s?) Chip(label: Text('Schritte heute: ${s.steps} von ${s.goal}')),
          ],
        ),
        if (restHint(repo.state, data.input.now) case final hint?) Card(child: ListTile(key: const Key('move-rest'), leading: const Text('🛌', style: TextStyle(fontSize: 28)), title: Text(hint))),
        ..._next(theme, data),
        for (final (goal, w) in data.ask)
          Card(
            child: ListTile(
              leading: const Icon(Icons.help_outline),
              title: Text('${_goalName(goal)} am ${moveWeekdays[w.date.weekday - 1]} um ${moveClock(w.start)}?'),
              subtitle: Wrap(
                spacing: 8,
                children: [
                  FilledButton(key: Key('move-walk-yes-$goal'), onPressed: () => unawaited(repo.set('done/$goal/${moveDateKey(w.date)}', true)), child: const Text('Ja, zählt')),
                  OutlinedButton(key: Key('move-walk-no-$goal'), onPressed: () => unawaited(repo.set('nowalk/$goal/${moveDateKey(w.date)}', true)), child: const Text('Nein')),
                ],
              ),
            ),
          ),
        for (final g in repo.state.goals)
          if (MoveHealth(repo.state).paceSuggestion(g, data.input.now) case final pace?)
            ListTile(
              key: Key('move-pace-${g.id}'),
              leading: const Icon(Icons.speed),
              title: Text('${g.name}: Du gehst etwa ${moveNumber(pace)} km/h (eingestellt ${moveNumber(g.speedKmh)}).'),
              trailing: TextButton(onPressed: () => unawaited(repo.set('goal/${g.id}', {...g.toJson(), 'v': pace})), child: const Text('Übernehmen')),
            ),
        for (final p in data.plans) ...[
          if (p.missing != null)
            ListTile(
              key: Key('move-missing-${p.goal.id}'),
              leading: const Icon(Icons.help_outline),
              title: Text('${p.goal.name}: Es fehlt noch ${p.missing}.'),
              subtitle: const Text('Antippen zum Eintragen.'),
              onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoveSetupPage(repo: repo, first: MoveStep.goals)))),
            ),
          if (p.message != null) ListTile(leading: const Icon(Icons.info_outline), title: Text('${p.goal.name}: ${p.message}')),
          if (p.skipped) ListTile(leading: const Icon(Icons.event_busy), title: Text('${p.goal.name}: diese Woche keine Vorschläge'), trailing: TextButton(onPressed: () => unawaited(repo.set('skip/${moveDateKey(data.input.monday)}/${p.goal.id}', null)), child: const Text('Doch vorschlagen'))),
        ],
        if (data.view.askVacation.isNotEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.beach_access),
              title: Text('Urlaub im Kalender (${data.view.askVacation.length} Tage). Fällt die Arbeit aus?'),
              subtitle: Wrap(
                spacing: 8,
                children: [
                  FilledButton(key: const Key('move-vacation-yes'), onPressed: () => unawaited(repo.setAll({for (final d in data.view.askVacation) 'vacation/$d': true})), child: const Text('Ja')),
                  OutlinedButton(onPressed: () => unawaited(repo.setAll({for (final d in data.view.askVacation) 'vacation/$d': false})), child: const Text('Nein')),
                ],
              ),
            ),
          ),
        if (restHint(repo.state, data.input.now) == null)
          if (_step(data) case final step?) ListTile(leading: const Icon(Icons.directions_walk), title: Text(step.reason), subtitle: const Text('Für das Schrittziel, ohne Termin.')),
        for (final day in data.input.week)
          if (!day.isBefore(DateTime(data.input.now.year, data.input.now.month, data.input.now.day))) ..._day(theme, data, day),
      ],
    );
  }

  /// Die nächsten Vorschläge groß oben, damit sie nicht in der Wochenliste untergehen.
  List<Widget> _next(ThemeData theme, MoveSnapshot data) {
    final all = [
      for (final p in data.plans)
        for (final s in p.suggestions)
          if (s.end.isAfter(data.input.now)) (p, s),
    ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));
    if (all.isEmpty) return const [];
    final cs = theme.colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text('Dein nächster Schritt', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      ),
      for (final (i, (p, s)) in all.take(3).indexed)
        Card(
          key: Key('move-next-card-$i'),
          color: i == 0 ? cs.primaryContainer : cs.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.goal.name, style: (i == 0 ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium)?.copyWith(fontWeight: FontWeight.w800)),
                Text('${moveWeekdays[s.start.weekday - 1]} ${s.start.day}.${s.start.month}. · ${_range(s.start, s.end)}', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton.icon(key: Key('move-next-take-$i'), icon: const Icon(Icons.event_available), label: const Text('Eintragen'), onPressed: _busy ? null : () => unawaited(_take(p.goal, s))),
                    TextButton(onPressed: _busy ? null : () => unawaited(_otherTime(p, s)), child: const Text('Andere Zeit')),
                  ],
                ),
              ],
            ),
          ),
        ),
    ];
  }

  MoveSuggestion? _step(MoveSnapshot data) {
    final s = data.steps;
    return s == null ? null : stepGap(data.input, steps: s.steps, goal: s.goal);
  }

  List<Widget> _day(ThemeData theme, MoveSnapshot data, DateTime day) {
    final key = moveDateKey(day);
    bool sameDay(DateTime d) => moveDateKey(d) == key;
    final rows = <Widget>[
      for (final e in data.view.planned)
        if (sameDay(e.start))
          ListTile(
            leading: const Icon(Icons.event_available),
            title: Text('${_range(e.start, e.end)}  ${_goalName(e.goal)}'),
            subtitle: moveCollides(e, data.view.busy)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Hier liegt inzwischen auch ein anderer Termin.'),
                      if (_replacement(data, e) case final r?)
                        TextButton(key: Key('move-replace-${e.uid}'), onPressed: _busy ? null : () => unawaited(_replace(e, r)), child: Text('Verschieben auf ${r.reason}')),
                    ],
                  )
                : const Text('im Kalender'),
            trailing: e.goal.isNotEmpty || repo.state.goals.isEmpty
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'Vorhaben zuordnen',
                    onSelected: (id) => unawaited(repo.set('assign/${moveHash(e.uid)}', id)),
                    itemBuilder: (_) => [for (final g in repo.state.goals) PopupMenuItem(value: g.id, child: Text(g.name))],
                  ),
          ),
      for (final a in data.view.allDay)
        if (sameDay(a.date))
          SwitchListTile(title: Text(a.title), subtitle: const Text('Ganztägig: Zeit blockieren?'), value: a.blocks, onChanged: (v) => unawaited(repo.set(a.key, v))),
      for (final h in data.view.hints)
        if (sameDay(h.start)) ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text('${_range(h.start, h.end)}  Hinweis: ${h.event.title}')),
      for (final b in repo.state.blocks)
        if (b.weekdays.contains(day.weekday)) ListTile(dense: true, leading: const Icon(Icons.lock_outline), title: Text('${moveClock(b.start)}–${moveClock(b.end)}  ${b.name}')),
      for (final p in data.plans)
        for (var i = 0; i < p.suggestions.length; i++)
          if (sameDay(p.suggestions[i].start)) _suggestion(theme, data, p, i),
    ];
    if (rows.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12, left: 4),
        child: Text('${moveWeekdays[day.weekday - 1]} ${day.day}.${day.month}.', style: theme.textTheme.titleSmall),
      ),
      ...rows,
    ];
  }

  Widget _suggestion(ThemeData theme, MoveSnapshot data, MoveGoalPlan p, int i) {
    final s = p.suggestions[i];
    final id = '${p.goal.id}-$i';
    return Card(
      key: Key('move-suggestion-$id'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${_range(s.start, s.end)}  ${p.goal.name}', style: theme.textTheme.titleMedium),
            Text(s.reason),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(key: Key('move-take-$id'), onPressed: _busy ? null : () => unawaited(_take(p.goal, s)), child: const Text('Übernehmen')),
                OutlinedButton(key: Key('move-time-$id'), onPressed: _busy ? null : () => unawaited(_otherTime(p, s)), child: const Text('Andere Zeit')),
                TextButton(key: Key('move-skip-$id'), onPressed: () => unawaited(repo.set('skip/${moveDateKey(data.input.monday)}/${p.goal.id}', true)), child: const Text('Diese Woche nicht')),
                TextButton(key: Key('move-task-$id'), onPressed: _busy ? null : () => unawaited(_asTask(p.goal)), child: const Text('Als Aufgabe ohne Uhrzeit')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
