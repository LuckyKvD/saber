import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/birthdays/birthday_dialog.dart';
import 'package:saber/data/birthdays/birthdays.dart';

void main() {
  test('Lesen mit und ohne Jahr, Alter nur mit Jahr', () {
    final a = Birthday.parse('Muster', '1990-03-05')!;
    final b = Birthday.parse('Beispiel', '--03-05')!;
    final day = DateTime(2030, 3, 5);
    expect(a.label(day), 'Muster (wird 40)');
    expect(b.label(day), 'Beispiel');
    expect(Birthday.parse('x', ''), isNull);
    expect(birthdaysOn([a, b], day).map((e) => e.name), ['Beispiel', 'Muster']);
  });

  test('29. Februar wird sonst am 28. gefeiert', () {
    final b = Birthday.parse('Muster', '2000-02-29')!;
    expect(b.next(DateTime(2030, 1, 1)), DateTime(2030, 2, 28));
    expect(b.next(DateTime(2032, 1, 1)), DateTime(2032, 2, 29));
  });

  test('Plan: heute nur vor der Uhrzeit, sonst im nächsten Jahr', () {
    final all = [Birthday.parse('Muster', '--03-05')!];
    expect(birthdayPlan(all, DateTime(2030, 3, 5, 8), 9 * 60).first.when, DateTime(2030, 3, 5, 9));
    expect(birthdayPlan(all, DateTime(2030, 3, 5, 10), 9 * 60).first.when, DateTime(2031, 3, 5, 9));
  });

  testWidgets('Fenster zeigt Namen und Konfetti', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: BirthdayDialog(names: ['Muster (wird 40)']))));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Muster (wird 40)'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ConfettiPainter), findsOneWidget);
  });
}
