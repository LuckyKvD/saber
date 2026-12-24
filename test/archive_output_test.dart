// Ausgabe aus dem Archiv nur mit Freigabe, Export ohne Überschreiben,
// Zwischendateien und die Wetter-Animation.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/weather/weather_effect.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_output.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/data/crypto/feder_crypto.dart';

const _kdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

class _Keystore implements ArchiveKeystore {
  @override
  Future<Uint8List> seal(Uint8List clear) async => Uint8List.fromList(clear);
  @override
  Future<Uint8List> open(Uint8List sealed) async => Uint8List.fromList(sealed);
}

class _Source implements AblageSource {
  _Source(this.bytes);
  final Uint8List bytes;
  @override
  int get size => bytes.length;
  @override
  Future<Uint8List> read(int offset, int length) async => bytes.sublist(offset, offset + length > size ? size : offset + length);
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ausgabe'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('Ausgabe nur mit PIN, je Freigabe einmal; Export überschreibt nichts', () async {
    ArchiveFiles files() => ArchiveFiles((sub) => DirBackend(Directory('${tmp.path}/blobs/$sub')), useIsolate: false);
    final vault = ArchiveVault(Directory('${tmp.path}/v'), _Keystore());
    final key = await vault.create(tree: 't', treeName: 'T', pin: '739146', recoveryBytes: Uint8List(32), files: files(), kdf: _kdf);
    final session = ArchiveSession(vault, filesFor: (_) => files());
    await session.unlock(key);

    final content = Uint8List.fromList(List.generate(3000000, (i) => i % 251));
    await ArchiveImporter(session.catalog, session.files, key, (s) async => [const PageText('Beispieltext')]).run([
      ArchiveCandidate(source: 'q', rel: 'Ordner/Beispiel.pdf', size: content.length, modified: 1, open: () => _Source(content)),
    ]);
    final docs = session.catalog.under('');
    expect(docs, hasLength(1));
    expect(session.catalog.under('Ordner'), hasLength(1));
    expect(session.catalog.under('Ord'), isEmpty);

    final wrapped = await vault.openWithFingerprint();
    await expectLater(ReleaseTicket.verify(vault, wrapped, '000001'), throwsA(isA<ArchiveLocked>()));

    final out = Directory('${tmp.path}/ziel');
    AblageBackend target(String folder) => DirBackend(Directory('${out.path}/$folder'));
    final output = ArchiveOutput(session);
    final ticket = await ReleaseTicket.verify(vault, wrapped, '739146');
    expect((await output.export(ticket, docs, target)).written, 1);
    expect(() => output.export(ticket, docs, target), throwsA(isA<ArchiveLocked>()));
    final file = File('${out.path}/Ordner/Beispiel.pdf');
    expect(file.readAsBytesSync(), content);

    final again = await output.export(await ReleaseTicket.verify(vault, wrapped, '739146'), docs, target);
    expect([again.present, again.written], [1, 0]);

    file.writeAsStringSync('etwas anderes');
    final third = await output.export(await ReleaseTicket.verify(vault, wrapped, '739146'), docs, target);
    expect(third.written, 1);
    expect(file.readAsStringSync(), 'etwas anderes');
    expect(File('${out.path}/Ordner/Beispiel (2).pdf').readAsBytesSync(), content);

    final temps = await output.temps(await ReleaseTicket.verify(vault, wrapped, '739146'), [docs.single, docs.single], Directory('${tmp.path}/teilen'));
    expect([for (final f in temps) f.uri.pathSegments.last], ['Beispiel.pdf', 'Beispiel (2).pdf']);
    expect(temps.last.readAsBytesSync(), content);
    session.lock();
  });

  test('Dateinamen werden für SD-Karte und USB entschärft', () {
    expect(ArchiveOutput.safeName('a:b?.pdf'), 'a_b_.pdf');
    expect(ArchiveOutput.safeFolder('x/../y'), 'x/_/y');
  });

  test('Wettercode wird zur passenden Animation', () {
    final day = DateTime(2026, 1, 1, 12), night = DateTime(2026, 1, 1, 23);
    expect(WeatherFx.of(61, day), WeatherFx.rain);
    expect(WeatherFx.of(73, day), WeatherFx.snow);
    expect(WeatherFx.of(45, day), WeatherFx.fog);
    expect(WeatherFx.of(95, day), WeatherFx.storm);
    expect(WeatherFx.of(3, day), WeatherFx.clouds);
    expect(WeatherFx.of(0, day), WeatherFx.sun);
    expect(WeatherFx.of(0, night), WeatherFx.moon);
  });

  testWidgets('Jede Animation läuft einmal und verschwindet wieder', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (c) {
                context = c;
                return const SizedBox.expand();
              },
            ),
          ],
        ),
      ),
    );
    for (final fx in WeatherFx.values) {
      WeatherEffect.play(context, fx);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(const Key('weather-effect')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weather-effect')), findsNothing);
    }
  });
}
