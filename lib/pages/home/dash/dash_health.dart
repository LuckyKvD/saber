import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/move_today.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Widget „Gesundheit“: Schritte (Balken zum Ziel), Blutdruck, durchschnittlicher Puls von heute und
/// Blutsauerstoff aus Health Connect, als Kacheln, die sich der Größe anpassen.
/// Fehlt ein Wert in Health Connect oder ist er nicht erlaubt, erscheint er nicht.
void registerDashHealth() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.gesundheit,
      name: 'Gesundheit',
      description: 'Schritte mit Balken, Blutdruck, Puls (Durchschnitt heute) und Blutsauerstoff aus Health Connect. Fehlende Werte erscheinen nicht. Nur auf diesem Gerät.',
      icon: Icons.favorite_border,
      minW: 3,
      minH: 1,
      defW: 4,
      defH: 2,
      maxW: 12,
      maxH: 4,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) =>
    DashHealthCard(key: ValueKey('gesundheit-${item.id}'), size: size, editing: host.editing);

/// Lädt den Stand; in Tests ersetzbar.
Future<StepsStatus?> Function() dashHealthLoad = HealthSteps.status;
Future<StepsStatus?> Function() dashHealthRequest = HealthSteps.request;

/// Spaltenzahl, bei der die Kacheln am größten werden (Richtmaß 100 × 70).
int dashHealthColumns(int n, double width, double height) {
  var best = 1;
  var score = 0.0;
  for (var c = 1; c <= n; c++) {
    final rows = (n / c).ceil();
    final w = width / c / 100, h = height / rows / 70;
    final s = w < h ? w : h;
    if (s > score) {
      score = s;
      best = c;
    }
  }
  return best;
}

/// Uhrzeit heute, sonst Wochentag (z. B. „08:15“ oder „Mo“).
String dashHealthWhen(DateTime t, DateTime now) {
  final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
  if (sameDay) return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  const days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  return days[t.weekday - 1];
}

String dashHealthSteps(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

class DashHealthCard extends StatefulWidget {
  const DashHealthCard({super.key, required this.size, this.editing = false});

  final DashSize size;
  final bool editing;

  @override
  State<DashHealthCard> createState() => _DashHealthCardState();
}

class _DashHealthCardState extends State<DashHealthCard> {
  StepsStatus? _s;
  var _body = const MoveToday();
  bool _loaded = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load([Future<StepsStatus?>? call]) async {
    final s = await (call ?? dashHealthLoad());
    final t = await moveToday(DateTime.now());
    if (!mounted) return;
    setState(() {
      _body = t;
      _s = s == null ? null : moveApply(s, t);
      _loaded = true;
    });
  }

  void _tap() {
    final s = _s;
    if (s != null && s.available && !s.granted) {
      _load(dashHealthRequest());
    } else {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stows.healthShow,
    builder: (context, show, _) {
      if (show) return _content(context);
      return widget.editing ? _note(context, 'Gesundheit: Werte sind ausgeblendet.') : const SizedBox.shrink();
    },
  );

  Widget _content(BuildContext context) {
    final s = _s;
    if (!_loaded) return const SizedBox.shrink();
    final theme = Theme.of(context);
    // Health Connect fehlt oder gibt es hier nicht: das Widget erscheint nicht (beim Bearbeiten ein Hinweis).
    if (s == null || !s.available) {
      return widget.editing ? _note(context, 'Gesundheit: Health Connect ist auf diesem Gerät nicht verfügbar.') : const SizedBox.shrink();
    }
    final anyVital = s.hasBloodPressure || s.pulse != null || s.spo2 != null;
    if (!s.granted && !anyVital) {
      return _note(context, 'Gesundheit: tippen und Zugriff auf Health Connect erlauben.', onTap: _tap, key: const Key('gesundheit-erlauben'));
    }
    final now = DateTime.now();
    final tiny = widget.size.tiny;
    final cs = theme.colorScheme;
    final items = <Widget>[];
    Widget tile(Key key, IconData icon, String label, String value, {String? hint, double? progress}) => Container(
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: FittedBox(
        fit: BoxFit.contain,
        // Gleiches Grundmaß für alle Kacheln, damit die Schrift überall gleich groß wird.
        child: SizedBox(
          width: 96,
          height: 66,
          // Lange Werte oder große Schrift werden kleiner statt abgeschnitten.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
            key: key,
            mainAxisSize: MainAxisSize.min,
            children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: cs.primary),
                const SizedBox(width: 3),
                Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
              ],
            ),
            Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.15)),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SizedBox(
                  width: 80,
                  child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress, minHeight: 7)),
                ),
              ),
            if (hint != null && !tiny) Text(hint, style: theme.textTheme.bodySmall?.copyWith(fontSize: 10, height: 1.1)),
          ],
            ),
          ),
        ),
      ),
    );
    if (s.state == 'ok') {
      final frac = s.goal <= 0 ? 0.0 : (s.total / s.goal).clamp(0.0, 1.0);
      items.add(tile(const Key('gesundheit-schritte'), Icons.directions_walk, 'Schritte', dashHealthSteps(s.total), progress: frac));
    }
    if (s.hasBloodPressure) {
      items.add(tile(const Key('gesundheit-blutdruck'), Icons.speed, 'Blutdruck', '${s.systolic}/${s.diastolic}', hint: s.bpAt == null ? null : dashHealthWhen(s.bpAt!, now)));
    }
    if (s.pulse != null) {
      items.add(tile(const Key('gesundheit-puls'), Icons.favorite_border, 'Puls', '${s.pulse}', hint: 'Ø heute'));
    }
    if (s.spo2 != null) {
      final v = s.spo2!;
      final txt = v == v.roundToDouble() ? '${v.round()} %' : '${v.toStringAsFixed(1).replaceAll('.', ',')} %';
      items.add(tile(const Key('gesundheit-sauerstoff'), Icons.air, 'Sauerstoff', txt, hint: s.spo2At == null ? null : dashHealthWhen(s.spo2At!, now)));
    }
    if (_body.weight case final w?) items.add(tile(const Key('gesundheit-gewicht'), Icons.monitor_weight_outlined, 'Gewicht', moveKg(w)));
    if (_body.fat case final f?) items.add(tile(const Key('gesundheit-koerperfett'), Icons.percent, 'Körperfett', movePercent(f)));
    if (items.isEmpty) {
      return widget.editing ? _note(context, 'Gesundheit: keine Werte in Health Connect gefunden.') : const SizedBox.shrink();
    }
    return Card(
      key: const Key('dash-gesundheit'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('gesundheit-tap'),
        onTap: _tap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: LayoutBuilder(
            builder: (context, box) {
              final cols = dashHealthColumns(items.length, box.maxWidth, box.maxHeight);
              return Column(
                children: [
                  for (var i = 0; i < items.length; i += cols)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final t in items.skip(i).take(cols)) Expanded(child: Padding(padding: const EdgeInsets.all(3), child: t)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text, {VoidCallback? onTap, Key? key}) => Card(
    key: key ?? const Key('dash-gesundheit-hinweis'),
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: const TextStyle(fontSize: 12)))),
      ),
    ),
  );
}
