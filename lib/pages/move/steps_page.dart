import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/step_stats.dart';

/// Schritte über Tage, Wochen, Monate und Jahre als Balken.
class StepsPage extends StatefulWidget {
  const StepsPage({super.key, required this.repo, this.now});

  final MoveRepo repo;
  final DateTime? now;

  @override
  State<StepsPage> createState() => _StepsPageState();
}

class _StepsPageState extends State<StepsPage> {
  var _period = StepPeriod.day;
  int? _sel;
  var _busy = false;
  String? _note;

  DateTime get _now => widget.now ?? DateTime.now();

  Future<void> _older() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    var months = 0;
    try {
      months = await MoveHealthService.backfill(widget.repo, months: 24);
    } on Object {
      months = 0;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = months == 0 ? 'Nichts gelesen. Zugriff unter Bewegung → Quellen prüfen.' : 'Bis zu $months Monate nachgelesen. Ältere Tage gibt es nur, soweit Health Connect sie hat.';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Schritte')),
    body: ListenableBuilder(
      listenable: widget.repo,
      builder: (context, _) {
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final health = MoveHealth(widget.repo.state);
        final compare = _period == StepPeriod.compare;
        final goal = widget.repo.state.value('health/goal/steps');
        final List<List<StepBar>> series;
        if (compare) {
          final years = [_now.year - 1, _now.year];
          series = [for (final y in years) StepStats.monthsOf(health, y)];
        } else {
          series = [StepStats.bars(health, _period, _now)];
        }
        final count = series.first.length;
        // Ohne Antippen gilt der jüngste Balken.
        final sel = (_sel ?? (compare ? _now.month - 1 : count - 1)).clamp(0, count - 1);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SegmentedButton<StepPeriod>(
              showSelectedIcon: false,
              segments: [for (final p in StepPeriod.values) ButtonSegment(value: p, label: Text(p.label, key: Key('steps-${p.name}'), maxLines: 1, softWrap: false, overflow: TextOverflow.fade))],
              selected: {_period},
              onSelectionChanged: (s) => setState(() {
                _period = s.first;
                _sel = null;
              }),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < series.length; i++) _summary(theme, series[i][sel], color: i == series.length - 1 ? cs.primary : cs.outline),
            const SizedBox(height: 8),
            _chart(cs, series, sel, goal: _period == StepPeriod.day && goal is num ? goal.round() : null),
            if (_period == StepPeriod.day && goal is num) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Grün: Tagesziel ${StepStats.number(goal.round())} erreicht.', style: theme.textTheme.bodySmall)),
            const SizedBox(height: 16),
            if (_busy) const LinearProgressIndicator(),
            if (_note != null) Text(_note!),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('steps-older'),
                icon: const Icon(Icons.history),
                label: const Text('Ältere Werte nachladen (2 Jahre)'),
                onPressed: _busy ? null : () => unawaited(_older()),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _summary(ThemeData theme, StepBar b, {required Color color}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(b.title, style: theme.textTheme.titleSmall?.copyWith(color: color)),
        Text(b.days == 0 ? 'Keine Werte' : '${StepStats.number(b.total)} Schritte', style: theme.textTheme.headlineSmall),
        if (_period != StepPeriod.day && b.days > 0) Text('im Mittel ${StepStats.number(b.average)} je Tag (${b.days} Tage mit Werten)', style: theme.textTheme.bodySmall),
      ],
    ),
  );

  Widget _chart(ColorScheme cs, List<List<StepBar>> series, int sel, {int? goal}) {
    final top = math.max(1, [for (final s in series) for (final b in s) b.total, ?goal].fold(0, math.max));
    const height = 180.0;
    return SizedBox(
      height: height + 20,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < series.first.length; i++)
            Expanded(
              child: GestureDetector(
                key: Key('steps-bar-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _sel = i),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: height,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var n = 0; n < series.length; n++)
                            Expanded(
                              child: Container(
                                height: height * series[n][i].total / top,
                                margin: const EdgeInsets.symmetric(horizontal: 1),
                                decoration: BoxDecoration(
                                  color: (goal != null && series[n][i].total >= goal ? const Color(0xFF2F9E44) : (n == series.length - 1 ? cs.primary : cs.outline))
                                      .withValues(alpha: i == sel ? 1 : 0.55),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 20,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(series.first[i].label, style: TextStyle(fontSize: 11, fontWeight: i == sel ? FontWeight.bold : FontWeight.normal)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
