import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

String todo(String uid, String extra) => 'BEGIN:VCALENDAR\r\nBEGIN:VTODO\r\nUID:$uid\r\nSUMMARY:$uid\r\n$extra\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';

void main() {
  test('offene Liste blendet erledigte aus, Erledigt-Liste zeigt nur diese', () {
    final open = todo('a', 'STATUS:NEEDS-ACTION');
    final done = todo('b', 'STATUS:COMPLETED\r\nCOMPLETED:20261212T101500Z');
    final byPercent = todo('c', 'PERCENT-COMPLETE:100');
    final cancelled = todo('d', 'STATUS:CANCELLED');
    for (final s in [open, done, byPercent, cancelled]) {
      final o = NextcloudDav.parseTasks(s, 'L').map((t) => t.uid).toList();
      final d = NextcloudDav.parseTasks(s, 'L', doneOnly: true).map((t) => t.uid).toList();
      expect(o.length + d.length <= 1, isTrue);
    }
    expect(NextcloudDav.parseTasks(open, 'L').length, 1);
    expect(NextcloudDav.parseTasks(open, 'L', doneOnly: true), isEmpty);
    expect(NextcloudDav.parseTasks(done, 'L'), isEmpty);
    expect(NextcloudDav.parseTasks(done, 'L', doneOnly: true).single.uid, 'b');
    expect(NextcloudDav.parseTasks(byPercent, 'L', doneOnly: true).length, 1);
    expect(NextcloudDav.parseTasks(cancelled, 'L'), isEmpty);
    expect(NextcloudDav.parseTasks(cancelled, 'L', doneOnly: true), isEmpty);
  });

  test('Erledigt-Zeitpunkt wird gelesen', () {
    final t = NextcloudDav.parseTasks(todo('b', 'STATUS:COMPLETED\r\nCOMPLETED:20261212T101500Z'), 'L', doneOnly: true).single;
    expect(t.completedAt, isNotNull);
    expect(t.completedAt!.toUtc().hour, 10);
  });
}
