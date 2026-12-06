import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/components/tasks/voice_task_sheet.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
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

  var _filter = TaskFilter.all;
  var _sort = TaskSort.due;
  String? _listUrl, _tag;
  var _query = '';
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
          _error = '$e';
        });
      }
    }
  }

  Future<void> _edit([DavTask? t]) async {
    if (_lists.isEmpty) return;
    final ok = await showFullTaskEditor(context, task: t, lists: _lists, preferredListUrl: _listUrl);
    if (ok) await _reload();
  }

  Future<void> _complete(DavTask t) async {
    try {
      await NextcloudDav.updateTask(t, complete: true);
      await _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _tile(DavTask t, DateTime now, {required bool sub}) {
    final scheme = Theme.of(context).colorScheme;
    final overdue = TaskView.isOverdue(t, now);
    final meta = <String>[
      TaskView.dueText(t, now),
      if (t.list != null && _listUrl == null && _lists.length > 1) t.list!,
      for (final g in t.tags) '#$g',
    ];
    final hasFeder = t.links.any(FederLink.isFederUri);
    return ListTile(
      key: Key('task-${t.href ?? t.title}'),
      dense: sub,
      contentPadding: EdgeInsets.only(left: sub ? 40 : 8, right: 8),
      leading: IconButton(
        tooltip: 'Erledigt',
        icon: Icon(Icons.radio_button_unchecked, color: switch (t.priority) {
          1 || 2 || 3 || 4 => scheme.error,
          5 => scheme.tertiary,
          _ => null,
        }),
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
          if (t.rrule != null) const Icon(Icons.repeat, size: 16),
          if (t.alarms.isNotEmpty) const Icon(Icons.notifications_none, size: 16),
          if (t.description != null) const Icon(Icons.notes, size: 16),
          if (hasFeder) const Icon(Icons.link, size: 16),
        ],
      ),
      onTap: () => _edit(t),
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
            ? TextField(
                key: const Key('tasks-search'),
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Aufgaben durchsuchen', border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('Aufgaben'),
        actions: [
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
          IconButton(tooltip: 'Neu laden', icon: const Icon(Icons.refresh), onPressed: _reload),
        ],
      ),
      floatingActionButton: _lists.isEmpty
          ? null
          : FloatingActionButton.extended(key: const Key('tasks-new'), onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Neue Aufgabe')),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                for (final e in _filterNames.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(key: Key('tasks-filter-${e.key.name}'), label: Text(e.value), selected: _filter == e.key, onSelected: (_) => setState(() => _filter = e.key)),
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
            child: _loading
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
                        for (final n in nodes) ...[
                          _tile(n.task, now, sub: false),
                          for (final c in n.children) _tile(c, now, sub: true),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
