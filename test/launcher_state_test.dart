import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/launcher/launcher_state.dart';

void main() {
  final folders = AppFolders.addApp(AppFolders.create(const [], 'Spiele', 'a', id: 'f1'), 'f1', 'b');

  test('Speichern und Lesen: Favoriten, Ordner, Nachrichten-Apps', () {
    final s = LauncherState(updated: 5, favorites: const ['x', 'y'], folders: folders, messageApps: const ['m']);
    final r = LauncherState.tryParse(s.encode())!;
    expect(r.updated, 5);
    expect(r.favorites, ['x', 'y']);
    expect(r.folders.single.name, 'Spiele');
    expect(r.folders.single.packages, ['a', 'b']);
    expect(r.messageApps, ['m']);
  });

  test('Nie gewählte Favoriten bleiben null (Standard-Favoriten gelten weiter)', () {
    final s = LauncherState(updated: 1, favorites: null, folders: const [], messageApps: const []);
    expect(LauncherState.tryParse(s.encode())!.favorites, isNull);
  });

  test('Kaputte oder neuere Versionen werden abgelehnt', () {
    expect(LauncherState.tryParse(''), isNull);
    expect(LauncherState.tryParse('{kaputt'), isNull);
    expect(LauncherState.tryParse('[]'), isNull);
    expect(LauncherState.tryParse('{"version":99,"updated":1}'), isNull);
    expect(LauncherState.tryParse('{"version":1}'), isNull);
    expect(LauncherState.tryParse('{"version":1,"updated":3}')!.folders, isEmpty);
  });

  test('Nur ein neuerer Stand wird übernommen, der neueste gewinnt', () {
    LauncherState at(int t) => LauncherState(updated: t, favorites: null, folders: const [], messageApps: const []);
    expect(LauncherState.newerThan(10, [at(5), at(10)]), isNull);
    expect(LauncherState.newerThan(10, const []), isNull);
    expect(LauncherState.newerThan(10, [at(11), at(30), at(20)])!.updated, 30);
    expect(LauncherState.newerThan(0, [at(1)])!.updated, 1);
  });
}
