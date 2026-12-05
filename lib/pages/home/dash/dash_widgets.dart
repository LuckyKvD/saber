import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/components/shelf/shelf_files.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_util.dart';
import 'package:saber/pages/home/dashboard_edit.dart' show taskPriorityBucket;
import 'package:saber/pages/home/dashboard_month.dart';
import 'package:saber/pages/home/favorites_strip.dart';

bool _registered = false;

/// Meldet die Widget-Typen von Phase 1 an (einmalig).
void registerDashWidgets() {
  if (_registered) return;
  _registered = true;
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.zuletzt,
      name: 'Zuletzt geöffnet',
      description: 'Die zuletzt bearbeiteten Notizbücher als Buchrücken.',
      icon: Icons.history,
      minW: 2,
      minH: 2,
      defW: 6,
      defH: 2,
      maxW: 12,
      maxH: 4,
      builder: _zuletzt,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.favoriten,
      name: 'Favoriten',
      description: 'Notizbücher, Zeitschriften, Bücher der Lesestube, Dokumente und Tabellen mit Cover.',
      icon: Icons.star,
      minW: 2,
      minH: 2,
      defW: 6,
      defH: 2,
      maxW: 12,
      maxH: 5,
      builder: _favoriten,
      settings: _favoritenSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.termine,
      name: 'Termine',
      description: 'Termine aus deinen Nextcloud-Kalendern: heute, 3 oder 7 Tage.',
      icon: Icons.event,
      minW: 2,
      minH: 2,
      defW: 4,
      defH: 6,
      maxW: 12,
      maxH: 14,
      builder: _termine,
      settings: _termineSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.aufgaben,
      name: 'Aufgaben',
      description: 'Fällige Aufgaben aus Nextcloud, abhaken direkt im Widget.',
      icon: Icons.checklist,
      minW: 2,
      minH: 2,
      defW: 4,
      defH: 6,
      maxW: 12,
      maxH: 14,
      builder: _aufgaben,
      settings: _aufgabenSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.monat,
      name: 'Monatskalender',
      description: 'Der Monat mit Terminpunkten. Antippen eines Tages filtert das Termine-Widget.',
      icon: Icons.calendar_month,
      minW: 3,
      minH: 3,
      defW: 4,
      defH: 4,
      maxW: 8,
      maxH: 8,
      builder: _monat,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.kontakte,
      name: 'Kontakt-Favoriten',
      description: 'Avatare deiner Favoriten-Kontakte; Antippen ruft an.',
      icon: Icons.contacts,
      minW: 2,
      minH: 2,
      defW: 3,
      defH: 4,
      maxW: 12,
      maxH: 10,
      builder: _kontakte,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.anrufe,
      name: 'Anrufe',
      description: 'Die letzten Anrufe; Antippen ruft zurück.',
      icon: Icons.phone,
      minW: 2,
      minH: 2,
      defW: 3,
      defH: 4,
      maxW: 12,
      maxH: 10,
      builder: _anrufe,
    ),
  );
}

// ------------------------------------------------------------------ Rahmen

/// Karte mit Kopfzeile; der Inhalt füllt den Rest.
class DashCard extends StatelessWidget {
  const DashCard({super.key, required this.icon, required this.title, required this.child, this.onAdd, this.addTooltip = 'Neu', this.trailing});

  final IconData icon;
  final String title;
  final Widget child;
  final VoidCallback? onAdd;
  final String addTooltip;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: SizedBox(
              height: 36,
              child: Row(
                children: [
                  Icon(icon, color: cs.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall)),
                  ?trailing,
                  if (onAdd != null) IconButton(tooltip: addTooltip, visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 20), onPressed: onAdd),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Lazy Liste aus fertigen Zeilen.
class _Rows extends StatelessWidget {
  const _Rows(this.rows);
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Scrollbar(
    child: ListView.builder(padding: const EdgeInsets.only(bottom: 8), itemCount: rows.length, itemBuilder: (_, i) => rows[i]),
  );
}

/// Kompaktansicht: ein paar Textzeilen.
class _Summary extends StatelessWidget {
  const _Summary(this.lines, {this.onTap});
  final List<String> lines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
        // Passt der Text nicht ganz hinein (kleinste Größe), wird er abgeschnitten statt zu überlaufen.
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (box.maxHeight - 8).clamp(0.0, double.infinity), minWidth: double.infinity),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < lines.length; i++)
                  Text(lines[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: i == 0 ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Padding _hint(String text) => Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(text));

int _int(Map<String, dynamic> s, String k, int def) {
  final v = s[k];
  return v is int ? v : def;
}

List<String> _strings(Object? v) => v is List ? [for (final e in v) if (e is String) e] : const [];

// ---------------------------------------------------------------- Zuletzt

Widget _zuletzt(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    DashCard(icon: Icons.history, title: 'Zuletzt geöffnet', child: const RecentStrip());

/// Zuletzt bearbeitete Notizbücher als Buchrücken.
class RecentStrip extends StatefulWidget {
  const RecentStrip({super.key, this.paths});

  /// Nur für Tests: feste Liste statt der zuletzt geöffneten Dateien.
  final List<String>? paths;

  @override
  State<RecentStrip> createState() => _RecentStripState();
}

class _RecentStripState extends State<RecentStrip> {
  List<String> _paths = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (widget.paths == null) {
      try {
        stows.recentFiles.addListener(_load);
      } on Object {
        // ohne Ablage (Test) keine Aktualisierung
      }
    }
  }

  @override
  void dispose() {
    if (widget.paths == null) {
      try {
        stows.recentFiles.removeListener(_load);
      } on Object {
        // s. o.
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    List<String> l;
    try {
      l = widget.paths ?? await FileManager.getRecentlyAccessed();
    } on Object {
      l = const [];
    }
    if (mounted) setState(() => _paths = l.take(20).toList());
  }

  @override
  Widget build(BuildContext context) {
    if (_paths.isEmpty) return _hint('Noch nichts geöffnet.');
    return LayoutBuilder(
      builder: (context, box) {
        final h = (box.maxHeight - 8).clamp(40.0, 400.0);
        return ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          itemCount: _paths.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final p = _paths[i];
            return SizedBox(
              width: NoteSpineArt.compactWidth,
              child: InkWell(
                key: ValueKey('recent-$p'),
                borderRadius: BorderRadius.circular(5),
                onTap: () => context.push(RoutePaths.editFilePath(p)),
                child: FavSpine(path: p, title: p.substring(p.lastIndexOf('/') + 1), height: h),
              ),
            );
          },
        );
      },
    );
  }
}

// -------------------------------------------------------------- Favoriten

Widget _favoriten(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final only = _strings(item.settings['items']);
  return DashCard(
    icon: Icons.star,
    title: 'Favoriten',
    child: LayoutBuilder(
      builder: (context, box) => FavoritesStrip(
        key: const Key('favorites-strip-widget'),
        only: only,
        height: box.maxHeight.clamp(60.0, 400.0),
        empty: _hint('Keine Favoriten. Markiere Notizen, Tabellen oder Dokumente mit dem Stern.'),
      ),
    ),
  );
}

Future<Map<String, dynamic>?> _favoritenSettings(BuildContext context, DashHost host, DashItem item) async {
  final all = Favorites.instance.all;
  final saved = _strings(item.settings['items']);
  final byKey = {for (final f in all) f.key: f};
  final order = [for (final k in saved) if (byKey.containsKey(k)) k, for (final f in all) if (!saved.contains(f.key)) f.key];
  final checked = saved.isEmpty ? {for (final f in all) f.key} : {for (final k in saved) if (byKey.containsKey(k)) k};
  final res = await showDialog<List<String>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Favoriten: Auswahl und Reihenfolge'),
        content: SizedBox(
          width: 380,
          height: 420,
          child: all.isEmpty
              ? const Text('Noch keine Favoriten. Markiere Einträge mit dem Stern.')
              : ReorderableListView(
                  onReorder: (a, b) => set(() {
                    if (b > a) b--;
                    order.insert(b, order.removeAt(a));
                  }),
                  children: [
                    for (final k in order)
                      CheckboxListTile(
                        key: ValueKey('fav-set-$k'),
                        dense: true,
                        value: checked.contains(k),
                        onChanged: (v) => set(() => v == true ? checked.add(k) : checked.remove(k)),
                        title: Text(byKey[k]!.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        secondary: const Icon(Icons.drag_handle),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('dash-set-ok'),
            onPressed: () {
              final chosen = [for (final k in order) if (checked.contains(k)) k];
              final defaults = [for (final f in all) f.key];
              // Alles in Standardreihenfolge = automatisch (neue Favoriten erscheinen von selbst).
              final auto = chosen.length == defaults.length && [for (var i = 0; i < chosen.length; i++) chosen[i] == defaults[i]].every((e) => e);
              Navigator.pop(c, auto ? <String>[] : chosen);
            },
            child: const Text('Übernehmen'),
          ),
        ],
      ),
    ),
  );
  if (res == null) return null;
  return {...item.settings, 'items': res};
}

// ---------------------------------------------------------------- Termine

List<DavEvent> _calFilter(List<DavEvent> l, List<String> names) => names.isEmpty ? l : [for (final e in l) if (names.contains(e.calendar)) e];

String _eventTime(DavEvent e) => e.allDay ? 'ganztägig' : '${dashTwo(e.start.hour)}:${dashTwo(e.start.minute)}–${dashTwo(e.end.hour)}:${dashTwo(e.end.minute)}';

Widget _termine(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final tage = _int(item.settings, 'tage', 3).clamp(1, 7);
  final names = _strings(item.settings['kal']);
  final today = dashDay(DateTime.now());
  final end = DateTime(today.year, today.month, today.day + tage);
  final filtered = host.filterDay != null && host.filterTargetId == item.id;
  Widget card(Widget body, {Widget? trailing}) => DashCard(
    icon: Icons.event,
    title: filtered ? 'Termine am ${host.filterDay!.day}.${host.filterDay!.month}.' : (tage == 1 ? 'Termine heute' : 'Termine'),
    trailing: trailing,
    onAdd: () => host.editEvent(),
    addTooltip: 'Neuer Termin',
    child: body,
  );
  if (!host.nextcloudChosen) {
    return card(ListTile(leading: const Icon(Icons.add_circle_outline), title: const Text('Kalender und Aufgabenlisten wählen'), subtitle: const Text('Nur die gewählten werden angezeigt.'), onTap: host.chooseSources));
  }
  // Auf einen Tag gefiltert: alle Termine dieses Tages aus dem Monat.
  final source = filtered ? host.monthEvents : host.events;
  final byDay = <DateTime, List<DavEvent>>{};
  for (final e in _calFilter(source, names)) {
    var d = dashDay(e.start).isBefore(today) && !filtered ? today : dashDay(e.start);
    final last = e.allDay ? e.end.subtract(const Duration(seconds: 1)) : e.end;
    do {
      final inRange = filtered ? d == dashDay(host.filterDay!) : d.isBefore(end);
      if (inRange) byDay.putIfAbsent(d, () => []).add(e);
      d = DateTime(d.year, d.month, d.day + 1);
    } while (!d.isAfter(dashDay(last)) && d.difference(today).inDays < 400);
  }
  final days = byDay.keys.toList()..sort();

  if (size.compact && !filtered) {
    final now = DateTime.now();
    final todays = byDay[today] ?? const <DavEvent>[];
    final next = [for (final d in days) for (final e in byDay[d]!) if (!e.end.isBefore(now)) (d, e)].firstOrNull;
    return card(
      _Summary([
        todays.isEmpty ? 'Heute keine Termine' : 'Heute: ${todays.length} Termin${todays.length == 1 ? '' : 'e'}',
        if (next != null) '${next.$1 == today ? '' : '${next.$1.day}.${next.$1.month}. '}${next.$2.allDay ? '' : '${dashTwo(next.$2.start.hour)}:${dashTwo(next.$2.start.minute)} '}${next.$2.title}',
      ]),
    );
  }
  final rows = <Widget>[];
  for (final d in days) {
    rows.add(Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 0), child: Text(dashDayLabel(d), style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600))));
    for (final e in byDay[d]!) {
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: SizedBox(width: size.w <= 3 ? 64 : 86, child: Text(_eventTime(e), style: Theme.of(context).textTheme.bodyMedium)),
          title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([if (e.location != null) e.location!, if (e.calendar != null) e.calendar!, if (e.recurring) 'Serie'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => host.editEvent(e),
        ),
      );
    }
  }
  if (rows.isEmpty) rows.add(_hint(filtered ? 'Keine Termine an diesem Tag.' : (tage == 1 ? 'Keine Termine heute.' : 'Keine Termine in den nächsten $tage Tagen.')));
  return card(
    _Rows(rows),
    trailing: filtered ? IconButton(key: const Key('dash-filter-clear'), tooltip: 'Filter aufheben', visualDensity: VisualDensity.compact, icon: const Icon(Icons.filter_alt_off, size: 20), onPressed: () => host.setFilterDay(null)) : null,
  );
}

Future<Map<String, dynamic>?> _termineSettings(BuildContext context, DashHost host, DashItem item) async {
  final cals = await host.calendarNames();
  if (!context.mounted) return null;
  var tage = _int(item.settings, 'tage', 3);
  final sel = {..._strings(item.settings['kal'])};
  final res = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Termine'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Zeitraum', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final (v, label) in const [(1, 'Heute'), (3, '3 Tage'), (7, '7 Tage')])
                ListTile(
                  key: Key('dash-tage-$v'),
                  dense: true,
                  leading: Icon(tage == v ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  title: Text(label),
                  onTap: () => set(() => tage = v),
                ),
              const SizedBox(height: 8),
              const Text('Kalender (keiner gewählt = alle)', style: TextStyle(fontWeight: FontWeight.bold)),
              if (cals.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Keine Kalender geladen.')),
              for (final n in cals)
                CheckboxListTile(dense: true, title: Text(n), value: sel.contains(n), onChanged: (v) => set(() => v == true ? sel.add(n) : sel.remove(n))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('dash-set-ok'), onPressed: () => Navigator.pop(c, {'tage': tage, 'kal': sel.toList()}), child: const Text('Übernehmen')),
        ],
      ),
    ),
  );
  if (res == null) return null;
  return {...item.settings, ...res};
}

// --------------------------------------------------------------- Aufgaben

Widget _aufgaben(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final list = item.settings['liste'] is String ? item.settings['liste'] as String : '';
  final showDone = item.settings['erledigt'] == true;
  final today = dashDay(DateTime.now());
  final end = DateTime(today.year, today.month, today.day + 3);
  Widget card(Widget body) => DashCard(icon: Icons.checklist, title: list.isEmpty ? 'Aufgaben' : 'Aufgaben · $list', onAdd: () => host.editTask(), addTooltip: 'Neue Aufgabe', child: body);
  if (!host.nextcloudChosen) {
    return card(ListTile(leading: const Icon(Icons.add_circle_outline), title: const Text('Kalender und Aufgabenlisten wählen'), subtitle: const Text('Nur die gewählten werden angezeigt.'), onTap: host.chooseSources));
  }
  final all = [for (final t in host.tasks) if (list.isEmpty || t.list == list) t];
  final shown = [for (final t in all) if (t.due != null && t.due!.isBefore(end)) t]
    ..sort((a, b) {
      final d = dashDay(a.due!).compareTo(dashDay(b.due!));
      if (d != 0) return d;
      final p = a.priorityRank.compareTo(b.priorityRank);
      if (p != 0) return p;
      final t = a.due!.compareTo(b.due!);
      return t != 0 ? t : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
  final undated = all.where((t) => t.due == null).length;

  if (size.compact) {
    return card(
      _Summary([
        shown.isEmpty ? 'Nichts fällig' : '${shown.length} fällig',
        if (shown.isNotEmpty) shown.first.title,
      ]),
    );
  }
  final rows = <Widget>[];
  for (final t in shown) {
    final late = t.dueHasTime ? t.due!.isBefore(DateTime.now()) : dashDay(t.due!).isBefore(today);
    final d = t.due!;
    final when = dashDay(d) == today ? 'heute' : '${d.day}.${d.month}.';
    rows.add(
      ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.only(left: 4, right: 0),
        leading: Checkbox(value: false, onChanged: t.href == null ? null : (_) => host.completeTask(t)),
        title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${late ? 'überfällig · ' : ''}$when${t.dueHasTime ? ' ${dashTwo(d.hour)}:${dashTwo(d.minute)}' : ''}${t.list == null ? '' : ' · ${t.list}'}',
          style: late ? TextStyle(color: cs.error) : null,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: size.w <= 2
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<int>(
                    tooltip: 'Priorität',
                    icon: Icon(
                      t.priority == 0 ? Icons.outlined_flag : Icons.flag,
                      size: 20,
                      color: switch (taskPriorityBucket(t.priority)) { 1 => cs.error, 5 => Colors.orange, 9 => cs.primary, _ => null },
                    ),
                    onSelected: t.href == null ? null : (v) => host.setPriority(t, v),
                    itemBuilder: (c) => const [
                      PopupMenuItem(value: 1, child: Text('Hoch')),
                      PopupMenuItem(value: 5, child: Text('Mittel')),
                      PopupMenuItem(value: 9, child: Text('Niedrig')),
                      PopupMenuItem(value: 0, child: Text('Keine')),
                    ],
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Neu terminieren',
                    icon: const Icon(Icons.event_repeat, size: 20),
                    onSelected: (v) => host.rescheduleTask(t, v),
                    itemBuilder: (c) => const [
                      PopupMenuItem(value: 'today', child: Text('Heute')),
                      PopupMenuItem(value: 'tomorrow', child: Text('Morgen')),
                      PopupMenuItem(value: 'day2', child: Text('Übermorgen')),
                      PopupMenuItem(value: 'week', child: Text('In einer Woche')),
                      PopupMenuItem(value: 'pick', child: Text('Datum wählen …')),
                    ],
                  ),
                ],
              ),
        onTap: () => host.editTask(t),
      ),
    );
  }
  if (showDone) {
    for (final t in host.doneTasks) {
      if (list.isNotEmpty && t.list != list) continue;
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsets.only(left: 4),
          leading: const Checkbox(value: true, onChanged: null),
          title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(decoration: TextDecoration.lineThrough)),
          subtitle: const Text('erledigt'),
        ),
      );
    }
  }
  if (rows.isEmpty) rows.add(_hint('Keine fälligen Aufgaben in den nächsten Tagen.'));
  if (undated > 0) rows.add(Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Dazu $undated Aufgabe(n) ohne Fälligkeitsdatum.', style: Theme.of(context).textTheme.bodySmall)));
  return card(_Rows(rows));
}

Future<Map<String, dynamic>?> _aufgabenSettings(BuildContext context, DashHost host, DashItem item) async {
  final lists = await host.taskListNames();
  if (!context.mounted) return null;
  var list = item.settings['liste'] is String ? item.settings['liste'] as String : '';
  var done = item.settings['erledigt'] == true;
  final res = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Aufgaben'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Liste', style: TextStyle(fontWeight: FontWeight.bold)),
              ListTile(dense: true, leading: Icon(list.isEmpty ? Icons.radio_button_checked : Icons.radio_button_unchecked), title: const Text('Alle gewählten Listen'), onTap: () => set(() => list = '')),
              for (final n in lists) ListTile(dense: true, leading: Icon(list == n ? Icons.radio_button_checked : Icons.radio_button_unchecked), title: Text(n), onTap: () => set(() => list = n)),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('dash-hide-done'),
                dense: true,
                title: const Text('Erledigte ausblenden'),
                subtitle: const Text('Aus: In dieser Sitzung abgehakte Aufgaben bleiben durchgestrichen stehen.'),
                value: !done,
                onChanged: (v) => set(() => done = !v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('dash-set-ok'), onPressed: () => Navigator.pop(c, {'liste': list, 'erledigt': done}), child: const Text('Übernehmen')),
        ],
      ),
    ),
  );
  if (res == null) return null;
  return {...item.settings, ...res};
}

// ----------------------------------------------------------------- Monat

Widget _monat(BuildContext context, DashHost host, DashItem item, DashSize size) => DashMonthCard(
  events: host.monthEvents,
  onMonth: host.loadMonth,
  onDay: host.onDay,
  compact: size.w <= 3 || size.h <= 3,
  selected: host.filterDay,
);

// -------------------------------------------------------------- Kontakte

Widget _kontakte(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final favs = host.favContacts;
  final Widget body;
  if (favs.isEmpty) {
    body = ListTile(leading: const Icon(Icons.star_border), title: const Text('Keine Favoriten'), subtitle: const Text('Antippen und Kontakte wählen.'), onTap: host.chooseFavContacts);
  } else if (size.compact) {
    body = ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      itemCount: favs.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (c, i) => _ContactTile(contact: favs[i], host: host, showName: false, cs: cs),
    );
  } else {
    body = Scrollbar(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 92, mainAxisExtent: 92),
        itemCount: favs.length,
        itemBuilder: (c, i) => _ContactTile(contact: favs[i], host: host, showName: true, cs: cs),
      ),
    );
  }
  return DashCard(icon: Icons.star, title: 'Kontakte', onAdd: host.chooseFavContacts, addTooltip: 'Kontakte wählen', child: body);
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({required this.contact, required this.host, required this.showName, required this.cs});
  final DavContact contact;
  final DashHost host;
  final bool showName;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) => InkWell(
    key: ValueKey('dash-contact-${contact.uid}'),
    borderRadius: BorderRadius.circular(8),
    onTap: () => host.callContact(contact),
    onLongPress: () => host.contactSheet(contact),
    child: Semantics(
      label: contact.name,
      child: SizedBox(
        width: showName ? null : 52,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                ContactAvatar(contact, radius: 24),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                    child: Padding(padding: const EdgeInsets.all(3), child: Icon(Icons.phone, size: 12, color: cs.onPrimary)),
                  ),
                ),
              ],
            ),
            if (showName) ...[
              const SizedBox(height: 4),
              Text(contact.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------- Anrufe

Widget _anrufe(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final Widget body;
  if (!host.callsAllowed) {
    body = ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Anrufliste anzeigen'), subtitle: const Text('Feder liest nur die letzten Anrufe, nichts verlässt das Gerät.'), onTap: host.allowCalls);
  } else if (host.calls.isEmpty) {
    body = _hint('Keine Anrufe.');
  } else if (size.compact) {
    final missed = host.calls.where((c) => c.missed).length;
    final last = host.calls.first;
    body = _Summary([missed == 0 ? 'Keine verpassten' : '$missed verpasst', 'Zuletzt: ${last.label}'], onTap: () => host.dial(last));
  } else {
    final today = dashDay(DateTime.now());
    body = _Rows([
      for (final c in host.calls)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Icon(c.missed ? Icons.call_missed : (c.outgoing ? Icons.call_made : Icons.call_received), color: c.missed ? cs.error : null),
          title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.missed ? TextStyle(color: cs.error) : null),
          subtitle: Text(
            '${dashDay(c.date) == today ? 'heute' : '${c.date.day}.${c.date.month}.'} ${dashTwo(c.date.hour)}:${dashTwo(c.date.minute)}'
            '${c.missed ? ' · verpasst' : (c.duration > 0 ? ' · ${c.duration ~/ 60}:${dashTwo(c.duration % 60)} min' : '')}',
          ),
          onTap: () => host.dial(c),
        ),
    ]);
  }
  return DashCard(icon: Icons.phone, title: 'Anrufe', child: body);
}
