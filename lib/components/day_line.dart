import 'package:material_ui/material_ui.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/move/achievements.dart';

const trophyColors = {
  TrophyTier.bronze: Color(0xFFCD7F32),
  TrophyTier.silver: Color(0xFF8E9AAF),
  TrophyTier.gold: Color(0xFFE6A700),
  TrophyTier.diamond: Color(0xFF00B4D8),
};

/// Kleiner Pokal in der Farbe seiner Stufe.
class TrophyIcon extends StatelessWidget {
  const TrophyIcon(this.tier, {super.key, this.size = 20});
  final TrophyTier tier;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _CupPainter(trophyColors[tier]!));
}

class _CupPainter extends CustomPainter {
  _CupPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final fill = Paint()..color = color;
    final handle = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.09;
    canvas.drawArc(Rect.fromLTWH(w * 0.06, h * 0.12, w * 0.36, h * 0.34), 1.2, 3.5, false, handle);
    canvas.drawArc(Rect.fromLTWH(w * 0.58, h * 0.12, w * 0.36, h * 0.34), -1.55, 3.5, false, handle);
    final bowl = Path()
      ..moveTo(w * 0.22, h * 0.06)
      ..lineTo(w * 0.78, h * 0.06)
      ..cubicTo(w * 0.78, h * 0.48, w * 0.64, h * 0.62, w * 0.5, h * 0.62)
      ..cubicTo(w * 0.36, h * 0.62, w * 0.22, h * 0.48, w * 0.22, h * 0.06);
    canvas.drawPath(bowl, fill);
    canvas.drawRect(Rect.fromLTWH(w * 0.45, h * 0.6, w * 0.1, h * 0.2), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.28, h * 0.79, w * 0.44, h * 0.15), Radius.circular(w * 0.05)), fill);
    canvas.drawRect(Rect.fromLTWH(w * 0.34, h * 0.12, w * 0.07, h * 0.28), Paint()..color = const Color(0x66FFFFFF));
  }

  @override
  bool shouldRepaint(_CupPainter old) => old.color != color;
}

/// Die wichtigsten Dinge eines Tages als kurze bunte Zeile.
List<(IconData, Color, String)> dayFacts(DayLog log, {bool health = true}) {
  String n(Object? v) => v is num ? (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1)).replaceAll('.', ',') : '';
  final h = log.health;
  final bp = h['bp'];
  String clip(String t) => t.length > 28 ? '${t.substring(0, 27)}…' : t;
  return [
    if (log.weather case final DiaryWeather w?) (Icons.wb_sunny_outlined, const Color(0xFFF59F00), '${w.tmin.round()} bis ${w.tmax.round()} °C'),
    if (health) ...[
      if (h['steps'] != null) (Icons.directions_walk, const Color(0xFF2F9E44), '${n(h['steps'])} Schritte'),
      if (bp is List && bp.length > 1) (Icons.speed, const Color(0xFFE03131), '${n(bp[0])}/${n(bp[1])}'),
      if (h['pulse'] != null) (Icons.favorite, const Color(0xFFD6336C), 'Puls ${n(h['pulse'])}'),
      if (h['weight'] != null) (Icons.monitor_weight_outlined, const Color(0xFF7048E8), '${n(h['weight'])} kg'),
      if (h['spo2'] != null) (Icons.air, const Color(0xFF1C7ED6), '${n(h['spo2'])} %'),
      if (h['temp'] != null) (Icons.thermostat, const Color(0xFFE8590C), '${n(h['temp'])} °C'),
    ],
    for (final f in log.films.entries) (Icons.movie_outlined, const Color(0xFF9C36B5), '${clip(f.key)} ${f.value} %'),
    for (final r in log.reads.entries) (Icons.menu_book, const Color(0xFF0C8599), '${clip(r.key)} ${r.value} %'),
  ];
}

class DayLine extends StatelessWidget {
  const DayLine(this.log, {super.key, this.health = true, this.single = false});
  final DayLog log;

  /// `false`: Gesundheitswerte und Pokale sind auf diesem Gerät ausgeblendet.
  final bool health;

  /// Eine schiebbare Zeile (im Eintrag) statt mehrerer Zeilen (in der Liste).
  final bool single;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      if (health)
        for (final t in log.awarded) Tooltip(message: '${t.title}: ${t.cheer}', triggerMode: TooltipTriggerMode.tap, child: TrophyIcon(t.tier)),
      for (final (icon, color, text) in dayFacts(log, health: health))
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 3),
            Text(text, style: const TextStyle(fontSize: 12)),
          ],
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    if (single) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 10), child: c)]),
      );
    }
    return Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: chips);
  }
}
