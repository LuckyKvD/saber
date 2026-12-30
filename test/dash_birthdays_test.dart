import 'dart:io';
import 'dart:ui' as ui;

import 'package:saber/data/dash/quotes.dart';
import 'package:saber/pages/home/dash/dash_quotes.dart';
import 'package:saber/data/dash/countdowns.dart';
import 'package:saber/pages/home/dash/dash_countdown.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/birthdays/birthdays.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/pages/home/dash/dash_birthdays.dart';
import 'package:saber/pages/home/dash/dash_health.dart';
import 'package:saber/pages/home/dash/dash_host.dart';

void main() {
  FlavorConfig.setup();

  testWidgets('zeigt die nächsten fünf mit Datum und Alter', (t) async {
    final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await t.runAsync(() async {
      for (final (name, file) in [('DejaVu', font), ('MaterialIcons', icons)]) {
        if (!file.existsSync()) continue;
        final loader = FontLoader(name)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
        await loader.load();
      }
    });
    final oldB = dashBirthdaysLoad, oldN = dashBirthdaysNow, oldH = dashHealthLoad;
    addTearDown(() {
      dashBirthdaysLoad = oldB;
      dashBirthdaysNow = oldN;
      dashHealthLoad = oldH;
    });
    dashBirthdaysNow = () => DateTime(2030, 3, 5, 10);
    dashBirthdaysLoad = () async => [
      for (final (i, d) in ['1990-03-05', '--03-06', '1975-04-01', '2001-05-02', '--06-03', '1980-07-04'].indexed) Birthday.parse('Person ${i + 1}', d)!,
    ];
    dashHealthLoad = () async => StepsStatus.fromMap({
      'sdk': 3,
      'granted': true,
      'state': 'ok',
      'total': 7532,
      'goal': 10000,
      'mode': 'max',
      'selected': <String>[],
      'sources': <Object>[],
      'vitals': {'sys': 122, 'dia': 79, 'pulse': 68, 'spo2': 97.0},
    });
    t.view.physicalSize = const Size(800, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'DejaVu'),
        home: RepaintBoundary(
          key: shot,
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                children: [
                  SizedBox(width: 380, height: 330, child: DashBirthdaysCard()),
                  SizedBox(height: 16),
                  // Wie im Wechsel-Widget mit zwei Zeilen Höhe.
                  SizedBox(width: 380, height: 160, child: DashBirthdaysCard()),
                  SizedBox(height: 16),
                  SizedBox(width: 380, height: 170, child: DashHealthCard(size: DashSize(4, 2))),
                  SizedBox(height: 16),
                  SizedBox(width: 380, height: 80, child: DashHealthCard(size: DashSize(4, 1))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('Person 1'), findsNWidgets(2));
    expect(find.text('wird 40'), findsNWidgets(2));
    expect(find.text('heute'), findsNWidgets(2));
    expect(find.text('morgen'), findsNWidgets(2));
    expect(find.text('Person 6'), findsNothing);
    await t.runAsync(() async {
      final image = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/summary/widgets.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('Countdown: anlegen, zählen, danach vorwärts', (tester) async {
    var store = '';
    Countdowns.read = () => store;
    Countdowns.write = (v) => store = v;
    dashCountdownNow = () => DateTime(2030, 3, 20, 23);
    addTearDown(() => dashCountdownNow = DateTime.now);
    final c = Countdown(id: 'a', title: 'Reise', date: DateTime(2030, 4, 2), icons: const ['🚢', '🌴']);
    expect(c.daysFrom(DateTime(2030, 3, 20, 23)), 13);
    expect(countdownText(13), ('13', 'Tage noch'));
    expect(countdownText(0).$1, 'Heute');
    expect(countdownText(-2), ('2', 'Tage her'));
    Countdowns.save(c, DateTime(2030));
    Countdowns.save(Countdown(id: 'b', title: 'Alt', date: DateTime(2030, 1, 1)), DateTime(2030, 3, 20));
    expect(Countdowns.all(DateTime(2030, 3, 20)).map((e) => e.id), ['a', 'b']);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 400, height: 300, child: DashCountdownCard()))));
    expect(find.text('Reise'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);
    expect(find.text('🚢'), findsWidgets);
    await tester.tap(find.byKey(const Key('countdown-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('countdown-title')), findsOneWidget);
  });

  test('Kurse: ISIN prüfen, deutschen Platz wählen, Verlauf lesen', () {
    expect(Quotes.validIsin('US0378331005'), isTrue);
    expect(Quotes.validIsin('US0378331006'), isFalse);
    expect(Quotes.validIsin('123456'), isFalse);
    final s = Quotes.parseSearch('US0378331005', '{"quotes":[{"symbol":"AAA","shortname":"Muster"},{"symbol":"AAA.DE","longname":"Muster AG"}]}');
    expect((s!.symbol, s.name), ('AAA.DE', 'Muster AG'));
    expect(Quotes.parseSearch('US0378331005', '{"quotes":[]}'), isNull);
  });

  testWidgets('Kurse: Widget zeigt Kurs, Veränderung und Verlauf', (tester) async {
    var store = '';
    Quotes.read = () => store;
    Quotes.write = (v) => store = v;
    Quotes.get = (_) async => '{"chart":{"result":[{"meta":{"regularMarketPrice":110,"currency":"EUR"},"indicators":{"quote":[{"close":[100,null,105,108]}]}}]}}';
    Quotes.save(const [Security(isin: 'US0378331005', symbol: 'AAA.DE', name: 'Muster AG')]);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 420, height: 240, child: DashQuotesCard()))));
    await tester.pump();
    await tester.pump();
    expect(find.text('110,00 EUR'), findsOneWidget);
    expect(find.textContaining('Monat +10,0 %'), findsOneWidget);
    expect(find.byKey(const Key('kurse-chart-US0378331005')), findsOneWidget);
  });
}
