import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/pages/home/dash/dash_offline.dart';

void main() {
  testWidgets('Hinweis nur ohne Internet, Inhalt bleibt', (tester) async {
    addTearDown(() => NetStatus.offline.value = false);
    NetStatus.offline.value = false;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DashOfflineHint(child: Text('Inhalt')))));
    expect(find.text(dashOfflineText), findsNothing);
    NetStatus.offline.value = true;
    await tester.pump();
    expect(find.text(dashOfflineText), findsOneWidget);
    expect(find.text('Inhalt'), findsOneWidget);
  });
}
