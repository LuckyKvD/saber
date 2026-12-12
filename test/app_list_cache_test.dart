import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/launcher_api.dart';

void main() {
  test('App-Liste: Speichern und Lesen; kaputte Daten sind leer', () {
    const apps = [
      LauncherApp(package: 'a', cls: 'A', label: 'Alpha', profile: 0, work: false),
      LauncherApp(package: 'b', cls: 'B', label: 'Beta', profile: 10, work: true),
    ];
    final r = AppListCache.decode(AppListCache.encode(apps));
    expect(r.map((e) => e.key).toList(), ['a/A/0', 'b/B/10']);
    expect(r.last.work, isTrue);
    expect(AppListCache.decode(''), isEmpty);
    expect(AppListCache.decode('{kaputt'), isEmpty);
    expect(AppListCache.decode('{"a":1}'), isEmpty);
    expect(AppListCache.decode('[{"package":"a"},1,{"package":"p","class":"c","label":"L"}]').single.label, 'L');
  });
}
