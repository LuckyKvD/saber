import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/computer_names.dart';

void main() {
  test('Computernamen: je Farbe vier, höchstens 14 Zeichen, eindeutig', () {
    expect(ComputerNames.ludo.length, 4);
    final all = <String>{};
    for (final l in ComputerNames.ludo) {
      expect(l.length, 4);
      for (final n in l) {
        expect(n.length, lessThanOrEqualTo(14), reason: n);
        expect(all.add(n), isTrue, reason: n);
      }
    }
  });

  test('Name passt zur Farbe und wird als Computername erkannt', () {
    final r = Random(3);
    for (var s = 0; s < 4; s++) {
      final n = ComputerNames.ludoName(s, r);
      expect(ComputerNames.ludo[s], contains(n));
      expect(ComputerNames.isComputerName(n), isTrue);
    }
    expect(ComputerNames.isComputerName('Computer Blau'), isTrue);
    expect(ComputerNames.isComputerName('Anna'), isFalse);
  });
}
