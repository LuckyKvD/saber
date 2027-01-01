import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/nextcloud/raised_mtime.dart';

void main() {
  final cutoff = DateTime.utc(2023, 12, 10, 10, 6, 31);
  final old = DateTime.utc(2019, 5, 1);

  test('Auf die Stichzeit angehobene Datei gilt als gleich', () {
    expect(raisedOnUpload(old, cutoff, cutoff), isTrue);
  });

  test('Neuere Server-Datei oder neue lokale Datei: normaler Vergleich', () {
    expect(raisedOnUpload(old, DateTime.utc(2027), cutoff), isFalse);
    expect(raisedOnUpload(DateTime.utc(2025), cutoff, cutoff), isFalse);
    expect(raisedOnUpload(old, null, cutoff), isFalse);
  });
}
