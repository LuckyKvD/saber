import 'dart:async';
import 'package:saber/data/net_errors.dart';
import 'package:saber/components/move_failed.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import '../wheel_picker.dart';
import 'package:saber/components/phone_call_button.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/components/tasks/color_dots.dart';
import 'package:saber/components/tasks/feder_link_picker.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/tasks/task_repeat.dart';
import 'package:saber/data/tasks/task_text_parser.dart';

/// Aufgabe anlegen ([task] null) oder bearbeiten: Titel, Beschreibung, Beginn und Fälligkeit
/// (minutengenau), Priorität, Fortschritt, Wiederholung, Erinnerungen, Tags, Unteraufgaben
/// und Verweise auf Feder-Inhalte. Gibt `true` zurück, wenn etwas gespeichert/geändert wurde.
Future<bool> showFullTaskEditor(
  BuildContext context, {
  DavTask? task,
  required List<DavCollection> lists,
  String? preferredListUrl,
  String? parentUid,
  String? initialText,
  String? initialDesc,
  List<String>? initialLinks,
  DateTime? initialDue,
  bool initialDueHasTime = false,
}) async {
  final r = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    barrierDismissible: false,
    builder: (_) => TaskEditor(task: task, lists: lists, preferredListUrl: preferredListUrl, parentUid: parentUid, initialText: initialText, initialDesc: initialDesc, initialLinks: initialLinks, initialDue: initialDue, initialDueHasTime: initialDueHasTime),
  );
  return r == true;
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({super.key, this.task, required this.lists, this.preferredListUrl, this.parentUid, this.initialText, this.initialDesc, this.initialLinks, this.initialDue, this.initialDueHasTime = false});

  final DavTask? task;
  final List<DavCollection> lists;
  final String? preferredListUrl;
  final String? parentUid;
  final String? initialText;

  /// Vorgabe für Beschreibung und Feder-Verknüpfungen einer neuen Aufgabe (z. B. aus einer Mail).
  final String? initialDesc;
  final List<String>? initialLinks;

  /// Vorgabe für die Fälligkeit einer neuen Aufgabe (z. B. aus einem KI-Vorschlag).
  final DateTime? initialDue;
  final bool initialDueHasTime;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final TextEditingController _title;
  late final TextEditingController _desc;
  final _subInput = TextEditingController();
  final _tagInput = TextEditingController();
  final _titleFocus = FocusNode();

  DateTime? _start, _due;
  var _startTime = false, _dueTime = false;
  var _prio = 0;
  var _percent = 0.0;
  String? _rrule;
  var _alarms = <int>[];
  var _tags = <String>[];
  var _links = <String>[];
  DavCollection? _list;

  /// Die bisherige Liste einer vorhandenen Aufgabe (zum Verschieben).
  DavCollection? _from;
  int? _color;
  var _dueTouched = false, _prioTouched = false;

  List<DavTask> _subs = [];
  final _newSubs = <_NewSub>[];

  var _busy = false;
  String? _error, _note;

  DavTask? get _task => widget.task;

  @override
  void initState() {
    super.initState();
    final t = _task;
    _title = TextEditingController(text: t?.title ?? widget.initialText ?? '');
    _desc = TextEditingController(text: t?.description ?? widget.initialDesc ?? '');
    if (t == null) _links = [...?widget.initialLinks];
    if (t != null) {
      _start = t.start;
      _startTime = t.startHasTime;
      _due = t.due;
      _dueTime = t.dueHasTime;
      _prio = _bucket(t.priority);
      _percent = t.percent.toDouble();
      _rrule = t.rrule;
      _alarms = [...t.alarms];
      _tags = [...t.tags];
      _links = [...t.links];
      _color = t.color;
      _dueTouched = _prioTouched = true;
    }
    final wanted = t?.listUrl ?? widget.preferredListUrl ?? DefaultTargets.taskList();
    _list = widget.lists.where((c) => wanted != null && DefaultTargets.sameUrl(c.url.toString(), wanted)).firstOrNull ?? widget.lists.firstOrNull;
    if (t != null) {
      _from = widget.lists.where((c) => t.listUrl != null ? DefaultTargets.sameUrl(c.url.toString(), t.listUrl!) : c.name == t.list).firstOrNull;
      if (_from != null) _list = _from;
    }
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) setState(_recognize);
    });
    if (t == null && widget.initialDue != null) {
      _due = widget.initialDue;
      _dueTime = widget.initialDueHasTime;
      _dueTouched = true;
    } else if (t == null && widget.initialText != null) {
      _recognize();
    }
    _loadSubs();
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _subInput.dispose();
    _tagInput.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  static int _bucket(int p) => p <= 0 ? 0 : (p <= 4 ? 1 : (p == 5 ? 5 : 9));

  Future<void> _loadSubs() async {
    final t = _task;
    if (t == null || t.uid == null || _list == null) return;
    try {
      final all = await NextcloudDav.fetchOpenTasks(_list!);
      if (!mounted) return;
      setState(() => _subs = [for (final x in all) if (x.parentUid == t.uid) x]);
    } catch (_) {}
  }

  /// Datum, Uhrzeit, Dringlichkeit und #Tags aus dem Titel in die Felder übernehmen.
  void _recognize() {
    final r = TaskTextParser.parse(_title.text, DateTime.now());
    if (!r.foundAnything) return;
    final useDue = r.due != null && !_dueTouched;
    if (r.due != null && !useDue) return; // Datum steht schon fest: Titel nicht anfassen
    final done = <String>[];
    if (useDue) {
      _due = r.due;
      _dueTime = r.hasTime;
      done.add('fällig ${_fmtDate(r.due!)}${r.hasTime ? ' ${_fmtTime(r.due!)}' : ''}');
    }
    if (r.priority != 0 && !_prioTouched) {
      _prio = r.priority;
      done.add(r.priority == 1 ? 'hohe Priorität' : (r.priority == 5 ? 'mittlere Priorität' : 'niedrige Priorität'));
    }
    for (final g in r.tags) {
      if (!_tags.contains(g)) _tags.add(g);
    }
    if (r.tags.isNotEmpty) done.add(r.tags.map((e) => '#$e').join(' '));
    _title.text = r.title;
    _note = done.isEmpty ? null : 'Übernommen: ${done.join(' · ')}';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _fmtDate(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
  static String _fmtTime(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  Future<void> _pickDate({required bool due}) async {
    final cur = (due ? _due : _start) ?? DateTime.now();
    final d = await wheelDate(context: context, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d == null) return;
    setState(() {
      final n = DateTime(d.year, d.month, d.day, cur.hour, cur.minute);
      if (due) {
        _due = n;
        _dueTouched = true;
      } else {
        _start = n;
      }
    });
  }

  Future<void> _pickTime({required bool due}) async {
    final cur = (due ? _due : _start) ?? DateTime.now();
    final t = await wheelTime(context: context, initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute));
    if (t == null) return;
    setState(() {
      final n = DateTime(cur.year, cur.month, cur.day, t.hour, t.minute);
      if (due) {
        _due = n;
        _dueTouched = true;
      } else {
        _start = n;
      }
    });
  }

  void _setQuick(int days) {
    final n = DateTime.now();
    final base = DateTime(n.year, n.month, n.day + days, _due != null && _dueTime ? _due!.hour : 0, _due != null && _dueTime ? _due!.minute : 0);
    setState(() {
      _due = base;
      _dueTouched = true;
    });
  }

  Widget _whenRow({
    required String label,
    required DateTime? value,
    required bool hasTime,
    required bool due,
  }) {
    final on = value != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: Key(due ? 'task-due-switch' : 'task-start-switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label),
          value: on,
          onChanged: (v) => setState(() {
            final n = DateTime.now();
            final d = v ? DateTime(n.year, n.month, n.day) : null;
            if (due) {
              _due = d;
              _dueTime = false;
              _dueTouched = true;
            } else {
              _start = d;
              _startTime = false;
            }
          }),
        ),
        if (on)
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(onPressed: () => _pickDate(due: due), child: Text(_fmtDate(value))),
              if (hasTime) OutlinedButton(onPressed: () => _pickTime(due: due), child: Text(_fmtTime(value))),
              TextButton(
                onPressed: () => setState(() {
                  final h = !hasTime;
                  if (due) {
                    _dueTime = h;
                    if (h) _due = DateTime(value.year, value.month, value.day, 9);
                    if (!h) _due = DateTime(value.year, value.month, value.day);
                    _dueTouched = true;
                  } else {
                    _startTime = h;
                    if (h) _start = DateTime(value.year, value.month, value.day, 9);
                    if (!h) _start = DateTime(value.year, value.month, value.day);
                  }
                }),
                child: Text(hasTime ? 'ohne Uhrzeit' : 'Uhrzeit'),
              ),
            ],
          ),
        if (due)
          Wrap(
            spacing: 6,
            children: [
              ActionChip(label: const Text('Heute'), onPressed: () => _setQuick(0)),
              ActionChip(label: const Text('Morgen'), onPressed: () => _setQuick(1)),
              ActionChip(label: const Text('In einer Woche'), onPressed: () => _setQuick(7)),
            ],
          ),
      ],
    );
  }

  static String _alarmText(int m) {
    if (m <= 0) return 'Zum Zeitpunkt';
    if (m < 60) return '$m Min. vorher';
    if (m < 1440) return '${m ~/ 60} Std. vorher';
    return '${m ~/ 1440} Tag${m ~/ 1440 == 1 ? '' : 'e'} vorher';
  }

  Future<void> _addAlarm() async {
    const options = [0, 5, 10, 15, 30, 60, 120, 1440, 2880];
    final m = await showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Erinnerung'),
        children: [
          for (final o in options)
            if (!_alarms.contains(o)) SimpleDialogOption(onPressed: () => Navigator.of(c).pop(o), child: Text(_alarmText(o))),
        ],
      ),
    );
    if (m != null) setState(() => _alarms = ([..._alarms, m]..sort((a, b) => b.compareTo(a))));
  }

  /// Text im Unteraufgaben-Feld als vorgemerkte Unteraufgabe übernehmen.
  void _commitSub() {
    final v = _subInput.text.trim();
    if (v.isEmpty) {
      _subInput.clear();
      return;
    }
    // Datum, Uhrzeit, Dringlichkeit und Tags im Satz werden wie beim Titel erkannt
    final r = TaskTextParser.parse(v, DateTime.now());
    setState(() => _newSubs.add(_NewSub(r.title, r.due, r.hasTime, r.priority, r.tags)));
    _subInput.clear();
  }

  void _addTag(String raw) {
    for (final p in raw.split(RegExp(r'[,\s]+'))) {
      final t = p.replaceFirst('#', '').trim();
      if (t.isNotEmpty && !_tags.contains(t)) _tags.add(t);
    }
    _tagInput.clear();
    setState(() {});
  }

  Future<void> _addLink() async {
    final l = await pickFederLink(context);
    if (l != null && !_links.contains(l.uri)) setState(() => _links.add(l.uri));
  }

  /// Datei vom Gerät wählen, verschlüsselt in Feder ablegen (Sync zur Nextcloud) und verknüpfen.
  Future<void> _attachFile() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.any);
      if (f == null) return;
      setState(() => _busy = true);
      final path = await Attachments.add(f.name, await f.readAsBytes());
      if (mounted) {
        setState(() {
          _busy = false;
          _links.add(FederLink(path).uri);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _openLink(FederLink fl) async {
    if (fl.kind == FederLinkKind.file) {
      await openAttachment(context, fl.path);
    } else {
      unawaited(openFederLink(context, fl));
    }
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  DavTask _build() => DavTask(
    title: _title.text.trim(),
    description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
    start: _start,
    startHasTime: _startTime,
    due: _due,
    dueHasTime: _dueTime,
    priority: _prio,
    percent: _percent.round().clamp(0, 100),
    tags: _tags,
    rrule: _rrule,
    alarms: ([..._alarms]..sort((a, b) => b.compareTo(a))),
    parentUid: _task?.parentUid ?? widget.parentUid,
    links: _links,
    color: _color,
    uid: _task?.uid,
    href: _task?.href,
    list: _task?.list,
    listUrl: _task?.listUrl,
  );

  Future<void> _save() async {
    _commitSub();
    if (_tagInput.text.trim().isNotEmpty) _addTag(_tagInput.text);
    setState(_recognize);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Bitte einen Titel eingeben.');
      return;
    }
    if (_alarms.isNotEmpty && _due == null && _start == null) {
      setState(() => _error = 'Erinnerungen brauchen ein Datum (Beginn oder Fällig).');
      return;
    }
    final t = _build();
    await _run(() async {
      final old = _task;
      if (old == null) {
        final list = _list;
        if (list == null) throw StateError('Keine Aufgabenliste verfügbar.');
        final uid = await NextcloudDav.addTask(list, t);
        for (final s in _newSubs) {
          await NextcloudDav.addTask(list, s.toTask(uid));
        }
      } else {
        await NextcloudDav.saveTask(t);
        if (t.percent >= 100) await NextcloudDav.updateTask(t, complete: true);
        var list = _list;
        final from = _from;
        if (from != null && list != null && list.url != from.url) {
          String? problem;
          if (await isOfflineNow()) {
            problem = moveOffline;
          } else {
            try {
              await NextcloudDav.moveTask(t, from, list);
              _from = list;
            } on Object catch (e) {
              problem = NetErrors.isOffline(e) ? moveOffline : '$e';
            }
          }
          if (problem != null) {
            list = from;
            if (mounted) await showMoveFailed(context, problem);
          }
        }
        if (_newSubs.isNotEmpty && old.uid != null && list != null) {
          for (final s in _newSubs) {
            await NextcloudDav.addTask(list, s.toTask(old.uid!));
          }
        }
      }
    });
  }

  Widget _section(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        child,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = _task;
    final size = MediaQuery.sizeOf(context);
    final repeatChoices = <String?, String>{null: 'Keine', for (final e in TaskRepeat.presets.entries) e.value: e.key};
    if (_rrule != null && !repeatChoices.containsKey(_rrule)) repeatChoices[_rrule] = 'Benutzerdefiniert (bleibt erhalten)';

    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.94),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
              child: Row(
                children: [
                  Expanded(child: Text(t == null ? 'Neue Aufgabe' : (t.isSub ? 'Unteraufgabe bearbeiten' : 'Aufgabe bearbeiten'), style: Theme.of(context).textTheme.titleLarge)),
                  IconButton(key: const Key('task-close'), icon: const Icon(Icons.close), onPressed: _busy ? null : () => Navigator.of(context).pop(false)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(contextMenuBuilder: federContextMenu, 
                      key: const Key('task-title'),
                      controller: _title,
                      focusNode: _titleFocus,
                      autofocus: t == null && widget.initialText == null,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: withPhoneCall(const InputDecoration(labelText: 'Titel', helperText: 'Datum, Uhrzeit, „dringend“ und #Tags im Satz werden erkannt'), _title),
                      onChanged: (_) {
                        if (_note != null) setState(() => _note = null);
                      },
                      onSubmitted: (_) => setState(_recognize),
                    ),
                    if (_note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(_note!, key: const Key('task-recognized'), style: TextStyle(color: scheme.primary)),
                      ),
                    if (t == null || (_from != null && !t.isSub && widget.lists.length > 1))
                      _section(
                        'Aufgabenliste',
                        DropdownButton<DavCollection>(
                          isExpanded: true,
                          value: _list,
                          hint: const Text('Aufgabenliste'),
                          items: [for (final k in widget.lists) DropdownMenuItem(value: k, child: Text(k.name))],
                          onChanged: (v) => setState(() => _list = v),
                        ),
                      )
                    else if (t.list != null)
                      Padding(padding: const EdgeInsets.only(top: 12), child: Text('Liste: ${t.list}')),
                    const SizedBox(height: 8),
                    TextField(contextMenuBuilder: federContextMenu, 
                      key: const Key('task-desc'),
                      controller: _desc,
                      minLines: 2,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: withPhoneCall(const InputDecoration(labelText: 'Beschreibung / Notizen'), _desc),
                    ),
                    const SizedBox(height: 8),
                    _whenRow(label: 'Beginn', value: _start, hasTime: _startTime, due: false),
                    _whenRow(label: 'Fällig', value: _due, hasTime: _dueTime, due: true),
                    _section(
                      'Priorität',
                      SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 1, label: Text('Hoch')),
                          ButtonSegment(value: 5, label: Text('Mittel')),
                          ButtonSegment(value: 9, label: Text('Niedrig')),
                          ButtonSegment(value: 0, label: Text('Keine')),
                        ],
                        selected: {_prio},
                        onSelectionChanged: (v) => setState(() {
                          _prio = v.first;
                          _prioTouched = true;
                        }),
                      ),
                    ),
                    _section('Farbe', ColorDots(selected: _color, inheritLabel: 'Farbe der Liste', onChanged: (c) => setState(() => _color = c))),
                    _section(
                      'Fortschritt: ${_percent.round()} %',
                      Slider(key: const Key('task-percent'), value: _percent, min: 0, max: 100, divisions: 20, label: '${_percent.round()} %', onChanged: (v) => setState(() => _percent = v)),
                    ),
                    _section(
                      'Wiederholung',
                      DropdownButton<String?>(
                        key: const Key('task-repeat'),
                        isExpanded: true,
                        value: _rrule,
                        items: [for (final e in repeatChoices.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                        onChanged: (v) => setState(() => _rrule = v),
                      ),
                    ),
                    _section(
                      'Erinnerungen',
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final m in _alarms) InputChip(label: Text(_alarmText(m)), onDeleted: () => setState(() => _alarms.remove(m))),
                          ActionChip(key: const Key('task-add-alarm'), avatar: const Icon(Icons.add_alert_outlined, size: 18), label: const Text('Hinzufügen'), onPressed: _addAlarm),
                        ],
                      ),
                    ),
                    _section(
                      'Tags',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_tags.isNotEmpty)
                            Wrap(
                              spacing: 6,
                              children: [for (final g in _tags) InputChip(label: Text('#$g'), onDeleted: () => setState(() => _tags.remove(g)))],
                            ),
                          TextField(contextMenuBuilder: federContextMenu, 
                            key: const Key('task-tag-input'),
                            controller: _tagInput,
                            decoration: const InputDecoration(hintText: 'Tag eingeben, Enter', isDense: true),
                            onSubmitted: _addTag,
                          ),
                        ],
                      ),
                    ),
                    _section(
                        'Unteraufgaben',
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final s in _subs)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: IconButton(
                                  icon: const Icon(Icons.radio_button_unchecked),
                                  tooltip: 'Erledigt',
                                  onPressed: () async {
                                    try {
                                      await NextcloudDav.updateTask(s, complete: true);
                                      if (mounted) setState(() => _subs.remove(s));
                                    } catch (e) {
                                      if (mounted) setState(() => _error = '$e');
                                    }
                                  },
                                ),
                                title: Text(s.title),
                                onTap: () async {
                                  final ok = await showFullTaskEditor(context, task: s, lists: widget.lists, preferredListUrl: s.listUrl);
                                  if (ok) await _loadSubs();
                                },
                              ),
                            for (final s in _newSubs)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.subdirectory_arrow_right),
                                title: Text(s.title),
                                subtitle: s.due == null ? const Text('ohne Datum – Antippen zum Setzen') : Text('${_fmtDate(s.due!)}${s.hasTime ? ' ${_fmtTime(s.due!)}' : ''}'),
                                onTap: () async {
                                  final cur = s.due ?? DateTime.now();
                                  final d = await wheelDate(context: context, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2100));
                                  if (d == null || !mounted) return;
                                  final t = await wheelTime(context: context, initialTime: TimeOfDay(hour: s.hasTime ? cur.hour : 9, minute: s.hasTime ? cur.minute : 0));
                                  setState(() {
                                    s.due = DateTime(d.year, d.month, d.day, t?.hour ?? 0, t?.minute ?? 0);
                                    s.hasTime = t != null;
                                  });
                                },
                                trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _newSubs.remove(s))),
                              ),
                            TextField(contextMenuBuilder: federContextMenu, 
                              key: const Key('task-sub-input'),
                              controller: _subInput,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: InputDecoration(
                                hintText: 'Unteraufgabe hinzufügen',
                                isDense: true,
                                suffixIcon: IconButton(key: const Key('task-sub-add'), icon: const Icon(Icons.add_circle_outline), onPressed: _commitSub),
                              ),
                              onSubmitted: (_) => _commitSub(),
                            ),
                          ],
                        ),
                      ),
                    _section(
                      'Verknüpfungen',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final u in _links)
                            Builder(
                              builder: (c) {
                                final fl = FederLink.tryParse(u);
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(fl == null ? Icons.link : (fl.kind == FederLinkKind.file ? Icons.attach_file : Icons.open_in_new)),
                                  title: Text(fl?.label ?? u, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: fl == null ? null : Text(fl.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  onTap: fl == null ? null : () => _openLink(fl),
                                  trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _links.remove(u))),
                                );
                              },
                            ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              children: [
                                TextButton.icon(key: const Key('task-add-link'), icon: const Icon(Icons.add_link), label: const Text('Feder-Inhalt verknüpfen'), onPressed: _addLink),
                                TextButton.icon(key: const Key('task-add-file'), icon: const Icon(Icons.attach_file), label: const Text('Datei anhängen'), onPressed: _busy ? null : _attachFile),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!, style: TextStyle(color: scheme.error)),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                children: [
                  if (t != null) ...[
                    TextButton(onPressed: _busy ? null : () => _run(() => NextcloudDav.deleteTask(t.href!, title: t.title)), child: const Text('Löschen')),
                    TextButton(onPressed: _busy ? null : () => _run(() => NextcloudDav.updateTask(t, complete: true)), child: const Text('Erledigt')),
                  ],
                  TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Abbrechen')),
                  FilledButton(key: const Key('task-save'), onPressed: _busy ? null : _save, child: Text(_busy ? '…' : 'Speichern')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vorgemerkte Unteraufgabe im Editor (wird beim Speichern angelegt).
class _NewSub {
  _NewSub(this.title, this.due, this.hasTime, this.priority, this.tags);

  final String title;
  DateTime? due;
  bool hasTime;
  final int priority;
  final List<String> tags;

  DavTask toTask(String parentUid) => DavTask(title: title, due: due, dueHasTime: hasTime, priority: priority, tags: tags, parentUid: parentUid);
}
