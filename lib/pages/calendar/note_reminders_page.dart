import 'package:saber/components/theming/feder_context_menu.dart';
import '../../components/wheel_picker.dart';
import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_warn_widgets.dart';
import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_briefing.dart';
import 'package:saber/data/launcher/message_alert.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/notify/reminder_entries.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/calendar/calendar_page.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Datum und Uhrzeit für Listen.
String fmtReminderTime(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

/// Ziel einer Erinnerung in Worten.
String reminderTarget(NoteReminder r) => reminderWhere(r);

/// Erinnerung für eine Notiz anlegen. [page]/[y] = markierter Bereich (sonst ganzes Notizbuch).
/// Zeigt oben die vorhandenen Erinnerungen dieser Notiz mit Löschen.
Future<void> showNoteReminderDialog(
  BuildContext context, {
  required String path,
  int? page,
  double? y,
  String kind = '',
}) {
  return showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (_) => _NoteReminderDialog(path: path, page: page, y: y, kind: kind),
  );
}

class _NoteReminderDialog extends StatefulWidget {
  const _NoteReminderDialog({required this.path, this.page, this.y, this.kind = ''});

  final String kind;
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
    final d = await wheelDate(
      context: context,
      initialDate: _when,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 20)),
    );
    if (d == null) return;
    setState(() => _when = DateTime(d.year, d.month, d.day, _when.hour, _when.minute));
  }

  Future<void> _pickTime() async {
    final t = await wheelTime(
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
      kind: widget.kind,
    );
    await Notices.instance.platform.requestPermission();
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final existing = NoteReminders.instance.forPath(widget.path);
    final hasTarget = widget.page != null;
    return AlertDialog(
      title: Text(widget.kind == 'v' ? 'Erinnerung an diese Aufnahme' : 'Erinnerung an diese Notiz'),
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
            TextField(contextMenuBuilder: federContextMenu, 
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
                  child: TextField(contextMenuBuilder: federContextMenu, 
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

IconData reminderIcon(ReminderEntry e) => switch (e.kind) {
  ReminderKind.note => Icons.sticky_note_2_outlined,
  ReminderKind.voice => Icons.mic_none,
  ReminderKind.event => Icons.event_outlined,
  ReminderKind.task => Icons.check_circle_outline,
  ReminderKind.resume => Icons.play_circle_outline,
  ReminderKind.mail => Icons.mail_outline,
};

String reminderKindName(ReminderKind k) => switch (k) {
  ReminderKind.note => 'Notiz',
  ReminderKind.voice => 'Aufnahme',
  ReminderKind.event => 'Termin',
  ReminderKind.task => 'Aufgabe',
  ReminderKind.resume => 'Weiterschauen/-lesen',
  ReminderKind.mail => 'Mail',
};

/// Zeile für Liste und Dashboard-Karte.
String reminderSubtitle(ReminderEntry e) =>
    '${e.overdue ? 'fällig war ' : ''}${fmtReminderTime(e.when)} · ${reminderKindName(e.kind)}'
    '${e.detail.isEmpty || e.kind == ReminderKind.voice ? '' : ' · ${e.detail}'}'
    '${e.repeatText.isEmpty ? '' : ' · ${e.repeatText}'}';

/// Öffnet das Ziel: Notiz an der Stelle, Aufnahmen-Fenster, sonst den Kalender.
void openReminderEntry(BuildContext context, ReminderEntry e) {
  final r = e.note;
  if (e.resumeKey != null) {
    Notices.instance.onOpen?.call({'k': 'w', ...?e.resumeExtra});
  } else if (r == null) {
    CalendarFocus.pending = e.focus;
    context.go(RoutePaths.home.replaceFirst(':subpage', 'calendar'));
  } else if (r.isVoice) {
    final v = VoiceNotes.parse(r.path.substring(r.path.lastIndexOf('/') + 1));
    unawaited(showVoiceSheet(context, noteName: v == null || v.note.isEmpty ? null : v.note));
  } else {
    context.push(RoutePaths.editFilePathAt(r.path, page: r.page, y: r.y));
  }
}

/// Alle Erinnerungen in einer Liste: Notizen, Sprachaufnahmen, Termine, Aufgaben.
class NoteRemindersPage extends StatefulWidget {
  const NoteRemindersPage({super.key});

  @override
  State<NoteRemindersPage> createState() => _NoteRemindersPageState();
}

class _NoteRemindersPageState extends State<NoteRemindersPage> {
  final reminders = NoteReminders.instance;
  List<({String key, DateTime when, String title, String body, bool isTask})> _cal = const [];
  ReminderKind? _filter;
  List<({String key, DateTime when, String title, String body, Map<String, Object?> extra})> _resume = const [];
  List<({String key, DateTime when, String title, String body})> _mail = const [];
  MailDb? _mailDb;
  List<ActiveMessage> _messages = const [];

  Future<void> _loadMessages() async {
    final list = await LauncherApi.activeMessages();
    if (mounted) setState(() => _messages = list);
  }

  void _loadResume() {
    final now = DateTime.now();
    final out = <({String key, DateTime when, String title, String body, Map<String, Object?> extra})>[];
    for (final i in ResumeReminders.collect()) {
      if (ResumeReminders.instance.isOff(i.key)) continue;
      var at = DateTime(now.year, now.month, now.day, i.hour);
      if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, i.hour);
      out.add((key: i.key, when: at, title: i.title, body: i.body, extra: i.extra));
    }
    _resume = out;
  }

  /// Zurückgestellte Mails (Feder-Post). Ohne Mail-Datenbank bleibt die Liste leer.
  Future<void> _loadMail() async {
    try {
      final db = _mailDb ??= await MailDb.instance();
      final list = [
        for (final (h, until) in db.snoozedList())
          (key: '${h.acc}|${h.path}|${h.uid}', when: until, title: h.subject.isEmpty ? '(kein Betreff)' : h.subject, body: h.fromName.isEmpty ? h.fromAddr : h.fromName),
      ];
      if (mounted) setState(() => _mail = list);
    } catch (_) {}
  }

  void _unsnoozeKey(String key) {
    final p = key.split('|');
    final uid = int.tryParse(p.last);
    if (_mailDb == null || p.length < 3 || uid == null) return;
    _mailDb!.unsnooze(p.first, p.sublist(1, p.length - 1).join('|'), uid);
    _loadMail();
  }

  List<SavedBriefing> get _briefings => BriefingStore.decode(stows.briefingSaved.value);

  @override
  void initState() {
    super.initState();
    _loadMail();
    stows.briefingSaved.waitUntilRead().then((_) {
      if (mounted) setState(() {});
    });
    stows.briefingSaved.addListener(_changed);
    unawaited(_loadMessages());
    LauncherApi.badges.addListener(_onBadges);
    LauncherApi.messageApps.addListener(_onBadges);
    reminders.addListener(_changed);
    reminders.load().then((_) {
      if (mounted) setState(() {});
    });
    ResumeReminders.instance.load().then((_) {
      if (mounted) setState(_loadResume);
    });
    ResumeReminders.instance.addListener(_changed);
    Notices.instance.calendarCache().then((c) {
      if (mounted) setState(() => _cal = c);
    }).ignore();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _onBadges() => unawaited(_loadMessages());

  @override
  void dispose() {
    LauncherApi.badges.removeListener(_onBadges);
    LauncherApi.messageApps.removeListener(_onBadges);
    stows.briefingSaved.removeListener(_changed);
    reminders.removeListener(_changed);
    ResumeReminders.instance.removeListener(_changed);
    super.dispose();
  }

  /// Meldungen der in „Nachrichten-Fenster“ angehakten Apps, die gerade in der Statusleiste stehen.
  List<Widget> _messageTiles(BuildContext context) {
    if (_messages.isEmpty) return const [];
    final apps = LauncherApi.apps.value;
    String appName(String pkg) {
      for (final a in apps) {
        if (a.package == pkg) return a.label;
      }
      return pkg;
    }

    String clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final cs = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(
          children: [
            Expanded(child: Text('Nachrichten anderer Apps', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: cs.primary))),
            TextButton.icon(
              key: const Key('rem-msg-clear'),
              icon: const Icon(Icons.clear_all),
              label: const Text('Alle löschen'),
              onPressed: () async {
                final n = await LauncherApi.dismissMessages();
                await _loadMessages();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(persist: false, content: Text(n == 0 ? 'Keine Meldungen zu löschen' : '$n Meldungen aus der Statusleiste entfernt. In den Apps bleiben sie ungelesen.')),
                );
              },
            ),
          ],
        ),
      ),
      for (final m in _messages)
        ListTile(
          key: Key('rem-msg-${m.key}'),
          leading: Icon(Icons.chat_bubble_outline, color: cs.primary),
          title: Text(m.title.isEmpty ? appName(m.package) : m.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${m.text.isEmpty ? '' : '${m.text}\n'}${appName(m.package)} · ${clock(m.time)}', maxLines: 3, overflow: TextOverflow.ellipsis),
          isThreeLine: m.text.isNotEmpty,
          onTap: () {
            for (final a in apps) {
              if (a.package == m.package) {
                unawaited(LauncherApi.launch(a));
                return;
              }
            }
          },
        ),
      const Divider(height: 1),
    ];
  }

  /// Die zuletzt erzeugten Briefings (Tag, Woche, Monat); Antippen öffnet sie wieder.
  List<Widget> _briefingTiles(BuildContext context) {
    final list = _briefings;
    if (list.isEmpty) return const [];
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text('Briefings', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
      ),
      for (final b in list)
        ListTile(
          key: Key('rem-briefing-${b.range.name}'),
          leading: Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary),
          title: Text(b.range.title),
          subtitle: Text('erstellt ${two(b.time.day)}.${two(b.time.month)}. um ${two(b.time.hour)}:${two(b.time.minute)}'),
          onTap: () => unawaited(showSavedBriefing(context, b)),
        ),
      const Divider(height: 1),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _loadResume();
    final all = buildReminderEntries(now: DateTime.now(), notes: reminders.active, calendar: _cal, resume: _resume, mail: _mail);
    final items = [for (final e in all) if (_filter == null || e.kind == _filter) e];
    return Scaffold(
      appBar: AppBar(title: const Text('Erinnerungen')),
      body: Column(
        children: [
          const WeatherWarnBanner(),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              spacing: 8,
              children: [
                ChoiceChip(key: const Key('rem-filter-all'), label: const Text('Alle'), selected: _filter == null, onSelected: (_) => setState(() => _filter = null)),
                for (final k in ReminderKind.values)
                  ChoiceChip(
                    key: Key('rem-filter-${k.name}'),
                    avatar: Icon(reminderIcon(ReminderEntry(kind: k, id: '', title: '', when: DateTime(2000))), size: 18),
                    label: Text(reminderKindName(k)),
                    selected: _filter == k,
                    onSelected: (_) => setState(() => _filter = _filter == k ? null : k),
                  ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty && _messages.isEmpty && _briefings.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Keine Erinnerungen. In einer Notiz oder an einer Aufnahme die Erinnerung setzen; Termine und Aufgaben erscheinen mit ihrer Meldezeit.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      if (_filter == null) ..._briefingTiles(context),
                      if (_filter == null) ..._messageTiles(context),
                      for (final it in items)
                        ListTile(
                          leading: Icon(it.overdue ? Icons.notification_important : reminderIcon(it), color: it.overdue ? Theme.of(context).colorScheme.error : null),
                          title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(reminderSubtitle(it), maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => openReminderEntry(context, it),
                          trailing: it.deletable
                              ? IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  tooltip: it.mailKey != null ? 'Mail jetzt zurückholen' : it.resumeKey != null ? 'Erinnerung abschalten' : 'Löschen',
                                  onPressed: () => it.mailKey != null ? _unsnoozeKey(it.mailKey!) : it.resumeKey != null ? unawaited(ResumeReminders.instance.setOff(it.resumeKey!, true)) : reminders.remove(it.id),
                                )
                              : null,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
