import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor_activity.dart';

void main() {
  test('Schreibmodus gilt, solange eine Notiz offen ist', () {
    expect(EditorActivity.writing, isFalse);
    EditorActivity.opened();
    EditorActivity.opened();
    EditorActivity.closed();
    expect(EditorActivity.writing, isTrue);
    EditorActivity.closed();
    EditorActivity.closed();
    expect(EditorActivity.writing, isFalse);
  });
}
