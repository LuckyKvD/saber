import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_reminder.dart';

void main() {
  var stamp = 0;
  void read(MoveState s, UsageMeter m, int month, int day) {
    final r = Reading(id: '${++stamp}', meter: m, day: usageDay(2030, month, day), value: stamp.toDouble());
    s.set('r/${r.id}', r.toJson(), now: stamp, device: 'a');
  }

  test('nur benutzte und fehlende Zähler', () {
    final s = MoveState();
    final end = usageDay(2030, 6, 30);
    expect(UsageReminder.missing(s, end), isEmpty);
    read(s, UsageMeter.gas, 5, 31);
    read(s, UsageMeter.water, 5, 31);
    expect(UsageReminder.missing(s, end), {UsageMeter.gas, UsageMeter.water});
    read(s, UsageMeter.gas, 6, 27);
    expect(UsageReminder.missing(s, end), {UsageMeter.water});
    s.set('skip/2030-06/water', true, now: ++stamp, device: 'a');
    expect(UsageReminder.missing(s, end), isEmpty);
  });

  test('Termine: letzter Tag bis zum 5., drei Monatsenden voraus', () {
    final s = MoveState();
    read(s, UsageMeter.draw, 5, 31);
    final plan = UsageReminder.plan(s, DateTime(2030, 6, 15));
    expect(plan.length, 24);
    expect(plan.map((d) => d.id).toSet().length, 24);
    final june = plan.where((d) => d.month == '2030-06').toList();
    expect(june.first.at, DateTime(2030, 6, 30, 18));
    expect(june.last.at, DateTime(2030, 7, 5, 18));
    expect(june.first.missing, {UsageMeter.draw});
    expect(plan.where((d) => d.month == '2030-05').every((d) => d.missing.isEmpty), isTrue);
    expect(UsageReminder.body({UsageMeter.draw, UsageMeter.feed, UsageMeter.water}), 'Verbrauch erfassen: Strom, Wasser');
  });
}
