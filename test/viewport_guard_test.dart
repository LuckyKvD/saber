import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/viewport_guard.dart';

void main() {
  test('Rand unten ohne Eingabefeld gilt als hängengeblieben', () {
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: false), isTrue);
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: true), isFalse);
    expect(ViewportGuard.isStuck(insetBottom: 0, textFieldFocused: false), isFalse);
  });
}
