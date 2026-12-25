import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/drag_reorder.dart';

void main() {
  test('Verschieben und gemerkte Reihenfolge', () {
    expect(moveId(['a', 'b', 'c'], 'c', 'a'), ['c', 'a', 'b']);
    expect(moveId(['a', 'b', 'c'], 'a', 'c'), ['b', 'c', 'a']);
    expect(moveId(['a', 'b'], 'a', 'x'), ['a', 'b']);
    expect(applyOrder(['a', 'b', 'c'], ''), ['a', 'b', 'c']);
    expect(applyOrder(['a', 'b', 'c'], '["c","weg","a"]'), ['c', 'b', 'a']);
    expect(applyOrder(['a'], 'kaputt'), ['a']);
  });

  testWidgets('Ziehen ordnet um, Halten ohne Ziehen behält die alte Aktion', (tester) async {
    final moves = <String>[];
    var still = 0;
    var taps = 0;
    Widget cell(String id) => SizedBox(
      width: 80,
      height: 80,
      child: DragReorder(
        group: 't',
        id: id,
        onStill: () => still++,
        onMove: (from, to) => moves.add('$from>$to'),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++, child: Center(child: Text(id))),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Row(children: [cell('a'), cell('b')]))));

    await tester.tap(find.text('a'));
    expect(taps, 1);

    await tester.longPress(find.text('a'));
    await tester.pumpAndSettle();
    expect(still, 1);
    expect(moves, isEmpty);

    final g = await tester.startGesture(tester.getCenter(find.text('a')));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(tester.getCenter(find.text('b')));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(moves, ['a>b']);
    expect(still, 1);
  });
}
