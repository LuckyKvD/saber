import 'package:saber/components/move_failed.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import '../../components/wheel_picker.dart';
import 'package:saber/components/phone_call_button.dart';
import 'package:saber/components/tasks/color_dots.dart';
import 'package:saber/data/navigate.dart';
import 'package:saber/components/tasks/links_section.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/attendees_section.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_alarm_defaults.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/calendar/repeat_spec.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/calendar/cal_format.dart';

/// Termin anlegen oder ändern.
class EventEditorPage extends StatefulWidget {
  const EventEditorPage({super.key, this.event, this.day, this.occurrence, this.instanceOnly = false, this.initialTitle, this.calendarUrl, this.initialDesc, this.initialLinks, this.initialEnd, this.initialLocation, this.initialAllDay = false});

  /// Vorgabe für Beschreibung und Feder-Verknüpfungen eines neuen Termins (z. B. aus einer Mail).
  final String? initialDesc;
  final List<String>? initialLinks;

  /// Vorgaben für Ende, Ort und Ganztägigkeit eines neuen Termins (z. B. aus einem KI-Vorschlag).
  final DateTime? initialEnd;
  final String? initialLocation;
  final bool initialAllDay;

  /// Vorgabe für den Titel eines neuen Termins.
  final String? initialTitle;

  /// Vorgabe-Kalender für einen neuen Termin.
  final String? calendarUrl;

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
  late RepeatSpec _rep;
  bool _repTouched = false;
  List<int> _alarms = [];
  bool _alarmsTouched = false;
  int? _color;
  bool _colorTouched = false;
  List<String> _links = [];
  bool _linksTouched = false;
  List<Attendee> _people = [];
  bool _peopleTouched = false;

  /// Deine Adresse laut Nextcloud (für Einladungen); null, bis sie gelesen ist oder bei Fehlern.
  String? _myAddr;

  /// Teilnehmer lassen sich ändern, wenn du selbst einlädst oder der Termin noch keine hat.
  /// Bei einer einzelnen Wiederholung nicht: sie erbt die Teilnehmer der Serie.
  bool get _canInvite {
    final e = widget.event;
    if (widget.instanceOnly) return false;
    if (e == null || e.organizer == null) return !(e?.hasAttendees ?? false);
    return _myAddr != null && Attendee.key(e.organizer!) == Attendee.key(_myAddr!);
  }

  bool get _showRepeat => !widget.instanceOnly && (widget.event == null || widget.event!.rid == null);

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    final writable = repo.calendars.where((c) => !c.readOnly).toList();
    unawaited(NextcloudDav.userAddress().then((a) {
      if (mounted) setState(() => _myAddr = a);
    }));
    _rep = RepeatSpec.parse(e?.rrule);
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
      _alarms = [...e.alarms];
      _color = e.color;
      _links = [...e.links];
      _people = [...e.people];
    } else {
      final d = widget.day ?? DateTime.now();
      final now = DateTime.now();
      final h = CalFormat.sameDay(d, now) ? (now.hour + 1).clamp(0, 22).toInt() : 9;
      _title = TextEditingController(text: widget.initialTitle ?? '');
      _location = TextEditingController(text: widget.initialLocation ?? '');
      _desc = TextEditingController(text: widget.initialDesc ?? '');
      _links = [...?widget.initialLinks];
      _allDay = false;
      _start = (d.hour != 0 || d.minute != 0) ? DateTime(d.year, d.month, d.day, d.hour, d.minute) : DateTime(d.year, d.month, d.day, h);
      _end = _start.add(const Duration(hours: 1));
      if (widget.initialAllDay) {
        _allDay = true;
        _start = DateTime(d.year, d.month, d.day);
        _end = widget.initialEnd != null && !widget.initialEnd!.isBefore(_start) ? DateTime(widget.initialEnd!.year, widget.initialEnd!.month, widget.initialEnd!.day) : _start;
      } else if (widget.initialEnd != null && widget.initialEnd!.isAfter(_start)) {
        _end = widget.initialEnd!;
      }
      _cal = writable.isEmpty ? null : (writable.where((c) => DefaultTargets.calendar() != null || widget.calendarUrl != null ? DefaultTargets.sameUrl(c.url, widget.calendarUrl ?? DefaultTargets.calendar()!) : false).firstOrNull ?? writable.first);
      final def = CalAlarmDefaults.of(_cal?.url ?? '');
      _alarms = def >= 0 ? [def] : [];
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
    final picked = await wheelDate(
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
    final picked = await wheelTime(
      context: context,
      initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute),
      // Eingabe per Tastatur: jede Minute genau, nicht nur 5er-Schritte des Zifferblatts.
      initialEntryMode: TimePickerEntryMode.input,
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

  String? _saveRrule() {
    if (_rep.kind == RepeatKind.weekly && _rep.weekdays.isEmpty) _rep.weekdays = {_start.weekday};
    if (_rep.end == RepeatEnd.until && _rep.until == null) _rep.until = DateTime(_start.year, _start.month + 3, _start.day);
    return _rep.toRrule(allDay: _allDay);
  }

  Future<void> _pickUntil() async {
    final init = _rep.until ?? DateTime(_start.year, _start.month + 3, _start.day);
    final d = await wheelDate(context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) setState(() => _rep.until = d);
  }

  static const _alarmPresets = <int, String>{
    0: 'Zum Beginn',
    5: '5 Minuten vorher',
    10: '10 Minuten vorher',
    15: '15 Minuten vorher',
    30: '30 Minuten vorher',
    60: '1 Stunde vorher',
    120: '2 Stunden vorher',
    1440: '1 Tag vorher',
    2880: '2 Tage vorher',
    10080: '1 Woche vorher',
  };

  static String alarmLabel(int m, {required bool allDay}) {
    if (allDay) {
      // Ganztägig: Bezug ist 00:00 des Tages.
      if (m <= 0) return m == 0 ? 'Am Tag um 00:00 Uhr' : 'Am Tag um ${(-m ~/ 60).toString().padLeft(2, '0')}:${(-m % 60).toString().padLeft(2, '0')} Uhr';
      final days = (m + 1439) ~/ 1440;
      final back = days * 1440 - m; // Minuten ab 00:00 des Tages `days` Tage vorher
      final hh = (back ~/ 60).toString().padLeft(2, '0');
      final mm = (back % 60).toString().padLeft(2, '0');
      return '${days == 1 ? 'Am Vortag' : '$days Tage vorher'} um $hh:$mm Uhr';
    }
    final preset = _alarmPresets[m];
    if (preset != null) return preset;
    final a = m.abs();
    final t = a % 1440 == 0 ? '${a ~/ 1440} Tag(e)' : a % 60 == 0 ? '${a ~/ 60} Std.' : '$a Min.';
    return m < 0 ? '$t nach Beginn' : '$t vorher';
  }

  /// Beliebige Minute: Zahl + Einheit + vor/nach Beginn. Ergebnis in Minuten vor Beginn.
  Future<int?> _customAlarm(BuildContext ctx) {
    final num = TextEditingController(text: '10');
    var unit = 1; // Minuten pro Einheit
    var after = false;
    return showDialog<int>(useRootNavigator: false, 
      context: ctx,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Eigene Erinnerung'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(contextMenuBuilder: federContextMenu, 
                controller: num,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Anzahl', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Min.')),
                  ButtonSegment(value: 60, label: Text('Std.')),
                  ButtonSegment(value: 1440, label: Text('Tage')),
                ],
                selected: {unit},
                onSelectionChanged: (v) => set(() => unit = v.first),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('vorher')),
                  ButtonSegment(value: true, label: Text('nachher')),
                ],
                selected: {after},
                onSelectionChanged: (v) => set(() => after = v.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(
              onPressed: () {
                final n = int.tryParse(num.text.trim());
                if (n == null || n < 0 || n > 100000) return;
                Navigator.pop(c, after ? -n * unit : n * unit);
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addAlarm() async {
    final choices = _allDay
        ? <int, String>{
            -540: 'Am Tag um 09:00 Uhr',
            -480: 'Am Tag um 08:00 Uhr',
            900: 'Am Vortag um 09:00 Uhr',
            360: 'Am Vortag um 18:00 Uhr',
            2340: '2 Tage vorher um 09:00 Uhr',
            9540: '1 Woche vorher um 09:00 Uhr',
          }
        : _alarmPresets;
    final picked = await showModalBottomSheet<int>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in choices.entries)
              ListTile(title: Text(e.value), enabled: !_alarms.contains(e.key), onTap: () => Navigator.pop(ctx, e.key)),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Eigene Zeit …'),
              onTap: () async {
                final v = await _customAlarm(ctx);
                if (v != null && ctx.mounted) Navigator.pop(ctx, v);
              },
            ),
          ],
        ),
      ),
    );
    if (picked == null || _alarms.contains(picked)) return;
    setState(() {
      _alarms = [..._alarms, picked]..sort((a, b) => b.compareTo(a));
      _alarmsTouched = true;
    });
  }

  Widget _alarmSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.notifications_outlined),
            const SizedBox(width: 12),
            const Expanded(child: Text('Erinnerungen')),
            TextButton.icon(onPressed: _addAlarm, icon: const Icon(Icons.add), label: const Text('Hinzufügen')),
          ],
        ),
        if (_alarms.isEmpty)
          const Padding(padding: EdgeInsets.only(left: 36), child: Text('Keine Erinnerung')),
        for (final m in _alarms)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.only(left: 36),
            title: Text(alarmLabel(m, allDay: _allDay)),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Entfernen',
              onPressed: () => setState(() {
                _alarms = [..._alarms]..remove(m);
                _alarmsTouched = true;
              }),
            ),
          ),
      ],
    );
  }

  Widget _repeatSection() {
    final kindLabel = const {
      RepeatKind.none: 'Keine',
      RepeatKind.daily: 'Täglich',
      RepeatKind.weekly: 'Wöchentlich',
      RepeatKind.monthly: 'Monatlich',
      RepeatKind.yearly: 'Jährlich',
    };
    final unit = const {
      RepeatKind.daily: 'Tag(e)',
      RepeatKind.weekly: 'Woche(n)',
      RepeatKind.monthly: 'Monat(e)',
      RepeatKind.yearly: 'Jahr(e)',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<RepeatKind>(
          initialValue: _rep.custom ? null : _rep.kind,
          hint: const Text('Benutzerdefiniert (bleibt unverändert)'),
          decoration: const InputDecoration(labelText: 'Wiederholung', border: OutlineInputBorder(), prefixIcon: Icon(Icons.repeat)),
          items: [for (final e in kindLabel.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() {
            if (v == null) return;
            final keepEnd = !_rep.custom;
            _rep = RepeatSpec(
              kind: v,
              interval: keepEnd ? _rep.interval : 1,
              weekdays: v == RepeatKind.weekly ? (keepEnd ? _rep.weekdays : {_start.weekday}) : <int>{},
              end: keepEnd ? _rep.end : RepeatEnd.never,
              count: _rep.count,
              until: _rep.until,
            );
            _repTouched = true;
          }),
        ),
        if (!_rep.custom && _rep.kind != RepeatKind.none) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Alle '),
              SizedBox(
                width: 64,
                child: TextFormField(contextMenuBuilder: federContextMenu, 
                  key: ValueKey('int-${_rep.kind}'),
                  initialValue: '${_rep.interval}',
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                  onChanged: (v) {
                    _rep.interval = (int.tryParse(v) ?? 1).clamp(1, 999).toInt();
                    _repTouched = true;
                  },
                ),
              ),
              Text(' ${unit[_rep.kind]}'),
            ],
          ),
          if (_rep.kind == RepeatKind.weekly) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(CalFormat.weekdays[d - 1]),
                    selected: _rep.weekdays.contains(d),
                    onSelected: (v) => setState(() {
                      v ? _rep.weekdays.add(d) : _rep.weekdays.remove(d);
                      _repTouched = true;
                    }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<RepeatEnd>(
                  initialValue: _rep.end,
                  decoration: const InputDecoration(labelText: 'Endet', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: RepeatEnd.never, child: Text('Nie')),
                    DropdownMenuItem(value: RepeatEnd.count, child: Text('Nach Anzahl')),
                    DropdownMenuItem(value: RepeatEnd.until, child: Text('Am Datum')),
                  ],
                  onChanged: (v) => setState(() {
                    _rep.end = v ?? RepeatEnd.never;
                    _repTouched = true;
                  }),
                ),
              ),
              const SizedBox(width: 8),
              if (_rep.end == RepeatEnd.count)
                SizedBox(
                  width: 96,
                  child: TextFormField(contextMenuBuilder: federContextMenu, 
                    initialValue: '${_rep.count}',
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(labelText: 'Mal', border: OutlineInputBorder()),
                    onChanged: (v) {
                      _rep.count = (int.tryParse(v) ?? 1).clamp(1, 999).toInt();
                      _repTouched = true;
                    },
                  ),
                ),
              if (_rep.end == RepeatEnd.until)
                OutlinedButton(
                  onPressed: _pickUntil,
                  child: Text(CalFormat.date(_rep.until ?? DateTime(_start.year, _start.month + 3, _start.day))),
                ),
            ],
          ),
        ],
      ],
    );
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
    final invite = _canInvite && _peopleTouched;
    if (invite && _people.isNotEmpty && (widget.event?.organizer ?? _myAddr) == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deine Adresse für Einladungen konnte nicht von Nextcloud gelesen werden. Bitte abgleichen und noch einmal versuchen.')));
      return;
    }
    final edit = EventEdit(
      title: title,
      start: _allDay ? CalFormat.day(_start) : _start,
      end: end,
      allDay: _allDay,
      location: _location.text.trim(),
      description: _desc.text.trim(),
      status: _status,
      rrule: _showRepeat ? _saveRrule() : null,
      editRrule: _showRepeat && (widget.event == null || _repTouched),
      alarms: (widget.event == null || _alarmsTouched) ? _alarms : null,
      color: _color,
      editColor: _colorTouched,
      links: (widget.event == null || _linksTouched) ? _links : null,
      people: invite ? _people : null,
      organizer: invite && _people.isNotEmpty ? (widget.event?.organizer ?? _myAddr) : null,
    );
    final nav = Navigator.of(context);
    if (widget.event == null) {
      await repo.create(cal, edit);
    } else if (widget.instanceOnly && widget.occurrence != null) {
      await repo.updateInstance(widget.event!, widget.occurrence!.start, edit);
    } else {
      final moving = cal.url != widget.event!.calendarUrl;
      // Ohne Verbindung wird gar nichts geändert; die Maske bleibt offen.
      if (moving && !await checkMovePossible(context, repo.reachable)) return;
      await repo.update(widget.event!, edit);
      if (moving) {
        final problem = await repo.move(widget.event!, cal).timeout(const Duration(seconds: 25), onTimeout: () => 'Nextcloud antwortet nicht. Bitte prüfe später, in welchem Kalender der Termin liegt.');
        if (problem != null && mounted) await showMoveFailed(context, problem);
      }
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
            if (e != null && e.hasAttendees && !_canInvite)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(widget.instanceOnly ? 'Dieser Termin hat Teilnehmer. Sie gelten für die ganze Serie und bleiben unverändert.' : 'Dieser Termin hat Teilnehmer, die ein anderer eingeladen hat. Teilnehmer und Einladungen bleiben unverändert erhalten.'),
              ),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: _title,
              autofocus: e == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: withPhoneCall(const InputDecoration(labelText: 'Titel', border: OutlineInputBorder()), _title),
            ),
            const SizedBox(height: 12),
            if (e == null || (!widget.instanceOnly && !e.hasAttendees && writable.any((c) => c.url == e.calendarUrl)))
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
                      onChanged: (v) => setState(() {
                        _cal = repo.calendar(v ?? '');
                        if (!_alarmsTouched) {
                          final def = CalAlarmDefaults.of(_cal?.url ?? '');
                          _alarms = def >= 0 ? [def] : [];
                        }
                      }),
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
            if (_showRepeat) ...[
              _repeatSection(),
              const SizedBox(height: 12),
            ],
            _alarmSection(),
            const SizedBox(height: 12),
            Text('Farbe', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            ColorDots(
              selected: _color,
              inheritLabel: 'Farbe des Kalenders',
              onChanged: (c) => setState(() {
                _color = c;
                _colorTouched = true;
              }),
            ),
            const SizedBox(height: 12),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: _location,
              decoration: withPhoneCall(InputDecoration(
                labelText: 'Ort',
                border: const OutlineInputBorder(),
                prefixIcon: ListenableBuilder(
                  listenable: _location,
                  builder: (_, _) => IconButton(
                    key: const Key('event-navigate'),
                    tooltip: 'Navigation starten (Google Maps)',
                    icon: const Icon(Icons.place_outlined),
                    onPressed: _location.text.trim().isEmpty ? null : () => navigateTo(_location.text),
                  ),
                ),
              ), _location),
            ),
            const SizedBox(height: 12),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: _desc,
              minLines: 3,
              maxLines: 8,
              decoration: withPhoneCall(const InputDecoration(labelText: 'Notizen', border: OutlineInputBorder(), alignLabelWithHint: true), _desc),
            ),
            const SizedBox(height: 12),
            if (_canInvite) ...[AttendeesSection(people: _people, myAddress: _myAddr, onChanged: () => _peopleTouched = true, checkBusy: (m) => NextcloudDav.freeBusy(m, _start, _allDay ? DateTime(_end.year, _end.month, _end.day + 1) : _end)), const SizedBox(height: 12)],
            Text('Verknüpfungen', style: Theme.of(context).textTheme.labelLarge),
            LinksSection(links: _links, onChanged: () => _linksTouched = true),
          ],
        ),
      ),
    );
  }
}
