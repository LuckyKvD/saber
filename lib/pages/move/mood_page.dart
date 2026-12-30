import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/move/mood_prompt.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/mood_notice.dart';
import 'package:saber/data/move/move_repo.dart';

/// Zeigt, was bei Android wirklich vorgemerkt ist: So lässt sich unterscheiden, ob Feder nicht
/// plant oder das Gerät die Meldung unterdrückt.
class _Planned extends StatefulWidget {
  const _Planned(this.repo);

  final MoveRepo repo;

  @override
  State<_Planned> createState() => _PlannedState();
}

class _PlannedState extends State<_Planned> {
  String? _text;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final pending = await FlutterLocalNotificationsPlugin().pendingNotificationRequests();
      final count = List.filled(MoodSlot.values.length, 0);
      for (final p in pending) {
        final slot = MoodNotices.slotOf(p.id);
        if (slot != null) count[slot.index]++;
      }
      if (mounted) setState(() => _text = [for (final s in MoodSlot.values) '${s.label} ${count[s.index]}'].join(' · '));
    } on Object {
      // Ohne Android (Test, Rechner) bleibt die Zeile weg.
    }
  }

  @override
  Widget build(BuildContext context) => _text == null
      ? const SizedBox.shrink()
      : Column(
          children: [
            ListTile(key: const Key('mood-planned'), dense: true, title: const Text('Bei Android vorgemerkt'), subtitle: Text(_text!)),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(onPressed: () => unawaited(MoodPrompt.test(widget.repo, delayed: false)), child: const Text('Probe sofort')),
                OutlinedButton(onPressed: () => unawaited(MoodPrompt.test(widget.repo, delayed: true)), child: const Text('Probe in 1 Minute')),
              ],
            ),
            const SizedBox(height: 8),
          ],
        );
}

/// Fragt nach dem Befinden; ein vorhandener Eintrag dieses Geräts wird vorbelegt und ersetzt.
Future<void> showMoodDialog(BuildContext context, MoveRepo repo, DateTime day, MoodSlot slot) async {
  // Meldung und Fenster von selbst sollen sich nicht stapeln.
  if (_dialogOpen) return;
  await repo.load();
  if (!context.mounted) return;
  final dayKey = MoodLog.dayKey(day);
  final old = MoodLog.all(repo.state).where((e) => e.day == dayKey && e.slot == slot).firstOrNull;
  _dialogOpen = true;
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _MoodDialog(repo, day, slot, old),
    );
  } finally {
    _dialogOpen = false;
  }
}

var _dialogOpen = false;

class _MoodDialog extends StatefulWidget {
  const _MoodDialog(this.repo, this.day, this.slot, this.old);
  final MoveRepo repo;
  final DateTime day;
  final MoodSlot slot;
  final MoodEntry? old;

  @override
  State<_MoodDialog> createState() => _MoodDialogState();
}

class _MoodDialogState extends State<_MoodDialog> {
  late final _text = TextEditingController(text: widget.old?.text ?? '');
  late Mood? _mood = widget.old?.mood;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final mood = _mood;
    if (mood == null) return;
    final ok = await MoodLog.save(widget.repo, widget.day, widget.slot, mood, _text.text);
    if (ok && mounted) Navigator.pop(context);
    if (!ok && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('mood-dialog'),
    scrollable: true,
    title: Text('Wie geht es dir? (${widget.slot.label})'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final m in Mood.values)
              InkWell(
                key: Key('mood-${m.name}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _mood = m),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: _mood == m ? Theme.of(context).colorScheme.primaryContainer : null,
                  ),
                  child: Column(children: [Text(m.emoji, style: const TextStyle(fontSize: 40)), Text(m.label)]),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('mood-text'),
          controller: _text,
          contextMenuBuilder: federContextMenu,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Wenn du magst: was ist los?', border: OutlineInputBorder()),
        ),
        if (widget.repo.error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(widget.repo.error!)),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Später')),
      FilledButton(key: const Key('mood-save'), onPressed: _mood == null ? null : () => unawaited(_save()), child: const Text('Speichern')),
    ],
  );
}

/// Verlauf aller Angaben nach Tagen, dazu die Zeiten der Abfragen.
class MoodPage extends StatelessWidget {
  const MoodPage({super.key, required this.repo, this.now});
  final MoveRepo repo;
  final DateTime Function()? now;

  DateTime get _now => (now ?? DateTime.now)();

  static DateTime _parse(String day) => DateTime.tryParse(day) ?? DateTime(2000);

  String _title(String day) {
    final n = _now;
    if (day == MoodLog.dayKey(n)) return 'Heute';
    if (day == MoodLog.dayKey(DateTime(n.year, n.month, n.day - 1))) return 'Gestern';
    final d = _parse(day);
    const names = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
    return '${names[d.weekday - 1]}, ${d.day}.${d.month}.${d.year}';
  }

  Future<void> _setTime(MoodConfig c, MoodSlot slot, int minute) =>
      repo.set(MoodLog.configKey, MoodConfig([...c.minutes]..[slot.index] = minute, ai: c.ai).toJson());

  static String _clock(int m) => '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')} Uhr';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Wie geht es dir?')),
    body: ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final entries = MoodLog.all(repo.state);
        final config = MoodConfig.of(repo.state);
        String? day;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            FilledButton.icon(
              key: const Key('mood-add'),
              icon: const Icon(Icons.add_reaction_outlined),
              label: const Text('Jetzt eintragen'),
              onPressed: () => unawaited(showMoodDialog(context, repo, _now, MoodSlot.at(_now))),
            ),
            Card(
              child: ExpansionTile(
                key: const Key('mood-settings'),
                leading: const Icon(Icons.schedule_outlined),
                title: const Text('Abfragen und Zeiten'),
                subtitle: const Text('Gilt für alle Geräte'),
                children: [
                  for (final slot in MoodSlot.values)
                    SwitchListTile(
                      key: Key('mood-slot-${slot.name}'),
                      title: Text(slot.label),
                      subtitle: Text(config.minutes[slot.index] < 0 ? 'Aus' : _clock(config.minutes[slot.index])),
                      value: config.minutes[slot.index] >= 0,
                      onChanged: (on) => unawaited(_setTime(config, slot, on ? slot.defaultMinute : -1)),
                      secondary: IconButton(
                        tooltip: 'Uhrzeit ändern',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final m = config.minutes[slot.index] < 0 ? slot.defaultMinute : config.minutes[slot.index];
                          final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
                          if (t != null) await _setTime(config, slot, t.hour * 60 + t.minute);
                        },
                      ),
                    ),
                  SwitchListTile(
                    key: const Key('mood-ai'),
                    title: const Text('In die KI-Gesundheitsbeurteilung'),
                    subtitle: const Text('Dein KI-Anbieter sieht dann auch den freien Text.'),
                    value: config.ai,
                    onChanged: (on) => unawaited(repo.set(MoodLog.configKey, MoodConfig(config.minutes, ai: on).toJson())),
                  ),
                  _Planned(repo),
                ],
              ),
            ),
            if (entries.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Noch keine Angaben. Sie sammeln sich ab heute.')),
            for (final e in entries) ...[
              if (e.day != day)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                  child: Text(_title(day = e.day), style: Theme.of(context).textTheme.titleMedium),
                ),
              ListTile(
                key: Key('mood-entry-${e.day}-${e.slot.name}-${e.device}'),
                leading: Text(e.mood.emoji, style: const TextStyle(fontSize: 28)),
                title: Text('${e.slot.label}: ${e.mood.label}'),
                subtitle: e.text.isEmpty ? null : Text(e.text),
                trailing: IconButton(
                  tooltip: 'Löschen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      useRootNavigator: false,
                      builder: (c) => AlertDialog(
                        title: const Text('Eintrag löschen?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
                        ],
                      ),
                    );
                    if (yes == true) await MoodLog.delete(repo, e);
                  },
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
