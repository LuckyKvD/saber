import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/media_state.dart';

MediaItem _m(String p, {bool playing = false}) => MediaItem(package: p, title: 't', artist: 'a', playing: playing);

void main() {
  test('Player-Auswahl: gewählter, sonst spielender, sonst erster', () {
    expect(MediaPick.index(const [], null), -1);
    final items = [_m('a'), _m('b', playing: true), _m('c')];
    expect(MediaPick.index(items, null), 1);
    expect(MediaPick.index(items, 'c'), 2);
    expect(MediaPick.index(items, 'weg'), 1);
    expect(MediaPick.index([_m('a'), _m('b')], null), 0);
  });

  test('Aus der Plattform-Karte lesen, fehlende Felder sind leer', () {
    final m = MediaItem.fromMap({'package': 'x', 'playing': true});
    expect(m.package, 'x');
    expect(m.title, '');
    expect(m.artist, '');
    expect(m.playing, isTrue);
    expect(m == MediaItem.fromMap({'package': 'x', 'playing': true}), isTrue);
  });
}
