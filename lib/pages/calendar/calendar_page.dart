import 'dart:async';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_warn_widgets.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/calendar/attendee_status.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/components/weather/weather_widgets.dart';
import 'package:saber/data/navigate.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/data/calendar/cal_alarm_defaults.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/calendar/task_layer.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/calendar/cal_format.dart';
import 'package:saber/pages/calendar/event_editor.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';
import 'package:saber/pages/calendar/search_page.dart';
import 'package:saber/pages/calendar/time_grid.dart';
import 'package:saber/pages/calendar/year_view.dart';
import 'package:saber/pages/tasks/tasks_page.dart';

const kCalendarServerHint =
    'Auf dem Nextcloud-Server liegen Kalenderdaten unverschlüsselt (so arbeitet der Kalender-Standard CalDAV). '
    'Lokal auf diesem Gerät speichert Feder den Zwischenspeicher verschlüsselt, sobald die Feder-Verschlüsselung aktiv ist.';

/// Rubrik „Kalender“: Monat und Agenda, Termine ansehen, anlegen, ändern, löschen.
/// Tag, den der Kalender beim nächsten Öffnen zeigen soll (aus der Erinnerungsliste).
abstract class CalendarFocus {
  static DateTime? pending;
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  final _mirror = ScreenMirror();

  final repo = CalRepo.instance;
  late DateTime _month;
  late DateTime _selected;
  int _view = 0;

  /// Startdatum der Agenda nach einem Sprung; `null` = ab heute.
  DateTime? _agendaFrom;
  int _agendaDays = 60;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = CalFormat.day(now);
    final focus = CalendarFocus.pending;
    CalendarFocus.pending = null;
    if (focus != null) {
      _selected = CalFormat.day(focus);
      _month = DateTime(focus.year, focus.month);
    }
    _view = const {0, 1, 2, 3, 4}.contains(stows.calendarView.value) ? stows.calendarView.value : 0;
    repo.addListener(_onRepo);
    // Nach jedem Abgleich mit Änderungen die Erinnerungen neu planen.
    repo.afterSync = () async {
      await Notices.instance.refreshCalendar();
    };
    _start();
  }

  Future<void> _start() async {
    await repo.load();
    if (!mounted) return;
    setState(() {});
    if (!stows.calendarHintSeen.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showHint());
    }
    await repo.refreshOverlays();
    await repo.sync();
    await _loadTasks();
  }

  List<DavCollection> _taskLists = [];
  final Map<String, DavTask> _tasksByHref = {};

  /// Offene Aufgaben mit Datum als Ebene laden (wenn eingeschaltet), sonst Ebene leeren.
  Future<void> _loadTasks() async {
    repo.showEvents = stows.calendarMode.value != 2;
    if (stows.calendarMode.value == 0) {
      repo.setTaskEvents(const []);
      return;
    }
    try {
      _taskLists = await NextcloudDav.fetchCollections(NcKind.task);
      final chosen = _chosenTaskLists();
      final lists = [for (final l in _taskLists) if (chosen.contains(l.url.toString())) l];
      final all = <DavTask>[];
      for (final l in lists) {
        for (final t in await NextcloudDav.fetchOpenTasks(l)) {
          all.add(t.withSource(href: t.href, list: l.name, listUrl: l.url.toString(), listColor: l.color));
        }
      }
      _tasksByHref
        ..clear()
        ..addEntries([for (final t in all) if (t.href != null) MapEntry(t.href!, t)]);
      if (mounted) repo.setTaskEvents(TaskLayer.eventsFor(all));
    } catch (_) {
      // Offline oder nicht angemeldet: Ebene bleibt, wie sie war.
    }
  }

  /// Aufgabenlisten im Kalender: eigene Auswahl, sonst die der Startseite, sonst alle.
  Set<String> _chosenTaskLists() {
    final own = stows.calendarTaskLists.value;
    if (own.isNotEmpty) return own.where((u) => u != '-').toSet();
    final dash = stows.dashTaskLists.value;
    if (dash.isNotEmpty) return dash.toSet();
    return {for (final l in _taskLists) l.url.toString()};
  }

  Future<void> _showTask(CalOccurrence o) async {
    final t = _tasksByHref[o.event.href];
    if (t == null) return;
    final action = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.checklist, size: 20, color: CalFormat.color(c, repo.colorOf(o.event))),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t.title, style: Theme.of(c).textTheme.titleLarge)),
                ],
              ),
              const SizedBox(height: 8),
              Text('Aufgabe · ${CalFormat.dayLong(o.start)}${o.allDay ? '' : '\n${CalFormat.span(o)}'}'),
              if (t.list != null) Text('Liste: ${t.list}', style: Theme.of(c).textTheme.bodySmall),
              if (t.description != null && t.description!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(t.description!)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: OutlinedButton.icon(key: const Key('cal-task-edit'), onPressed: () => Navigator.of(c).pop('edit'), icon: const Icon(Icons.edit), label: const Text('Ändern'))),
                  const SizedBox(width: 12),
                  Expanded(child: OutlinedButton.icon(key: const Key('cal-task-done'), onPressed: () => Navigator.of(c).pop('done'), icon: const Icon(Icons.check), label: const Text('Erledigt'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    try {
      if (action == 'done') {
        await NextcloudDav.updateTask(t, complete: true);
      } else if (await showFullTaskEditor(context, task: t, lists: _taskLists)) {
        // gespeichert
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _loadTasks();
  }

  /// Aufgabe per Ziehen verschieben: nur die Fälligkeit ändert sich.
  Future<void> _moveTask(CalOccurrence o, DateTime ns) async {
    final t = _tasksByHref[o.event.href];
    if (t == null) return;
    try {
      final hasTime = !o.allDay;
      await NextcloudDav.updateTask(t, changeDue: true, due: hasTime ? ns : DateTime(ns.year, ns.month, ns.day), dueHasTime: hasTime);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _loadTasks();
  }

  Future<void> _showHint() async {
    if (!mounted) return;
    await showDialog<void>(useRootNavigator: false, 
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
    _mirror.dispose();
    repo.removeListener(_onRepo);
    super.dispose();
  }

  // ----------------------------------------------------------- Aktionen

  Future<void> _edit(CalEvent? e, {DateTime? day, CalOccurrence? occ, bool instanceOnly = false}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EventEditorPage(event: e, day: day, occurrence: occ, instanceOnly: instanceOnly)),
    );
  }

  /// Bei Serien: nur diese Wiederholung oder die ganze Serie? `null` = abbrechen.
  Future<bool?> _askScope(String verb) {
    return showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Serientermin $verb'),
        content: const Text('Soll nur diese eine Wiederholung betroffen sein oder die ganze Serie?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          OutlinedButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Ganze Serie')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Nur diese')),
        ],
      ),
    );
  }

  bool _isGeneratedInstance(CalOccurrence o) => o.event.isSeries && o.event.rid == null;

  Future<void> _deleteOcc(CalOccurrence o) async {
    final e = o.event;
    if (e.isSeries) {
      final only = e.rid != null ? true : await _askScope('löschen');
      if (only == null) return;
      if (only) {
        await repo.deleteInstance(e, o.start);
        return;
      }
    }
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Termin löschen?'),
        content: Text(e.isSeries ? '„${e.title}“: Die ganze Serie wird gelöscht.' : '„${e.title}“ wird gelöscht.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true) await repo.delete(e);
  }

  Future<void> _editOcc(CalOccurrence o) async {
    final e = o.event;
    if (_isGeneratedInstance(o)) {
      final only = await _askScope('ändern');
      if (only == null) return;
      await _edit(e, occ: o, instanceOnly: only);
    } else {
      await _edit(e, occ: o, instanceOnly: e.rid != null);
    }
  }

  EventEdit _editOf(CalEvent e, DateTime start, DateTime end) => EventEdit(
    title: e.title,
    start: start,
    end: end,
    allDay: e.allDay,
    location: e.location,
    description: e.description,
    status: e.status,
  );

  /// Verschieben oder Dauer ändern aus der Raster-Ansicht.
  Future<void> _change(CalOccurrence o, DateTime ns, DateTime ne) async {
    final e = o.event;
    if (TaskLayer.isTask(e)) {
      await _moveTask(o, ns);
      return;
    }
    if (_isGeneratedInstance(o)) {
      final only = await _askScope('verschieben');
      if (only == null) return;
      if (only) {
        await repo.updateInstance(e, o.start, _editOf(e, ns, ne));
      } else {
        await repo.update(e, _editOf(e, e.start.add(ns.difference(o.start)), e.end.add(ne.difference(o.end))));
      }
      return;
    }
    await repo.update(e, _editOf(e, ns, ne));
  }

  Future<void> _show(CalOccurrence o) async {
    final e = o.event;
    if (TaskLayer.isTask(e)) {
      await _showTask(o);
      return;
    }
    final cal = repo.calendar(e.calendarUrl);
    final readOnly = cal?.readOnly ?? false;
    final action = await showModalBottomSheet<String>(useRootNavigator: false, 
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
                if (e.location != null) Padding(padding: const EdgeInsets.only(top: 8), child: InkWell(key: const Key('event-sheet-navigate'), onTap: () => navigateTo(e.location!), child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [const Icon(Icons.place, size: 18), const SizedBox(width: 6), Expanded(child: Text(e.location!)), EventWeather(location: e.location, when: o.start, allDay: e.allDay), const SizedBox(width: 8), const Icon(Icons.navigation_outlined, size: 18), const SizedBox(width: 4), const Text('Navigation')])))),
                if (e.hasAttendees)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AttendeeStatus(event: e, canRespond: !readOnly, onRespond: (p) => Navigator.of(c).pop('respond:$p')),
                  ),
                if (e.description != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(e.description!)),
                for (final u in e.links)
                  Builder(
                    builder: (_) {
                      final fl = FederLink.tryParse(u);
                      return ListTile(
                        key: const Key('event-link'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(fl == null ? Icons.link : (fl.kind == FederLinkKind.file ? Icons.attach_file : Icons.open_in_new)),
                        title: Text(fl?.label ?? u, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: fl == null
                            ? null
                            : () async {
                                if (fl.kind == FederLinkKind.file) {
                                  await openAttachment(context, fl.path);
                                } else {
                                  unawaited(openFederLink(context, fl));
                                }
                              },
                      );
                    },
                  ),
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
    if (action != null && action.startsWith('respond:')) {
      final me = await NextcloudDav.userAddress();
      if (me != null) {
        await repo.respond(e, me, action.substring(8));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(switch (action.substring(8)) {
            'ACCEPTED' => 'Zugesagt. Der Einladende erfährt es beim nächsten Abgleich.',
            'TENTATIVE' => 'Vorläufig zugesagt.',
            _ => 'Abgesagt.',
          })));
        }
      }
    }
    if (action == 'edit') await _editOcc(o);
    if (action == 'delete') await _deleteOcc(o);
  }

  Future<void> _addSub() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kalender-Abo hinzufügen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(contextMenuBuilder: federContextMenu, controller: name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Adresse (https:// oder webcal://)'),
            ),
            const SizedBox(height: 8),
            const Text('Die Adresse eines öffentlichen Kalenders (.ics). Feder holt ihn selbst und zeigt ihn nur an.', style: TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Hinzufügen')),
        ],
      ),
    );
    if (ok == true) {
      if (Overlays.subUri(url.text) == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Das ist keine gültige Adresse.')));
      } else {
        await repo.addSub(name.text, url.text);
      }
    }
    name.dispose();
    url.dispose();
  }

  Future<void> _filter() async {
    await showModalBottomSheet<void>(useRootNavigator: false, 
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('Zusätzliche Ebenen', style: Theme.of(c).textTheme.titleMedium),
              ),
              for (final cal in repo.overlayCalendars)
                CheckboxListTile(
                  value: repo.isVisible(cal.url),
                  onChanged: (v) => repo.setVisible(cal.url, v ?? true),
                  secondary: Icon(Icons.circle, color: CalFormat.color(c, cal.color)),
                  title: Text(cal.name),
                  subtitle: Text(
                    switch (cal.url) {
                      Overlays.stPauliId => 'Spielplan und Ergebnisse (Quelle: OpenLigaDB)',
                      Overlays.gamescomId => 'Messewoche in Köln',
                      Overlays.holidaysId => 'gesetzliche Feiertage',
                      _ => 'Abo',
                    },
                  ),
                  controlAffinity: ListTileControlAffinity.trailing,
                ),
              for (final x in repo.state.subs)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => repo.removeSub(x.id),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text('Abo „${x.name}“ entfernen'),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add_link),
                title: const Text('Kalender-Abo mit Adresse hinzufügen'),
                onTap: _addSub,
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
    await showDialog<void>(useRootNavigator: false, 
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

  static int _isoWeek(DateTime d) {
    final thursday = DateTime(d.year, d.month, d.day + 4 - d.weekday);
    final jan1 = DateTime(thursday.year);
    return (thursday.difference(jan1).inDays ~/ 7) + 1;
  }

  DateTime get _weekStart => DateTime(_selected.year, _selected.month, _selected.day - (_selected.weekday - 1));

  String get _title {
    switch (_view) {
      case 2:
        final s = _weekStart;
        final e = DateTime(s.year, s.month, s.day + 6);
        return 'KW ${_isoWeek(s)} · ${s.day}.${s.month}. – ${e.day}.${e.month}.${e.year}';
      case 3:
        return CalFormat.dayShort(_selected);
      case 4:
        return '${_selected.year}';
      default:
        return '${CalFormat.months[_month.month - 1]} ${_month.year}';
    }
  }

  void _step(int dir) => setState(() {
    switch (_view) {
      case 2:
        _selected = DateTime(_selected.year, _selected.month, _selected.day + 7 * dir);
        _month = DateTime(_selected.year, _selected.month);
      case 3:
        _selected = DateTime(_selected.year, _selected.month, _selected.day + dir);
        _month = DateTime(_selected.year, _selected.month);
      case 4:
        _selected = DateTime(_selected.year + dir, 1, 1);
        _month = DateTime(_selected.year, 1);
      default:
        _month = DateTime(_month.year, _month.month + dir);
        _selected = DateTime(_month.year, _month.month, 1);
    }
  });

  void _today() => setState(() {
    _agendaFrom = null;
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = CalFormat.day(now);
  });

  /// Datum eintippen oder im Kalender wählen und dorthin springen (alle Ansichten).
  Future<void> _jumpToDate() async {
    final d = await showDialog<DateTime>(useRootNavigator: false, context: context, builder: (_) => _JumpDateDialog(initial: _selected));
    if (d == null || !mounted) return;
    setState(() {
      _selected = CalFormat.day(d);
      _month = DateTime(d.year, d.month);
      _agendaFrom = _view == 1 ? CalFormat.day(d) : null;
    });
  }

  void _setView(int v) {
    setState(() {
      _view = v;
      _month = DateTime(_selected.year, _selected.month);
    });
    stows.calendarView.value = v;
  }

  Future<void> _search() async {
    final o = await Navigator.of(context).push<CalOccurrence>(MaterialPageRoute(builder: (_) => CalendarSearchPage(repo: repo)));
    if (o != null && mounted) {
      setState(() {
        _selected = CalFormat.day(o.start);
        _month = DateTime(o.start.year, o.start.month);
      });
      await _show(o);
    }
  }

  Widget _syncButton() {
    final pending = repo.pendingCount;
    final icon = repo.syncing
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(repo.lastError != null ? Icons.cloud_off : Icons.cloud_sync_outlined);
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: repo.lastError ?? (pending > 0 ? '$pending Änderung(en) warten auf den Server' : 'Mit Nextcloud abgleichen'),
      onPressed: repo.syncing
          ? null
          : () async {
              await repo.refreshOverlays(force: true);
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
    const labels = {0: 'Monat', 1: 'Agenda', 2: 'Woche', 3: 'Tag', 4: 'Jahr'};
    const compact = VisualDensity.compact;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
      child: Row(
        children: [
          if (_view != 1)
            IconButton(visualDensity: compact, tooltip: 'Zurück', icon: const Icon(Icons.chevron_left), onPressed: () => _step(-1)),
          Flexible(
            child: Text(
              _view == 1 ? (_agendaFrom == null ? 'Agenda' : 'Agenda ab ${CalFormat.date(_agendaFrom!)}') : _title,
              style: Theme.of(context).textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_view != 1)
            IconButton(visualDensity: compact, tooltip: 'Weiter', icon: const Icon(Icons.chevron_right), onPressed: () => _step(1)),
          const Spacer(),
          _mirror.button(),
          IconButton(visualDensity: compact, tooltip: 'Heute', icon: const Icon(Icons.today), onPressed: _today),
          IconButton(key: const Key('cal-jump'), visualDensity: compact, tooltip: 'Zu Datum springen', icon: const Icon(Icons.edit_calendar_outlined), onPressed: _jumpToDate),
          PopupMenuButton<int>(
            tooltip: 'Ansicht',
            icon: const Icon(Icons.dashboard_customize_outlined),
            onSelected: _setView,
            itemBuilder: (c) => [
              for (final e in labels.entries)
                CheckedPopupMenuItem(value: e.key, checked: _view == e.key, child: Text(e.value)),
            ],
          ),
          IconButton(visualDensity: compact, tooltip: 'Suchen', icon: const Icon(Icons.search), onPressed: _search),
          IconButton(
            visualDensity: compact,
            tooltip: 'Notiz-Erinnerungen',
            icon: ListenableBuilder(
              listenable: Weather.instance,
              builder: (_, _) => Badge(
                key: const Key('cal-bell-badge'),
                smallSize: 9,
                isLabelVisible: currentHomeWarn() != null,
                child: const Icon(Icons.notifications_active_outlined),
              ),
            ),
            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const NoteRemindersPage())),
          ),
          IconButton(key: const Key('open-combo'), visualDensity: compact, tooltip: 'Termine und To-Dos anzeigen', icon: const Icon(Icons.tune), onPressed: _comboSheet),
          IconButton(visualDensity: compact, tooltip: 'Kalender und Ebenen', icon: const Icon(Icons.layers_outlined), onPressed: _filter),
          _syncButton(),
        ],
      ),
    );
  }

  /// Anzeige und Filter für Termine und To-Dos an einer Stelle.
  Future<void> _comboSheet() async {
    if (_taskLists.isEmpty) {
      try {
        _taskLists = await NextcloudDav.fetchCollections(NcKind.task);
      } catch (_) {}
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: StatefulBuilder(
          builder: (c, set) {
            final chosen = _chosenTaskLists();
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Kalender/To-Do', style: Theme.of(c).textTheme.titleMedium)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<int>(
                    key: const Key('combo-mode'),
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Termine')),
                      ButtonSegment(value: 1, label: Text('Beides')),
                      ButtonSegment(value: 2, label: Text('To-Dos')),
                    ],
                    selected: {stows.calendarMode.value},
                    onSelectionChanged: (v) {
                      stows.calendarMode.value = v.first;
                      set(() {});
                      _loadTasks();
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    'Bei „Beides“ und „To-Dos“ erscheinen offene Aufgaben mit Datum im Kalender.',
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ),
                if (stows.calendarMode.value != 2) ...[
                  Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text('Kalender', style: Theme.of(c).textTheme.titleSmall)),
                  for (final cal in repo.calendars)
                    CheckboxListTile(
                      dense: true,
                      value: repo.isVisible(cal.url),
                      onChanged: (v) {
                        repo.setVisible(cal.url, v ?? true);
                        set(() {});
                      },
                      secondary: Icon(Icons.circle, size: 16, color: CalFormat.color(c, cal.color)),
                      title: Text(cal.name),
                      subtitle: cal.readOnly
                          ? const Text('nur lesen')
                          : InkWell(
                              key: Key('cal-alarm-${cal.url}'),
                              onTap: () async {
                                final v = await showDialog<int>(useRootNavigator: false, 
                                  context: c,
                                  builder: (d) => SimpleDialog(
                                    title: Text('Erinnerung für neue Termine in „${cal.name}“'),
                                    children: [
                                      SimpleDialogOption(onPressed: () => Navigator.pop(d, -2), child: const Text('Allgemeiner Standard')),
                                      for (final e in CalAlarmDefaults.options.entries)
                                        SimpleDialogOption(onPressed: () => Navigator.pop(d, e.key), child: Text(e.value)),
                                    ],
                                  ),
                                );
                                if (v == null) return;
                                CalAlarmDefaults.set(cal.url, v == -2 ? null : v);
                                set(() {});
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  'Erinnerung neuer Termine: ${CalAlarmDefaults.options[CalAlarmDefaults.of(cal.url)] ?? '${CalAlarmDefaults.of(cal.url)} Min. vorher'}'
                                  '${CalAlarmDefaults.own(cal.url) == null ? ' (allgemein)' : ''} ›',
                                  style: TextStyle(color: Theme.of(c).colorScheme.primary, fontSize: 12),
                                ),
                              ),
                            ),
                    ),
                ],
                if (stows.calendarMode.value != 0) ...[
                  Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text('Aufgabenlisten', style: Theme.of(c).textTheme.titleSmall)),
                  if (_taskLists.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Keine Aufgabenlisten gefunden (offline?).')),
                  for (final l in _taskLists)
                    CheckboxListTile(
                      key: Key('combo-list-${l.url}'),
                      dense: true,
                      value: chosen.contains(l.url.toString()),
                      onChanged: (v) {
                        final next = {...chosen};
                        if (v == true) {
                          next.add(l.url.toString());
                        } else {
                          next.remove(l.url.toString());
                        }
                        stows.calendarTaskLists.value = next.isEmpty ? <String>['-'] : next.toList();
                        set(() {});
                        _loadTasks();
                      },
                      secondary: Icon(Icons.circle, size: 16, color: l.color == null ? Theme.of(c).colorScheme.outline : Color(l.color!)),
                      title: Text(l.name.startsWith('/') ? '(ohne Namen)' : l.name),
                    ),
                ],
                const Divider(),
                ListTile(
                  key: const Key('open-tasks'),
                  leading: const Icon(Icons.checklist),
                  title: const Text('Aufgabenverwaltung öffnen'),
                  subtitle: const Text('Alle Aufgaben mit Filtern, Suche und Unteraufgaben'),
                  onTap: () {
                    Navigator.of(c).pop();
                    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const TasksPage()));
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
    if (mounted) setState(() {});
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

    return Column(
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
            EventWeather(location: o.event.location, when: o.start, allDay: o.event.allDay),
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
    final from = _agendaFrom ?? today;
    final to = DateTime(from.year, from.month, from.day + _agendaDays);
    final occ = repo.occurrences(from, to);
    final byDay = <DateTime, List<CalOccurrence>>{};
    for (final o in occ) {
      for (final d in o.days) {
        if (!d.isBefore(from) && d.isBefore(to)) (byDay[d] ??= []).add(o);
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

  /// Seitliches Wischen schaltet weiter (von rechts nach links) oder zurück (Monatsansicht samt Tagesliste).
  Widget _swipeable(Widget child) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragEnd: (d) {
      final v = d.primaryVelocity ?? 0;
      if (v.abs() > 300) _step(v < 0 ? 1 : -1);
    },
    child: child,
  );

  Widget _grid(List<DateTime> days) => TimeGrid(
    key: ValueKey('grid-${days.first}-${days.length}'),
    days: days,
    repo: repo,
    onTap: _show,
    onCreate: (start) => _createAt(start),
    onChange: _change,
    onSwipe: _step,
    onDayTap: days.length > 1
        ? (d) => setState(() {
            _selected = d;
            _view = 3;
          })
        : null,
  );

  Future<void> _createAt(DateTime start) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EventEditorPage(day: start)));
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
        child: _mirror.area(Column(
          children: [
            _header(),
            _banner(),
            Expanded(
              child: !repo.loaded
                  ? const Center(child: CircularProgressIndicator())
                  : switch (_view) {
                      1 => _agenda(),
                      2 => _grid([for (var i = 0; i < 7; i++) DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i)]),
                      3 => _grid([CalFormat.day(_selected)]),
                      4 => _swipeable(YearView(
                        year: _selected.year,
                        repo: repo,
                        onDay: (d) => setState(() {
                          _selected = d;
                          _month = DateTime(d.year, d.month);
                          _view = 3;
                        }),
                        onMonth: (m) => setState(() {
                          _selected = m;
                          _month = m;
                          _view = 0;
                        }),
                      )),
                      _ => _swipeable(LayoutBuilder(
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
                      )),
                    },
            ),
          ],
        )),
      ),
    );
  }
}


/// Dialog „Zu Datum springen“: Datum tippen (24.12.2026, 24.12., 2026-12-24) oder im Kalender wählen.
class _JumpDateDialog extends StatefulWidget {
  const _JumpDateDialog({required this.initial});
  final DateTime initial;

  @override
  State<_JumpDateDialog> createState() => _JumpDateDialogState();
}

class _JumpDateDialogState extends State<_JumpDateDialog> {
  late final TextEditingController _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go() {
    final d = CalFormat.parseDate(_c.text);
    if (d == null) {
      setState(() => _error = 'Kein gültiges Datum. Beispiel: 24.12.2026');
      return;
    }
    Navigator.of(context).pop(d);
  }

  Future<void> _pick() async {
    final d = await showDatePicker(useRootNavigator: false, 
      context: context,
      initialDate: CalFormat.parseDate(_c.text) ?? widget.initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (d != null && mounted) Navigator.of(context).pop(d);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Zu Datum springen'),
    content: TextField(contextMenuBuilder: federContextMenu, 
      key: const Key('cal-jump-field'),
      controller: _c,
      autofocus: true,
      keyboardType: TextInputType.datetime,
      textInputAction: TextInputAction.go,
      onSubmitted: (_) => _go(),
      decoration: InputDecoration(
        hintText: 'TT.MM.JJJJ',
        errorText: _error,
        suffixIcon: IconButton(key: const Key('cal-jump-pick'), tooltip: 'Im Kalender wählen', icon: const Icon(Icons.calendar_month), onPressed: _pick),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      FilledButton(key: const Key('cal-jump-go'), onPressed: _go, child: const Text('Springen')),
    ],
  );
}
