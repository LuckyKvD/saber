import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/throttle.dart';

void main() {
  testWidgets('Viele Anstöße: sofort einmal, danach einmal nachziehen', (tester) async {
    var runs = 0;
    final t = Throttle(() => runs++);
    for (var i = 0; i < 1000; i++) {
      t.call();
    }
    expect(runs, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(runs, 2);
    await tester.pump(const Duration(seconds: 4));
    expect(runs, 2);
  });
}
