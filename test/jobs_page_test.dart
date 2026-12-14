import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/net_icon.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/pages/jobs_page.dart';

void main() {
  test('Offline-Befund sperrt Versuche, Online hebt sie auf und holt nach', () async {
    var caught = 0;
    NetStatus.onReconnect = () async => caught++;
    NetStatus.apply(false);
    expect(NetStatus.offline.value, isTrue);
    expect(NetErrors.recentlyOffline, isTrue);
    NetStatus.apply(false);
    expect(caught, 0);
    NetStatus.apply(true);
    await Future<void>.delayed(Duration.zero);
    expect(NetStatus.offline.value, isFalse);
    expect(NetErrors.recentlyOffline, isFalse);
    expect(caught, 1);
    NetStatus.apply(true); // kein weiterer Wechsel
    expect(caught, 1);
  });

  testWidgets('Wartende Aufgaben zeigen Einträge und verwerfen sie', (t) async {
    final prev = OfflineQueue.instance;
    OfflineQueue.instance = OfflineQueue(MemoryOfflineStore());
    addTearDown(() => OfflineQueue.instance = prev);
    await t.runAsync(() => OfflineQueue.instance.enqueue('task.add', {'label': 'Milch'}));
    await t.pumpWidget(const MaterialApp(home: JobsPage()));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Neu: Milch'), findsOneWidget);
    await t.tap(find.byKey(const Key('job-op-drop-1')));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Neu: Milch'), findsNothing);
    expect(find.textContaining('Nichts wartet'), findsOneWidget);
  });

  testWidgets('Netz-Symbol zeigt WLAN, Roaming und Offline', (t) async {
    for (final k in ['wifi', 'roaming', 'none']) {
      NetStatus.kind.value = k;
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: NetIcon())));
      expect(find.byKey(Key('net-icon-$k')), findsOneWidget);
    }
    NetStatus.kind.value = 'unknown';
  });
}
