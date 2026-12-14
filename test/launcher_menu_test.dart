import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/flavor_config.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Versteckte Apps werden gespeichert und wieder geladen', () {
    LauncherApi.setHidden({'b.app', 'a.app'});
    expect(stows.launcherHidden.value, '["a.app","b.app"]');
    LauncherApi.hidden.value = const {};
    LauncherApi.loadFolders();
    expect(LauncherApi.hidden.value, {'a.app', 'b.app'});
    LauncherApi.setHidden({...LauncherApi.hidden.value}..remove('a.app'));
    expect(LauncherApi.hidden.value, {'b.app'});
  });

  test('Kaputte Liste ergibt keine versteckten Apps', () {
    stows.launcherHidden.value = '{kaputt';
    LauncherApi.loadFolders();
    expect(LauncherApi.hidden.value, isEmpty);
    stows.launcherHidden.value = '';
  });
}
