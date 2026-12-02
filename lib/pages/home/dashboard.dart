import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/home.dart';

/// Eine zuletzt bearbeitete Datei für die Startseite.
class DashRecent {
  const DashRecent(this.kind, this.path, this.modified);

  /// `doc`, `sheet` oder `note`.
  final String kind;

  /// Pfad ohne Endung.
  final String path;
  final DateTime modified;
}

/// Feder-Startseite: Termine und Aufgaben der nächsten Tage aus Nextcloud,
/// zuletzt bearbeitete Dateien und Sprünge in die Bereiche.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  /// Wie viele Kalendertage (ab heute) Termine und Aufgaben gezeigt werden.
  static const days = 3;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver {
  static final _log = Logger('Dashboard');

  List<DavEvent> _events = const [];
  List<DavTask> _tasks = const [];
  List<DashRecent> _recent = const [];
  String? _error;
  var _loading = false;
  DateTime? _stand;

  static const _wd = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const _mon = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readCache();
    unawaited(_loadRecent());
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadRecent());
      unawaited(_refresh());
    }
  }

  // ----------------------------------------------------------------- Daten

  void _readCache() {
    try {
      final raw = stows.dashCache.value;
      if (raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _events = [for (final e in (j['e'] as List)) DavEvent.fromJson((e as Map).cast<String, dynamic>())];
      _tasks = [for (final e in (j['t'] as List)) DavTask.fromJson((e as Map).cast<String, dynamic>())];
      _stand = DateTime.fromMillisecondsSinceEpoch(j['s'] as int);
    } catch (e) {
      _log.warning('Zwischenspeicher der Startseite unlesbar: $e');
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    final reason = NextcloudDav.notReadyReason();
    final cals = stows.dashCalendars.value;
    final lists = stows.dashTaskLists.value;
    if (reason != null || (cals.isEmpty && lists.isEmpty)) {
      if (mounted) setState(() => _error = reason);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final today = DateTime.now();
      final from = DateTime(today.year, today.month, today.day);
      final to = DateTime(from.year, from.month, from.day + DashboardPage.days);
      final events = <DavEvent>[];
      final tasks = <DavTask>[];
      if (cals.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.event).timeout(const Duration(seconds: 15))) {
          if (!cals.contains(c.url.toString())) continue;
          events.addAll(await NextcloudDav.fetchEvents(c, from, to).timeout(const Duration(seconds: 15)));
        }
      }
      if (lists.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.task).timeout(const Duration(seconds: 15))) {
          if (!lists.contains(c.url.toString())) continue;
          tasks.addAll(await NextcloudDav.fetchOpenTasks(c).timeout(const Duration(seconds: 15)));
        }
      }
      events.sort((a, b) => a.start.compareTo(b.start));
      final now = DateTime.now();
      stows.dashCache.value = jsonEncode({
        'e': [for (final e in events) e.toJson()],
        't': [for (final t in tasks) t.toJson()],
        's': now.millisecondsSinceEpoch,
      });
      if (!mounted) return;
      setState(() {
        _events = events;
        _tasks = tasks;
        _stand = now;
      });
    } catch (e, st) {
      _log.warning('Startseite: Abruf fehlgeschlagen: $e', e, st);
      if (mounted) setState(() => _error = 'Abruf nicht möglich (zeige letzten Stand). $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadRecent() async {
    final found = <DashRecent>[];
    Future<void> scan(String dir, String ext, String kind, {String? skip}) async {
      final d = Directory('${FileManager.documentsDirectory}$dir');
      if (!d.existsSync()) return;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is! File || !e.path.endsWith(ext)) continue;
        if (skip != null && e.path.contains(skip)) continue;
        final rel = e.path.substring(FileManager.documentsDirectory.length).replaceAll(Platform.pathSeparator, '/');
        found.add(DashRecent(kind, rel.substring(0, rel.length - ext.length), e.lastModifiedSync()));
      }
    }

    try {
      await scan(Documents.root, Documents.extension, 'doc', skip: '/${Documents.templatesName}/');
      await scan(Sheets.root, Sheets.extension, 'sheet');
      for (final p in stows.recentFiles.value) {
        final f = FileManager.getFile('$p.sbn2');
        if (f.existsSync()) found.add(DashRecent('note', p, f.lastModifiedSync()));
      }
    } catch (e) {
      _log.warning('Zuletzt bearbeitet nicht lesbar: $e');
    }
    found.sort((a, b) => b.modified.compareTo(a.modified));
    if (mounted) setState(() => _recent = found.take(6).toList());
  }

  // --------------------------------------------------------------- Hilfen

  static String _two(int n) => n.toString().padLeft(2, '0');
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  String _dayLabel(DateTime d) {
    final today = _day(DateTime.now());
    final diff = _day(d).difference(today).inDays;
    final date = '${_wd[d.weekday - 1]}, ${d.day}. ${_mon[d.month - 1]}';
    if (diff == 0) return 'Heute · $date';
    if (diff == 1) return 'Morgen · $date';
    return date;
  }

  void _go(String subpage) => context.go('${RoutePaths.prefixOfHome}/$subpage');

  Future<void> _open(DashRecent r) async {
    switch (r.kind) {
      case 'doc':
        await context.push(RoutePaths.docPath(r.path));
      case 'sheet':
        await context.push(RoutePaths.sheetPath(r.path));
      default:
        await context.push(RoutePaths.editFilePath(r.path));
    }
    unawaited(_loadRecent());
  }

  Future<void> _choose() async {
    if (NextcloudDav.notReadyReason() != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Du bist nicht bei Nextcloud angemeldet.')));
      return;
    }
    List<DavCollection> cals, lists;
    try {
      cals = await NextcloudDav.fetchCollections(NcKind.event);
      lists = await NextcloudDav.fetchCollections(NcKind.task);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    final selCal = stows.dashCalendars.value.toSet();
    final selList = stows.dashTaskLists.value.toSet();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Startseite: was anzeigen?'),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text('Kalender', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final k in cals)
                  CheckboxListTile(
                    dense: true,
                    title: Text(k.name),
                    value: selCal.contains(k.url.toString()),
                    onChanged: (v) => set(() => v == true ? selCal.add(k.url.toString()) : selCal.remove(k.url.toString())),
                  ),
                const SizedBox(height: 8),
                const Text('Aufgabenlisten', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final k in lists)
                  CheckboxListTile(
                    dense: true,
                    title: Text(k.name),
                    value: selList.contains(k.url.toString()),
                    onChanged: (v) => set(() => v == true ? selList.add(k.url.toString()) : selList.remove(k.url.toString())),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    stows.dashCalendars.value = selCal.toList();
    stows.dashTaskLists.value = selList.toList();
    await _refresh();
  }

  // --------------------------------------------------------------- Bauen

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final nothingChosen = stows.dashCalendars.value.isEmpty && stows.dashTaskLists.value.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_wd[now.weekday - 1]}, ${now.day}. ${_mon[now.month - 1]} ${now.year}'),
        actions: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(tooltip: 'Aktualisieren', icon: const Icon(Icons.refresh), onPressed: () {
              unawaited(_loadRecent());
              unawaited(_refresh());
            }),
          IconButton(tooltip: 'Kalender und Aufgabenlisten wählen', icon: const Icon(Icons.tune), onPressed: _choose),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          unawaited(_loadRecent());
          await _refresh();
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _jumpRow(cs),
            const SizedBox(height: 12),
            if (_error != null) _note(cs, _error!),
            _card(
              cs,
              Icons.event,
              'Termine',
              nothingChosen
                  ? [_choosePrompt()]
                  : _eventRows(cs),
            ),
            _card(
              cs,
              Icons.checklist,
              'Aufgaben',
              nothingChosen ? [_choosePrompt()] : _taskRows(cs),
            ),
            _card(cs, Icons.history, 'Zuletzt bearbeitet', _recentRows()),
            if (_stand != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Stand Nextcloud: ${_day(_stand!) == _day(now) ? 'heute' : '${_stand!.day}.${_stand!.month}.'} ${_two(_stand!.hour)}:${_two(_stand!.minute)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _choosePrompt() => ListTile(
    leading: const Icon(Icons.add_circle_outline),
    title: const Text('Kalender und Aufgabenlisten wählen'),
    subtitle: const Text('Nur die gewählten werden angezeigt.'),
    onTap: _choose,
  );

  Widget _note(ColorScheme cs, String text) => Card(
    color: cs.errorContainer,
    child: Padding(padding: const EdgeInsets.all(12), child: Text(text, style: TextStyle(color: cs.onErrorContainer))),
  );

  Widget _jumpRow(ColorScheme cs) {
    Widget b(IconData icon, String label, String sub) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: () => _go(sub),
          child: Column(children: [Icon(icon), const SizedBox(height: 4), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)]),
        ),
      ),
    );
    return Row(
      children: [
        b(Icons.auto_stories, 'Tagebuch', HomePage.diarySubpage),
        b(Icons.description, 'Dokumente', HomePage.documentsSubpage),
        b(Icons.table_chart, 'Tabellen', HomePage.sheetsSubpage),
        b(Icons.edit_note, 'Notizen', HomePage.browseSubpage),
        b(Icons.menu_book, 'Lesestube', HomePage.pdfSubpage),
      ],
    );
  }

  Widget _card(ColorScheme cs, IconData icon, String title, List<Widget> rows) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(children: [Icon(icon, color: cs.primary), const SizedBox(width: 8), Text(title, style: Theme.of(context).textTheme.titleMedium)]),
          ),
          ...rows,
        ],
      ),
    ),
  );

  List<Widget> _eventRows(ColorScheme cs) {
    final today = _day(DateTime.now());
    final end = DateTime(today.year, today.month, today.day + DashboardPage.days);
    final byDay = <DateTime, List<DavEvent>>{};
    for (final e in _events) {
      // mehrtägige Termine an jedem Tag im Zeitraum zeigen
      var d = _day(e.start).isBefore(today) ? today : _day(e.start);
      final last = e.allDay ? e.end.subtract(const Duration(seconds: 1)) : e.end;
      do {
        if (d.isBefore(end)) byDay.putIfAbsent(d, () => []).add(e);
        d = DateTime(d.year, d.month, d.day + 1);
      } while (!d.isAfter(_day(last)));
    }
    if (byDay.isEmpty) {
      return [const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Keine Termine in den nächsten Tagen.'))];
    }
    final days = byDay.keys.toList()..sort();
    return [
      for (final d in days) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(_dayLabel(d), style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
        ),
        for (final e in byDay[d]!)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: SizedBox(
              width: 92,
              child: Text(
                e.allDay ? 'ganztägig' : '${_two(e.start.hour)}:${_two(e.start.minute)}–${_two(e.end.hour)}:${_two(e.end.minute)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            title: Text(e.title),
            subtitle: e.location == null ? null : Text(e.location!),
          ),
      ],
    ];
  }

  List<Widget> _taskRows(ColorScheme cs) {
    final today = _day(DateTime.now());
    final end = DateTime(today.year, today.month, today.day + DashboardPage.days);
    final shown = [
      for (final t in _tasks)
        if (t.due != null && t.due!.isBefore(end)) t,
    ]..sort((a, b) => a.due!.compareTo(b.due!));
    final undated = _tasks.where((t) => t.due == null).length;
    final rows = <Widget>[];
    for (final t in shown) {
      final late = t.dueHasTime ? t.due!.isBefore(DateTime.now()) : _day(t.due!).isBefore(today);
      final d = t.due!;
      final when = _day(d) == today
          ? 'heute'
          : '${d.day}.${d.month}.';
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Icon(late ? Icons.error_outline : Icons.radio_button_unchecked, color: late ? cs.error : null),
          title: Text(t.title),
          subtitle: Text(
            '${late ? 'überfällig · ' : ''}$when${t.dueHasTime ? ' ${_two(d.hour)}:${_two(d.minute)}' : ''}${t.list == null ? '' : ' · ${t.list}'}',
            style: late ? TextStyle(color: cs.error) : null,
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      rows.add(const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Keine fälligen Aufgaben in den nächsten Tagen.')));
    }
    if (undated > 0) {
      rows.add(Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Dazu $undated Aufgabe(n) ohne Fälligkeitsdatum.', style: Theme.of(context).textTheme.bodySmall)));
    }
    return rows;
  }

  List<Widget> _recentRows() {
    if (_recent.isEmpty) {
      return [const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Noch nichts bearbeitet.'))];
    }
    IconData icon(String k) => switch (k) {
      'doc' => Icons.description,
      'sheet' => Icons.table_chart,
      _ => Icons.edit_note,
    };
    return [
      for (final r in _recent)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Icon(icon(r.kind)),
          title: Text(r.path.split('/').last),
          subtitle: Text('${r.modified.day}.${r.modified.month}.${r.modified.year} ${_two(r.modified.hour)}:${_two(r.modified.minute)}'),
          onTap: () => _open(r),
        ),
    ];
  }
}
