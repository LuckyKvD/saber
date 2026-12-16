import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';

import '../../components/wheel_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/offline_banner.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/components/tasks/voice_task_sheet.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/tasks/task_text_parser.dart';
import 'package:saber/data/tasks/task_view.dart';

/// Feder: Aufgabenverwaltung – alle offenen Aufgaben aus Nextcloud mit Ansichten
/// (Heute, Überfällig, Woche, ohne Datum), Suche, Listen- und Tag-Filter, Sortierung,
/// Unteraufgaben, Fortschritt und Erledigen per Haken.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  List<DavCollection> _lists = [];
  List<DavTask> _tasks = [];
  var _loading = true;
  String? _error;

  var _showDone = false;
  List<DavTask> _done = [];
  var _doneLoading = false;

  var _filter = TaskFilter.all;
  var _sort = TaskSort.due;
  String? _listUrl, _tag;
  var _query = '';
  final _collapsed = <String>{};
  var _searching = false;
  final _search = TextEditingController();

  static const _filterNames = {
    TaskFilter.all: 'Alle',
    TaskFilter.today: 'Heute',
    TaskFilter.overdue: 'Überfällig',
    TaskFilter.week: '7 Tage',
    TaskFilter.undated: 'Ohne Datum',
  };
  static const _sortNames = {
    TaskSort.due: 'Fälligkeit',
    TaskSort.priority: 'Priorität',
    TaskSort.title: 'Titel',
    TaskSort.list: 'Liste',
  };

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    await NextcloudDav.waitReady();
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) {
      setState(() {
        _loading = false;
        _error = reason;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final lists = await NextcloudDav.fetchCollections(NcKind.task);
      final all = <DavTask>[];
      for (final l in lists) {
        all.addAll(await NextcloudDav.fetchOpenTasks(l));
      }
      if (!mounted) return;
      setState(() {
        _lists = lists;
        _tasks = all;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = NetErrors.isOffline(e) ? NetErrors.note(null) : '$e';
        });
      }
    }
  }

  Future<void> _edit([DavTask? t]) async {
    if (_lists.isEmpty) return;
    final ok = await showFullTaskEditor(context, task: t, lists: _lists, preferredListUrl: _listUrl);
    if (ok) await _reload();
  }

  Future<void> _loadDone() async {
    setState(() => _doneLoading = true);
    try {
      final all = <DavTask>[];
      for (final l in _lists) {
        all.addAll(await NextcloudDav.fetchDoneTasks(l));
      }
      all.sort((a, b) {
        final x = a.completedAt, y = b.completedAt;
        if (x == null && y == null) return a.title.compareTo(b.title);
        if (x == null) return 1;
        if (y == null) return -1;
        return y.compareTo(x);
      });
      if (mounted) setState(() => _done = all);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erledigte Aufgaben nicht lesbar: $e')));
    } finally {
      if (mounted) setState(() => _doneLoading = false);
    }
  }

  /// Erledigt rückgängig machen: Die Aufgabe ist wieder offen.
  Future<void> _reopen(DavTask t) async {
    try {
      await NextcloudDav.updateTask(t, reopen: true);
      await _reload();
      if (_showDone) await _loadDone();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('„${t.title}“ ist wieder offen.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _doneTile(DavTask t) {
    final at = t.completedAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final when = at == null ? 'erledigt' : 'erledigt am ${two(at.day)}.${two(at.month)}.${at.year} ${two(at.hour)}:${two(at.minute)}';
    return ListTile(
      key: Key('done-${t.href ?? t.title}'),
      leading: IconButton(tooltip: 'Wieder offen', icon: const Icon(Icons.check_circle, color: Colors.green), onPressed: () => _reopen(t)),
      title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(decoration: TextDecoration.lineThrough)),
      subtitle: Text([when, if (t.list != null && _lists.length > 1) t.list!].join(' · ')),
      trailing: TextButton(onPressed: () => _reopen(t), child: const Text('Wiederherstellen')),
    );
  }

  Future<void> _complete(DavTask t) async {
    try {
      await NextcloudDav.updateTask(t, complete: true);
      await _reload();
      if (_showDone) await _loadDone();
      // Versehentlich angetippt? Wiederkehrende Aufgaben wandern nur zum nächsten Termin und sind nicht erledigt.
      if (mounted && t.rrule == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('„${t.title}“ erledigt'), action: SnackBarAction(label: 'Rückgängig', onPressed: () => _reopen(t))));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Unteraufgabe direkt unter [t] anlegen (nur Titel; Details danach per Antippen).
  Future<void> _addSub(DavTask t) async {
    final list = _lists.where((l) => l.url.toString() == t.listUrl).firstOrNull;
    if (list == null || t.uid == null) return;
    final c = TextEditingController();
    DateTime? due;
    var withTime = false;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('Unteraufgabe zu „${t.title}“'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('sub-title'),
                controller: c,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(helperText: 'Datum, Uhrzeit, „dringend“, #Tags im Satz werden erkannt'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(due == null ? 'Fällig am …' : '${due!.day}.${due!.month}.${due!.year}${withTime ? ' ${due!.hour.toString().padLeft(2, '0')}:${due!.minute.toString().padLeft(2, '0')}' : ''}'),
                    onPressed: () async {
                      final cur = due ?? DateTime.now();
                      final day = await wheelDate(context: d, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2100));
                      if (day == null || !d.mounted) return;
                      final tm = await wheelTime(context: d, initialTime: TimeOfDay(hour: withTime ? cur.hour : 9, minute: withTime ? cur.minute : 0));
                      set(() {
                        due = DateTime(day.year, day.month, day.day, tm?.hour ?? 0, tm?.minute ?? 0);
                        withTime = tm != null;
                      });
                    },
                  ),
                  if (due != null) TextButton(onPressed: () => set(() => due = null), child: const Text('Datum entfernen')),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Hinzufügen')),
          ],
        ),
      ),
    );
    final text = c.text.trim();
    c.dispose();
    if (ok != true || text.isEmpty) return;
    final r = TaskTextParser.parse(text, DateTime.now());
    try {
      await NextcloudDav.addTask(
        list,
        DavTask(
          title: r.title,
          due: due ?? r.due,
          dueHasTime: due != null ? withTime : r.hasTime,
          priority: r.priority,
          tags: r.tags,
          parentUid: t.uid,
        ),
      );
      _collapsed.remove(t.href ?? t.title);
      await _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  List<Widget> _rows(TaskNode n, DateTime now, int depth) {
    final collapsed = _collapsed.contains(n.task.href ?? n.task.title);
    return [
      _tile(n.task, now, depth: depth, node: n, collapsed: collapsed),
      if (!collapsed) for (final c in n.children) ..._rows(c, now, depth + 1),
    ];
  }

  Widget _tile(DavTask t, DateTime now, {required int depth, required TaskNode node, required bool collapsed}) {
    final sub = depth > 0;
    final scheme = Theme.of(context).colorScheme;
    final overdue = TaskView.isOverdue(t, now);
    final meta = <String>[
      TaskView.dueText(t, now),
      if (t.list != null && _listUrl == null && _lists.length > 1) t.list!,
      for (final g in t.tags) '#$g',
      if (node.openBelow > 0) '${node.openBelow} offen darunter',
    ];
    final hasFeder = t.links.any(FederLink.isFederUri);
    return ListTile(
      key: Key('task-${t.href ?? t.title}'),
      dense: sub,
      contentPadding: EdgeInsets.only(left: 8.0 + 28.0 * depth, right: 8),
      leading: IconButton(
        tooltip: 'Erledigt',
        icon: Icon(Icons.radio_button_unchecked, color: t.shownColor == null ? null : Color(t.shownColor!)),
        onPressed: () => _complete(t),
      ),
      title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(meta.join(' · '), style: TextStyle(color: overdue ? scheme.error : null)),
          if (t.percent > 0) Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(value: t.percent / 100)),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (node.children.isNotEmpty)
            IconButton(
              tooltip: collapsed ? 'Aufklappen' : 'Zuklappen',
              visualDensity: VisualDensity.compact,
              icon: Icon(collapsed ? Icons.expand_more : Icons.expand_less),
              onPressed: () => setState(() {
                final k = t.href ?? t.title;
                if (!_collapsed.remove(k)) _collapsed.add(k);
              }),
            ),
          IconButton(key: Key('add-sub-${t.href ?? t.title}'), tooltip: 'Unteraufgabe hinzufügen', visualDensity: VisualDensity.compact, icon: const Icon(Icons.subdirectory_arrow_right), onPressed: () => _addSub(t)),
          if (t.priority > 0)
            Icon(Icons.flag, size: 16, color: switch (t.priority) {
              1 || 2 || 3 || 4 => scheme.error,
              5 => scheme.tertiary,
              _ => scheme.outline,
            }),
          if (t.pending) const Icon(Icons.cloud_upload_outlined, size: 16, key: Key('task-pending')),
          if (t.rrule != null) const Icon(Icons.repeat, size: 16),
          if (t.alarms.isNotEmpty) const Icon(Icons.notifications_none, size: 16),
          if (t.description != null) const Icon(Icons.notes, size: 16),
          if (hasFeder) const Icon(Icons.link, size: 16),
        ],
      ),
      onTap: () => _edit(t),
    );
  }

  Widget _doneBody() {
    if (_doneLoading) return const Center(child: CircularProgressIndicator());
    final q = _query.trim().toLowerCase();
    final shown = [for (final t in _done) if (q.isEmpty || t.title.toLowerCase().contains(q)) t];
    if (shown.isEmpty) return Center(child: Text(_done.isEmpty ? 'Keine erledigten Aufgaben.' : 'Nichts passt zur Suche.'));
    return RefreshIndicator(
      onRefresh: _loadDone,
      child: ListView(padding: const EdgeInsets.only(bottom: 88), children: [for (final t in shown) _doneTile(t)]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final nodes = TaskView.arrange(_tasks, filter: _filter, listUrl: _listUrl, tag: _tag, query: _query, sort: _sort, now: now);
    final tags = TaskView.tagsOf(_tasks);
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('tasks-search'),
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Aufgaben durchsuchen', border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('Aufgaben'),
        actions: [ScrollActions(children: [
          IconButton(
            tooltip: 'Suchen',
            icon: Icon(_searching ? Icons.search_off : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _query = '';
                _search.clear();
              }
            }),
          ),
          PopupMenuButton<TaskSort>(
            tooltip: 'Sortieren',
            icon: const Icon(Icons.sort),
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (c) => [
              for (final e in _sortNames.entries) CheckedPopupMenuItem(value: e.key, checked: _sort == e.key, child: Text('Nach ${e.value}')),
            ],
          ),
          if (Speech.supported && _lists.isNotEmpty)
            IconButton(
              key: const Key('tasks-voice'),
              tooltip: 'Aufgabe per Sprache',
              icon: const Icon(Icons.mic),
              onPressed: () async {
                if (await captureTaskByVoice(context, lists: _lists, preferredListUrl: _listUrl)) await _reload();
              },
            ),
          IconButton(
            tooltip: 'Neu laden',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              NetErrors.markOnline(); // ausdrücklich neu versuchen
              unawaited(_reload());
            },
          ),
        ])],
      ),
      floatingActionButton: _lists.isEmpty
          ? null
          : FloatingActionButton.extended(key: const Key('tasks-new'), onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Neue Aufgabe')),
      body: Column(
        children: [
          OfflineBanner(prefix: 'task.', onChanged: () => unawaited(_reload())),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                for (final e in _filterNames.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: Key('tasks-filter-${e.key.name}'),
                      label: Text(e.value),
                      selected: !_showDone && _filter == e.key,
                      onSelected: (_) => setState(() {
                        _showDone = false;
                        _filter = e.key;
                      }),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: const Key('tasks-filter-done'),
                    avatar: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Erledigt'),
                    selected: _showDone,
                    onSelected: (_) {
                      setState(() => _showDone = true);
                      _loadDone();
                    },
                  ),
                ),
              ],
            ),
          ),
          if (_lists.length > 1 || tags.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                children: [
                  for (final l in _lists.length > 1 ? _lists : const <DavCollection>[])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(l.name),
                        avatar: const Icon(Icons.list_alt, size: 16),
                        selected: _listUrl == l.url.toString(),
                        onSelected: (v) => setState(() => _listUrl = v ? l.url.toString() : null),
                      ),
                    ),
                  for (final g in tags)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(label: Text('#$g'), selected: _tag == g, onSelected: (v) => setState(() => _tag = v ? g : null)),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _showDone
                ? _doneBody()
                : _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                : nodes.isEmpty
                ? Center(child: Text(_tasks.isEmpty ? 'Keine offenen Aufgaben.' : 'Nichts passt zu diesem Filter.'))
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 88),
                      children: [
                        for (final n in nodes) ..._rows(n, now, 0),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
