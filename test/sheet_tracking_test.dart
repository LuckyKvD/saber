import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_model.dart';

void main() {
  test('Aufzeichnen: Ändern, Leeren, Annehmen, Ablehnen', () {
    final wb = Workbook();
    wb.setInput(0, 0, 0, '10');
    wb.setInput(0, 1, 0, 'alt');
    wb.startTracking();
    expect(wb.trackedChanges(), isEmpty);
    wb.setInput(0, 0, 0, '12');
    wb.clearRange(0, 1, 0, 1, 0);
    wb.setInput(0, 2, 0, '=A1*2');
    var changes = wb.trackedChanges();
    expect([for (final c in changes) '${c.col}:${c.before}>${c.after}'], ['0:10>12', '1:alt>', '2:>=A1*2']);
    wb.acceptChange(changes[0]);
    wb.rejectChange(changes[1]);
    changes = wb.trackedChanges();
    expect(changes.single.col, 2);
    expect(wb.sheets[0].at(1, 0)!.raw, 'alt');
    expect(wb.sheets[0].at(0, 0)!.raw, '12');
  });

  test('Zeilen einfügen ist keine Änderung, Löschen wird vermerkt', () {
    final wb = Workbook();
    wb.setInput(0, 0, 1, '5');
    wb.setInput(0, 1, 1, '=A2+1');
    wb.startTracking();
    wb.insertRows(0, 0, 2);
    expect(wb.trackedChanges(), isEmpty);
    wb.deleteRows(0, 3, 1);
    expect(wb.sheets[0].trackLog.single, contains('5'));
  });

  test('Speichern und Laden behält den gemerkten Stand', () {
    final wb = Workbook();
    wb.setInput(0, 0, 0, 'eins');
    wb.startTracking();
    wb.setInput(0, 0, 0, 'zwei');
    final again = Workbook.fromJsonString(wb.toJsonString());
    expect(again.tracking, isTrue);
    expect(again.trackedChanges().single.before, 'eins');
    again.stopTracking();
    expect(Workbook.fromJsonString(again.toJsonString()).tracking, isFalse);
  });
}
