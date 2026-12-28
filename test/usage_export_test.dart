import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_pdf.dart';
import 'package:saber/data/usage/usage_photos.dart';
import 'package:saber/data/usage/usage_report.dart';
import 'package:saber/data/usage/usage_tariff.dart';

MoveState _state({int photos = 0}) {
  final s = MoveState();
  var n = 0;
  for (var year = 2029; year <= 2030; year++) {
    for (var month = 1; month <= 12; month++) {
      for (final m in UsageMeter.values) {
        final r = Reading(
          id: '${++n}',
          meter: m,
          day: usageDay(year, month, lastDayOfMonth(year, month)),
          value: 100.0 * ((year - 2029) * 12 + month),
          note: month == 3 ? 'Prüfung ≤ 3 m³' : '',
          photos: n <= photos ? ['foto-$n'] : const [],
        );
        s.set('r/${r.id}', r.toJson(), now: n, device: 'a');
      }
    }
  }
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  UsageReport report(MoveState s) => UsageReport.of(s, groups: {...UsageGroup.values}, from: usageDay(2030, 1, 1), to: usageDay(2030, 12, 31), now: usageDay(2031, 1, 2));

  test('Excel: Blätter, echte Werte, Diagramme', () {
    final bytes = report(_state()).xlsx();
    final wb = XlsxImport.parse(bytes).workbook;
    expect(wb.sheets.map((s) => s.name), ['Übersicht', 'Gas', 'Strom', 'Wasser', 'Ablesungen']);
    expect(wb.valueAt(4, 3, 1), 1300.0);
    expect(wb.valueAt(4, 0, 1), isA<double>());
    expect(wb.displayAt(4, 0, 1), '31.01.2030');
    expect(wb.sheets[2].charts.length, 2);
    final names = [for (final f in ZipDecoder().decodeBytes(bytes)) f.name];
    expect(names.where((n) => n.startsWith('xl/charts/chart')).length, 4);
    final chart = utf8.decode(ZipDecoder().decodeBytes(bytes).files.firstWhere((f) => f.name.startsWith('xl/charts/chart')).content as List<int>);
    expect(chart, contains('srgbClr'));
    expect(chart, contains('>Monat<'));
  });

  test('Kosten und Vertrag im Export', () async {
    final s = _state();
    final tariff = Tariff(
      id: 't',
      group: UsageGroup.power,
      provider: 'Beispiel',
      from: usageDay(2029, 1, 1),
      components: const [PriceComponent(name: 'Arbeit', values: [Change(null, 0.3)])],
      contract: Contract(end: usageDay(2031, 12, 31), notice: 3, renew: 12),
    );
    s.set('t/t', tariff.toJson(), now: 100000, device: 'a');
    final r = report(s);
    expect(r.costs, isNotEmpty);
    expect(r.contracts.single.$2, contains('30.09.2031'));
    final wb = XlsxImport.parse(r.xlsx()).workbook;
    expect(wb.sheets.map((x) => x.name), contains('Kosten'));
    expect((await usagePdf(r, photos: false)).length, greaterThan(1000));
  });

  test('dump', () async {
    final s = _state(photos: 102);
    final t = Tariff(id: 't', group: UsageGroup.power, provider: 'Beispiel', from: usageDay(2029, 1, 1), components: const [PriceComponent(name: 'Arbeit', values: [Change(null, 0.3)])], contract: Contract(end: usageDay(2031, 12, 31), notice: 3, renew: 12));
    s.set('t/t', t.toJson(), now: 100000, device: 'a');
    final picture = img.encodeJpg(img.fill(img.Image(width: 400, height: 260), color: img.ColorRgb8(90, 120, 150)));
    final r = report(s);
    for (final (name, bytes) in [('a.xlsx', r.xlsx()), ('a.pdf', await usagePdf(r, load: (_) async => picture))]) {
      final b = base64Encode(bytes);
      for (var i = 0; i < b.length; i += 3000) {
        // ignore: avoid_print
        print('DUMP $name ${b.substring(i, i + 3000 > b.length ? b.length : i + 3000)}');
      }
    }
  });

  test('PDF mit 0, 1 und 5 Fotos und fehlendem Foto', () async {
    final picture = img.encodeJpg(img.Image(width: 60, height: 40));
    for (final count in [0, 1, 5]) {
      var missing = -1;
      final bytes = await usagePdf(
        report(_state(photos: 300 + count)),
        load: (name) async => name == 'foto-289' ? null : picture,
        missing: (n) => missing = n,
      );
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(missing, lessThanOrEqualTo(1));
    }
    final none = await usagePdf(report(_state()), photos: false);
    expect(none.length, greaterThan(1000));
  });

  test('Foto: verkleinert und ohne Aufnahmedaten', () {
    final source = img.Image(width: 3000, height: 1500);
    source.exif.imageIfd['Make'] = 'Irgendwas';
    final out = preparePhoto(img.encodeJpg(source))!;
    final back = img.decodeImage(out)!;
    expect(back.width, 2000);
    expect(back.exif.imageIfd['Make'], isNull);
    expect(out.length, lessThan(500 * 1024));
    expect(preparePhoto(utf8.encode('kein Bild')), isNull);
  });
}
