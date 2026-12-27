import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/birthdays/birthday_service.dart';
import 'package:saber/data/birthdays/birthdays.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Feder-Widget „Geburtstage“: die nächsten fünf mit Datum und, wenn bekannt, Alter.
void registerDashBirthdays() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.geburtstage,
      name: 'Geburtstage',
      description: 'Die nächsten fünf Geburtstage deiner Kontakte mit Datum und Alter.',
      icon: Icons.cake_outlined,
      minW: 3,
      minH: 2,
      defW: 4,
      defH: 3,
      maxW: 12,
      maxH: 6,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => DashBirthdaysCard(key: ValueKey('geburtstage-${item.id}'));

/// Laden und heutiger Tag; in Tests ersetzbar.
Future<List<Birthday>> Function() dashBirthdaysLoad = BirthdayService.load;
DateTime Function() dashBirthdaysNow = DateTime.now;

/// „heute“, „morgen“ oder Wochentag mit Datum.
String dashBirthdayWhen(DateTime day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  if (day == today) return 'heute';
  if (day == DateTime(today.year, today.month, today.day + 1)) return 'morgen';
  const days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  return '${days[day.weekday - 1]}, ${day.day}.${day.month}.';
}

class DashBirthdaysCard extends StatefulWidget {
  const DashBirthdaysCard({super.key});

  @override
  State<DashBirthdaysCard> createState() => _DashBirthdaysCardState();
}

class _DashBirthdaysCardState extends State<DashBirthdaysCard> {
  List<Birthday>? _all;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    BirthdayService.revision.addListener(_reload);
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => _reload());
    _reload();
  }

  @override
  void dispose() {
    BirthdayService.revision.removeListener(_reload);
    _timer?.cancel();
    super.dispose();
  }

  void _reload() => unawaited(
    dashBirthdaysLoad().then((v) {
      if (mounted) setState(() => _all = v);
    }),
  );

  @override
  Widget build(BuildContext context) {
    final all = _all;
    if (all == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final now = dashBirthdaysNow();
    final next = [...all]..sort((a, b) {
      final d = a.next(now).compareTo(b.next(now));
      return d != 0 ? d : a.name.compareTo(b.name);
    });
    return Card(
      key: const Key('dash-geburtstage'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Antippen liest die Kontakte neu.
        onTap: () => unawaited(BirthdayService.instance.refresh()),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: LayoutBuilder(
            builder: (context, box) {
              // Niedrig und breit (z. B. im Wechsel-Widget): zwei Spalten, damit die Schrift lesbar bleibt.
              final two = box.maxHeight < 260 && box.maxWidth >= 320 && next.length > 1;
              final rows = [for (final b in next.take(5)) _row(theme, b, b.next(now), now, dense: two)];
              final half = (rows.length + 1) ~/ 2;
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: box.maxWidth < 260 ? 260 : box.maxWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Geburtstage', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                      if (next.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Noch keine Geburtstage in den Kontakten. Tippen zum Neulesen.')),
                      if (two)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Column(children: rows.sublist(0, half))),
                            const SizedBox(width: 8),
                            Expanded(child: Column(children: rows.sublist(half))),
                          ],
                        )
                      else
                        ...rows,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _row(ThemeData theme, Birthday b, DateTime day, DateTime now, {bool dense = false}) {
    final today = day == DateTime(now.year, now.month, now.day);
    final age = b.year == null || day.year <= b.year! ? null : day.year - b.year!;
    return Container(
      margin: EdgeInsets.only(top: dense ? 3 : 6),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 2 : 6),
      decoration: BoxDecoration(
        color: today ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const CustomPaint(size: Size(30, 30), painter: CakePainter()),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text(dashBirthdayWhen(day, now), style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (age != null) Text('wird $age', style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// Die kleine Torte vor dem Namen: Teller, zwei Böden mit Guss und eine brennende Kerze.
class CakePainter extends CustomPainter {
  const CakePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 30, size.height / 30);
    final p = Paint()..isAntiAlias = true;
    RRect box(double l, double t, double r, double b, double radius) => RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));
    canvas.drawRRect(box(1, 26, 29, 29, 1.5), p..color = const Color(0xFFB0BEC5));
    canvas.drawRRect(box(3, 19, 27, 27, 2), p..color = const Color(0xFF8D5524));
    canvas.drawRRect(box(6, 12, 24, 20, 2), p..color = const Color(0xFFF6C177));
    // Guss mit Tropfen auf beiden Böden.
    p.color = const Color(0xFFFF6FA5);
    canvas.drawRRect(box(6, 11, 24, 15, 2), p);
    canvas.drawRRect(box(3, 18.5, 27, 21.5, 1.5), p);
    for (final x in const [8.0, 13.0, 18.0, 22.0]) {
      canvas.drawCircle(Offset(x, 15), 1.6, p);
    }
    for (final x in const [6.0, 12.0, 18.0, 24.0]) {
      canvas.drawCircle(Offset(x, 21.5), 1.5, p);
    }
    canvas.drawRRect(box(13.8, 5, 16.2, 11.5, 0.8), p..color = const Color(0xFF4DABF7));
    canvas.drawOval(const Rect.fromLTRB(13, 0, 17, 5.4), p..color = const Color(0xFFFF922B));
    canvas.drawOval(const Rect.fromLTRB(14, 2, 16, 5), p..color = const Color(0xFFFFE066));
  }

  @override
  bool shouldRepaint(CakePainter oldDelegate) => false;
}
