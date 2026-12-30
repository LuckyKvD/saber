import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/health_findings_card.dart';

class MemFindings implements FindingFiles {
  final map = <String, Uint8List>{};

  @override
  Future<List<String>> names() async => map.keys.toList();
  @override
  Future<Uint8List?> read(String name) async => map[name];
  @override
  Future<void> write(String name, List<int> bytes) async => map[name] = Uint8List.fromList(bytes);
  @override
  Future<void> delete(String name) async => map.remove(name);
}

final _pdf = utf8.encode('%PDF-1.4 erfunden');

void main() {
  FlavorConfig.setup();
  late MemFindings files;

  setUp(() {
    files = MemFindings();
    HealthFindings.files = files;
  });

  test('Befund-Dateien werden auf dem Gerät verschlüsselt', () {
    expect(LocalCrypto.isEncryptablePath('/_Gesundheit/ab.fbef'), isTrue);
    expect(LocalCrypto.isEncryptablePath('/_Gesundheit/ab.json'), isTrue);
  });

  test('Nur PDFs bis 15 MB', () {
    expect(HealthFindings.check(_pdf), isNull);
    expect(HealthFindings.check(utf8.encode('Hallo Welt')), isNotNull);
    expect(HealthFindings.check(Uint8List(HealthFindings.maxBytes + 1)..setAll(0, utf8.encode('%PDF-'))), isNotNull);
  });

  test('Antwort wird in Text und Werte geteilt', () {
    final p = HealthFindings.parse('Alles gut.\nWERTE:\n```json\n[{"name":"LDL","value":"131,5","unit":"mg/dl","low":null,"high":116}]\n```');
    expect(p.text, 'Alles gut.');
    expect(p.values.single.value, 131.5);
    expect(p.values.single.outside, isTrue);
    expect(HealthFindings.parse('Text WERTE: kaputt').values, isEmpty);
  });

  test('Ablegen, beurteilen mit Verlauf, löschen', () async {
    final old = await HealthFindings.add(FindingKind.labor, DateTime(2029, 1, 5), _pdf);
    HealthFindings.ask = (s, u, f) async => 'Früh\nWERTE: [{"name":"LDL","value":150,"unit":"mg/dl"}]';
    await HealthFindings.assess(old);

    var sent = '';
    HealthFindings.ask = (s, u, f) async {
      sent = u;
      expect(f.single.bytes, _pdf);
      return 'Neu\nWERTE: [{"name":"LDL","value":130,"unit":"mg/dl"}]';
    };
    await HealthFindings.assess(await HealthFindings.add(FindingKind.labor, DateTime(2030, 1, 5), _pdf));
    expect(sent, contains('LDL 150 mg/dl'));

    final all = await HealthFindings.list();
    expect(all.map((f) => f.text), ['Neu', 'Früh']);
    expect(HealthFindings.history(all, 'LDL').map((e) => e.$2), [150, 130]);

    await HealthFindings.delete(all.first.id);
    await HealthFindings.delete(all.last.id);
    expect(files.map.keys.where((n) => !n.endsWith('.weg')), isEmpty);
  });

  test('PDF geht als Dokument an Claude, Mistral lehnt ab', () async {
    stows.aiKeyClaude.value = 'test';
    stows.aiKeyMistral.value = 'test';
    Map<String, dynamic>? body;
    final client = MockClient((r) async {
      body = jsonDecode(r.body) as Map<String, dynamic>;
      return http.Response('{"content":[{"type":"text","text":"ok"}]}', 200);
    });
    await AiClient.complete(system: 's', user: 'u', files: [AiFile(_pdf)], maxTokens: 100, client: client, use: AiProvider.claude);
    final content = (body!['messages'] as List).single['content'] as List;
    expect(content.first['type'], 'document');
    expect(body!['max_tokens'], 8000);
    await expectLater(
      AiClient.complete(system: 's', user: 'u', files: [AiFile(_pdf)], client: client, use: AiProvider.mistral),
      throwsA(isA<AiException>()),
    );
  });

  test('Ordner: neue PDFs werden einmal übernommen und beurteilt, Gelöschtes bleibt weg', () async {
    stows.healthFolderLab.value = 'uri:a\nBlut';
    stows.healthFolderEkg.value = '';
    stows.healthSeen.value = '';
    stows.healthPending.value = '';
    var asked = 0;
    HealthFindings.ask = (s, u, f) async {
      asked++;
      return 'DATUM: 2020-02-03\nSchön!';
    };
    HealthFolders.listFiles = (_) async => [
      {'name': 'a.pdf', 'uri': 'a', 'size': _pdf.length, 'modified': 1},
      {'name': 'kopie.pdf', 'uri': 'b', 'size': _pdf.length, 'modified': 1},
      {'name': 'riesig.pdf', 'uri': 'c', 'size': HealthFindings.maxBytes + 1, 'modified': 1},
    ];
    HealthFolders.readFile = (_) async => Uint8List.fromList(_pdf);
    expect(await HealthFolders.scan(), 1);
    final f = (await HealthFindings.list()).single;
    expect(f.text, 'Schön!');
    expect(f.date, DateTime(2020, 2, 3));
    expect(HealthFolders.problems.value.single, contains('riesig.pdf'));
    expect(await HealthFolders.scan(), 0);
    await HealthFindings.delete(f.id);
    stows.healthSeen.value = '';
    expect(await HealthFolders.scan(), 0);
    expect(await HealthFindings.list(), isEmpty);
    expect(asked, 1);
  });

  testWidgets('Befunde-Karte zeigt die beiden Ordner und öffnet einen Befund', (t) async {
    t.view.physicalSize = const Size(360, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    stows.healthFolderLab.value = 'uri:a\nBlut';
    stows.healthFolderEkg.value = '';
    stows.healthFolderDoc.value = 'uri:c\nBerichte';
    final f = await HealthFindings.add(FindingKind.ekg, DateTime(2030, 1, 5), _pdf);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HealthFindingsCard()))));
    await t.pumpAndSettle();
    expect(find.text('Blut'), findsOneWidget);
    expect(find.text('Noch nicht gewählt'), findsOneWidget);
    await t.tap(find.byKey(const Key('folder-ekg')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('finding-${f.id}')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('finding-dialog')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Berichte: jeder einzelne Befund ist direkt sichtbar und lässt sich öffnen', (t) async {
    final f = await HealthFindings.add(FindingKind.ekg, DateTime(2030, 1, 5), _pdf);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HealthFindingsCard(reportsView: true)))));
    await t.pumpAndSettle();
    expect(find.text('Noch nicht beurteilt'), findsOneWidget);
    await t.tap(find.byKey(Key('report-finding-${f.id}')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('finding-dialog')), findsOneWidget);
  });

  test('Sonstige Berichte verdrängen die Arztberichte nicht', () {
    final doctor = Finding(id: 'a', kind: FindingKind.arzt, date: DateTime(2030, 1, 1), text: 'Brief.');
    final device = Finding(id: 'b', kind: FindingKind.arzt, date: DateTime(2030, 2, 1), text: 'Auswertung.', data: const {'source': 'geraet'});
    expect([doctor.fromDevice, device.fromDevice], [false, true]);
    expect(FindingKind.arzt.heading, 'Arzt, Klinik, sonstige Berichte');
  });
}
