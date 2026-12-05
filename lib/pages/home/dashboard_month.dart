import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Kleiner Monatskalender für die Startseite: Wochen ab Montag, heute
/// hervorgehoben, Punkte unter Tagen mit Terminen, Pfeile zum Blättern.
class DashMonthCard extends StatefulWidget {
  const DashMonthCard({
    super.key,
    required this.events,
    required this.onMonth,
    required this.onDay,
    this.compact = false,
    this.selected,
  });

  /// Vom Nutzer gewählter Tag (filtert das Termine-Widget); wird umrandet.
  final DateTime? selected;

  /// Kleine Fassung: kurzer Monatsname, dichtere Zellen.
  final bool compact;

  /// Termine des angezeigten Monats (vom Aufrufer nachgeladen).
  final List<DavEvent> events;

  /// Wird beim Blättern aufgerufen (1. Tag des Monats).
  final ValueChanged<DateTime> onMonth;

  /// Tipp auf einen Tag.
  final ValueChanged<DateTime> onDay;

  static const monthNames = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
  static const monthShort = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];
  static const _wk = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  /// Alle Kalendertage (nur Datum), die ein Termin berührt.
  static Set<DateTime> daysOf(List<DavEvent> events) {
    final out = <DateTime>{};
    for (final e in events) {
      var d = DateTime(e.start.year, e.start.month, e.start.day);
      var last = DateTime(e.end.year, e.end.month, e.end.day);
      // Ende ist bei ganztägigen Terminen exklusiv; bei Terminen bis 00:00 ebenso.
      final endsAtMidnight = e.end.hour == 0 && e.end.minute == 0;
      if ((e.allDay || endsAtMidnight) && last.isAfter(d)) last = DateTime(last.year, last.month, last.day - 1);
      var guard = 0;
      while (!d.isAfter(last) && guard++ < 62) {
        out.add(d);
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    return out;
  }

  @override
  State<DashMonthCard> createState() => _DashMonthCardState();
}

class _DashMonthCardState extends State<DashMonthCard> {
  late DateTime _shown;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _shown = DateTime(n.year, n.month);
  }

  void _go(int delta) {
    setState(() => _shown = DateTime(_shown.year, _shown.month + delta));
    widget.onMonth(_shown);
  }

  void _today() {
    final n = DateTime.now();
    setState(() => _shown = DateTime(n.year, n.month));
    widget.onMonth(_shown);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final marked = DashMonthCard.daysOf(widget.events);
    final first = _shown;
    final offset = first.weekday - 1; // Montag = 0
    final count = DateTime(first.year, first.month + 1, 0).day;
    final rows = ((offset + count) / 7).ceil();

    final dot = widget.compact ? 22.0 : 30.0;

    Widget cell(int i) {
      final dayNo = i - offset + 1;
      if (dayNo < 1 || dayNo > count) return const SizedBox.shrink();
      final d = DateTime(first.year, first.month, dayNo);
      final isToday = d == today;
      final isSel = widget.selected != null && DateTime(widget.selected!.year, widget.selected!.month, widget.selected!.day) == d;
      final has = marked.contains(d);
      final weekend = d.weekday >= 6;
      return InkWell(
        customBorder: const CircleBorder(),
        onTap: () => widget.onDay(d),
        child: Center(
          child: Container(
            width: dot,
            height: dot,
            decoration: isToday
                ? BoxDecoration(color: cs.primary, shape: BoxShape.circle, border: isSel ? Border.all(color: cs.tertiary, width: 2) : null)
                : (isSel ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: cs.primary, width: 2)) : null),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  '$dayNo',
                  style: (widget.compact ? tt.labelSmall : tt.bodySmall)?.copyWith(
                    fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                    color: isToday ? cs.onPrimary : (weekend ? cs.onSurfaceVariant : cs.onSurface),
                  ),
                ),
                if (has)
                  Positioned(
                    bottom: 3,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(color: isToday ? cs.onPrimary : cs.tertiary, shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      child: Padding(
        padding: widget.compact ? const EdgeInsets.fromLTRB(4, 2, 4, 4) : const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, constraints: BoxConstraints.tightFor(width: widget.compact ? 28 : 40, height: widget.compact ? 28 : 40), iconSize: widget.compact ? 18 : 24, tooltip: 'Vorheriger Monat', icon: const Icon(Icons.chevron_left), onPressed: () => _go(-1)),
                Expanded(
                  child: InkWell(
                    onTap: _today,
                    child: Text(
                      '${(widget.compact ? DashMonthCard.monthShort : DashMonthCard.monthNames)[first.month - 1]} ${first.year}',
                      textAlign: TextAlign.center,
                      style: widget.compact ? tt.labelLarge : tt.titleSmall,
                    ),
                  ),
                ),
                IconButton(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, constraints: BoxConstraints.tightFor(width: widget.compact ? 28 : 40, height: widget.compact ? 28 : 40), iconSize: widget.compact ? 18 : 24, tooltip: 'Nächster Monat', icon: const Icon(Icons.chevron_right), onPressed: () => _go(1)),
              ],
            ),
            Row(
              children: [
                for (final w in DashMonthCard._wk)
                  Expanded(
                    child: Center(child: Text(w, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant))),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Column(
                children: [
                  for (var r = 0; r < rows; r++)
                    Expanded(
                      child: Row(
                        children: [for (var c = 0; c < 7; c++) Expanded(child: cell(r * 7 + c))],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
