import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:io';

import 'package:saber/components/weather/weather_widgets.dart';
import 'package:saber/data/navigate.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/agenda_changes.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheet/sheet_formula.dart' show parseCellRef;
import 'package:saber/data/sheets.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/components/shelf/shelf_files.dart';
import 'package:saber/pages/home/dash/dash_extra.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_kino.dart';
import 'package:saber/pages/home/dash/dash_note_reminders.dart';
import 'package:saber/pages/home/dash/dash_android_widget.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_util.dart';
import 'package:saber/pages/home/dashboard_edit.dart' show taskPriorityBucket;
import 'package:saber/pages/home/dashboard_month.dart';
import 'package:saber/pages/home/favorites_strip.dart';
import 'package:saber/pages/news/news_page.dart';
import 'package:saber/pages/home/dash/dash_health.dart';
import 'package:saber/pages/news/news_thumb.dart';

bool _registered = false;

/// Meldet die Widget-Typen von Phase 1 an (einmalig).
void registerDashWidgets() {
  if (_registered) return;
  _registered = true;
  _registerPhase2();
  registerDashKino();
  registerDashNoteReminders();
  registerDashExtra();
  registerDashAndroidWidget();
  registerDashHealth();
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
    return ListenableBuilder(
      listenable: ImageLibrary.instance,
      builder: (context, _) {
        // Ohne Hintergrundbild bleibt alles wie bisher (auch ohne geladene Einstellungen).
        if (ImageLibrary.instance.wallpaperId == 0) return _frame(context, cs, null);
        return ListenableBuilder(
          listenable: stows.widgetOpacity,
          builder: (context, _) => _frame(context, cs, stows.widgetOpacity.value.clamp(0.0, 1.0).toDouble()),
        );
      },
    );
  }

  Widget _frame(BuildContext context, ColorScheme cs, double? see) {
    // Mit Hintergrundbild: Karte durchscheinend, ohne Schatten; sonst wie bisher.
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: see == null ? null : cs.surfaceContainerLow.withValues(alpha: see),
      elevation: see == null ? null : 0,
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
  final res = await showDialog<List<String>>(useRootNavigator: false, 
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
          leading: SizedBox(
            width: size.w <= 3 ? 64 : 86,
            child: Row(
              children: [
                if (e.shownColor != null) Container(width: 4, height: 28, margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(color: Color(e.shownColor!), borderRadius: BorderRadius.circular(2))),
                Expanded(child: Text(_eventTime(e), style: Theme.of(context).textTheme.bodyMedium)),
              ],
            ),
          ),
          title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([if (e.location != null) e.location!, if (e.calendar != null) e.calendar!, if (e.recurring) 'Serie'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: e.location == null || e.location!.trim().isEmpty
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EventWeather(location: e.location, when: e.start, allDay: e.allDay),
                    IconButton(key: Key('dash-navigate-${e.start.millisecondsSinceEpoch}'), tooltip: 'Navigation (Google Maps)', visualDensity: VisualDensity.compact, icon: const Icon(Icons.place, size: 22), onPressed: () => navigateTo(e.location!)),
                  ],
                ),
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
  final res = await showDialog<Map<String, dynamic>>(useRootNavigator: false, 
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
  final undated = all.where((t) => t.due == null && t.parentUid == null).length;

  if (size.compact) {
    return card(
      _Summary([
        shown.isEmpty ? 'Nichts fällig' : '${shown.length} fällig',
        if (shown.isNotEmpty) shown.first.title,
      ]),
    );
  }
  final rows = <Widget>[];
  // Unteraufgaben hängen eingerückt unter ihrer Hauptaufgabe (auch ohne eigenes Datum, wie bei Todoist)
  final byUid = {for (final t in all) if (t.uid != null) t.uid!: t};
  final shownUids = {for (final t in shown) if (t.uid != null) t.uid!};
  List<DavTask> below(DavTask t, [int depth = 0]) => depth > 6 || t.uid == null
      ? const []
      : [
          for (final c in all)
            if (c.parentUid == t.uid) ...[c, ...below(c, depth + 1)],
        ];
  final top = [for (final t in shown) if (t.parentUid == null || !shownUids.contains(t.parentUid)) t];
  Widget subRow(DavTask c, int depth) => ListTile(
    dense: true,
    visualDensity: VisualDensity.compact,
    contentPadding: EdgeInsets.only(left: 4.0 + 24.0 * depth),
    leading: Checkbox(value: false, side: c.shownColor == null ? null : BorderSide(color: Color(c.shownColor!), width: 2.5), onChanged: c.href == null ? null : (_) => host.completeTask(c)),
    title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: c.due == null ? null : Text('${dashDay(c.due!) == today ? 'heute' : '${c.due!.day}.${c.due!.month}.'}${c.dueHasTime ? ' ${dashTwo(c.due!.hour)}:${dashTwo(c.due!.minute)}' : ''}', maxLines: 1),
    onTap: () => host.editTask(c),
  );
  int depthOf(DavTask c) {
    var d = 0;
    var cur = c;
    while (cur.parentUid != null && byUid[cur.parentUid] != null && d < 8) {
      cur = byUid[cur.parentUid]!;
      d++;
    }
    return d;
  }

  for (final t in top) {
    final parent = t.parentUid == null ? null : byUid[t.parentUid];
    final late = t.dueHasTime ? t.due!.isBefore(DateTime.now()) : dashDay(t.due!).isBefore(today);
    final d = t.due!;
    final when = dashDay(d) == today ? 'heute' : '${d.day}.${d.month}.';
    rows.add(
      ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.only(left: 4, right: 0),
        leading: Checkbox(value: false, side: t.shownColor == null ? null : BorderSide(color: Color(t.shownColor!), width: 2.5), onChanged: t.href == null ? null : (_) => host.completeTask(t)),
        title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${late ? 'überfällig · ' : ''}$when${t.dueHasTime ? ' ${dashTwo(d.hour)}:${dashTwo(d.minute)}' : ''}${t.list == null ? '' : ' · ${t.list}'}${parent == null ? '' : ' · zu „${parent.title}“'}',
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
    final base = depthOf(t);
    for (final c in below(t)) {
      rows.add(subRow(c, depthOf(c) - base));
    }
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
  final res = await showDialog<Map<String, dynamic>>(useRootNavigator: false, 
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
          trailing: CallNotes.linkFor(c) == null
              ? null
              : IconButton(
                  key: Key('call-note-${c.date.millisecondsSinceEpoch}'),
                  tooltip: 'Notiz zu diesem Anruf',
                  icon: const Icon(Icons.sticky_note_2_outlined),
                  onPressed: () => CallNotes.open(context, c),
                ),
          onTap: () => host.dial(c),
        ),
    ]);
  }
  return DashCard(icon: Icons.phone, title: 'Anrufe', child: body);
}


// ================================================================= Phase 2

void _registerPhase2() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.tag,
      name: 'Tagesübersicht',
      description: 'Heutige Termine, fällige Aufgaben und letzte Anrufe kompakt in einem Widget.',
      icon: Icons.today,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 6,
      maxW: 12,
      maxH: 14,
      builder: _tag,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.news,
      name: 'Lesestube-News',
      description: 'Neueste Nachrichten aus deinen Nextcloud-News-Feeds; Quellen wählbar.',
      icon: Icons.newspaper,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 6,
      maxW: 12,
      maxH: 14,
      builder: _news,
      settings: _newsSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.dokument,
      name: 'Dokument',
      description: 'Ein gewähltes Dokument mit Textvorschau; Antippen öffnet es.',
      icon: Icons.description,
      minW: 2,
      minH: 2,
      defW: 3,
      defH: 4,
      maxW: 8,
      maxH: 12,
      builder: _dokument,
      settings: _dokumentSettings,
    ),
  );
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.tabelle,
      name: 'Tabelle',
      description: 'Eine gewählte Tabelle, optional nur ein Zellbereich als Live-Ansicht; Antippen öffnet sie.',
      icon: Icons.table_chart,
      minW: 2,
      minH: 2,
      defW: 4,
      defH: 5,
      maxW: 12,
      maxH: 14,
      builder: _tabelle,
      settings: _tabelleSettings,
    ),
  );
}

// ------------------------------------------------- Datenzugriff (für Tests austauschbar)

/// Zwischenspeicher der Nachrichten.
NewsStore Function() dashNewsStore = FileNewsStore.new;

/// Holt neueste Artikel vom Server (null = nicht möglich, dann gilt der Zwischenspeicher).
Future<List<NewsItem>?> Function(bool unreadOnly) dashNewsFetch = _defaultNewsFetch;

/// Öffnet einen Artikel in der Lesestube-Ansicht; gibt den (evtl. als gelesen markierten) Artikel zurück.
Future<NewsItem?> Function(BuildContext context, NewsItem item, String feedName) dashNewsOpen = (context, item, feed) =>
    Navigator.of(context).push<NewsItem>(MaterialPageRoute(builder: (_) => NewsArticlePage(api: NewsApi(), item: item, feedName: feed)));

DateTime? _lastNewsFetch;

Future<List<NewsItem>?> _defaultNewsFetch(bool unreadOnly) async {
  try {
    await NextcloudDav.waitReady();
    if (NewsApi.notReadyReason() != null) return null;
    final last = _lastNewsFetch;
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 5)) return null;
    _lastNewsFetch = DateTime.now();
    return await NewsApi().items(unreadOnly: unreadOnly, batch: 40);
  } on Object {
    return null;
  }
}

/// Textvorschau eines Dokuments (reiner Text, gekürzt) oder null, wenn es fehlt.
Future<String?> Function(String path) dashDocText = _defaultDocText;

Future<String?> _defaultDocText(String path) async {
  try {
    if (!Documents.exists(path)) return null;
    final doc = await Documents.load(path);
    final b = StringBuffer();
    for (final op in doc.delta) {
      if (op is Map && op['insert'] is String) b.write(op['insert']);
      if (b.length > 1500) break;
    }
    return b.toString().trim();
  } on Object {
    return null;
  }
}

/// Angezeigte Zellwerte der Tabelle im Bereich [range] (leer = zusammenhängender Bereich ab A1).
/// null, wenn die Tabelle fehlt.
Future<List<List<String>>?> Function(String path, String range) dashSheetCells = _defaultSheetCells;

const dashSheetMaxCols = 12, dashSheetMaxRows = 60;

Future<List<List<String>>?> _defaultSheetCells(String path, String range) async {
  try {
    if (!Sheets.exists(path)) return null;
    final wb = await Sheets.load(path);
    final si = wb.active.clamp(0, wb.sheets.length - 1);
    final box = dashParseRange(range) ?? (() {
      final r = wb.sheets[si].currentRegion(0, 0);
      return (c1: r.c1, r1: r.r1, c2: r.c2, r2: r.r2);
    })();
    final c2 = box.c2 < box.c1 + dashSheetMaxCols ? box.c2 : box.c1 + dashSheetMaxCols - 1;
    final r2 = box.r2 < box.r1 + dashSheetMaxRows ? box.r2 : box.r1 + dashSheetMaxRows - 1;
    return [
      for (var r = box.r1; r <= r2; r++) [for (var c = box.c1; c <= c2; c++) wb.displayAt(si, c, r)],
    ];
  } on Object {
    return null;
  }
}

/// "B2:D9" oder "C5" -> Rahmen (0-basiert); sonst null.
({int c1, int r1, int c2, int r2})? dashParseRange(String text) {
  final t = text.trim().replaceAll(r'$', '');
  if (t.isEmpty) return null;
  final parts = t.split(':');
  if (parts.length > 2) return null;
  final a = parseCellRef(parts[0].trim());
  final b = parts.length == 2 ? parseCellRef(parts[1].trim()) : a;
  if (a == null || b == null) return null;
  return (c1: a.col < b.col ? a.col : b.col, r1: a.row < b.row ? a.row : b.row, c2: a.col > b.col ? a.col : b.col, r2: a.row > b.row ? a.row : b.row);
}

/// Alle Dokumente bzw. Tabellen (Pfade ohne Endung), rekursiv.
Future<List<String>> Function() dashAllDocs = () async => _walk(Documents.root, (d) {
  final l = Documents.list(d);
  return (l.folders, l.docs);
});

Future<List<String>> Function() dashAllSheets = () async => _walk(Sheets.root, (d) {
  final l = Sheets.list(d);
  return (l.folders, l.files);
});

List<String> _walk(String dir, (List<String>, List<String>) Function(String) list, [int depth = 0]) {
  final (folders, files) = list(dir);
  return [
    for (final f in files) if (!dir.contains('/Aus der Ablage')) '$dir/$f',
    if (depth < 6)
      for (final f in folders) ..._walk('$dir/$f', list, depth + 1),
  ];
}

// ------------------------------------------------------------ Tagesübersicht

Widget _tag(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final cs = Theme.of(context).colorScheme;
  final now = DateTime.now();
  final today = dashDay(now);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final events = [
    for (final e in host.events)
      if (e.start.isBefore(tomorrow) && (e.allDay ? e.end.isAfter(today) : !e.end.isBefore(today))) e,
  ]..sort((a, b) => a.start.compareTo(b.start));
  final tasks = [
    for (final t in host.tasks)
      if (t.due != null && t.due!.isBefore(tomorrow)) t,
  ]..sort((a, b) => a.due!.compareTo(b.due!));
  final calls = host.callsAllowed ? host.calls.take(3).toList() : const <CallEntry>[];
  final missed = calls.where((c) => c.missed).length;

  Widget card(Widget body) => DashCard(icon: Icons.today, title: 'Heute · ${dashWeekdays[now.weekday - 1]}, ${now.day}. ${dashMonths[now.month - 1]}', child: body);

  if (!host.nextcloudChosen && !host.callsAllowed) {
    return card(ListTile(leading: const Icon(Icons.add_circle_outline), title: const Text('Kalender und Aufgabenlisten wählen'), onTap: host.chooseSources));
  }
  if (size.compact) {
    final next = events.where((e) => e.allDay || !e.end.isBefore(now)).firstOrNull;
    return card(
      _Summary([
        '${events.length} Termin${events.length == 1 ? '' : 'e'} · ${tasks.length} Aufgabe${tasks.length == 1 ? '' : 'n'}${missed > 0 ? ' · $missed verpasst' : ''}',
        if (next != null) '${next.allDay ? '' : '${dashTwo(next.start.hour)}:${dashTwo(next.start.minute)} '}${next.title}',
      ]),
    );
  }
  Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 0), child: Text(t, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)));
  final rows = <Widget>[
    head('Termine'),
    if (events.isEmpty) _hint('Heute keine Termine.'),
    for (final e in events)
      ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: SizedBox(width: 64, child: Text(e.allDay ? 'ganztägig' : '${dashTwo(e.start.hour)}:${dashTwo(e.start.minute)}')),
        title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => host.editEvent(e),
      ),
    head('Aufgaben'),
    if (tasks.isEmpty) _hint('Nichts fällig.'),
    for (final t in tasks)
      ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: InkResponse(
          key: Key('agenda-task-check-${t.uid ?? t.title}'),
          onTap: () => host.completeTask(t),
          radius: 18,
          child: const Icon(Icons.check_box_outline_blank, size: 20),
        ),
        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: t.due!.isBefore(today) ? const Text('überfällig') : null,
        onTap: () => host.editTask(t),
      ),
    if (host.callsAllowed) ...[
      head('Anrufe'),
      if (calls.isEmpty) _hint('Keine Anrufe.'),
      for (final c in calls)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Icon(c.missed ? Icons.call_missed : (c.outgoing ? Icons.call_made : Icons.call_received), size: 20, color: c.missed ? cs.error : null),
          title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${dashTwo(c.date.hour)}:${dashTwo(c.date.minute)}'),
          onTap: () => host.dial(c),
        ),
    ],
  ];
  return card(_Rows(rows));
}

// --------------------------------------------------------------------- News

Widget _news(BuildContext context, DashHost host, DashItem item, DashSize size) => _NewsBody(key: ValueKey('news-${item.id}'), item: item, size: size);

class _NewsBody extends StatefulWidget {
  const _NewsBody({super.key, required this.item, required this.size});
  final DashItem item;
  final DashSize size;

  @override
  State<_NewsBody> createState() => _NewsBodyState();
}

class _NewsBodyState extends State<_NewsBody> {
  List<NewsItem> _items = const [];
  NewsCache? _cache;
  Map<int, String> _feedNames = const {};
  bool _loaded = false;

  var _selfSaving = false;

  @override
  void initState() {
    super.initState();
    AgendaChanges.news.addListener(_cacheChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    AgendaChanges.news.removeListener(_cacheChanged);
    super.dispose();
  }

  /// Artikel wurde woanders gelesen oder mit Stern versehen: Liste und Android-Widget sofort nachziehen.
  void _cacheChanged() {
    if (!_selfSaving && mounted) unawaited(_load(fetch: false));
  }

  @override
  void didUpdateWidget(covariant _NewsBody old) {
    super.didUpdateWidget(old);
    if (old.item.settings.toString() != widget.item.settings.toString()) unawaited(_load());
  }

  bool get _unreadOnly => widget.item.settings['ungelesen'] != false;

  Future<void> _load({bool fetch = true}) async {
    final cache = NewsCache(dashNewsStore());
    _cache = cache;
    await cache.load();
    final fresh = fetch ? await dashNewsFetch(_unreadOnly) : null;
    if (fresh != null && fresh.isNotEmpty) {
      cache.putList('3:0:${_unreadOnly ? 'unread' : 'all'}', fresh);
      _selfSaving = true;
      try {
        await cache.save();
      } finally {
        _selfSaving = false;
      }
    }
    final byId = <int, NewsItem>{};
    for (final l in cache.lists.values) {
      for (final i in l.items) {
        byId[i.id] = i;
      }
    }
    for (final i in fresh ?? const <NewsItem>[]) {
      byId[i.id] = i;
    }
    final feeds = {for (final f in _strings(widget.item.settings['feeds'])) ?int.tryParse(f)};
    var list = [
      for (final i in byId.values)
        if ((feeds.isEmpty || feeds.contains(i.feedId)) && (!_unreadOnly || i.unread)) i,
    ]..sort((a, b) => (b.published ?? DateTime(1970)).compareTo(a.published ?? DateTime(1970)));
    list = list.take(_int(widget.item.settings, 'anzahl', 10).clamp(1, 50)).toList();
    if (!mounted) return;
    setState(() {
      _items = list;
      _feedNames = {for (final f in cache.feeds) f.id: f.title};
      _loaded = true;
    });
    unawaited(AgendaWidget.pushNews(list, _feedNames));
  }

  static String _ago(DateTime? d) {
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 60) return 'vor ${diff.inMinutes.clamp(1, 59)} Min.';
    if (diff.inHours < 24) return 'vor ${diff.inHours} Std.';
    return '${d.day}.${d.month}.';
  }

  void _open() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewsPage()));

  /// Öffnet genau den angetippten Artikel; ein als gelesen markierter Artikel wird übernommen.
  Future<void> _openItem(NewsItem i) async {
    final NewsItem? r;
    try {
      r = await dashNewsOpen(context, i, _feedNames[i.feedId] ?? '');
    } on Object {
      if (mounted) _open();
      return;
    }
    if (r != null && _cache != null) {
      _cache!.updateItem(r);
      await _cache!.save();
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget card(Widget body) => DashCard(icon: Icons.newspaper, title: 'Lesestube-News', child: body);
    if (!_loaded) return card(const SizedBox.shrink());
    if (_items.isEmpty) return card(ListTile(key: const Key('dash-news-empty'), leading: const Icon(Icons.open_in_new), title: const Text('Keine Nachrichten im Zwischenspeicher'), subtitle: const Text('Lesestube → News öffnen'), onTap: _open));
    if (widget.size.compact) {
      return card(_Summary(['${_items.length} Nachricht${_items.length == 1 ? '' : 'en'}', _items.first.title], onTap: _open));
    }
    return card(
      _Rows([
        for (final i in _items)
          ListTile(
            key: ValueKey('news-${i.id}'),
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: i.previewImage.isEmpty
                ? (i.unread ? Icon(Icons.circle, size: 10, color: cs.primary) : const SizedBox(width: 10))
                : Stack(
                    clipBehavior: Clip.none,
                    children: [
                      NewsThumb(key: Key('dash-news-thumb-${i.id}'), url: i.previewImage, size: 48),
                      if (i.unread) Positioned(left: -3, top: -3, child: Icon(Icons.circle, size: 10, color: cs.primary)),
                    ],
                  ),
            title: Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text([?_feedNames[i.feedId], _ago(i.published)].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => _openItem(i),
          ),
      ]),
    );
  }
}

Future<Map<String, dynamic>?> _newsSettings(BuildContext context, DashHost host, DashItem item) async {
  final cache = NewsCache(dashNewsStore());
  await cache.load();
  if (!context.mounted) return null;
  var anzahl = _int(item.settings, 'anzahl', 10);
  var ungelesen = item.settings['ungelesen'] != false;
  final sel = {..._strings(item.settings['feeds'])};
  return showDialog<Map<String, dynamic>>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Lesestube-News'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Anzahl', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final v in const [5, 10, 20])
                ListTile(dense: true, leading: Icon(anzahl == v ? Icons.radio_button_checked : Icons.radio_button_unchecked), title: Text('$v Nachrichten'), onTap: () => set(() => anzahl = v)),
              SwitchListTile(dense: true, title: const Text('Nur ungelesene'), value: ungelesen, onChanged: (v) => set(() => ungelesen = v)),
              const SizedBox(height: 8),
              const Text('Quellen (keine gewählt = alle)', style: TextStyle(fontWeight: FontWeight.bold)),
              if (cache.feeds.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Noch keine Feeds bekannt. Öffne einmal Lesestube → News.')),
              for (final f in cache.feeds)
                CheckboxListTile(dense: true, title: Text(f.title), value: sel.contains('${f.id}'), onChanged: (v) => set(() => v == true ? sel.add('${f.id}') : sel.remove('${f.id}'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('dash-set-ok'), onPressed: () => Navigator.pop(c, {'anzahl': anzahl, 'ungelesen': ungelesen, 'feeds': sel.toList()}), child: const Text('OK')),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ Dokument

Widget _dokument(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final path = item.settings['pfad'] as String?;
  if (path == null || path.isEmpty) {
    return DashCard(icon: Icons.description, title: 'Dokument', child: ListTile(key: const Key('dash-pick'), leading: const Icon(Icons.add_circle_outline), title: const Text('Dokument wählen'), onTap: () => host.configure(item)));
  }
  return _FileBody(key: ValueKey('dok-${item.id}-$path'), path: path, size: size, isSheet: false, range: '');
}

Future<Map<String, dynamic>?> _dokumentSettings(BuildContext context, DashHost host, DashItem item) async {
  final all = await dashAllDocs();
  if (!context.mounted) return null;
  return _pickFile(context, 'Dokument wählen', all, item.settings['pfad'] as String?, null);
}

// ------------------------------------------------------------------- Tabelle

Widget _tabelle(BuildContext context, DashHost host, DashItem item, DashSize size) {
  final path = item.settings['pfad'] as String?;
  if (path == null || path.isEmpty) {
    return DashCard(icon: Icons.table_chart, title: 'Tabelle', child: ListTile(key: const Key('dash-pick'), leading: const Icon(Icons.add_circle_outline), title: const Text('Tabelle wählen'), onTap: () => host.configure(item)));
  }
  final range = (item.settings['bereich'] as String?) ?? '';
  return _FileBody(key: ValueKey('tab-${item.id}-$path-$range'), path: path, size: size, isSheet: true, range: range);
}

Future<Map<String, dynamic>?> _tabelleSettings(BuildContext context, DashHost host, DashItem item) async {
  final all = await dashAllSheets();
  if (!context.mounted) return null;
  return _pickFile(context, 'Tabelle wählen', all, item.settings['pfad'] as String?, (item.settings['bereich'] as String?) ?? '');
}

/// Auswahl einer Datei; [range] != null blendet das Feld für den Zellbereich ein.
Future<Map<String, dynamic>?> _pickFile(BuildContext context, String title, List<String> all, String? current, String? range) {
  var chosen = current;
  final ctl = TextEditingController(text: range ?? '');
  return showDialog<Map<String, dynamic>>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (range != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(contextMenuBuilder: federContextMenu, 
                    key: const Key('dash-range'),
                    controller: ctl,
                    decoration: InputDecoration(labelText: 'Zellbereich (z. B. A1:D10, leer = alles ab A1)', errorText: dashParseRange(ctl.text) == null && ctl.text.trim().isNotEmpty ? 'Ungültiger Bereich' : null),
                    onChanged: (_) => set(() {}),
                  ),
                ),
              if (all.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Nichts gefunden.')),
              for (final p in all)
                ListTile(
                  dense: true,
                  leading: Icon(chosen == p ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  title: Text(p.substring(p.lastIndexOf('/') + 1)),
                  subtitle: Text(p.substring(1, p.lastIndexOf('/') < 1 ? 1 : p.lastIndexOf('/')), maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => set(() => chosen = p),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('dash-set-ok'),
            onPressed: chosen == null || (range != null && ctl.text.trim().isNotEmpty && dashParseRange(ctl.text) == null) ? null : () => Navigator.pop(c, {'pfad': chosen, if (range != null) 'bereich': ctl.text.trim().toUpperCase()}),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

/// Vorschau eines Dokuments oder einer Tabelle. Lädt nur, solange sichtbar (das Raster baut
/// Widgets außerhalb des Bildschirms nicht), und lädt neu, wenn die Datei gespeichert wird.
class _FileBody extends StatefulWidget {
  const _FileBody({super.key, required this.path, required this.size, required this.isSheet, required this.range});
  final String path, range;
  final DashSize size;
  final bool isSheet;

  @override
  State<_FileBody> createState() => _FileBodyState();
}

class _FileBodyState extends State<_FileBody> {
  String? _text;
  List<List<String>>? _cells;
  bool _loaded = false;
  StreamSubscription<FileOperation>? _sub;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    try {
      _sub = FileManager.fileWriteStream.stream.listen((e) {
        if (e.filePath.startsWith(widget.path)) unawaited(_load());
      });
    } on Object {
      // ohne Dateiverwaltung (Test): keine Live-Aktualisierung
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final String? text;
    final List<List<String>>? cells;
    if (widget.isSheet) {
      text = null;
      cells = await dashSheetCells(widget.path, widget.range);
    } else {
      text = await dashDocText(widget.path);
      cells = null;
    }
    if (!mounted) return;
    setState(() {
      _text = text;
      _cells = cells;
      _loaded = true;
    });
  }

  void _open() => context.push(widget.isSheet ? RoutePaths.sheetPath(widget.path) : RoutePaths.docPath(widget.path));

  @override
  Widget build(BuildContext context) {
    final name = widget.path.substring(widget.path.lastIndexOf('/') + 1);
    final icon = widget.isSheet ? Icons.table_chart : Icons.description;
    Widget card(Widget body) => DashCard(icon: icon, title: name, child: body);
    if (!_loaded) return card(const SizedBox.shrink());
    final missing = widget.isSheet ? _cells == null : _text == null;
    if (missing) return card(_hint('Datei nicht gefunden (verschoben, gelöscht oder noch nicht synchronisiert).'));
    if (widget.isSheet) {
      final cells = _cells!;
      if (widget.size.compact || cells.isEmpty) {
        final cols = cells.isEmpty ? 0 : cells.first.length;
        return card(_Summary(['${cells.length} × $cols Zellen', if (widget.range.isNotEmpty) widget.range], onTap: _open));
      }
      return card(InkWell(onTap: _open, child: _CellGrid(cells: cells, header: widget.range.isEmpty)));
    }
    final text = _text!;
    if (widget.size.compact) {
      return card(_Summary([text.isEmpty ? '(leer)' : text.split('\n').first, '${text.length} Zeichen'], onTap: _open));
    }
    return card(
      InkWell(
        onTap: _open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
          child: LayoutBuilder(
            builder: (c, box) => Text(text.isEmpty ? '(leer)' : text, maxLines: ((box.maxHeight - 12) / 20).floor().clamp(1, 60), overflow: TextOverflow.fade),
          ),
        ),
      ),
    );
  }
}

/// Zellwerte als Raster; Zeilen werden lazy gebaut, quer wird gescrollt.
class _CellGrid extends StatelessWidget {
  const _CellGrid({required this.cells, required this.header});
  final List<List<String>> cells;
  final bool header;

  static const _w = 92.0;

  @override
  Widget build(BuildContext context) {
    final cols = cells.isEmpty ? 0 : cells.first.length;
    final cs = Theme.of(context).colorScheme;
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: cols * _w,
          child: ListView.builder(
            itemCount: cells.length,
            itemExtent: 28,
            itemBuilder: (_, r) => DecoratedBox(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)))),
              child: Row(
                children: [
                  for (final v in cells[r])
                    SizedBox(
                      width: _w,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Align(alignment: Alignment.centerLeft, child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: header && r == 0 ? FontWeight.w700 : FontWeight.w400))),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
