import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/usage/usage_chart_data.dart';
import 'package:saber/data/usage/usage_model.dart';

/// Säulen (oder Linie) ab null, mit Einheit; geschätzte Werte sind schraffiert. Antippen zeigt den Wert.
class UsageChart extends StatefulWidget {
  const UsageChart(this.data, {super.key, this.line = false});
  final ChartSet data;
  final bool line;

  @override
  State<UsageChart> createState() => _UsageChartState();
}

class _UsageChartState extends State<UsageChart> {
  int? _index;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    if (data.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('Noch nicht genug Ablesungen für dieses Diagramm.'));
    final i = _index != null && _index! < data.labels.length ? _index : null;
    String shown(ChartValue v) => v.value == null ? 'keine Angabe' : '${usageNumber(v.value!, digits: 2)} ${data.unit}${v.estimated ? ' (geschätzt)' : ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (_, size) => GestureDetector(
            onTapDown: (d) {
              final plot = size.maxWidth - _ChartPainter.left;
              final at = ((d.localPosition.dx - _ChartPainter.left) / plot * data.labels.length).floor();
              setState(() => _index = at.clamp(0, data.labels.length - 1));
            },
            child: CustomPaint(
              size: Size(size.maxWidth, 200),
              painter: _ChartPainter(data, widget.line, theme.colorScheme.onSurface, i),
            ),
          ),
        ),
        if (i != null) Text('${data.labels[i]}: ${[for (final s in data.series) '${s.name} ${shown(s.values[i])}'].join(' · ')}'),
        Wrap(
          spacing: 12,
          children: [
            for (final s in data.series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [Container(width: 12, height: 12, color: Color(s.color)), const SizedBox(width: 4), Text(s.name)],
              ),
            if (data.series.any((s) => s.values.any((v) => v.estimated))) const Text('schraffiert = geschätzt'),
            Text('Einheit: ${data.unit}'),
          ],
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.data, this.line, this.ink, this.selected);
  final ChartSet data;
  final bool line;
  final Color ink;
  final int? selected;

  static const left = 48.0;

  @override
  void paint(Canvas canvas, Size size) {
    const bottom = 18.0, top = 8.0;
    final height = size.height - bottom - top, width = size.width - left;
    final n = data.labels.length;
    if (n == 0 || width <= 0) return;
    final high = data.highest <= 0 ? 1.0 : data.highest;
    final magnitude = math.pow(10, (math.log(high) / math.ln10).floor()).toDouble();
    final scale = (high / magnitude).ceil() * magnitude;
    double y(double v) => top + height - v / scale * height;
    void label(String text, Offset at, {bool rightAligned = false}) {
      final t = TextPainter(text: TextSpan(text: text, style: TextStyle(color: ink, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      t.paint(canvas, rightAligned ? at.translate(-t.width, 0) : at);
    }

    final grid = Paint()
      ..color = ink.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      final v = scale * k / 4;
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), grid);
      label(usageNumber(v, digits: scale < 10 ? 2 : 0), Offset(left - 4, y(v) - 6), rightAligned: true);
    }
    final slot = width / n;
    final step = math.max(1, (n * 34 / width).ceil());
    for (var i = 0; i < n; i += step) {
      label(data.labels[i], Offset(left + slot * i, size.height - bottom + 4));
    }
    if (selected != null) {
      canvas.drawRect(Rect.fromLTWH(left + slot * selected!, top, slot, height), Paint()..color = ink.withValues(alpha: 0.08));
    }
    if (line) {
      for (final s in data.series) {
        final paint = Paint()
          ..color = Color(s.color)
          ..strokeWidth = 2;
        Offset? last;
        for (var i = 0; i < n; i++) {
          final v = s.values[i].value;
          if (v == null) {
            last = null;
            continue;
          }
          final p = Offset(left + slot * (i + 0.5), y(v));
          if (last != null) canvas.drawLine(last, p, paint);
          canvas.drawCircle(p, n > 60 ? 1.5 : 3, paint);
          last = p;
        }
      }
      return;
    }
    final bar = slot * 0.8 / data.series.length;
    for (var k = 0; k < data.series.length; k++) {
      final s = data.series[k];
      for (var i = 0; i < n; i++) {
        final v = s.values[i];
        if (v.value == null) continue;
        final rect = Rect.fromLTRB(left + slot * i + slot * 0.1 + bar * k, y(v.value!), left + slot * i + slot * 0.1 + bar * (k + 1), y(0));
        canvas.drawRect(rect, Paint()..color = Color(s.color));
        if (v.estimated) {
          canvas.save();
          canvas.clipRect(rect);
          final hatch = Paint()
            ..color = const Color(0xCCFFFFFF)
            ..strokeWidth = 1.5;
          for (var d = rect.left - rect.height; d < rect.right; d += 5) {
            canvas.drawLine(Offset(d, rect.bottom), Offset(d + rect.height, rect.top), hatch);
          }
          canvas.restore();
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.data != data || old.line != line || old.ink != ink || old.selected != selected;
}
