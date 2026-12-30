import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/viewport_guard.dart';

void main() {
  test('Rand unten ohne Eingabefeld gilt als hängengeblieben', () {
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: false), isTrue);
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: true), isFalse);
    expect(ViewportGuard.isStuck(insetBottom: 0, textFieldFocused: false), isFalse);
  });

  test('Sichtbare Tastatur zählt nicht, unsichtbare auch trotz Fokus', () {
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: true, imeVisible: true), isFalse);
    expect(ViewportGuard.isStuck(insetBottom: 615, textFieldFocused: true, imeVisible: false), isTrue);
  });

  testWidgets('Geisterrand wird aus den Maßen genommen und kehrt zurück', (tester) async {
    addTearDown(() => ViewportGuard.phantom.value = false);
    var bottom = -1.0;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
        child: ViewportGuard.wrap(
          Builder(
            builder: (context) {
              bottom = MediaQuery.viewInsetsOf(context).bottom;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(bottom, 300);
    ViewportGuard.phantom.value = true;
    await tester.pump();
    expect(bottom, 0);
    ViewportGuard.phantom.value = false;
    await tester.pump();
    expect(bottom, 300);
  });
}
