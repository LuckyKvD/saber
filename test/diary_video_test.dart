import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';

void main() {
  group('Tagebuch-Videos (Namen)', () {
    test('Pfad und Nummer passen zusammen', () {
      final p = Diary.videoPath('/Tagebuch/2026/12/2026-12-05', 3);
      expect(p, '/Tagebuch/2026/12/2026-12-05.video3.mp4');
      expect(Diary.videoIndex(Diary.baseName(p)), 3);
    });

    test('fremde Dateien haben keine Nummer', () {
      expect(Diary.videoIndex('2026-12-05.ort'), isNull);
      expect(Diary.videoIndex('2026-12-05.sbe'), isNull);
      expect(Diary.videoIndex('2026-12-05.videoX.mp4'), isNull);
    });

    test('Zeitstempel im Eintragsnamen stört nicht', () {
      expect(Diary.videoIndex('2026-12-05 Urlaub.video12.mp4'), 12);
    });
  });

  group('Export-Stücke', () {
    test('chunks teilt gleichmäßig und behält die Reihenfolge', () {
      final parts = Diary.chunks([1, 2, 3, 4, 5, 6, 7], 3);
      expect(parts, [
        [1, 2, 3],
        [4, 5, 6],
        [7],
      ]);
    });

    test('chunks: leere Liste und genau ein Stück', () {
      expect(Diary.chunks(<int>[], 5), isEmpty);
      expect(Diary.chunks([1, 2], 5), [
        [1, 2],
      ]);
    });
  });
}
