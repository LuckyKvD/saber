import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Fragt bei Serien, ob nur dieser Termin oder die ganze Serie gemeint ist.
Future<DavScope?> _askScope(BuildContext context, String verb) => showDialog<DavScope>(
  context: context,
  builder: (c) => AlertDialog(
    icon: const Icon(Icons.repeat),
    title: const Text('Serientermin'),
    content: Text('Was soll $verb werden?'),
    actions: [
      TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
      TextButton(onPressed: () => Navigator.of(c).pop(DavScope.one), child: const Text('Nur dieser Termin')),
      FilledButton(onPressed: () => Navigator.of(c).pop(DavScope.all), child: const Text('Ganze Serie')),
    ],
  ),
);

/// Termin anlegen ([event] null) oder ändern. true = etwas wurde geändert.
Future<bool> showEventEditor(
  BuildContext context, {
  DavEvent? event,
  required List<DavCollection> calendars,
  String? preferredCalendarUrl,
}) async {
  final title = TextEditingController(text: event?.title ?? '');
  final place = TextEditingController(text: event?.location ?? '');
  final now = DateTime.now();
  var allDay = event?.allDay ?? false;
  var start = event?.start ?? DateTime(now.year, now.month, now.day, now.hour + 1);
  var end = event == null
      ? start.add(const Duration(hours: 1))
      : (event.allDay ? event.end.subtract(const Duration(days: 1)) : event.end);
  if (end.isBefore(start)) end = start;
  final wanted = event?.calendarUrl ?? preferredCalendarUrl;
  DavCollection? cal = calendars.where((c) => c.url.toString() == wanted).firstOrNull ?? calendars.firstOrNull;
  String? error;
  var busy = false;

  final result = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> pickDate(bool isStart) async {
          final cur = isStart ? start : end;
          final d = await showDatePicker(
            context: c,
            initialDate: cur,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (d == null) return;
          set(() {
            final n = DateTime(d.year, d.month, d.day, cur.hour, cur.minute);
            if (isStart) {
              final len = end.difference(start);
              start = n;
              end = n.add(len);
            } else {
              end = n;
            }
          });
        }

        Future<void> pickTime(bool isStart) async {
          final cur = isStart ? start : end;
          final t = await showTimePicker(context: c, initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute));
          if (t == null) return;
          set(() {
            final n = DateTime(cur.year, cur.month, cur.day, t.hour, t.minute);
            if (isStart) {
              final len = end.difference(start);
              start = n;
              end = n.add(len);
            } else {
              end = n;
            }
          });
        }

        Future<void> save() async {
          if (title.text.trim().isEmpty) {
            set(() => error = 'Bitte einen Titel eingeben.');
            return;
          }
          if (cal == null) {
            set(() => error = 'Kein Kalender verfügbar.');
            return;
          }
          if (end.isBefore(start)) {
            set(() => error = 'Das Ende liegt vor dem Beginn.');
            return;
          }
          set(() {
            busy = true;
            error = null;
          });
          try {
            if (event == null) {
              await NextcloudDav.createEvent(
                calendar: cal!,
                summary: title.text.trim(),
                start: start,
                end: allDay ? start : end,
                allDay: allDay,
                location: place.text,
              );
            } else {
              Future<void> doUpdate(DavScope? scope) => NextcloudDav.updateEvent(
                event,
                title: title.text.trim(),
                start: start,
                end: allDay ? start : end,
                allDay: allDay,
                location: place.text,
                moveTo: cal,
                scope: scope,
              );
              try {
                await doUpdate(null);
              } on SeriesChoiceNeeded {
                final scope = await _askScope(c, 'geändert');
                if (scope == null) {
                  set(() => busy = false);
                  return;
                }
                await doUpdate(scope);
              }
            }
            if (c.mounted) Navigator.of(c).pop(true);
          } catch (e) {
            set(() {
              busy = false;
              error = '$e';
            });
          }
        }

        Future<void> remove() async {
          final sure = await showDialog<bool>(
            context: c,
            builder: (d) => AlertDialog(
              title: const Text('Termin löschen?'),
              content: Text('„${event!.title}“ wird in Nextcloud gelöscht.'),
              actions: [
                TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
                FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Löschen')),
              ],
            ),
          );
          if (sure != true) return;
          set(() => busy = true);
          try {
            try {
              await NextcloudDav.deleteEvent(event!);
            } on SeriesChoiceNeeded {
              final scope = await _askScope(c, 'gelöscht');
              if (scope == null) {
                set(() => busy = false);
                return;
              }
              await NextcloudDav.deleteEvent(event!, scope: scope);
            }
            if (c.mounted) Navigator.of(c).pop(true);
          } catch (e) {
            set(() {
              busy = false;
              error = '$e';
            });
          }
        }

        return AlertDialog(
          title: Text(event == null ? 'Neuer Termin' : 'Termin bearbeiten'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: title, autofocus: event == null, decoration: const InputDecoration(labelText: 'Titel')),
                  TextField(controller: place, decoration: const InputDecoration(labelText: 'Ort (optional)')),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ganztägig'),
                    value: allDay,
                    onChanged: (v) => set(() => allDay = v),
                  ),
                  Row(
                    children: [
                      const SizedBox(width: 48, child: Text('Von')),
                      OutlinedButton(onPressed: () => pickDate(true), child: Text(_date(start))),
                      if (!allDay) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: () => pickTime(true), child: Text(_time(start))),
                      ],
                    ],
                  ),
                  if (!allDay)
                    Row(
                      children: [
                        const SizedBox(width: 48, child: Text('Bis')),
                        OutlinedButton(onPressed: () => pickDate(false), child: Text(_date(end))),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: () => pickTime(false), child: Text(_time(end))),
                      ],
                    ),
                  const SizedBox(height: 8),
                  DropdownButton<DavCollection>(
                    isExpanded: true,
                    value: cal,
                    hint: const Text('Kalender'),
                    items: [for (final k in calendars) DropdownMenuItem(value: k, child: Text(k.name))],
                    onChanged: (v) => set(() => cal = v),
                  ),
                  if (event != null && cal != null && cal!.url.toString() != event.calendarUrl)
                    const Text('Der Termin wird in diesen Kalender verschoben.', style: TextStyle(fontSize: 12)),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (event != null) TextButton(onPressed: busy ? null : remove, child: const Text('Löschen')),
            TextButton(onPressed: busy ? null : () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: busy ? null : save, child: Text(busy ? '…' : 'Speichern')),
          ],
        );
      },
    ),
  );
  return result == true;
}

/// Aufgabe anlegen ([task] null) oder ändern/erledigen/neu terminieren.
Future<bool> showTaskEditor(
  BuildContext context, {
  DavTask? task,
  required List<DavCollection> lists,
  String? preferredListUrl,
}) async {
  final title = TextEditingController(text: task?.title ?? '');
  var hasDue = task == null ? true : task.due != null;
  var due = task?.due ?? DateTime.now();
  var hasTime = task?.dueHasTime ?? false;
  final wanted = task?.listUrl ?? preferredListUrl;
  DavCollection? list = lists.where((c) => c.url.toString() == wanted).firstOrNull ?? lists.firstOrNull;
  String? error;
  var busy = false;
  // Priorität in drei Stufen wie in Nextcloud: 0 keine, 1 hoch, 5 mittel, 9 niedrig.
  final oldPrio = taskPriorityBucket(task?.priority ?? 0);
  var prio = oldPrio;

  final result = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> run(Future<void> Function() job) async {
          set(() {
            busy = true;
            error = null;
          });
          try {
            await job();
            if (c.mounted) Navigator.of(c).pop(true);
          } catch (e) {
            set(() {
              busy = false;
              error = '$e';
            });
          }
        }

        return AlertDialog(
          title: Text(task == null ? 'Neue Aufgabe' : 'Aufgabe bearbeiten'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: title, autofocus: task == null, decoration: const InputDecoration(labelText: 'Titel')),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fällig am'),
                    value: hasDue,
                    onChanged: (v) => set(() => hasDue = v),
                  ),
                  if (hasDue)
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: c,
                              initialDate: due,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (d != null) set(() => due = DateTime(d.year, d.month, d.day, due.hour, due.minute));
                          },
                          child: Text(_date(due)),
                        ),
                        const SizedBox(width: 8),
                        if (hasTime)
                          OutlinedButton(
                            onPressed: () async {
                              final t = await showTimePicker(context: c, initialTime: TimeOfDay(hour: due.hour, minute: due.minute));
                              if (t != null) set(() => due = DateTime(due.year, due.month, due.day, t.hour, t.minute));
                            },
                            child: Text(_time(due)),
                          ),
                        TextButton(
                          onPressed: () => set(() {
                            hasTime = !hasTime;
                            if (hasTime) due = DateTime(due.year, due.month, due.day, 9);
                          }),
                          child: Text(hasTime ? 'ohne Uhrzeit' : 'Uhrzeit'),
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 1, label: Text('Hoch')),
                      ButtonSegment(value: 5, label: Text('Mittel')),
                      ButtonSegment(value: 9, label: Text('Niedrig')),
                      ButtonSegment(value: 0, label: Text('Keine')),
                    ],
                    selected: {prio},
                    onSelectionChanged: (v) => set(() => prio = v.first),
                  ),
                  if (task == null) ...[
                    const SizedBox(height: 8),
                    DropdownButton<DavCollection>(
                      isExpanded: true,
                      value: list,
                      hint: const Text('Aufgabenliste'),
                      items: [for (final k in lists) DropdownMenuItem(value: k, child: Text(k.name))],
                      onChanged: (v) => set(() => list = v),
                    ),
                  ] else if (task.list != null)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text('Liste: ${task.list}')),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (task != null) ...[
              TextButton(
                onPressed: busy ? null : () => run(() => NextcloudDav.delete(task.href!)),
                child: const Text('Löschen'),
              ),
              TextButton(
                onPressed: busy ? null : () => run(() => NextcloudDav.updateTask(task, complete: true)),
                child: const Text('Erledigt'),
              ),
            ],
            TextButton(onPressed: busy ? null : () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () {
                      if (title.text.trim().isEmpty) {
                        set(() => error = 'Bitte einen Titel eingeben.');
                        return;
                      }
                      if (task == null) {
                        if (list == null) {
                          set(() => error = 'Keine Aufgabenliste verfügbar.');
                          return;
                        }
                        run(
                          () => NextcloudDav.createTask(
                            list: list!,
                            summary: title.text.trim(),
                            due: due,
                            dueHasTime: hasDue && hasTime,
                            noDue: !hasDue,
                            priority: prio,
                          ),
                        );
                      } else {
                        run(
                          () => NextcloudDav.updateTask(
                            task,
                            title: title.text.trim(),
                            changeDue: true,
                            due: hasDue ? due : null,
                            dueHasTime: hasTime,
                            changePriority: prio != oldPrio,
                            priority: prio,
                          ),
                        );
                      }
                    },
              child: Text(busy ? '…' : 'Speichern'),
            ),
          ],
        );
      },
    ),
  );
  return result == true;
}

/// Priorität (RFC 5545, 0–9) auf die drei Stufen 1 hoch, 5 mittel, 9 niedrig (0 keine) abbilden.
int taskPriorityBucket(int p) => p <= 0 ? 0 : (p <= 4 ? 1 : (p == 5 ? 5 : 9));
