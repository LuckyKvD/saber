import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/pages/home/health_strip.dart';

StepsStatus status({int total = 6230, int? sys, int? dia, int? pulse, double? spo2, bool granted = true, String state = 'ok', int sdk = 3}) => StepsStatus(
  sdk: sdk,
  granted: granted,
  background: false,
  state: state,
  total: total,
  goal: 10000,
  mode: 'max',
  selected: const {},
  sources: const [],
  systolic: sys,
  diastolic: dia,
  pulse: pulse,
  spo2: spo2,
);

void main() {
  FlavorConfig.setup();
  tearDown(() => HealthStripModel.status.value = null);

  test('hasData: nur mit Health Connect und mindestens einem Wert', () {
    expect(HealthStripModel.hasData(null), isFalse);
    expect(HealthStripModel.hasData(status(sdk: 1)), isFalse);
    expect(HealthStripModel.hasData(status()), isTrue);
    expect(HealthStripModel.hasData(status(granted: false, state: 'perm')), isFalse);
    expect(HealthStripModel.hasData(status(granted: false, state: 'perm', pulse: 70)), isTrue);
  });

  testWidgets('Zeile zeigt Schritte, Puls, Blutdruck und Sauerstoff; Fehlendes fehlt', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: HealthStrip())));
    expect(find.byKey(const Key('home-health-strip')), findsNothing);

    HealthStripModel.status.value = status(sys: 120, dia: 80, pulse: 72, spo2: 97);
    await t.pump();
    expect(find.byKey(const Key('home-health-strip')), findsOneWidget);
    expect(find.text('6.230'), findsOneWidget);
    expect(find.text('72'), findsOneWidget);
    expect(find.text('120/80'), findsOneWidget);
    expect(find.text('97 %'), findsOneWidget);

    HealthStripModel.status.value = status(spo2: 96.5);
    await t.pump();
    expect(find.byKey(const Key('hs-steps')), findsOneWidget);
    expect(find.byKey(const Key('hs-puls')), findsNothing);
    expect(find.byKey(const Key('hs-bp')), findsNothing);
    expect(find.text('96,5 %'), findsOneWidget);

    HealthStripModel.status.value = null;
    await t.pump();
    expect(find.byKey(const Key('home-health-strip')), findsNothing);
  });

  testWidgets('Zeile passt auch in schmale Kopfzeilen (verkleinert statt überlaufen)', (t) async {
    t.view.physicalSize = const Size(200, 400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    HealthStripModel.status.value = status(sys: 120, dia: 80, pulse: 72, spo2: 97);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: HealthStrip())));
    expect(find.byKey(const Key('hs-spo2')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
