import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/move/achievements.dart';

typedef ShelfEntry = ({DateTime day, Trophy trophy, String? place});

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

const _months = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

class TrophyShelfPage extends StatefulWidget {
  const TrophyShelfPage({super.key, this.load = _loadShelf});
  final Future<List<ShelfEntry>> Function() load;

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
    return Scaffold(
      appBar: AppBar(title: const Text('Pokalregal')),
      body: entries == null
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
          ? const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Noch ist das Regal leer. Der erste Pokal wartet auf dich.', textAlign: TextAlign.center)),
            )
          : LayoutBuilder(builder: _shelves),
    );
  }

  Widget _shelves(BuildContext context, BoxConstraints box) {
    final entries = _entries!;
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
        for (var i = 0; i < m.value.length; i += columns) _board(context, m.value.skip(i).take(columns).toList(), columns),
      ],
    ];
    return ListView.builder(padding: const EdgeInsets.all(12), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }

  /// Ein Regalbrett: die Pokale stehen auf dem Holz, darunter die Schildchen.
  Widget _board(BuildContext context, List<ShelfEntry> items, int columns) {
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
                    Text(e.trophy.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: small?.copyWith(fontWeight: FontWeight.w700)),
                    Text('${e.day.day}.${e.day.month}.${e.day.year}', style: small),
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
