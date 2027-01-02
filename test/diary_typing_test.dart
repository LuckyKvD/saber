import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary_typing.dart';

void main() {
  test('Zeilen schätzen und volle Seite erkennen', () {
    expect(DiaryTyping.lines('\n'), 1);
    expect(DiaryTyping.lines('kurz\n\nnoch eine\n'), 3);
    expect(DiaryTyping.lines('${'a' * 120}\n'), 3);
    expect(DiaryTyping.isFull('x\n' * 10), isFalse);
    expect(DiaryTyping.isFull('x\n' * 25), isTrue);
  });
}
