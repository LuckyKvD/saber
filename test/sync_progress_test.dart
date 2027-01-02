import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/nextcloud/sync_progress.dart';

void main() {
  setUp(SyncProgress.reset);

  test('Fehlschlag wird gemerkt und beim nächsten Erfolg vergessen', () async {
    await expectLater(
      SyncProgress.track<void>(SyncProgress.failedUploads, '/a', () async => throw StateError('x')),
      throwsStateError,
    );
    expect(SyncProgress.failedUploads, {'/a'});
    await SyncProgress.track<void>(SyncProgress.failedUploads, '/a', () async {});
    expect(SyncProgress.failedUploads, isEmpty);
  });

  test('Text und Anteil', () {
    expect(const SyncStep('Vergleiche', 50, 200).fraction, 0.25);
    expect(const SyncStep('Vergleiche', 50, 200).text, 'Vergleiche: 50 von 200');
    expect(const SyncStep('Liste', 7).fraction, isNull);
  });
}
