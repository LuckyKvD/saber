import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_health.dart';

/// Werte der letzten [days] Tage, alt nach neu; Blutdruck liefert [index] 0 (oben) oder 1 (unten).
List<(DateTime, double)> healthSeries(MoveHealth health, String type, DateTime now, {int days = 90, int? index}) {
  final out = <(DateTime, double)>[];
  for (var i = days - 1; i >= 0; i--) {
    final day = DateTime(now.year, now.month, now.day - i);
    var v = health.value(type, day);
    if (index != null) v = v is List && v.length > index ? v[index] as Object? : null;
    if (v is num) out.add((day, v.toDouble()));
  }
  return out;
}

/// Kleine Verlaufskurve mit Kleinst- und Größtwert; [target] als gestrichelte Ziellinie.
class TrendChart extends StatelessWidget {
  const TrendChart({super.key, required this.title, required this.series, this.second = const [], this.target});

  final String title;
  final List<(DateTime, double)> series, second;
  final double? target;

  static String _n(double v) => (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1)).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    if (series.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);
    String d(DateTime t) => '${t.day}.${t.month}.';
    final all = [...series, ...second].map((e) => e.$2);
    final low = all.reduce((a, b) => a < b ? a : b), high = all.reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$title · zuletzt ${_n(series.last.$2)}${second.isEmpty ? '' : '/${_n(second.last.$2)}'}', style: theme.textTheme.titleSmall),
          Text('${d(series.first.$1)} bis ${d(series.last.$1)} · ${_n(low)} bis ${_n(high)}${target == null ? '' : ' · Ziel ${_n(target!)}'}', style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          SizedBox(
            height: 90,
            child: CustomPaint(painter: _TrendPainter(series, second, target, theme.colorScheme.primary, theme.colorScheme.tertiary, theme.colorScheme.outline)),
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.series, this.second, this.target, this.color, this.color2, this.line);
  final List<(DateTime, double)> series, second;
  final double? target;
  final Color color, color2, line;

  @override
  void paint(Canvas canvas, Size size) {
    final all = [...series, ...second].map((e) => e.$2).toList();
    if (target != null) all.add(target!);
    var low = all.reduce((a, b) => a < b ? a : b), high = all.reduce((a, b) => a > b ? a : b);
    if (high - low < 1) {
      low -= 0.5;
      high += 0.5;
    }
    final start = series.first.$1, span = series.last.$1.difference(start).inHours.clamp(1, 1 << 30);
    Offset at((DateTime, double) p) => Offset(
      3 + (size.width - 6) * (p.$1.difference(start).inHours / span).clamp(0.0, 1.0),
      3 + (size.height - 6) * (1 - (p.$2 - low) / (high - low)),
    );
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = line.withValues(alpha: 0.4));
    if (target != null) {
      final y = at((start, target!)).dy;
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(Offset(x, y), Offset(x + 5, y), Paint()..color = line..strokeWidth = 1);
      }
    }
    for (final (s, c) in [(series, color), (second, color2)]) {
      if (s.isEmpty) continue;
      final path = Path()..moveTo(at(s.first).dx, at(s.first).dy);
      for (final p in s.skip(1)) {
        path.lineTo(at(p).dx, at(p).dy);
      }
      canvas.drawPath(path, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 2);
      canvas.drawCircle(at(s.last), 3, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.series != series || old.second != second || old.target != target || old.color != color;
}
