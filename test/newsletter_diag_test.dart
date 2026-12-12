import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_html.dart';

Future<String> _m(WidgetTester t, String html, double width) async {
  await t.binding.setSurfaceSize(Size(width + 40, 4000));
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(20), child: HtmlWidget(html, buildAsync: false)))),
  ));
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  for (final e in find.byType(RichText).evaluate()) {
    final rt = e.widget as RichText;
    if (rt.text.toPlainText(includeSemanticsLabels: false).contains('Beiträge')) {
      final s = t.getSize(find.byWidget(rt));
      return '${s.width.round()}x${s.height.round()}';
    }
  }
  return 'none';
}

String _rm(String h, String tag, {bool pxOnly = false}) =>
    h.replaceAllMapped(RegExp('(<$tag\\b[^>]*?) width="([^"]*)"'), (m) => pxOnly && m[2]!.endsWith('%') ? m[0]! : m[1]!);

void main() {
  final raw = File('test/fixtures/newsletter_nested_tables.html').readAsStringSync();
  testWidgets('diag', (t) async {
    final c = sanitizeMailHtml(raw).html;
    final tdAll = _rm(_rm(c, 'td'), 'th');
    final tbl = _rm(c, 'table');
    final both = _rm(tdAll, 'table');
    final noStyleW = both.replaceAll(RegExp(r'width\s*:\s*[^;"]+;?'), '');
    final v = <String, String>{
      'R0 aktuell': c,
      'R1 td-width weg': tdAll,
      'R2 td px weg': _rm(c, 'td', pxOnly: true),
      'R3 table-width weg': tbl,
      'R4 td+table weg': both,
      'R5 R4 + style width weg': noStyleW,
      'R6 ohne max-width': c.replaceAll(RegExp(r'max-width\s*:\s*[^;"]+;?'), ''),
      'R7 ohne min-width': c.replaceAll(RegExp(r'min-width\s*:\s*[^;"]+;?'), ''),
      'R8 R5 ohne min/max': noStyleW.replaceAll(RegExp(r'm(ax|in)-width\s*:\s*[^;"]+;?'), ''),
    };
    final out = StringBuffer();
    for (final e in v.entries) {
      out.writeln('ZZ ${e.key}: 420=${await _m(t, e.value, 420)} 1000=${await _m(t, e.value, 1000)}');
    }
    fail('\n$out');
  });
}
