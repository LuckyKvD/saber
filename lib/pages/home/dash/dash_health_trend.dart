import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/move/step_stats.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/move/health_charts.dart';
import 'package:saber/pages/move/steps_page.dart';

/// Widget „Gesundheitsverlauf“: Schritte, Blutdruck, Puls und Gewicht der letzten 30 Tage als kleine Diagramme.
void registerDashHealthTrend() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.gesundheitVerlauf,
      name: 'Gesundheitsverlauf',
      description: 'Schritte, Blutdruck (letzte zehn Messungen), Puls und Gewicht der letzten 30 Tage als Diagramme. Fehlende Werte erscheinen nicht.',
      icon: Icons.insights,
      minW: 3,
      minH: 3,
      defW: 6,
      defH: 6,
      maxW: 12,
      maxH: 12,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    DashHealthTrend(key: ValueKey('gesundheit-verlauf-${item.id}'), editing: host.editing);

/// Die Verläufe, alt nach neu.
class HealthTrend {
  const HealthTrend({this.steps = const [], this.pressure = const [], this.pulse = const [], this.weight = const [], this.goal, this.measured = false});

  final List<(DateTime, double)> steps, pulse, weight;

  /// Zeitpunkt, oberer und unterer Wert.
  final List<(DateTime, double, double)> pressure;
  final double? goal;

  /// [pressure] sind einzelne Messungen; sonst je Tag der letzte Wert.
  final bool measured;

  bool get isEmpty => steps.isEmpty && pressure.isEmpty && pulse.isEmpty && weight.isEmpty;

  static const days = 30;

  /// Die letzten zehn Messungen des Geräts, außer im Bewegungs-Stand (anderes Gerät) gibt es neuere Tage.
  static HealthTrend from(MoveHealth h, DateTime now, {List<(DateTime, double, double)> measurements = const []}) {
    final daily = <(DateTime, double, double)>[];
    for (var i = 89; i >= 0; i--) {
      final day = DateTime(now.year, now.month, now.day - i);
      final v = h.value('bp', day);
      if (v is List && v.length > 1 && v[0] is num && v[1] is num) daily.add((day, (v[0] as num).toDouble(), (v[1] as num).toDouble()));
    }
    bool current() {
      if (measurements.isEmpty) return false;
      if (daily.isEmpty) return true;
      final m = measurements.last.$1;
      return !DateTime(m.year, m.month, m.day).isBefore(daily.last.$1);
    }

    final measured = current();
    final all = measured ? measurements : daily;
    final goal = h.state.value('health/goal/steps');
    return HealthTrend(
      steps: healthSeries(h, 'steps', now, days: days),
      pressure: all.length > 10 ? all.sublist(all.length - 10) : all,
      pulse: healthSeries(h, 'pulse', now, days: days),
      weight: healthSeries(h, 'weight', now, days: days),
      goal: goal is num ? goal.toDouble() : null,
      measured: measured,
    );
  }
}

Future<HealthTrend?> _load() async {
  if (!MoveService.started) return null;
  try {
    final repo = MoveService.repo;
    if (!repo.loaded) await repo.load();
    if (!repo.state.hasSetup) return null;
    return HealthTrend.from(MoveHealth(repo.state), DateTime.now(), measurements: await HealthSteps.recentPressure());
  } on Object {
    return null;
  }
}

/// In Tests ersetzbar.
Future<HealthTrend?> Function() dashHealthTrendLoad = _load;

class DashHealthTrend extends StatefulWidget {
  const DashHealthTrend({super.key, this.editing = false});

  final bool editing;

  @override
  State<DashHealthTrend> createState() => _DashHealthTrendState();
}

class _DashHealthTrendState extends State<DashHealthTrend> {
  HealthTrend? _t;
  var _loaded = false;
  MoveRepo? _repo;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (MoveService.started) {
      _repo = MoveService.repo..addListener(_reload);
      unawaited(MoveHealthService.refresh(_repo!));
    }
    _reload();
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _reload());
  }

  @override
  void dispose() {
    _repo?.removeListener(_reload);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final t = await dashHealthTrendLoad();
    if (!mounted) return;
    setState(() {
      _t = t;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stows.healthShow,
    builder: (context, show, _) {
      if (!show) return widget.editing ? _note('Gesundheitsverlauf: Werte sind ausgeblendet.') : const SizedBox.shrink();
      if (!_loaded) return const SizedBox.shrink();
      final t = _t;
      if (t == null || t.isEmpty) return _note('Gesundheitsverlauf: noch keine Werte. Unter „Bewegung“ Health Connect verbinden.');
      return _content(context, t);
    },
  );

  Widget _note(String text) => Card(
    key: const Key('dash-verlauf-hinweis'),
    margin: EdgeInsets.zero,
    child: Padding(padding: const EdgeInsets.all(10), child: Center(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)))),
  );

  Widget _content(BuildContext context, HealthTrend t) {
    final cs = Theme.of(context).colorScheme;
    String n(double v) => StepStats.number(v.round());
    String one(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    double mean(Iterable<double> v) => v.fold(0.0, (a, b) => a + b) / v.length;
    final panels = <Widget>[
      if (t.steps.isNotEmpty)
        _Panel(
          key: const Key('verlauf-schritte'),
          title: 'Schritte',
          value: 'Ø ${n(mean(t.steps.map((e) => e.$2)))}',
          painter: _Painter.bars(t.steps, color: cs.primary, line: cs.outline, goal: t.goal),
          onTap: _repo == null ? null : () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StepsPage(repo: _repo!)))),
        ),
      if (t.pressure.isNotEmpty)
        _Panel(
          key: const Key('verlauf-blutdruck'),
          title: t.measured ? 'Blutdruck (${t.pressure.length} Messungen)' : 'Blutdruck (${t.pressure.length} Tageswerte)',
          value: 'Ø ${mean(t.pressure.map((e) => e.$2)).round()}/${mean(t.pressure.map((e) => e.$3)).round()}',
          painter: _Painter.pressure(t.pressure, color: cs.error, color2: cs.primary, line: cs.outline),
        ),
      if (t.pulse.isNotEmpty)
        _Panel(
          key: const Key('verlauf-puls'),
          title: 'Puls (Tagesmittel)',
          value: 'Ø ${mean(t.pulse.map((e) => e.$2)).round()}',
          painter: _Painter.dots(t.pulse, color: cs.tertiary, line: cs.outline),
        ),
      if (t.weight.isNotEmpty)
        _Panel(
          key: const Key('verlauf-gewicht'),
          title: 'Gewicht',
          value: '${one(t.weight.last.$2)} kg',
          painter: _Painter.bars(t.weight, color: cs.secondary, line: cs.outline, fromZero: false),
        ),
    ];
    return Card(
      key: const Key('dash-gesundheit-verlauf'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth >= 340 && panels.length > 1 ? 2 : 1;
            return Column(
              children: [
                for (var i = 0; i < panels.length; i += cols)
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final p in panels.skip(i).take(cols)) Expanded(child: Padding(padding: const EdgeInsets.all(3), child: p))],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({super.key, required this.title, required this.value, required this.painter, this.onTap});

  final String title, value;
  final _Painter painter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String date(DateTime d) => '${d.day}.${d.month}.';
    String n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: LayoutBuilder(
            builder: (context, box) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11))),
                    Text(value, maxLines: 1, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
                Expanded(child: CustomPaint(size: Size.infinite, painter: painter)),
                if (box.maxHeight >= 90)
                  Text(
                    '${date(painter.first)} bis ${date(painter.last)} · ${n(painter.low)} bis ${n(painter.high)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Chart { bars, dots, pressure }

class _Painter extends CustomPainter {
  _Painter.bars(this.series, {required this.color, required this.line, this.goal, this.fromZero = true}) : kind = _Chart.bars, pairs = const [], color2 = color;
  _Painter.dots(this.series, {required this.color, required this.line}) : kind = _Chart.dots, pairs = const [], color2 = color, goal = null, fromZero = false;
  _Painter.pressure(this.pairs, {required this.color, required this.color2, required this.line}) : kind = _Chart.pressure, series = const [], goal = null, fromZero = false;

  final _Chart kind;
  final List<(DateTime, double)> series;
  final List<(DateTime, double, double)> pairs;
  final Color color, color2, line;
  final double? goal;
  final bool fromZero;

  Iterable<double> get _values => kind == _Chart.pressure ? [for (final p in pairs) ...[p.$2, p.$3]] : series.map((e) => e.$2);
  double get low => _values.reduce((a, b) => a < b ? a : b);
  double get high => _values.reduce((a, b) => a > b ? a : b);
  DateTime get first => kind == _Chart.pressure ? pairs.first.$1 : series.first.$1;
  DateTime get last => kind == _Chart.pressure ? pairs.last.$1 : series.last.$1;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height < 8 || size.width < 8) return;
    var bottom = fromZero ? 0.0 : low;
    var top = high;
    if (goal != null && goal! > top) top = goal!;
    // Ein Rand nach unten, damit der kleinste Balken sichtbar bleibt.
    if (!fromZero) bottom -= (top - bottom) * 0.15 + 0.5;
    if (top - bottom < 1) top = bottom + 1;
    double y(double v) => 2 + (size.height - 4) * (1 - (v - bottom) / (top - bottom));
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), Paint()..color = line.withValues(alpha: 0.4));

    if (kind == _Chart.pressure) {
      // Jede Messung gleich breit: Strich vom unteren zum oberen Wert.
      final slot = size.width / pairs.length;
      for (var i = 0; i < pairs.length; i++) {
        final x = slot * (i + 0.5);
        canvas.drawLine(Offset(x, y(pairs[i].$2)), Offset(x, y(pairs[i].$3)), Paint()..color = line.withValues(alpha: 0.7)..strokeWidth = 3);
        canvas.drawCircle(Offset(x, y(pairs[i].$2)), 4, Paint()..color = color);
        canvas.drawCircle(Offset(x, y(pairs[i].$3)), 4, Paint()..color = color2);
      }
      return;
    }

    // Ein Platz je Tag der letzten 30, der jüngste Wert steht rechts beim heutigen Tag.
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final slot = size.width / HealthTrend.days;
    for (final (day, v) in series) {
      final back = today.difference(DateTime.utc(day.year, day.month, day.day)).inDays.clamp(0, HealthTrend.days - 1);
      final x = slot * (HealthTrend.days - back - 0.5);
      if (kind == _Chart.dots) {
        canvas.drawCircle(Offset(x, y(v)), (slot * 0.35).clamp(2.0, 4.0), Paint()..color = color);
      } else {
        final c = goal != null && v >= goal! ? const Color(0xFF2F9E44) : color;
        canvas.drawRect(Rect.fromLTRB(x - slot * 0.35, y(v), x + slot * 0.35, size.height - 1), Paint()..color = c);
      }
    }
    if (goal != null) {
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(Offset(x, y(goal!)), Offset(x + 5, y(goal!)), Paint()..color = const Color(0xFF2F9E44)..strokeWidth = 1.5);
      }
    }
  }

  @override
  bool shouldRepaint(_Painter old) => old.series != series || old.pairs != pairs || old.color != color || old.goal != goal;
}
