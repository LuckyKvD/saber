import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/pages/home/dash/dash_health_trend.dart';
import 'package:saber/pages/home/dash/dash_health.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';

StepsStatus _status({bool granted = true, String state = 'ok', int total = 7532, Map<String, Object?> vitals = const {}}) => StepsStatus.fromMap({
  'sdk': 3,
  'granted': granted,
  'state': state,
  'total': total,
  'goal': 10000,
  'mode': 'max',
  'selected': <String>[],
  'sources': <Object>[],
  'vitals': vitals,
});

Future<void> _show(WidgetTester tester, StepsStatus? s, {bool editing = false}) async {
  final old = dashHealthLoad;
  addTearDown(() => dashHealthLoad = old);
  dashHealthLoad = () async => s;
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: SizedBox(width: 400, height: 56, child: DashHealthCard(size: const DashSize(4, 1), editing: editing)))),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  FlavorConfig.setup();
  test('Gesundheits-Widget ist angemeldet und passt in die kleinste Höhe', () {
    registerDashWidgets();
    final t = DashRegistry.byId(DashTypes.gesundheit)!;
    expect(t.minH, 1);
    expect(t.defH, greaterThanOrEqualTo(t.minH));
  });

  test('Anzeige: Zahlen mit Punkt, Zeit heute oder Wochentag', () {
    expect(dashHealthSteps(7532), '7.532');
    expect(dashHealthSteps(12), '12');
    expect(dashHealthSteps(1234567), '1.234.567');
    final now = DateTime(2026, 12, 18, 12);
    expect(dashHealthWhen(DateTime(2026, 12, 18, 8, 5), now), '08:05');
    expect(dashHealthWhen(DateTime(2026, 12, 15, 8, 5), now), 'Di');
  });

  testWidgets('zeigt Schritte, Blutdruck, Puls und Sauerstoff', (tester) async {
    await _show(tester, _status(vitals: {'sys': 122, 'dia': 79, 'bpAt': DateTime.now().millisecondsSinceEpoch, 'pulse': 68, 'spo2': 97.0, 'spo2At': DateTime.now().millisecondsSinceEpoch}));
    expect(find.byKey(const Key('gesundheit-schritte')), findsOneWidget);
    expect(find.byKey(const Key('gesundheit-blutdruck')), findsOneWidget);
    expect(find.byKey(const Key('gesundheit-puls')), findsOneWidget);
    expect(find.byKey(const Key('gesundheit-sauerstoff')), findsOneWidget);
    expect(find.text('122/79'), findsOneWidget);
    expect(find.text('7.532'), findsOneWidget);
  });

  testWidgets('fehlende Werte erscheinen nicht', (tester) async {
    await _show(tester, _status(vitals: {'pulse': 70}));
    expect(find.byKey(const Key('gesundheit-schritte')), findsOneWidget);
    expect(find.byKey(const Key('gesundheit-puls')), findsOneWidget);
    expect(find.byKey(const Key('gesundheit-blutdruck')), findsNothing);
    expect(find.byKey(const Key('gesundheit-sauerstoff')), findsNothing);
  });

  testWidgets('ohne Schritte-Erlaubnis zeigt es trotzdem die anderen Werte', (tester) async {
    await _show(tester, _status(granted: true, state: 'perm', vitals: {'sys': 120, 'dia': 80}));
    expect(find.byKey(const Key('gesundheit-schritte')), findsNothing);
    expect(find.byKey(const Key('gesundheit-blutdruck')), findsOneWidget);
  });

  testWidgets('ohne Zugriff: Hinweis zum Erlauben', (tester) async {
    await _show(tester, _status(granted: false, state: 'perm'));
    expect(find.byKey(const Key('gesundheit-erlauben')), findsOneWidget);
  });

  testWidgets('ohne Health Connect: nichts', (tester) async {
    await _show(tester, StepsStatus.fromMap({'sdk': 1}));
    expect(find.byKey(const Key('dash-gesundheit')), findsNothing);
    expect(find.byKey(const Key('gesundheit-erlauben')), findsNothing);
  });

  testWidgets('leer: ohne Bearbeiten nichts', (tester) async {
    await _show(tester, _status(state: 'err'));
    expect(find.byKey(const Key('dash-gesundheit-hinweis')), findsNothing);
  });

  testWidgets('leer: beim Bearbeiten ein Hinweis', (tester) async {
    await _show(tester, _status(state: 'err'), editing: true);
    expect(find.byKey(const Key('dash-gesundheit-hinweis')), findsOneWidget);
  });

  test('Kacheln: schmal und hoch untereinander, sonst im Raster', () {
    expect(dashHealthColumns(6, 400, 56), 6);
    expect(dashHealthColumns(6, 360, 160), 3);
    expect(dashHealthColumns(4, 100, 320), 1);
  });

  Future<void> showTrend(WidgetTester tester, HealthTrend? t, {double width = 400}) async {
    final old = dashHealthTrendLoad;
    addTearDown(() => dashHealthTrendLoad = old);
    dashHealthTrendLoad = () async => t;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: width, height: 320, child: const DashHealthTrend())))));
    await tester.pump();
    await tester.pump();
  }

  test('Verlauf: zehn Messungen, sonst Tageswerte', () {
    final now = DateTime(2026, 12, 20, 12);
    final state = MoveState();
    final health = MoveHealth(state);
    final ten = [for (var i = 1; i <= 12; i++) (DateTime(2026, 12, i, 8), 120.0 + i, 80.0)];
    final t = HealthTrend.from(health, now, measurements: ten);
    expect(t.measured, isTrue);
    expect(t.pressure.length, 10);
    expect(t.pressure.first.$2, 123);
    expect(HealthTrend.from(health, now).isEmpty, isTrue);
  });

  testWidgets('Verlauf zeigt vier Diagramme, auch schmal', (tester) async {
    final now = DateTime.now();
    final days = [for (var i = 9; i >= 0; i--) (DateTime(now.year, now.month, now.day - i), 70.0 + i)];
    final t = HealthTrend(steps: days, pulse: days, weight: days, pressure: [for (final d in days) (d.$1, 125.0, 82.0)], goal: 75);
    for (final width in [400.0, 220.0]) {
      await showTrend(tester, t, width: width);
      for (final k in ['schritte', 'blutdruck', 'puls', 'gewicht']) {
        expect(find.byKey(Key('verlauf-$k')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Ø 125/82'), findsOneWidget);
  });

  testWidgets('Verlauf ohne Werte: Hinweis', (tester) async {
    await showTrend(tester, const HealthTrend());
    expect(find.byKey(const Key('dash-verlauf-hinweis')), findsOneWidget);
  });
}
