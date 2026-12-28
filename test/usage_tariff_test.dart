import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

void main() {
  Series series(Map<DateTime, double> values, [UsageMeter m = UsageMeter.draw]) {
    var i = 0;
    return Series(m, [for (final e in values.entries) Reading(id: '${++i}', meter: m, day: e.key, value: e.value)]);
  }

  final tariff = Tariff(
    id: 't',
    group: UsageGroup.power,
    provider: 'Beispiel',
    from: usageDay(2029, 1, 1),
    components: const [
      PriceComponent(name: 'Arbeit', values: [Change(null, 0.30)]),
      PriceComponent(name: 'Grund', perYear: true, values: [Change(null, 120)]),
    ],
  );
  final own = series({usageDay(2029, 12, 31): 1000, usageDay(2030, 12, 31): 4600});

  test('Kosten über ein Jahr', () {
    final c = tariffCost(tariff, own, usageTime(usageDay(2029, 12, 31)), usageTime(usageDay(2030, 12, 31)))!;
    expect(c.net, closeTo(1200, 0.01));
    expect(c.gross, closeTo(1428, 0.01));
  });

  test('Rechnung prüfen', () {
    final bill = Bill(id: 'b', meter: UsageMeter.draw, from: usageDay(2029, 12, 31), to: usageDay(2030, 12, 31), startValue: 1000, endValue: 5000, endEstimated: true);
    final r = checkBill(bill, own, tariff: tariff);
    expect(r.difference, closeTo(400, 1e-6));
    expect(r.percent, closeTo(11.11, 0.01));
    expect(r.euro, closeTo(142.8, 0.01));
    expect(r.light, Light.red);
    expect(r.notes.join(), contains('zu deinen Gunsten'));
  });

  test('Kündigungstermine', () {
    var c = Contract(end: usageDay(2030, 12, 31), notice: 3, noticeUnit: 'm', renew: 12);
    var s = contractStatus(c, usageDay(2030, 1, 1));
    expect(s.lastDay, usageDay(2030, 9, 30));
    expect(noticeBefore(s.lastDay!, 56, 'd'), usageDay(2030, 8, 5));
    s = contractStatus(c.copyWith(kept: [dayKey(usageDay(2030, 12, 31))]), usageDay(2030, 8, 10));
    expect(s.end, usageDay(2031, 12, 31));
    expect(s.lastDay, usageDay(2031, 9, 30));

    c = Contract(end: usageDay(2031, 6, 25), notice: 4, noticeUnit: 'w', renew: 1, renewUnit: 'd');
    expect(contractStatus(c, usageDay(2031, 1, 1)).lastDay, usageDay(2031, 5, 28));
    expect(contractStatus(c, usageDay(2031, 6, 1)).state, ContractState.anytime);

    c = Contract(start: usageDay(2029, 3, 10), minMonths: 23, notice: 4, noticeUnit: 'w', renew: 1, renewUnit: 'd', priceUntil: usageDay(2031, 3, 9));
    s = contractStatus(c, usageDay(2030, 1, 1));
    expect(s.end, usageDay(2031, 2, 9));
    expect(s.computed, isTrue);
    expect(s.lastDay, usageDay(2031, 1, 12));
    final p = priceReminder(c, usageDay(2031, 1, 20))!;
    expect(p.remind, usageDay(2031, 1, 26));
    expect(p.lastDay, usageDay(2031, 2, 9));
  });

  test('freie Tage und Stand zum Stichtag', () {
    expect(workdayBefore(usageDay(2030, 10, 3)), usageDay(2030, 10, 2));
    final s = series({usageDay(2030, 1, 1): 100, usageDay(2030, 1, 31): 130});
    expect(standAt(s, usageDay(2030, 1, 16))!.value, closeTo(115, 1e-6));
    expect(standAt(s, usageDay(2030, 3, 1)), isNull);
  });
}
