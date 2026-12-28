import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_today.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_health.dart';

/// Stand der Gesundheitswerte für die Kopfzeile der Startseite (aus Health Connect, nur auf diesem Gerät).
/// Lädt alle fünf Minuten neu, solange die Startseite offen ist. Nur Android.
abstract final class HealthStripModel {
  static final status = ValueNotifier<StepsStatus?>(null);
  static final body = ValueNotifier<MoveToday>(const MoveToday());
  static Timer? _timer;
  static var _users = 0;

  static Future<void> refresh() async {
    final s = await dashHealthLoad();
    final t = await moveToday(DateTime.now());
    body.value = t;
    status.value = s == null ? null : moveApply(s, t);
  }

  static void start() {
    if (!Platform.isAndroid) return;
    if (_users++ == 0) {
      unawaited(refresh());
      _timer = Timer.periodic(const Duration(minutes: 5), (_) => unawaited(refresh()));
    }
  }

  static void stop() {
    if (!Platform.isAndroid || _users == 0) return;
    if (--_users == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Gibt es etwas anzuzeigen? Ohne Health Connect oder ohne Werte bleibt die Zeile weg.
  static bool hasData(StepsStatus? s) {
    if (s == null || !s.available) return false;
    return (s.state == 'ok' && s.granted) || s.hasBloodPressure || s.pulse != null || s.spo2 != null;
  }
}

/// Zeile über die ganze Breite unter der Kopfzeile: Schritte, Puls (Durchschnitt heute), Blutdruck und Blutsauerstoff.
/// Fehlende Werte erscheinen nicht.
class HealthStrip extends StatelessWidget {
  const HealthStrip({super.key});

  /// Was sich ein- und ausblenden lässt: Kennung → Bezeichnung.
  static const items = <String, String>{
    'steps': 'Schritte',
    'goals': 'Zielanzeige',
    'pulse': 'Puls',
    'bp': 'Blutdruck',
    'spo2': 'Sauerstoff',
    'temp': 'Temperatur',
    'weight': 'Gewicht',
    'fat': 'Körperfett',
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([HealthStripModel.status, HealthStripModel.body, stows.homeHealthHidden, stows.healthShow]),
      builder: (context, _) {
        final s = HealthStripModel.status.value;
        if (!HealthStripModel.hasData(s)) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final color = theme.colorScheme.primary;
        final style = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface);
        Widget item(Key key, IconData icon, String text) => Row(
          key: key,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 3),
            Text(text, style: style),
          ],
        );
        if (!stows.healthShow.value) return const SizedBox.shrink();
        final hidden = stows.homeHealthHidden.value.split(',').toSet();
        final items = <Widget>[];
        if (s!.state == 'ok' && s.granted) items.add(item(const Key('hs-steps'), Icons.directions_walk, dashHealthSteps(s.total)));
        if (s.pulse != null) items.add(item(const Key('hs-puls'), Icons.favorite_border, '${s.pulse}'));
        if (s.hasBloodPressure) items.add(item(const Key('hs-bp'), Icons.speed, '${s.systolic}/${s.diastolic}'));
        if (s.spo2 != null) {
          final v = s.spo2!;
          items.add(item(const Key('hs-spo2'), Icons.air, v == v.roundToDouble() ? '${v.round()} %' : '${v.toStringAsFixed(1).replaceAll('.', ',')} %'));
        }
        final body = HealthStripModel.body.value;
        if (body.weight case final w?) items.add(item(const Key('hs-weight'), Icons.monitor_weight_outlined, moveKg(w)));
        if (body.fat case final f?) items.add(item(const Key('hs-fat'), Icons.percent, movePercent(f)));
        if (body.temp case final t?) items.add(item(const Key('hs-temp'), Icons.thermostat, '${t.toStringAsFixed(1).replaceAll('.', ',')} °C'));
        items.removeWhere((w) {
          final id = (w.key! as ValueKey<String>).value.substring(3);
          return hidden.contains(id == 'puls' ? 'pulse' : id);
        });
        if (body.goals.isNotEmpty && !hidden.contains('goals')) {
          items.insert(
            0,
            Row(
              key: const Key('hs-goals'),
              mainAxisSize: MainAxisSize.min,
              children: [for (final g in body.goals) Padding(padding: const EdgeInsets.only(right: 4), child: SizedBox.square(dimension: 23, child: FittedBox(child: GoalDot(g))))],
            ),
          );
        }
        return Padding(
          key: const Key('home-health-strip'),
          padding: const EdgeInsets.only(top: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: 16),
                  items[i],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Kleiner Bogen je Ziel mit Zeichen in der Mitte; ist das Ziel erreicht, ist er gefüllt und zeigt einen Haken.
class GoalDot extends StatelessWidget {
  const GoalDot(this.goal, {super.key});

  final GoalProgress goal;

  static const _icons = {'steps': Icons.directions_walk, 'bp': Icons.speed, 'weight': Icons.monitor_weight_outlined};

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      key: Key('goal-${goal.id}'),
      width: 18,
      height: 18,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (goal.reached) DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: colors.primary), child: const SizedBox.expand()),
          if (!goal.reached) Positioned.fill(child: CircularProgressIndicator(value: goal.progress, strokeWidth: 2.5, backgroundColor: colors.outlineVariant)),
          Icon(goal.reached ? Icons.check : _icons[goal.id], size: goal.reached ? 13 : 9, color: goal.reached ? colors.onPrimary : colors.primary),
        ],
      ),
    );
  }
}
