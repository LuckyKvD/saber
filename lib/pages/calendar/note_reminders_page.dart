import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/routes.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Datum und Uhrzeit für Listen.
String fmtReminderTime(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

/// Ziel einer Erinnerung in Worten.
String reminderTarget(NoteReminder r) {
  if (r.page == null) return 'ganzes Notizbuch';
  return r.y == null ? 'Seite ${r.page! + 1}' : 'Bereich auf Seite ${r.page! + 1}';
}

/// Erinnerung für eine Notiz anlegen. [page]/[y] = markierter Bereich (sonst ganzes Notizbuch).
/// Zeigt oben die vorhandenen Erinnerungen dieser Notiz mit Löschen.
Future<void> showNoteReminderDialog(
  BuildContext context, {
  required String path,
  int? page,
  double? y,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _NoteReminderDialog(path: path, page: page, y: y),
  );
}

class _NoteReminderDialog extends StatefulWidget {
  const _NoteReminderDialog({required this.path, this.page, this.y});

  final String path;
  final int? page;
  final double? y;

  @override
  State<_NoteReminderDialog> createState() => _NoteReminderDialogState();
}

class _NoteReminderDialogState extends State<_NoteReminderDialog> {
  final _label = TextEditingController();
  final _n = TextEditingController(text: '1');
  late DateTime _when;
  String _unit = ''; // '' = einmalig
  late bool _wholeBook;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _when = DateTime(now.year, now.month, now.day + 1, 9);
    _wholeBook = widget.page == null;
  }

  @override
  void dispose() {
    _label.dispose();
    _n.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 20)),
    );
    if (d == null) return;
    setState(() => _when = DateTime(d.year, d.month, d.day, _when.hour, _when.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _when.hour, minute: _when.minute),
      initialEntryMode: TimePickerEntryMode.input,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null) return;
    setState(() => _when = DateTime(_when.year, _when.month, _when.day, t.hour, t.minute));
  }

  void _in(Duration d) {
    final n = DateTime.now().add(d);
    setState(() => _when = DateTime(n.year, n.month, n.day, n.hour, n.minute));
  }

  void _inMonths(int m) {
    final n = DateTime.now();
    final total = n.year * 12 + n.month - 1 + m;
    final y = total ~/ 12, mo = total % 12 + 1;
    final last = DateTime(y, mo + 1, 0).day;
    setState(() => _when = DateTime(y, mo, n.day > last ? last : n.day, 9));
  }

  Future<void> _save() async {
    final n = int.tryParse(_n.text.trim()) ?? 1;
    final nav = Navigator.of(context);
    await NoteReminders.instance.add(
      path: widget.path,
      when: _when,
      page: _wholeBook ? null : widget.page,
      y: _wholeBook ? null : widget.y,
      label: _label.text.trim(),
      repeatUnit: _unit,
      repeatN: n < 1 ? 1 : n,
    );
    await Notices.instance.platform.requestPermission();
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final existing = NoteReminders.instance.forPath(widget.path);
    final hasTarget = widget.page != null;
    return AlertDialog(
      title: const Text('Erinnerung an diese Notiz'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (existing.isNotEmpty) ...[
              const Text('Vorhanden', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final r in existing)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(fmtReminderTime(DateTime.fromMillisecondsSinceEpoch(r.when))),
                  subtitle: Text('${reminderTarget(r)} · ${r.repeatText}${r.label.isEmpty ? '' : ' · ${r.label}'}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Löschen',
                    onPressed: () async {
                      await NoteReminders.instance.remove(r.id);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              const Divider(),
            ],
            if (hasTarget)
              SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: true, label: Text('Notizbuch')),
                  ButtonSegment(value: false, label: Text(widget.y == null ? 'Diese Seite' : 'Markierung')),
                ],
                selected: {_wholeBook},
                onSelectionChanged: (v) => setState(() => _wholeBook = v.first),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _label,
              decoration: const InputDecoration(labelText: 'Text (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event),
                    label: Text('${_two(_when.day)}.${_two(_when.month)}.${_when.year}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule),
                    label: Text('${_two(_when.hour)}:${_two(_when.minute)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                ActionChip(label: const Text('in 1 Std.'), onPressed: () => _in(const Duration(hours: 1))),
                ActionChip(label: const Text('in 1 Woche'), onPressed: () => _in(const Duration(days: 7))),
                ActionChip(label: const Text('in 1 Monat'), onPressed: () => _inMonths(1)),
                ActionChip(label: const Text('in 1 Jahr'), onPressed: () => _inMonths(12)),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Wiedervorlage'),
            const SizedBox(height: 4),
            Row(
              children: [
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _n,
                    enabled: _unit.isNotEmpty,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'alle', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('einmalig')),
                      DropdownMenuItem(value: 'd', child: Text('Tage')),
                      DropdownMenuItem(value: 'w', child: Text('Wochen')),
                      DropdownMenuItem(value: 'm', child: Text('Monate')),
                      DropdownMenuItem(value: 'y', child: Text('Jahre')),
                    ],
                    onChanged: (v) => setState(() => _unit = v ?? ''),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen')),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}

/// Alle Notiz-Erinnerungen (auf allen Geräten gleich), zum Öffnen und Löschen.
class NoteRemindersPage extends StatefulWidget {
  const NoteRemindersPage({super.key});

  @override
  State<NoteRemindersPage> createState() => _NoteRemindersPageState();
}

class _NoteRemindersPageState extends State<NoteRemindersPage> {
  final reminders = NoteReminders.instance;

  @override
  void initState() {
    super.initState();
    reminders.addListener(_changed);
    reminders.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    reminders.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final items = [
      for (final r in reminders.active)
        (r: r, next: r.next(now)),
    ]..sort((a, b) {
        final x = a.next, y = b.next;
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Notiz-Erinnerungen')),
      body: items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Noch keine. In einer Notiz oben die Glocke antippen, oder einen Bereich mit dem Lasso markieren und dort die Glocke wählen.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                for (final it in items)
                  ListTile(
                    leading: Icon(it.next == null ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
                    title: Text(it.r.title),
                    subtitle: Text(
                      '${it.next == null ? 'abgelaufen (${fmtReminderTime(DateTime.fromMillisecondsSinceEpoch(it.r.when))})' : fmtReminderTime(it.next!)}'
                      ' · ${reminderTarget(it.r)} · ${it.r.repeatText}',
                    ),
                    onTap: () => context.push(RoutePaths.editFilePathAt(it.r.path, page: it.r.page, y: it.r.y)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Löschen',
                      onPressed: () => reminders.remove(it.r.id),
                    ),
                  ),
              ],
            ),
    );
  }
}
