import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_draft.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/usage/usage_entry_page.dart';
import 'package:saber/pages/usage/usage_page.dart';
import 'package:saber/pages/usage/usage_tariff_page.dart';

class _Store implements MoveStore {
  String? text;
  @override
  Future<String?> load() async => text;
  @override
  Future<void> save(String t) async => text = t;
}

class _Exchange implements MoveExchange {
  final files = <String, String>{};
  @override
  Future<Map<String, String?>> readAll() async => {...files};
  @override
  Future<void> write(String device, String text) async => files[device] = text;
}

MoveRepo _repo(String device, _Exchange exchange) => MoveRepo(store: _Store(), exchange: exchange, device: () => device);

Reading _r(String id, UsageMeter m, int month, double v) => Reading(id: id, meter: m, day: usageDay(2024, month, 28), value: v);

void main() {
  setUp(() => UsageDrafts.store = _Store());

  testWidgets('Erfassen speichert nur ausgefüllte Zähler', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _repo('a', _Exchange());
    await repo.saveReadings([_r('1', UsageMeter.gas, 1, 100), _r('2', UsageMeter.gas, 2, 130)]);
    await tester.pumpWidget(MaterialApp(home: UsagePage(repo: repo)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('usage-card-gas')), findsOneWidget);
    await tester.tap(find.byKey(const Key('usage-add')));
    await tester.pumpAndSettle();
    expect(find.byType(UsageEntryPage), findsOneWidget);
    await tester.enterText(find.byKey(const Key('usage-value-water')), '12,5');
    await tester.tap(find.byKey(const Key('usage-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('usage-results-ok')));
    await tester.pumpAndSettle();
    expect(repo.state.readings.where((r) => r.meter == UsageMeter.water).single.value, 12.5);
    expect(repo.state.readings.length, 3);
  });

  testWidgets('Zählernummer nachtragen und Zählerwechsel ohne alte Nummer', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _repo('a', _Exchange());
    await repo.saveReadings([_r('1', UsageMeter.gas, 1, 100), _r('2', UsageMeter.gas, 2, 130)]);

    // Nur die Nummer nachtragen gilt für alle bisherigen Ablesungen.
    await repo.renumber(UsageMeter.gas, '', 'A-1');
    expect(repo.state.readings.map((r) => r.number), everyElement('A-1'));
    expect(repo.state.meterNumber(UsageMeter.gas), 'A-1');

    await tester.pumpWidget(MaterialApp(home: UsageEntryPage(repo: repo, today: usageDay(2024, 3, 28))));
    await tester.pumpAndSettle();
    expect(find.text('A-1'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('usage-value-gas')), '5');
    await tester.enterText(find.byKey(const Key('usage-number-gas')), 'B-2');
    await tester.tap(find.byKey(const Key('usage-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zähler wurde gewechselt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    final gas = repo.state.series(UsageMeter.gas);
    expect(gas.readings.map((r) => r.number), ['A-1', 'A-1', 'B-2']);
    expect(repo.state.swaps(UsageMeter.gas).keys, contains('B-2'));
  });

  test('Ohne alte Nummer bekommt der bisherige Zähler einen Platzhalter; Berichtigen nimmt den Wechsel mit', () async {
    final repo = _repo('a', _Exchange());
    await repo.saveReadings([_r('1', UsageMeter.water, 1, 100)]);
    await repo.renumber(UsageMeter.water, '', 'Zähler 1', before: usageTime(usageDay(2024, 2, 1)));
    await repo.saveReadings([Reading(id: '2', meter: UsageMeter.water, day: usageDay(2024, 2, 28), value: 2, number: 'N')]);
    await repo.saveSwap(UsageMeter.water, 'N', const MeterSwap(end: 110, start: 0));
    await repo.renumber(UsageMeter.water, 'N', 'M');
    expect(repo.state.swaps(UsageMeter.water).keys, ['M']);
    expect(repo.state.meterNumber(UsageMeter.water), 'M');
  });

  testWidgets('Tarif anlegen und anzeigen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _repo('a', _Exchange());
    await repo.saveReadings([_r('1', UsageMeter.draw, 1, 100), _r('2', UsageMeter.draw, 2, 400)]);
    await tester.pumpWidget(MaterialApp(home: UsageTariffPage(repo: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('usage-tariff-add-power')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('usage-tariff-save')));
    await tester.pumpAndSettle();
    expect(repo.state.tariffs.single.group, UsageGroup.power);
    expect(find.text('Kündigungstermin fehlt', findRichText: true), findsNothing);
    expect(find.textContaining('Noch keine Preise eingetragen.'), findsOneWidget);
  });

  test('Zwei Geräte offline: beides bleibt, Löschen wirkt überall', () async {
    final exchange = _Exchange();
    final a = _repo('a', exchange), b = _repo('b', exchange);
    await a.saveReadings([_r('1', UsageMeter.gas, 1, 100)]);
    await b.saveReadings([_r('2', UsageMeter.water, 1, 5), _r('3', UsageMeter.gas, 1, 101)]);
    await a.sync();
    await b.sync();
    await a.sync();
    expect(a.state.readings.length, 3);
    await b.set('r/1', null);
    await b.sync();
    await a.sync();
    expect(a.state.readings.map((r) => r.id).toSet(), {'2', '3'});
    exchange.files['c'] = 'kaputt';
    exchange.files['d'] = '{"v":99,"reset":0,"r":{}}';
    await a.sync();
    expect(a.error, isNotNull);
    expect(exchange.files['c'], 'kaputt');
    expect(a.state.readings.length, 2);
  });
}
