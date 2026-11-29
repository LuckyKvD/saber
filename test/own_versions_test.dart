import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/nextcloud/own_versions.dart';

void main() {
  setUp(OwnVersions.clear);

  test('eigene Fassungen werden erkannt, fremde nicht', () {
    OwnVersions.add('/a.sbn2', [1, 2, 3]);
    OwnVersions.add('/a.sbn2', [4, 5]);
    expect(OwnVersions.has('/a.sbn2', [1, 2, 3]), isTrue);
    expect(OwnVersions.has('/a.sbn2', [4, 5]), isTrue);
    expect(OwnVersions.has('/a.sbn2', [9]), isFalse);
    expect(OwnVersions.has('/b.sbn2', [1, 2, 3]), isFalse, reason: 'gilt nur für dieselbe Datei');
  });

  test('es werden nur die letzten acht Fassungen gemerkt', () {
    for (var i = 0; i < 12; i++) {
      OwnVersions.add('/a.sbn2', [i]);
    }
    expect(OwnVersions.has('/a.sbn2', [0]), isFalse);
    expect(OwnVersions.has('/a.sbn2', [11]), isTrue);
  });
}
