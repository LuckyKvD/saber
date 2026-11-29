import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';

import 'doc_model_test.dart' show wrapTestImage;

/// Messung: Neusetzen eines Dokuments mit ~100 Seiten beim Verschieben eines
/// Umfluss-Bildes (Zeiten auf dem Test-Rechner; das Tablet ist deutlich langsamer).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Zeitmessung: 100 Seiten, Bild mit Umfluss verschieben', () {
    const t =
        'Der schnelle braune Fuchs springt über den faulen Hund, während die Sonne langsam hinter den Hügeln untergeht und ein leichter Wind durch die Bäume weht. ';
    final delta = <Map<String, dynamic>>[];
    for (var n = 1; n <= 100; n++) {
      delta.add({'insert': 'Kapitel $n'});
      delta.add({
        'insert': '\n',
        'attributes': {'header': 1},
      });
      if (n == 3) {
        delta.add({
          'insert': {docImageEmbed: 'a'},
        });
      }
      delta.add({'insert': '${t * 14}\n'});
    }
    final doc = FederDoc(delta: delta, images: {'a': wrapTestImage('wrap', x: 150, y: 100)});
    final cache = <String, LaidPara>{};
    var sw = Stopwatch()..start();
    var lay = DocLayout.build(doc, cache: cache);
    final full1 = sw.elapsedMilliseconds;
    sw = Stopwatch()..start();
    lay = DocLayout.build(doc, cache: cache);
    final full2 = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('PERF Seiten=${lay.pages.length} voll(kalt)=$full1 ms voll(warm)=$full2 ms');
    final img = doc.images['a']!;
    var worst = 0, sum = 0;
    for (var i = 0; i < 40; i++) {
      img.y = 100 + i * 12.0;
      img.x = 100 + (i % 5) * 20.0;
      sw = Stopwatch()..start();
      lay = DocLayout.build(doc, cache: cache, reuse: lay);
      final ms = sw.elapsedMilliseconds;
      sum += ms;
      if (ms > worst) worst = ms;
    }
    // ignore: avoid_print
    print('PERF schnell: Mittel=${sum / 40} ms, schlechtester=$worst ms');
    expect(lay.pages.length, greaterThan(50));
    expect(worst, lessThan(10000));
  });
}
