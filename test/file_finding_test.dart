import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/pages/move/file_finding.dart';

class _Files implements FindingFiles {
  final data = <String, List<int>>{};
  @override
  Future<List<String>> names() async => [...data.keys];
  @override
  Future<Uint8List?> read(String name) async => data[name] == null ? null : Uint8List.fromList(data[name]!);
  @override
  Future<void> write(String name, List<int> bytes) async => data[name] = bytes;
  @override
  Future<void> delete(String name) async => data.remove(name);
}

void main() {
  setUpAll(FlavorConfig.setup);
  final pdf = utf8.encode('%PDF-1.7 Beispiel');

  late FindingFiles old;
  setUp(() {
    old = HealthFindings.files;
    HealthFindings.files = _Files();
  });
  tearDown(() => HealthFindings.files = old);

  test('Geteilte PDF wird nur einmal abgelegt, Gelöschtes darf wieder herein', () async {
    final first = await HealthFindings.addShared(FindingKind.ekg, DateTime(2030, 1, 2), pdf);
    expect(first.added!.kind, FindingKind.ekg);
    final again = await HealthFindings.addShared(FindingKind.labor, DateTime(2030, 1, 3), pdf);
    expect(again.added, isNull);
    expect(again.existing!.id, first.added!.id);
    await HealthFindings.delete(first.added!.id);
    expect((await HealthFindings.addShared(FindingKind.ekg, DateTime(2030, 1, 4), pdf)).added, isNotNull);
    expect(await HealthFindings.list(), hasLength(1));
  });

  testWidgets('Drei Arten zur Wahl, danach Bestätigung', (t) async {
    String? chosen;
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return TextButton(
                onPressed: () async => chosen = await showDialog<String>(context: c, builder: (d) => SimpleDialog(children: findingTiles(d, 'x'))),
                child: const Text('los'),
              );
            },
          ),
        ),
      ),
    );
    await t.tap(find.text('los'));
    await t.pumpAndSettle();
    for (final kind in FindingKind.values) {
      expect(find.byKey(Key('x-finding-${kind.name}')), findsOneWidget);
    }
    await t.tap(find.byKey(const Key('x-finding-labor')));
    await t.pumpAndSettle();
    expect(findingChoice(chosen!), FindingKind.labor);
    expect(findingChoice('library'), isNull);
    final done = fileAsFinding(context, FindingKind.labor, pdf);
    await t.pumpAndSettle();
    expect(find.textContaining('Als „Blutwerte“ abgelegt'), findsOneWidget);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await done;
  });
}
