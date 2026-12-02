import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/dashboard_month.dart';

void main() {
  test('daysOf markiert alle berührten Tage, ganztägig exklusiv', () {
    final days = DashMonthCard.daysOf([
      DavEvent(title: 'a', start: DateTime(2026, 12, 3, 10), end: DateTime(2026, 12, 3, 11), allDay: false),
      DavEvent(title: 'b', start: DateTime(2026, 12, 5), end: DateTime(2026, 12, 8), allDay: true),
      DavEvent(title: 'c', start: DateTime(2026, 12, 10, 22), end: DateTime(2026, 12, 11, 2), allDay: false),
    ]);
    expect(days, {
      DateTime(2026, 12, 3),
      DateTime(2026, 12, 5),
      DateTime(2026, 12, 6),
      DateTime(2026, 12, 7),
      DateTime(2026, 12, 10),
      DateTime(2026, 12, 11),
    });
  });
}
