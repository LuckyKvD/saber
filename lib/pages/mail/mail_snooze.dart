import 'package:material_ui/material_ui.dart';
import 'package:saber/components/wheel_picker.dart';
import 'package:saber/data/mail/mail_db.dart';

/// Vorschläge für „Erinnere mich …“ ab [now] (nur Zeitpunkte in der Zukunft).
List<(String, DateTime)> snoozePresets(DateTime now) {
  DateTime day(int plus, int hour) => DateTime(now.year, now.month, now.day + plus, hour);
  final out = <(String, DateTime)>[];
  if (now.hour < 17) out.add(('Heute Abend, 18:00', day(0, 18)));
  out.add(('Morgen früh, 8:00', day(1, 8)));
  final in3 = day(3, 8);
  out.add(('In 3 Tagen, 8:00', in3));
  var toMonday = (DateTime.monday - now.weekday + 7) % 7;
  if (toMonday == 0) toMonday = 7;
  final monday = day(toMonday, 8);
  if (monday != in3 && toMonday != 1) out.add(('Nächsten Montag, 8:00', monday));
  return out;
}

String formatSnooze(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}, ${two(d.hour)}:${two(d.minute)} Uhr';
}

/// Zeitpunkt wählen. `null` = abgebrochen.
Future<DateTime?> pickSnoozeTime(BuildContext context) async {
  final now = DateTime.now();
  final picked = await showModalBottomSheet<DateTime>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(padding: EdgeInsets.all(12), child: Text('Erinnern an diese Mail')),
          for (final p in snoozePresets(now))
            ListTile(key: Key('mail-snooze-${p.$2.millisecondsSinceEpoch}'), leading: const Icon(Icons.snooze), title: Text(p.$1), onTap: () => Navigator.pop(ctx, p.$2)),
          ListTile(
            key: const Key('mail-snooze-custom'),
            leading: const Icon(Icons.event_outlined),
            title: const Text('Datum und Uhrzeit wählen …'),
            onTap: () => Navigator.pop(ctx, DateTime.fromMillisecondsSinceEpoch(0)),
          ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return null;
  if (picked.millisecondsSinceEpoch != 0) return picked;
  final soon = now.add(const Duration(hours: 1));
  final d = await wheelDate(context: context, initialDate: soon, firstDate: DateTime(now.year, now.month, now.day), lastDate: DateTime(now.year + 3));
  if (d == null || !context.mounted) return null;
  final t = await wheelTime(context: context, initialTime: TimeOfDay(hour: soon.hour, minute: 0));
  if (t == null || !context.mounted) return null;
  final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
  if (!at.isAfter(now)) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Der Zeitpunkt liegt in der Vergangenheit.')));
    return null;
  }
  return at;
}

/// Mails zurückstellen: sie verschwinden bis zum gewählten Zeitpunkt und kommen dann
/// als ungelesen zurück. Gibt `true` zurück, wenn zurückgestellt wurde.
Future<bool> snoozeMails(BuildContext context, MailDb db, List<MailHeader> list) async {
  if (list.isEmpty) return false;
  final until = await pickSnoozeTime(context);
  if (until == null) return false;
  for (final h in list) {
    db.snooze(h, until);
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${list.length == 1 ? 'Mail kommt' : '${list.length} Mails kommen'} zurück: ${formatSnooze(until)}')));
  }
  return true;
}

/// Übersicht der zurückgestellten Mails, einzeln zurückholbar. `true`, wenn sich etwas geändert hat.
Future<bool> showSnoozedList(BuildContext context, MailDb db) async {
  var changed = false;
  await showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final list = db.snoozedList();
        return AlertDialog(
          title: const Text('Zurückgestellte Mails'),
          content: SizedBox(
            width: 420,
            child: list.isEmpty
                ? const Text('Keine Mail zurückgestellt.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final (h, until) in list)
                        ListTile(
                          title: Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${h.fromName.isEmpty ? h.fromAddr : h.fromName}\nkommt zurück: ${formatSnooze(until)}'),
                          isThreeLine: true,
                          trailing: IconButton(
                            tooltip: 'Jetzt zurückholen',
                            icon: const Icon(Icons.undo),
                            onPressed: () {
                              db.unsnooze(h.acc, h.path, h.uid);
                              changed = true;
                              setState(() {});
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Schließen'))],
        );
      },
    ),
  );
  return changed;
}
