import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/components/move_failed.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import '../../components/wheel_picker.dart';
import 'package:saber/data/default_targets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Fragt bei Serien, ob nur dieser Termin oder die ganze Serie gemeint ist.
Future<DavScope?> _askScope(BuildContext context, String verb) => showDialog<DavScope>(useRootNavigator: false, 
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
  DavCollection? cal = calendars.where((c) => wanted != null && DefaultTargets.sameUrl(c.url.toString(), wanted)).firstOrNull ?? calendars.firstOrNull;
  String? error;
  var busy = false;

  final result = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> pickDate(bool isStart) async {
          final cur = isStart ? start : end;
          final d = await wheelDate(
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
          final t = await wheelTime(context: c, initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute));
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
          final moving = event != null && cal!.url.toString() != event.calendarUrl;
          if (moving && !await checkMovePossible(c, CalRepo.instance.reachable)) return;
          if (event != null && await isOfflineNow()) {
            set(() => error = 'Ohne Verbindung lässt sich dieser Termin hier nicht ändern.');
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
              ).timeout(const Duration(seconds: 20), onTimeout: () => throw StateError('Nextcloud antwortet nicht.'));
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
          final sure = await showDialog<bool>(useRootNavigator: false, 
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
                  TextField(contextMenuBuilder: federContextMenu, controller: title, autofocus: event == null, decoration: const InputDecoration(labelText: 'Titel')),
                  DropdownButton<DavCollection>(
                    isExpanded: true,
                    value: cal,
                    hint: const Text('Kalender'),
                    items: [for (final k in calendars) DropdownMenuItem(value: k, child: Text(k.name))],
                    onChanged: (v) => set(() => cal = v),
                  ),
                  if (event != null && cal != null && cal!.url.toString() != event.calendarUrl)
                    const Text('Der Termin wird in diesen Kalender verschoben.', style: TextStyle(fontSize: 12)),
                  TextField(contextMenuBuilder: federContextMenu, controller: place, decoration: const InputDecoration(labelText: 'Ort (optional)')),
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
}) => showFullTaskEditor(context, task: task, lists: lists, preferredListUrl: preferredListUrl);

/// Priorität (RFC 5545, 0–9) auf die drei Stufen 1 hoch, 5 mittel, 9 niedrig (0 keine) abbilden.
int taskPriorityBucket(int p) => p <= 0 ? 0 : (p <= 4 ? 1 : (p == 5 ? 5 : 9));
