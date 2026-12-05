import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/pages/calendar/cal_format.dart';

/// Termin anlegen oder ändern.
class EventEditorPage extends StatefulWidget {
  const EventEditorPage({super.key, this.event, this.day, this.occurrence, this.instanceOnly = false});

  /// `null` = neuer Termin.
  final CalEvent? event;

  /// Vorgabetag für einen neuen Termin.
  final DateTime? day;

  /// Das angetippte Vorkommen (bei Serien).
  final CalOccurrence? occurrence;

  /// Nur diese Wiederholung ändern, nicht die ganze Serie.
  final bool instanceOnly;

  @override
  State<EventEditorPage> createState() => _EventEditorPageState();
}

class _EventEditorPageState extends State<EventEditorPage> {
  final repo = CalRepo.instance;
  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _desc;
  late DateTime _start;
  late DateTime _end;
  late bool _allDay;
  late CalCalendar? _cal;
  String? _status;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    final writable = repo.calendars.where((c) => !c.readOnly).toList();
    if (e != null) {
      _title = TextEditingController(text: e.title);
      _location = TextEditingController(text: e.location ?? '');
      _desc = TextEditingController(text: e.description ?? '');
      _allDay = e.allDay;
      final occ = widget.instanceOnly ? widget.occurrence : null;
      _start = occ?.start ?? e.start;
      // Ganztägig: Ende ist exklusiv gespeichert, im Formular zeigen wir den letzten Tag.
      final endRaw = occ?.end ?? e.end;
      _end = e.allDay ? endRaw.subtract(const Duration(days: 1)) : endRaw;
      if (e.allDay && _end.isBefore(_start)) _end = _start;
      _cal = repo.calendar(e.calendarUrl);
      _status = e.status;
    } else {
      final d = widget.day ?? DateTime.now();
      final now = DateTime.now();
      final h = CalFormat.sameDay(d, now) ? (now.hour + 1).clamp(0, 22).toInt() : 9;
      _title = TextEditingController();
      _location = TextEditingController();
      _desc = TextEditingController();
      _allDay = false;
      _start = (d.hour != 0 || d.minute != 0) ? DateTime(d.year, d.month, d.day, d.hour, d.minute) : DateTime(d.year, d.month, d.day, h);
      _end = _start.add(const Duration(hours: 1));
      _cal = writable.isEmpty ? null : writable.first;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final cur = start ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      final n = DateTime(picked.year, picked.month, picked.day, cur.hour, cur.minute);
      if (start) {
        final dur = _end.difference(_start);
        _start = n;
        _end = n.add(dur);
      } else {
        _end = n;
        if (_end.isBefore(_start)) _start = _end;
      }
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final cur = start ? _start : _end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      final n = DateTime(cur.year, cur.month, cur.day, picked.hour, picked.minute);
      if (start) {
        final dur = _end.difference(_start);
        _start = n;
        _end = n.add(dur);
      } else {
        _end = n;
        if (_end.isBefore(_start)) _end = _start;
      }
    });
  }

  Future<void> _save() async {
    final cal = _cal;
    if (cal == null) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bitte einen Titel eingeben.')));
      return;
    }
    final end = _allDay ? DateTime(_end.year, _end.month, _end.day + 1) : _end;
    final edit = EventEdit(
      title: title,
      start: _allDay ? CalFormat.day(_start) : _start,
      end: end,
      allDay: _allDay,
      location: _location.text.trim(),
      description: _desc.text.trim(),
      status: _status,
    );
    final nav = Navigator.of(context);
    if (widget.event == null) {
      await repo.create(cal, edit);
    } else if (widget.instanceOnly && widget.occurrence != null) {
      await repo.updateInstance(widget.event!, widget.occurrence!.start, edit);
    } else {
      await repo.update(widget.event!, edit);
    }
    if (mounted) nav.pop(true);
  }

  Widget _row(String label, DateTime d, {required bool start}) => Row(
    children: [
      SizedBox(width: 56, child: Text(label)),
      Expanded(
        child: OutlinedButton(
          onPressed: () => _pickDate(start: start),
          child: Align(alignment: Alignment.centerLeft, child: Text(CalFormat.dayShort(d))),
        ),
      ),
      if (!_allDay) ...[
        const SizedBox(width: 8),
        OutlinedButton(onPressed: () => _pickTime(start: start), child: Text(CalFormat.time(d))),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final writable = repo.calendars.where((c) => !c.readOnly).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(e == null ? 'Neuer Termin' : 'Termin ändern'),
        actions: [
          TextButton.icon(
            onPressed: _cal == null ? null : _save,
            icon: const Icon(Icons.check),
            label: const Text('Speichern'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (e != null && e.isSeries)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(widget.instanceOnly ? 'Nur diese eine Wiederholung wird geändert.' : 'Serientermin: Die Änderung gilt für die ganze Serie.'),
              ),
            if (e != null && e.hasAttendees)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('Dieser Termin hat Teilnehmer. Teilnehmer und Einladungen bleiben unverändert erhalten.'),
              ),
            TextField(
              controller: _title,
              autofocus: e == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Titel', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            if (e == null)
              writable.isEmpty
                  ? const Text('Noch kein beschreibbarer Kalender bekannt. Bitte zuerst mit Nextcloud abgleichen.')
                  : DropdownButtonFormField<String>(
                      initialValue: _cal?.url,
                      decoration: const InputDecoration(labelText: 'Kalender', border: OutlineInputBorder()),
                      items: [
                        for (final c in writable)
                          DropdownMenuItem(
                            value: c.url,
                            child: Row(
                              children: [
                                Icon(Icons.circle, size: 12, color: CalFormat.color(context, c.color)),
                                const SizedBox(width: 8),
                                Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _cal = repo.calendar(v ?? '')),
                    )
            else
              Text('Kalender: ${_cal?.name ?? ''}', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ganztägig'),
              value: _allDay,
              onChanged: (v) => setState(() => _allDay = v),
            ),
            _row('Beginn', _start, start: true),
            const SizedBox(height: 8),
            _row('Ende', _end, start: false),
            const SizedBox(height: 12),
            TextField(
              controller: _location,
              decoration: const InputDecoration(labelText: 'Ort', border: OutlineInputBorder(), prefixIcon: Icon(Icons.place_outlined)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _desc,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(labelText: 'Notizen', border: OutlineInputBorder(), alignLabelWithHint: true),
            ),
          ],
        ),
      ),
    );
  }
}
