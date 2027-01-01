import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/nextcloud/path_index.dart';

void main() {
  test('40.000 Suchen in 20.000 Serverdateien bleiben schnell', () {
    final items = {for (var i = 0; i < 20000; i++) 'Feder/$i'};
    final index = PathIndex<String>((s) => s);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 40000; i++) {
      expect(index.lookup(items, 'Feder/${i % 20000}') != null, isTrue);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    expect(index.lookup(items, 'Feder/neu'), isNull);
  });

  test('Index folgt Änderungen an der Menge', () {
    final index = PathIndex<(String, int)>((e) => e.$1);
    final items = {('a', 1)};
    expect(index.lookup(items, 'a'), ('a', 1));
    index.replace(items, ('a', 1), ('a', 2));
    expect(index.lookup(items, 'a'), ('a', 2));
    items.add(('b', 1));
    expect(index.lookup(items, 'b'), ('b', 1));
    expect(index.lookup({('c', 1)}, 'a'), isNull);
  });
}
