import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/offline/offline_queue.dart';

void main() {
  late OfflineQueue q;
  setUp(() => q = OfflineQueue(MemoryOfflineStore()));

  test('Änderungen werden in Reihenfolge übertragen und danach entfernt', () async {
    final seen = <String>[];
    q.handlers['task'] = (op) async => seen.add('${op.kind}:${op.data['x']}');
    await q.enqueue('task.update', {'x': 1});
    await q.enqueue('task.delete', {'x': 2});
    expect(await q.waiting(), 2);
    expect(await q.flush(), 2);
    expect(seen, ['task.update:1', 'task.delete:2']);
    expect(await q.ops(), isEmpty);
  });

  test('Netzfehler: Rest bleibt wartend, nichts geht verloren', () async {
    var n = 0;
    q.handlers['task'] = (op) async {
      n++;
      if (op.data['x'] == 2) throw const SocketException('Failed host lookup');
    };
    await q.enqueue('task.update', {'x': 1});
    await q.enqueue('task.update', {'x': 2});
    await q.enqueue('task.update', {'x': 3});
    expect(await q.flush(), 1);
    expect(n, 2); // 3 wurde nicht mehr versucht
    expect((await q.ops()).map((o) => o.data['x']), [2, 3]);
    expect(await q.waiting(), 2);
  });

  test('Ablehnung: Änderung bleibt sichtbar als abgelehnt, die nächste läuft weiter; erneut versuchen und verwerfen', () async {
    q.handlers['task'] = (op) async {
      if (op.data['x'] == 1) throw StateError('Status 404');
    };
    await q.enqueue('task.update', {'x': 1});
    await q.enqueue('task.update', {'x': 2});
    expect(await q.flush(), 1);
    final left = await q.ops();
    expect(left.length, 1);
    expect(left.single.rejected, isTrue);
    expect(left.single.error, contains('404'));
    expect(await q.waiting(), 0);
    // abgelehnte werden nicht erneut versucht, bis man es freigibt
    expect(await q.flush(), 0);
    await q.retry(left.single.id);
    expect((await q.ops()).single.rejected, isFalse);
    await q.discard(left.single.id);
    expect(await q.ops(), isEmpty);
  });

  test('Speicher überlebt einen Neustart (neue Instanz, gleicher Speicher)', () async {
    final store = MemoryOfflineStore();
    final a = OfflineQueue(store);
    await a.enqueue('task.create', {'t': 'Milch'});
    await a.cachePut('cols.task', [1, 2]);
    final b = OfflineQueue(store);
    expect((await b.ops()).single.data['t'], 'Milch');
    expect(await b.cacheGet<List>('cols.task'), [1, 2]);
    // Nummern laufen weiter
    final next = await b.enqueue('task.create', {'t': 'Brot'});
    expect(next.id, 2);
  });

  test('Kaputte Einträge im Speicher werden übersprungen', () {
    final s = OfflineState.fromJson({
      'ops': [
        {'i': 1, 'k': 'task.update', 'd': {'a': 1}, 'c': 5},
        'müll',
        {'i': 'x'},
      ],
    });
    expect(s.ops.length, 1);
  });
}
