import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/move/achievements.dart';

typedef ShelfEntry = ({DateTime day, Trophy trophy, String? place});

/// Eine Gruppe der Übersicht „Alle Erfolge“: je Pokal mit seiner Bedingung.
typedef CatalogueGroup = ({String name, List<({Trophy trophy, String how})> items});

/// Die Pokale aller Tage, neueste zuerst. „Dabei geblieben“ ist kein Erfolg und bleibt draußen.
List<ShelfEntry> shelfEntries(Map<DateTime, DayLog> logs, [Map<DateTime, String> diaryPlaces = const {}]) {
  final days = logs.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in days)
      for (final t in [...logs[d]!.awarded]..sort((a, b) => b.tier.index - a.tier.index))
        if (!t.quiet) (day: d, trophy: t, place: logs[d]!.places[t.id]?.$1 ?? diaryPlaces[d]),
  ];
}

Future<List<ShelfEntry>> _loadShelf() async {
  await DayLogs.capture();
  final places = <DateTime, String>{};
  try {
    for (final (day, loc) in await Diary.allLocations()) {
      final name = loc.place;
      if (name != null && name.isNotEmpty) places[DateTime(day.year, day.month, day.day)] = name;
    }
  } on Object {
    // Ohne Tagebuchorte bleibt das Regal trotzdem vollständig.
  }
  return shelfEntries(await DayLogs.all(), places);
}

/// Alle Gesundheitspokale mit ihrer Bedingung.
final List<CatalogueGroup> healthCatalogue = () {
  List<({Trophy trophy, String how})> g(Map<String, String> m) => [for (final e in m.entries) (trophy: Trophy.all[e.key]!, how: e.value)];
  return <CatalogueGroup>[
    (
      name: 'Schritte',
      items: g(const {
        'walk': '5.000 Schritte an einem Tag',
        'goal': 'Dein Schrittziel erreichen',
        'over': 'Anderthalbfaches Schrittziel',
        'ten': '10.000 Schritte an einem Tag',
        'hike': '20.000 Schritte an einem Tag',
        'record': 'Mehr als an jedem der letzten 90 Tage (braucht 14 Tage mit Werten)',
        'comeback': 'Ziel erreicht nach drei Tagen darunter',
        'weekend': 'Samstag und Sonntag am Ziel',
        'week70': '70.000 Schritte in sieben Tagen',
        'k15': '15.000 Schritte an einem Tag',
        'k30': '30.000 Schritte an einem Tag',
        'twice': 'Das Doppelte deines Schrittziels',
        'month300': '300.000 Schritte in 30 Tagen',
        'week100': '100.000 Schritte in sieben Tagen',
      }),
    ),
    (
      name: 'Serien',
      items: g(const {
        'streak3': 'Drei Tage in Folge am Ziel',
        'streak7': 'Sieben Tage in Folge am Ziel',
        'streak30': '30 Tage in Folge am Ziel',
        'streak14': '14 Tage in Folge am Ziel',
        'streak60': '60 Tage in Folge am Ziel',
        'streak100': '100 Tage in Folge am Ziel',
        'streak365': '365 Tage in Folge am Ziel',
      }),
    ),
    (
      name: 'Sammler',
      items: g(const {
        'sum100k': 'Insgesamt 100.000 Schritte',
        'sum500k': 'Insgesamt 500.000 Schritte',
        'sum1m': 'Insgesamt 1.000.000 Schritte',
        'sum5m': 'Insgesamt 5.000.000 Schritte',
      }),
    ),
    (
      name: 'Training (braucht aufgezeichnete Einheiten)',
      items: g(const {
        'sweat': 'Eine Trainingseinheit',
        'round': 'Eine Einheit mit 8 km oder mehr',
        'hattrick': 'Drei Trainingstage in einer Woche',
        'active': '150 Minuten Training in einer Woche',
        'early': 'Eine Einheit vor 7 Uhr beginnen',
        'night': 'Eine Einheit ab 21 Uhr beginnen',
        'pair': 'Zwei Einheiten an einem Tag',
        'long': 'Eine Einheit von 2 Stunden',
        'km20': 'Eine Einheit mit 20 km',
        'km42': 'Eine Einheit mit 42,2 km',
        'km100': '100 km Training in 30 Tagen',
        's10': 'Insgesamt 10 Einheiten',
        's50': 'Insgesamt 50 Einheiten',
        's200': 'Insgesamt 200 Einheiten',
      }),
    ),
    (
      name: 'Schlaf (braucht Schlafdaten)',
      items: g(const {
        'sleep': 'Mindestens sieben Stunden Schlaf',
        'sleep5': 'Fünf Nächte in Folge mindestens sieben Stunden',
        'sleep9': 'Mindestens 9 Stunden Schlaf',
        'sleep14': '14 Nächte in Folge mindestens 7 Stunden',
      }),
    ),
    (
      name: 'Werte (brauchen Messungen und Ziele)',
      items: g(const {
        'bp': 'Blutdruck im Ziel',
        'scale': 'Gewicht gemessen',
        'low': 'Neuer Tiefstwert seit dem Start',
        'weight': 'Zielgewicht erreicht',
        'bp7': 'Blutdruck 7 Tage in Folge im Ziel',
        'weigh7': '7 Tage in Folge wiegen',
      }),
    ),
    (
      name: 'Kultur',
      items: g(const {
        'read': 'An dem Tag gelesen',
        'film': 'An dem Tag einen Film gesehen',
        'culture': 'Gelesen und geschaut am selben Tag',
      }),
    ),
    (
      name: 'Wild und selten',
      items: g(const {
        'k40': '40.000 Schritte an einem Tag',
        'monday': '10.000 Schritte an einem Montag',
        'pal': 'Schrittzahl ist ein Palindrom (z. B. 8.448)',
        'schnaps': 'Schrittzahl aus lauter gleichen Ziffern (z. B. 7.777)',
        'exact': 'Höchstens 20 Schritte über dem Ziel',
        'flat': 'Exakt 10.000 Schritte',
        'count': 'Exakt 12.345 Schritte',
        'pi': 'Schrittzahl beginnt mit 3141',
        'fri13': 'Schrittziel an einem Freitag, dem 13.',
        'newyear': 'Schrittziel am 1. Januar',
        'xmas': 'Schrittziel vom 24. bis 26. Dezember',
        'silvester': 'Schrittziel am 31. Dezember',
        'leap': 'Schrittziel an einem 29. Februar',
      }),
    ),
  ];
}();

const _months = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

class TrophyShelfPage extends StatefulWidget {
  const TrophyShelfPage({super.key, this.load = _loadShelf, this.title = 'Pokalregal', this.catalogue});
  final Future<List<ShelfEntry>> Function() load;
  final String title;

  /// Ohne Angabe die Gesundheitspokale.
  final List<CatalogueGroup>? catalogue;

  @override
  State<TrophyShelfPage> createState() => _TrophyShelfPageState();
}

class _TrophyShelfPageState extends State<TrophyShelfPage> {
  List<ShelfEntry>? _entries;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final e = await widget.load();
    if (mounted) setState(() => _entries = e);
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          bottom: const TabBar(tabs: [Tab(text: 'Regal'), Tab(text: 'Alle Erfolge')]),
        ),
        body: entries == null
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  entries.isEmpty
                      ? const Center(
                          child: Padding(padding: EdgeInsets.all(24), child: Text('Noch ist das Regal leer. Der erste Pokal wartet auf dich.', textAlign: TextAlign.center)),
                        )
                      : LayoutBuilder(builder: _shelves),
                  _catalogue(context),
                ],
              ),
      ),
    );
  }

  Widget _catalogue(BuildContext context) {
    final groups = widget.catalogue ?? healthCatalogue;
    final got = <String, List<DateTime>>{};
    for (final e in _entries!) {
      (got[e.trophy.id] ??= []).add(e.day);
    }
    final total = groups.fold(0, (a, g) => a + g.items.length);
    final done = groups.fold(0, (a, g) => a + g.items.where((i) => got.containsKey(i.trophy.id)).length);
    final rows = <Widget>[
      Text('$done von $total erreicht', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 10, borderRadius: BorderRadius.circular(5)),
      for (final g in groups) ...[
        Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text(g.name, style: Theme.of(context).textTheme.titleMedium)),
        for (final i in g.items) _line(context, i.trophy, i.how, got[i.trophy.id]),
      ],
    ];
    return ListView.builder(padding: const EdgeInsets.all(12), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }

  Widget _line(BuildContext context, Trophy t, String how, List<DateTime>? days) {
    final open = days == null;
    final icon = TrophyIcon(t.tier, shape: t.shape, size: 48);
    // Neueste zuerst: das erste Datum ist das letzte Mal.
    final when = open ? 'noch offen' : '${days.length > 1 ? 'zuletzt' : 'erreicht am'} ${days.first.day}.${days.first.month}.${days.first.year}';
    return ListTile(
      key: Key('catalogue-${t.id}'),
      contentPadding: EdgeInsets.zero,
      // Offene Erfolge stehen blass und grau da.
      leading: open
          ? Opacity(
              opacity: 0.3,
              child: ColorFiltered(colorFilter: const ColorFilter.mode(Color(0xFF808080), BlendMode.srcIn), child: icon),
            )
          : icon,
      title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${gameNameOf(t.id) == null ? '' : '${gameNameOf(t.id)} · '}${const ['Leicht', 'Mittel', 'Schwer', 'Sehr schwer'][t.tier.index]} · $how\n$when'),
      isThreeLine: true,
      // Immer mit Zähler: wie oft schon erreicht.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${days?.length ?? 0}×',
            key: Key('catalogue-count-${t.id}'),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: 8),
          open ? const Icon(Icons.lock_outline) : const Icon(Icons.check_circle, color: Color(0xFF2F9E44)),
        ],
      ),
      onTap: open ? null : () => showTrophy(context, t, days.first),
    );
  }

  Widget _shelves(BuildContext context, BoxConstraints box) {
    final entries = _entries!;
    final times = <String, int>{};
    for (final e in entries) {
      times[e.trophy.id] = (times[e.trophy.id] ?? 0) + 1;
    }
    final columns = ((box.maxWidth - 24) / 116).floor().clamp(2, 8);
    final months = <(int, int), List<ShelfEntry>>{};
    for (final e in entries) {
      (months[(e.day.year, e.day.month)] ??= []).add(e);
    }
    int count(TrophyTier t) => entries.where((e) => e.trophy.tier == t).length;
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final t in TrophyTier.values.reversed)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    TrophyIcon(t, size: 24),
                    const SizedBox(width: 4),
                    Text('${count(t)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
          ],
        ),
      ),
      for (final m in months.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
          child: Text('${_months[m.key.$2 - 1]} ${m.key.$1}', style: Theme.of(context).textTheme.titleMedium),
        ),
        for (var i = 0; i < m.value.length; i += columns) _board(context, m.value.skip(i).take(columns).toList(), columns, times),
      ],
    ];
    return ListView.builder(padding: const EdgeInsets.all(12), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }

  /// Ein Regalbrett: die Pokale stehen auf dem Holz, darunter die Schildchen.
  Widget _board(BuildContext context, List<ShelfEntry> items, int columns, Map<String, int> times) {
    final small = Theme.of(context).textTheme.bodySmall;
    Widget cell(Widget? child) => Expanded(child: child ?? const SizedBox.shrink());
    List<Widget> row(Widget Function(ShelfEntry) build) => [for (var i = 0; i < columns; i++) cell(i < items.length ? build(items[i]) : null)];
    Widget tap(ShelfEntry e, Widget child) => GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => showTrophy(context, e.trophy, e.day), child: child);
    return Column(
      children: [
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: row((e) => tap(e, Center(child: TrophyIcon(e.trophy.tier, shape: e.trophy.shape, size: 72)))),
        ),
        Container(
          height: 12,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD9A066), Color(0xFF9C6636), Color(0xFF6B4220)]),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 4))],
          ),
        ),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: row(
            (e) => tap(
              e,
              Padding(
                key: Key('shelf-${e.day.day}.${e.day.month}-${e.trophy.id}'),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  children: [
                    if (gameNameOf(e.trophy.id) case final game?)
                      Text(game, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: small?.copyWith(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary)),
                    Text(e.trophy.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: small?.copyWith(fontWeight: FontWeight.w700)),
                    Text('${e.day.day}.${e.day.month}.${e.day.year}', style: small),
                    Text('${times[e.trophy.id]}× erreicht', style: small?.copyWith(fontWeight: FontWeight.w700)),
                    if (e.place != null) Text('📍 ${e.place}', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
