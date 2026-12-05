import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/pages/calendar/cal_format.dart';

/// Jahresübersicht: zwölf kleine Monate, Tage mit Terminen sind farbig hinterlegt.
class YearView extends StatelessWidget {
  const YearView({super.key, required this.year, required this.repo, required this.onDay, required this.onMonth});

  final int year;
  final CalRepo repo;
  final void Function(DateTime day) onDay;
  final void Function(DateTime month) onMonth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final occ = repo.occurrences(DateTime(year), DateTime(year + 1));
    final marks = <DateTime, int?>{};
    for (final o in occ) {
      for (final d in o.days) {
        if (d.year == year) marks.putIfAbsent(d, () => repo.colorOf(o.event));
      }
    }
    final today = CalFormat.day(DateTime.now());
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth > 1000 ? 4 : (box.maxWidth > 560 ? 3 : 2);
        final cellW = box.maxWidth / cols;
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 96),
          child: Wrap(
            children: [
              for (var m = 1; m <= 12; m++)
                SizedBox(
                  width: cellW,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: _month(context, cs, m, marks, today),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _month(BuildContext context, ColorScheme cs, int m, Map<DateTime, int?> marks, DateTime today) {
    final first = DateTime(year, m);
    final offset = first.weekday - 1;
    final daysIn = DateTime(year, m + 1, 0).day;
    final rows = (offset + daysIn + 6) ~/ 7;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => onMonth(first),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(CalFormat.months[m - 1], style: Theme.of(context).textTheme.titleSmall),
          ),
        ),
        Row(
          children: [
            for (final w in CalFormat.weekdays)
              Expanded(child: Center(child: Text(w.substring(0, 1), style: const TextStyle(fontSize: 9)))),
          ],
        ),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final dayNum = r * 7 + c - offset + 1;
                      if (dayNum < 1 || dayNum > daysIn) return const SizedBox(height: 22);
                      final d = DateTime(year, m, dayNum);
                      final has = marks.containsKey(d);
                      final col = has ? CalFormat.color(context, marks[d]) : null;
                      final isToday = d == today;
                      return InkWell(
                        onTap: () => onDay(d),
                        child: Container(
                          height: 22,
                          alignment: Alignment.center,
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(
                            color: isToday ? cs.primary : col?.withAlpha(70),
                            shape: BoxShape.circle,
                            border: has && !isToday ? Border.all(color: col!, width: 1) : null,
                          ),
                          child: Text('$dayNum', style: TextStyle(fontSize: 10, color: isToday ? cs.onPrimary : cs.onSurface)),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
