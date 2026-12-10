import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_widgets.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/pages/calendar/cal_format.dart';

/// Tages- und Wochenansicht mit Stundenraster. Termine lassen sich lange gedrückt verschieben
/// (Stift oder Finger) und am unteren Rand in der Dauer ziehen. Langes Drücken auf eine freie Stelle legt einen Termin an.
class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.days,
    required this.repo,
    required this.onTap,
    required this.onCreate,
    required this.onChange,
    this.onDayTap,
    this.onSwipe,
  });

  final List<DateTime> days;
  final CalRepo repo;
  final void Function(CalOccurrence) onTap;
  final void Function(DateTime start) onCreate;
  final Future<void> Function(CalOccurrence o, DateTime newStart, DateTime newEnd) onChange;
  final void Function(DateTime day)? onDayTap;

  /// Seitliches Wischen: +1 = weiter (von rechts nach links), -1 = zurück.
  final void Function(int dir)? onSwipe;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _Placed {
  _Placed(this.o, this.start, this.end);

  final CalOccurrence o;
  final DateTime start, end;
  int col = 0;
  int cols = 1;
}

class _TimeGridState extends State<TimeGrid> {
  static const hourH = 52.0;
  static const bottomPad = 64.0;
  static const labelW = 44.0;
  late final ScrollController _scroll;

  String? _dragKey;
  Offset _drag = Offset.zero;
  String? _resizeKey;
  double _resize = 0;

  /// Während Verschieben/Dauer-Ziehen darf der Raster nicht scrollen (sonst gewinnt bei Fingern das Scrollen).
  bool _busy = false;
  Timer? _timer;
  String? _pendingKey;
  Offset _down = Offset.zero;
  bool _suppressTap = false;

  @override
  void initState() {
    super.initState();
    final h = max(0, DateTime.now().hour - 1);
    _scroll = ScrollController(initialScrollOffset: h * hourH);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  bool _writable(CalOccurrence o) => !(widget.repo.calendar(o.event.calendarUrl)?.readOnly ?? false);

  /// Überlappende Termine eines Tages nebeneinander anordnen.
  List<_Placed> _layout(DateTime day, List<CalOccurrence> list) {
    final dayStart = day;
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    final placed = <_Placed>[];
    for (final o in list) {
      if (o.allDay) continue;
      final s = o.start.isBefore(dayStart) ? dayStart : o.start;
      var e = o.end.isAfter(dayEnd) ? dayEnd : o.end;
      if (!e.isAfter(s)) e = s.add(const Duration(minutes: 20));
      placed.add(_Placed(o, s, e));
    }
    placed.sort((a, b) => a.start.compareTo(b.start));
    var group = <_Placed>[];
    DateTime? groupEnd;
    void flush() {
      final colEnds = <DateTime>[];
      for (final p in group) {
        var c = colEnds.indexWhere((end) => !end.isAfter(p.start));
        if (c < 0) {
          colEnds.add(p.end);
          c = colEnds.length - 1;
        } else {
          colEnds[c] = p.end;
        }
        p.col = c;
      }
      for (final p in group) {
        p.cols = max(1, colEnds.length);
      }
      group = [];
      groupEnd = null;
    }

    for (final p in placed) {
      if (groupEnd != null && !p.start.isBefore(groupEnd!)) flush();
      group.add(p);
      groupEnd = groupEnd == null || p.end.isAfter(groupEnd!) ? p.end : groupEnd;
    }
    flush();
    return placed;
  }

  static int _snap(double minutes) => (minutes / 5).round() * 5;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final days = widget.days;
    final from = days.first;
    final to = DateTime(days.last.year, days.last.month, days.last.day + 1);
    final occ = widget.repo.occurrences(from, to);
    final today = CalFormat.day(DateTime.now());

    return LayoutBuilder(
      builder: (context, box) {
        final colW = (box.maxWidth - labelW) / days.length;
        final allDayByDay = <DateTime, List<CalOccurrence>>{
          for (final d in days) d: [for (final o in occ) if (o.allDay && o.days.contains(d)) o],
        };
        final timedByDay = <DateTime, List<CalOccurrence>>{
          for (final d in days)
            d: [
              for (final o in occ)
                if (!o.allDay && o.start.isBefore(DateTime(d.year, d.month, d.day + 1)) && (o.end.isAfter(d) || o.start == d)) o,
            ],
        };
        final maxAll = allDayByDay.values.fold<int>(0, (m, l) => max(m, l.length));

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: widget.onSwipe == null
              ? null
              : (d) {
                  // Nicht, solange ein Termin verschoben oder in der Dauer gezogen wird.
                  if (_busy || _dragKey != null || _resizeKey != null || _pendingKey != null) return;
                  final v = d.primaryVelocity ?? 0;
                  if (v.abs() > 300) widget.onSwipe!(v < 0 ? 1 : -1);
                },
          child: Column(
          children: [
            // Kopf mit Tagen
            Row(
              children: [
                const SizedBox(width: labelW),
                for (final d in days)
                  Expanded(
                    child: InkWell(
                      onTap: widget.onDayTap == null ? null : () => widget.onDayTap!(d),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            Text(CalFormat.weekdays[d.weekday - 1], style: Theme.of(context).textTheme.labelSmall),
                            Container(
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              decoration: d == today ? BoxDecoration(color: cs.primary, shape: BoxShape.circle) : null,
                              child: Text('${d.day}', style: TextStyle(color: d == today ? cs.onPrimary : cs.onSurface)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            // Ganztägig
            if (maxAll > 0)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 84),
                child: SingleChildScrollView(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(width: labelW, child: Padding(padding: EdgeInsets.only(left: 4, top: 2), child: Text('ganztg.', style: TextStyle(fontSize: 9)))),
                      for (final d in days)
                        Expanded(
                          child: Column(
                            children: [for (final o in allDayByDay[d]!) _allDayChip(o)],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                physics: _busy ? const NeverScrollableScrollPhysics() : null,
                child: SizedBox(
                  // Unten Luft lassen: Termine kurz vor Mitternacht (z. B. 23:55)
                  // ragen mit ihrer Mindesthöhe über 24 h hinaus und waren sonst
                  // abgeschnitten und nicht antippbar.
                  height: 24 * hourH + bottomPad,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onLongPressStart: (d) {
                      if (_pendingKey != null || _dragKey != null || _resizeKey != null) return;
                      final x = d.localPosition.dx - labelW;
                      if (x < 0) return;
                      final i = (x / colW).floor().clamp(0, days.length - 1).toInt();
                      final minutes = _snap(d.localPosition.dy / hourH * 60).clamp(0, 23 * 60 + 55).toInt();
                      final day = days[i];
                      widget.onCreate(DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60));
                    },
                    child: Stack(
                      children: [
                        for (var h = 0; h < 24; h++) ...[
                          Positioned(
                            left: 0,
                            top: h * hourH - 6,
                            width: labelW - 6,
                            child: Text(h == 0 ? '' : '${h.toString().padLeft(2, '0')}:00', textAlign: TextAlign.right, style: const TextStyle(fontSize: 10)),
                          ),
                          Positioned(
                            left: labelW,
                            right: 0,
                            top: h * hourH,
                            height: 0.5,
                            child: ColoredBox(color: cs.outlineVariant),
                          ),
                        ],
                        for (var i = 0; i <= days.length; i++)
                          Positioned(left: labelW + i * colW, top: 0, bottom: 0, width: 0.5, child: ColoredBox(color: cs.outlineVariant)),
                        for (var i = 0; i < days.length; i++) ...[
                          if (days[i] == today) _nowLine(i, colW, cs),
                          for (final p in _layout(days[i], timedByDay[days[i]]!)) _event(p, i, colW),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          ),
        );
      },
    );
  }

  Widget _nowLine(int i, double colW, ColorScheme cs) {
    final n = DateTime.now();
    final top = (n.hour * 60 + n.minute) / 60 * hourH;
    return Positioned(
      left: labelW + i * colW,
      width: colW,
      top: top - 1,
      height: 2,
      child: ColoredBox(color: cs.error),
    );
  }

  Widget _allDayChip(CalOccurrence o) {
    final c = CalFormat.color(context, widget.repo.colorOf(o.event));
    return GestureDetector(
      onTap: () => widget.onTap(o),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(1, 1, 1, 0),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
        child: Text(
          o.event.title.isEmpty ? '(ohne Titel)' : o.event.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: CalFormat.onColor(c)),
        ),
      ),
    );
  }

  void _endDrag(CalOccurrence o, String key, double colW, {bool commit = true}) {
    _timer?.cancel();
    _pendingKey = null;
    if (_dragKey != key) return;
    final dy = _drag.dy, dx = _drag.dx;
    setState(() {
      _dragKey = null;
      _drag = Offset.zero;
      _busy = false;
    });
    // Das Antippen nach dem Loslassen nicht als Tipp werten.
    Future<void>.delayed(const Duration(milliseconds: 250), () => _suppressTap = false);
    if (!commit) return;
    final dm = _snap(dy / hourH * 60);
    final dd = widget.days.length > 1 ? (dx / colW).round() : 0;
    if (dm == 0 && dd == 0) return;
    final s = o.start;
    final ns = DateTime(s.year, s.month, s.day + dd, s.hour, s.minute + dm);
    widget.onChange(o, ns, ns.add(o.end.difference(o.start)));
  }

  void _endResize(CalOccurrence o, {required bool commit}) {
    final dm = _snap(_resize / hourH * 60);
    setState(() {
      _resizeKey = null;
      _resize = 0;
      _busy = false;
    });
    if (!commit || dm == 0) return;
    var ne = o.end.add(Duration(minutes: dm));
    if (ne.difference(o.start) < const Duration(minutes: 15)) ne = o.start.add(const Duration(minutes: 15));
    widget.onChange(o, o.start, ne);
  }

  Widget _event(_Placed p, int dayIdx, double colW) {
    final o = p.o;
    final c = CalFormat.color(context, widget.repo.colorOf(o.event));
    final dayStart = widget.days[dayIdx];
    final startMin = p.start.difference(dayStart).inMinutes.toDouble();
    final endMin = p.end.difference(dayStart).inMinutes.toDouble();
    final w = colW / p.cols;
    final writable = _writable(o);
    final key = o.key;
    final dragging = _dragKey == key;
    final extra = _resizeKey == key ? _resize : 0.0;
    final top = startMin / 60 * hourH + (dragging ? _drag.dy : 0);
    final height = max(18.0, (endMin - startMin) / 60 * hourH + extra - 1);
    final left = labelW + dayIdx * colW + p.col * w + (dragging ? _drag.dx : 0);
    final dark = c.computeLuminance() < 0.5;

    return Positioned(
      key: ValueKey(key),
      left: left + 1,
      top: top,
      width: w - 2,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: writable
                  ? (e) {
                      _down = e.position;
                      _pendingKey = key;
                      _timer?.cancel();
                      _timer = Timer(const Duration(milliseconds: 380), () {
                        if (!mounted || _pendingKey != key) return;
                        HapticFeedback.mediumImpact();
                        setState(() {
                          _dragKey = key;
                          _busy = true;
                          _suppressTap = true;
                          _drag = Offset.zero;
                        });
                      });
                    }
                  : null,
              onPointerMove: writable
                  ? (e) {
                      if (_dragKey == key) {
                        setState(() => _drag = e.position - _down);
                      } else if (_pendingKey == key && (e.position - _down).distance > 12) {
                        _timer?.cancel();
                        _pendingKey = null;
                      }
                    }
                  : null,
              onPointerUp: writable ? (_) => _endDrag(o, key, colW) : null,
              onPointerCancel: writable ? (_) => _endDrag(o, key, colW, commit: false) : null,
              child: GestureDetector(
                onTap: () {
                  if (_suppressTap) return;
                  widget.onTap(o);
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                  decoration: BoxDecoration(
                    color: dark ? c : c.withAlpha(215),
                    borderRadius: BorderRadius.circular(4),
                    border: dragging ? Border.all(color: Colors.white, width: 2) : null,
                    boxShadow: dragging ? const [BoxShadow(blurRadius: 6, color: Colors.black38)] : null,
                  ),
                  child: DefaultTextStyle(
                    style: TextStyle(fontSize: 11, color: CalFormat.onColor(c)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.event.title.isEmpty ? '(ohne Titel)' : o.event.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (height > 36)
                          Row(
                            children: [
                              Flexible(child: Text('${CalFormat.time(o.start)}–${CalFormat.time(o.end)}', maxLines: 1, overflow: TextOverflow.clip)),
                              if (colW > 90) Flexible(child: EventWeather(location: o.event.location, when: o.start, color: CalFormat.onColor(c))),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (writable)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 24,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => setState(() {
                  _timer?.cancel();
                  _pendingKey = null;
                  _resizeKey = key;
                  _resize = 0;
                  _down = e.position;
                  _busy = true;
                }),
                onPointerMove: (e) => setState(() => _resize = e.position.dy - _down.dy),
                onPointerUp: (_) => _endResize(o, commit: true),
                onPointerCancel: (_) => _endResize(o, commit: false),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 32,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 3),
                    decoration: BoxDecoration(color: CalFormat.onColor(c).withAlpha(190), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
