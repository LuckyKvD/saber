import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/calendar/cal_format.dart';
import 'package:saber/pages/calendar/event_editor.dart';

const kCalendarServerHint =
    'Auf dem Nextcloud-Server liegen Kalenderdaten unverschlüsselt (so arbeitet der Kalender-Standard CalDAV). '
    'Lokal auf diesem Gerät speichert Feder den Zwischenspeicher verschlüsselt, sobald die Feder-Verschlüsselung aktiv ist.';

/// Rubrik „Kalender“: Monat und Agenda, Termine ansehen, anlegen, ändern, löschen.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  final repo = CalRepo.instance;
  late DateTime _month;
  late DateTime _selected;
  int _view = 0;
  int _agendaDays = 60;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = CalFormat.day(now);
    _view = stows.calendarView.value == 1 ? 1 : 0;
    repo.addListener(_onRepo);
    _start();
  }

  Future<void> _start() async {
    await repo.load();
    if (!mounted) return;
    setState(() {});
    if (!stows.calendarHintSeen.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showHint());
    }
    await repo.sync();
  }

  Future<void> _showHint() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hinweis zum Kalender'),
        content: const Text(kCalendarServerHint),
        actions: [
          TextButton(
            onPressed: () {
              stows.calendarHintSeen.value = true;
              Navigator.of(c).pop();
            },
            child: const Text('Verstanden'),
          ),
        ],
      ),
    );
  }

  void _onRepo() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    repo.removeListener(_onRepo);
    super.dispose();
  }

  // ----------------------------------------------------------- Aktionen

  Future<void> _edit(CalEvent? e, {DateTime? day}) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EventEditorPage(event: e, day: day)));
  }

  Future<void> _delete(CalEvent e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Termin löschen?'),
        content: Text(e.isSeries ? '„${e.title}“ ist ein Serientermin. Es wird die ganze Serie gelöscht.' : '„${e.title}“ wird gelöscht.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true) await repo.delete(e);
  }

  Future<void> _show(CalOccurrence o) async {
    final e = o.event;
    final cal = repo.calendar(e.calendarUrl);
    final readOnly = cal?.readOnly ?? false;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.circle, size: 14, color: CalFormat.color(c, repo.colorOf(e))),
                    const SizedBox(width: 8),
                    Expanded(child: Text(e.title.isEmpty ? '(ohne Titel)' : e.title, style: Theme.of(c).textTheme.titleLarge)),
                  ],
                ),
                const SizedBox(height: 8),
                Text('${CalFormat.dayLong(o.start)}\n${CalFormat.span(o)}'),
                if (e.isSeries) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Serientermin')),
                if (e.location != null) Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [const Icon(Icons.place_outlined, size: 18), const SizedBox(width: 6), Expanded(child: Text(e.location!))])),
                if (e.hasAttendees)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [const Icon(Icons.group_outlined, size: 18), const SizedBox(width: 6), Text('${e.attendees} Teilnehmer')]),
                  ),
                if (e.description != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(e.description!)),
                const SizedBox(height: 8),
                Text('Kalender: ${cal?.name ?? ''}${readOnly ? ' (nur lesen)' : ''}', style: Theme.of(c).textTheme.bodySmall),
                if (repo.hasOp(e.href)) const Text('Noch nicht zum Server übertragen.', style: TextStyle(fontStyle: FontStyle.italic)),
                const SizedBox(height: 12),
                if (!readOnly)
                  Row(
                    children: [
                      Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.of(c).pop('edit'), icon: const Icon(Icons.edit), label: const Text('Ändern'))),
                      const SizedBox(width: 12),
                      Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.of(c).pop('delete'), icon: const Icon(Icons.delete_outline), label: const Text('Löschen'))),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') await _edit(e);
    if (action == 'delete') await _delete(e);
  }

  Future<void> _filter() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: AnimatedBuilder(
          animation: repo,
          builder: (c, _) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Kalender', style: Theme.of(c).textTheme.titleMedium),
              ),
              if (repo.calendars.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Noch keine Kalender geladen.')),
              for (final cal in repo.calendars)
                CheckboxListTile(
                  value: repo.isVisible(cal.url),
                  onChanged: (v) => repo.setVisible(cal.url, v ?? true),
                  secondary: Icon(Icons.circle, color: CalFormat.color(c, cal.color)),
                  title: Text(cal.name),
                  subtitle: cal.readOnly ? const Text('nur lesen') : null,
                ),
              const Divider(),
              Padding(padding: const EdgeInsets.all(16), child: Text(kCalendarServerHint, style: Theme.of(c).textTheme.bodySmall)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _conflicts() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AnimatedBuilder(
        animation: repo,
        builder: (c, _) {
          final list = repo.conflicts;
          if (list.isEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (c.mounted && Navigator.of(c).canPop()) Navigator.of(c).pop();
            });
          }
          return AlertDialog(
            title: const Text('Änderungen prüfen'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final k in list) _conflictCard(c, k)],
                ),
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Später'))],
          );
        },
      ),
    );
  }

  String _describe(CalEvent? e) {
    if (e == null) return 'Auf dem Server gelöscht';
    final o = CalOccurrence(e, e.start, e.end);
    return '${e.title.isEmpty ? '(ohne Titel)' : e.title}\n${CalFormat.dayShort(e.start)} · ${CalFormat.span(o)}${e.location == null ? '' : '\n${e.location}'}';
  }

  Widget _conflictCard(BuildContext c, CalConflict k) {
    final rejected = k.op.state == CalOpState.rejected;
    final delete = k.op.kind == CalOpKind.delete;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              rejected
                  ? (k.op.error ?? 'Der Server hat die Änderung abgelehnt.')
                  : 'Dieser Termin wurde auf dem Server geändert, während du ihn ${delete ? 'gelöscht' : 'bearbeitet'} hast.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(delete ? 'Du wolltest löschen:' : 'Deine Fassung:', style: Theme.of(c).textTheme.labelMedium),
            Text(_describe(k.mine)),
            if (!rejected) ...[
              const SizedBox(height: 8),
              Text('Auf dem Server:', style: Theme.of(c).textTheme.labelMedium),
              Text(_describe(k.server)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (!rejected)
                  FilledButton(
                    onPressed: () => repo.resolve(k.op.id, keepMine: true),
                    child: Text(delete ? 'Trotzdem löschen' : 'Meine behalten'),
                  ),
                OutlinedButton(
                  onPressed: () => repo.resolve(k.op.id, keepMine: false),
                  child: Text(rejected ? 'Verwerfen' : 'Server-Stand übernehmen'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------- Kopf

  void _step(int dir) => setState(() {
    _month = DateTime(_month.year, _month.month + dir);
    _selected = DateTime(_month.year, _month.month, 1);
  });

  void _today() => setState(() {
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = CalFormat.day(now);
  });

  Widget _syncButton() {
    final pending = repo.pendingCount;
    final icon = repo.syncing
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(repo.lastError != null ? Icons.cloud_off : Icons.cloud_sync_outlined);
    return IconButton(
      tooltip: repo.lastError ?? (pending > 0 ? '$pending Änderung(en) warten auf den Server' : 'Mit Nextcloud abgleichen'),
      onPressed: repo.syncing
          ? null
          : () async {
              final r = await repo.sync(force: true);
              if (!mounted) return;
              final msg = r.error != null
                  ? 'Kein Abgleich möglich: ${r.error}'
                  : 'Abgleich fertig (${r.pulled} neu/geändert, ${r.pushed} gesendet).';
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
            },
      icon: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: icon),
    );
  }

  Widget _header() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 0),
      child: Row(
        children: [
          if (_view == 0) ...[
            IconButton(tooltip: 'Vorheriger Monat', icon: const Icon(Icons.chevron_left), onPressed: () => _step(-1)),
            Flexible(
              child: Text(
                '${CalFormat.months[_month.month - 1]} ${_month.year}',
                style: Theme.of(context).textTheme.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(tooltip: 'Nächster Monat', icon: const Icon(Icons.chevron_right), onPressed: () => _step(1)),
          ] else
            Padding(padding: const EdgeInsets.only(left: 8), child: Text('Agenda', style: Theme.of(context).textTheme.titleLarge)),
          const Spacer(),
          TextButton(onPressed: _today, child: const Text('Heute')),
          SegmentedButton<int>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: 0, icon: Icon(Icons.calendar_view_month), tooltip: 'Monat'),
              ButtonSegment(value: 1, icon: Icon(Icons.view_agenda_outlined), tooltip: 'Agenda'),
            ],
            selected: {_view},
            onSelectionChanged: (s) {
              setState(() => _view = s.first);
              stows.calendarView.value = s.first;
            },
          ),
          IconButton(tooltip: 'Kalender auswählen', icon: Icon(Icons.layers_outlined, color: cs.onSurface), onPressed: _filter),
          _syncButton(),
        ],
      ),
    );
  }

  Widget _banner() {
    final n = repo.conflicts.length;
    if (n == 0) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.warning_amber_rounded),
        title: Text(n == 1 ? '1 Änderung braucht deine Entscheidung' : '$n Änderungen brauchen deine Entscheidung'),
        trailing: TextButton(onPressed: _conflicts, child: const Text('Prüfen')),
      ),
    );
  }

  // ----------------------------------------------------------- Monat

  Widget _month_(BoxConstraints box) {
    final first = DateTime(_month.year, _month.month);
    final offset = first.weekday - 1;
    final daysIn = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = (offset + daysIn + 6) ~/ 7;
    final gridStart = DateTime(first.year, first.month, 1 - offset);
    final gridEnd = DateTime(gridStart.year, gridStart.month, gridStart.day + rows * 7);
    final occ = repo.occurrences(gridStart, gridEnd);
    final byDay = <DateTime, List<CalOccurrence>>{};
    for (final o in occ) {
      for (final d in o.days) {
        if (!d.isBefore(gridStart) && d.isBefore(gridEnd)) (byDay[d] ??= []).add(o);
      }
    }
    final cs = Theme.of(context).colorScheme;
    final today = CalFormat.day(DateTime.now());
    final cellH = (box.maxHeight - 24) / rows;
    final chips = ((cellH - 24) / 16).floor().clamp(0, 5).toInt();

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 300) _step(v < 0 ? 1 : -1);
      },
      child: Column(
        children: [
          SizedBox(
            height: 24,
            child: Row(
              children: [
                for (final w in CalFormat.weekdays)
                  Expanded(child: Center(child: Text(w, style: Theme.of(context).textTheme.labelSmall))),
              ],
            ),
          ),
          for (var r = 0; r < rows; r++)
            Expanded(
              child: Row(
                children: [
                  for (var cI = 0; cI < 7; cI++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final day = DateTime(gridStart.year, gridStart.month, gridStart.day + r * 7 + cI);
                          final inMonth = day.month == _month.month;
                          final isToday = day == today;
                          final sel = day == _selected;
                          final list = byDay[day] ?? const <CalOccurrence>[];
                          return InkWell(
                            onTap: () => setState(() => _selected = day),
                            onDoubleTap: () => _edit(null, day: day),
                            child: Container(
                              decoration: BoxDecoration(
                                color: sel ? cs.primaryContainer.withAlpha(110) : null,
                                border: Border.all(color: cs.outlineVariant.withAlpha(120), width: 0.5),
                              ),
                              padding: const EdgeInsets.all(2),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      alignment: Alignment.center,
                                      decoration: isToday ? BoxDecoration(color: cs.primary, shape: BoxShape.circle) : null,
                                      child: Text(
                                        '${day.day}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isToday ? cs.onPrimary : (inMonth ? cs.onSurface : cs.onSurface.withAlpha(110)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (chips > 0)
                                    ...[
                                      for (final o in list.take(chips))
                                        _chip(o),
                                      if (list.length > chips)
                                        Text('+${list.length - chips}', style: const TextStyle(fontSize: 10)),
                                    ]
                                  else if (list.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Wrap(
                                        spacing: 2,
                                        runSpacing: 2,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          for (final o in list.take(4))
                                            Icon(Icons.circle, size: 7, color: CalFormat.color(context, repo.colorOf(o.event))),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(CalOccurrence o) {
    final c = CalFormat.color(context, repo.colorOf(o.event));
    final filled = o.allDay;
    return Container(
      height: 15,
      margin: const EdgeInsets.only(top: 1),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: filled ? c : c.withAlpha(50),
        borderRadius: BorderRadius.circular(3),
        border: filled ? null : Border(left: BorderSide(color: c, width: 2)),
      ),
      alignment: Alignment.centerLeft,
      child: Text(
        o.event.title.isEmpty ? '(ohne Titel)' : o.event.title,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(fontSize: 10, color: filled ? CalFormat.onColor(c) : Theme.of(context).colorScheme.onSurface),
      ),
    );
  }

  // ----------------------------------------------------------- Listen

  Widget _tile(CalOccurrence o) {
    final c = CalFormat.color(context, repo.colorOf(o.event));
    return InkWell(
      onTap: () => _show(o),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Container(width: 4, height: 38, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.event.title.isEmpty ? '(ohne Titel)' : o.event.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    '${CalFormat.span(o)}${o.event.location == null ? '' : ' · ${o.event.location}'}',
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (repo.hasOp(o.event.href)) const Icon(Icons.cloud_upload_outlined, size: 16),
            if (o.event.isSeries) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.repeat, size: 16)),
          ],
        ),
      ),
    );
  }

  Widget _dayList() {
    final from = _selected;
    final to = DateTime(from.year, from.month, from.day + 1);
    final list = repo.occurrences(from, to);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(CalFormat.dayLong(_selected), style: Theme.of(context).textTheme.titleSmall),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Keine Termine'))
              : ListView(padding: const EdgeInsets.only(bottom: 88), children: [for (final o in list) _tile(o)]),
        ),
      ],
    );
  }

  Widget _agenda() {
    final today = CalFormat.day(DateTime.now());
    final to = DateTime(today.year, today.month, today.day + _agendaDays);
    final occ = repo.occurrences(today, to);
    final byDay = <DateTime, List<CalOccurrence>>{};
    for (final o in occ) {
      for (final d in o.days) {
        if (!d.isBefore(today) && d.isBefore(to)) (byDay[d] ??= []).add(o);
      }
    }
    final days = byDay.keys.toList()..sort();
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (days.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Keine Termine in den nächsten Tagen.'))),
        for (final d in days) ...[
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(120),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              d == today ? 'Heute · ${CalFormat.dayShort(d)}' : CalFormat.dayShort(d),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final o in byDay[d]!) _tile(o),
        ],
        Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: OutlinedButton(onPressed: () => setState(() => _agendaDays += 60), child: const Text('Weitere 60 Tage')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(null, day: _selected),
        icon: const Icon(Icons.add),
        label: const Text('Neuer Termin'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            _banner(),
            Expanded(
              child: !repo.loaded
                  ? const Center(child: CircularProgressIndicator())
                  : _view == 1
                  ? _agenda()
                  : LayoutBuilder(
                      builder: (context, box) {
                        final wide = box.maxWidth > box.maxHeight * 1.15;
                        if (wide) {
                          return Row(
                            children: [
                              Expanded(flex: 3, child: LayoutBuilder(builder: (c, b) => _month_(b))),
                              SizedBox(width: 340, child: _dayList()),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            Expanded(flex: 5, child: LayoutBuilder(builder: (c, b) => _month_(b))),
                            Expanded(flex: 4, child: _dayList()),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
