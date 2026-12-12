import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/pages/home/dash/dash_extra.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';

void main() {
  group('App-Ordner', () {
    test('Neuer Ordner, App hinzufügen, eine App liegt nur in einem Ordner', () {
      var f = AppFolders.create(const [], 'Spiele', 'a', id: 'f1');
      f = AppFolders.addApp(f, 'f1', 'b');
      expect(f.single.packages, ['a', 'b']);
      f = AppFolders.create(f, 'Büro', 'b', id: 'f2');
      expect(f[0].packages, ['a']);
      expect(f[1].packages, ['b']);
      f = AppFolders.addApp(f, 'f1', 'b');
      expect(f.map((e) => e.packages).toList(), [['a', 'b']], reason: 'leerer Ordner verschwindet');
    });

    test('Leerer Ordner verschwindet, Auflösen gibt die Apps frei, Umbenennen begrenzt den Namen', () {
      var f = AppFolders.create(const [], 'X', 'a', id: 'f1');
      expect(AppFolders.removeApp(f, 'a'), isEmpty);
      expect(AppFolders.hidden(f), {'a'});
      f = AppFolders.rename(f, 'f1', 'N' * 80);
      expect(f.single.name.length, AppFolders.maxNameLength);
      f = AppFolders.rename(f, 'f1', '   ');
      expect(f.single.name, 'Ordner');
      expect(AppFolders.hidden(AppFolders.delete(f, 'f1')), isEmpty);
      expect(AppFolders.folderOf(f, 'a')?.id, 'f1');
      expect(AppFolders.folderOf(f, 'zzz'), isNull);
    });

    test('Speichern und Lesen; kaputte Daten und doppelte Einträge werden abgefangen', () {
      final f = AppFolders.addApp(AppFolders.create(const [], 'A', 'a', id: 'f1'), 'f1', 'b');
      expect(AppFolders.parse(AppFolders.encode(f)).single.packages, ['a', 'b']);
      expect(AppFolders.parse(''), isEmpty);
      expect(AppFolders.parse('{kaputt'), isEmpty);
      expect(AppFolders.parse('{"a":1}'), isEmpty);
      final dup = AppFolders.parse('[{"id":"f1","name":"A","apps":["a","a"]},{"id":"f2","name":"B","apps":["a","c"]},{"id":"f1","name":"C","apps":[]}]');
      expect(dup.map((e) => e.packages).toList(), [['a'], ['c']]);
      expect(AppFolders.newId(dup), 'f3');
    });
  });

  group('Wechsel-Widget mit Android-Widgets', () {
    setUpAll(registerDashWidgets);

    test('Android-Widgets werden gelesen; Doppelte und Kaputte fallen weg', () {
      final a = rotatorAndroid({
        'android': [
          {'id': 5, 'label': 'Wetter'},
          {'id': 5, 'label': 'Doppelt'},
          {'id': 'x'},
          'kaputt',
          {'id': 7},
        ],
      });
      expect(a.map((e) => e.id).toList(), [5, 7]);
      expect(a.last.label, 'Widget');
      expect(rotatorAndroid(const {}), isEmpty);
    });

    test('Mit Android-Widgets kommen keine Standard-Typen dazu; Seiten: erst eigene, dann Android', () {
      expect(rotatorTypes({'android': [{'id': 5, 'label': 'W'}]}), isEmpty);
      final pages = rotatorPages({'typen': [DashTypes.mail], 'android': [{'id': 5, 'label': 'W'}]});
      expect(pages.map((p) => p.key).toList(), [DashTypes.mail, 'android:5']);
      expect(pages.last.androidId, 5);
      expect(rotatorPages(const {}).length, 2, reason: 'Standard: Anrufe und E-Mail');
    });

    test('Die Kachel Android-Widget selbst ist im Wechsel nicht wählbar', () {
      expect(rotatorChoices().any((t) => t.id == DashTypes.androidWidget), isFalse);
      expect(DashRegistry.isKnown(DashTypes.androidWidget), isTrue);
    });
  });
}
