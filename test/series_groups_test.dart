import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/series_groups.dart';

KinoFile _f(String rel) => KinoFile(rel: rel, uri: rel, size: 1, modified: 1);

List<int> _sizes(List<String> rels) => [for (final g in groupSeries(rels.map(_f))) g.values.fold<int>(0, (a, l) => a + l.length)]..sort();

void main() {
  test('Mit und ohne Jahr im selben Ordner ist eine Serie', () {
    expect(
      _sizes([
        'Serien/Die Praxis (1978)/Season 01/Die Praxis (1978) – S01E01.mp4',
        'Serien/Die Praxis (1978)/Season 07/Die Praxis – S07E05.mp4',
        'Serien/Die Praxis (1978)/Season 07/Praxis neu – S07E06.mp4',
      ]),
      [3],
    );
  });

  test('Gleicher Name in zwei Ordnern wird zusammengefasst', () {
    expect(_sizes(['Serien/Die Praxis (1978)/Season 01/Die Praxis (1978) – S01E01.mp4', 'Die Praxis/Season 07/Die: Praxis – S07E05.mp4']), [2]);
  });

  test('Neuverfilmungen und Sammelordner bleiben getrennt', () {
    expect(_sizes(['Doktor (1963)/Season 01/Doktor (1963) – S01E01.mp4', 'Doktor (2005)/Season 01/Doktor (2005) – S01E01.mp4']), [1, 1]);
    expect(_sizes(['Serien/Season 01/Alpha – S01E01.mp4', 'Serien/Season 01/Beta – S01E01.mp4']), [1, 1]);
  });
}
