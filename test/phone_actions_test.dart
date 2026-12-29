import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/reject_replies_dialog.dart';
import 'package:saber/pages/home/dial_pad.dart';

void main() {
  const calllog = MethodChannel('de.luckykvd.feder/calllog');
  const callstate = MethodChannel('de.luckykvd.feder/callstate');

  testWidgets('Anrufliste: Nummer sperren und Eintrag löschen nach Rückfrage', (tester) async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(calllog, (c) async {
      calls.add(c);
      return switch (c.method) {
        'status' || 'requestWrite' => true,
        'recent' => [
          {'number': '0151 000', 'type': 3, 'date': 1000, 'duration': 0},
        ],
        'delete' => 1,
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(callstate, (c) async {
      calls.add(c);
      return c.method == 'blockNumber' ? true : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(calllog, null);
      messenger.setMockMethodCallHandler(callstate, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialPad(context, contacts: const [], onCallNumber: (n) async {}, onCallContact: (c) async {}),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dial-log')));
    await tester.pumpAndSettle();

    Future<void> choose(String key) async {
      await tester.longPress(find.text('0151 000').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dial-log-confirm')));
      await tester.pumpAndSettle();
    }

    await choose('dial-log-block');
    expect(calls.where((c) => c.method == 'blockNumber').single.arguments, {'number': '0151 000'});

    await choose('dial-log-delete');
    expect(calls.where((c) => c.method == 'delete').single.arguments, {'number': '0151 000', 'date': 1000});
    expect(find.text('0151 000'), findsNothing);
  });

  testWidgets('SMS beim Ablehnen: fünf Felder, Speichern gibt die Texte zurück', (tester) async {
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => saved = await showDialog<List<String>>(context: context, builder: (_) => const RejectRepliesDialog(texts: ['Eins'])),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      expect(find.byKey(Key('reject-reply-$i')), findsOneWidget);
    }
    await tester.enterText(find.byKey(const Key('reject-reply-4')), ' Fünf ');
    await tester.tap(find.byKey(const Key('reject-reply-save')));
    await tester.pumpAndSettle();
    expect(saved, ['Eins', '', '', '', 'Fünf']);
  });
}
