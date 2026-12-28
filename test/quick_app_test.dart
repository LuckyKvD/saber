import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/quick_app.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

const _bank = LauncherApp(package: 'x.bank', cls: 'x.bank.Main', label: 'Bezahlen Test', profile: 0, work: false);
const _other = LauncherApp(package: 'x.other', cls: 'x.other.Main', label: 'Andere', profile: 0, work: false);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  testWidgets('erstes Tippen wählt und startet, danach startet ein Tippen direkt, lang drücken ändert', (tester) async {
    final started = <String>[];
    const channel = MethodChannel('de.luckykvd.feder/launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') started.add((call.arguments as Map)['package'] as String);
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      LauncherApi.apps.value = const [];
      stows.payApp.value = '';
      stows.cardsApp.value = '';
    });
    LauncherApi.apps.value = const [_other, _bank];
    stows.payApp.value = '';

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: QuickAppButton(QuickSlot.pay)))));
    await tester.tap(find.byKey(const Key('dash-quick-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-pick-x.bank')));
    await tester.pumpAndSettle();
    expect(started, ['x.bank']);
    expect(stows.payApp.value, _bank.key);

    await tester.tap(find.byKey(const Key('dash-quick-pay')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-picker')), findsNothing);
    expect(started, ['x.bank', 'x.bank']);

    await tester.longPress(find.byKey(const Key('dash-quick-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-pick-x.other')));
    await tester.pumpAndSettle();
    expect(stows.payApp.value, _other.key);
    expect(started.length, 2, reason: 'Ändern startet nichts');
    expect(stows.cardsApp.value, '', reason: 'jeder Knopf merkt sich seine eigene App');
  });

  test('nach einem App-Update zählt das Paket', () {
    expect(QuickApp.find('x.bank/x.bank.Alt/0', const [_other, _bank])?.package, 'x.bank');
    expect(QuickApp.find('x.weg/y/0', const [_bank]), isNull);
    expect(QuickApp.find('', const [_bank]), isNull);
  });
}
