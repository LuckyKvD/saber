import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/weather/weather_detail.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/weather/weather_service.dart';

WxForecast forecast() {
  final n = DateTime.now();
  final start = DateTime(n.year, n.month, n.day);
  final times = [for (var i = 0; i < 48; i++) start.add(Duration(hours: i))];
  final body = '{"current":{"weather_code":0,"temperature_2m":5},"hourly":{'
      '"time":[${times.map((t) => '"${t.toIso8601String().substring(0, 16)}"').join(',')}],'
      '"temperature_2m":[${List.filled(48, 3).join(',')}],'
      '"weather_code":[${List.filled(48, 0).join(',')}],'
      '"precipitation_probability":[${List.filled(48, 10).join(',')}]},'
      '"daily":{"precipitation_probability_max":[10]}}';
  return WxForecast.parse(body, n)!;
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  testWidgets('14 Tage eines gemerkten Orts: Name dieses Orts, kein Standort-Aktualisieren', (tester) async {
    Weather.instance.place = 'Standortstadt';
    addTearDown(() => Weather.instance.place = '');
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: WeatherDetail(forecast: forecast(), title: 'Ort B'))));
    await tester.pump();
    expect(find.text('Ort B'), findsOneWidget);
    expect(find.text('Standortstadt'), findsNothing);
    expect(find.byKey(const Key('weather-refresh')), findsNothing);
  });

  testWidgets('Ohne eigenen Ort: Standortname und Aktualisieren wie bisher', (tester) async {
    Weather.instance.place = 'Standortstadt';
    addTearDown(() => Weather.instance.place = '');
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: WeatherDetail(forecast: forecast()))));
    await tester.pump();
    expect(find.text('Standortstadt'), findsOneWidget);
  });
}
