import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/health_explain.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/pages/move/report_share.dart';
import 'package:saber/pages/move/health_charts.dart';

/// „Blutwerte im Vergleich“: Tabelle über alle Befunde und je Wert eine Kurve.
class LabOverviewPage extends StatelessWidget {
  const LabOverviewPage({super.key, required this.all});
  final List<Finding> all;

  static String _n(double v) => (v == v.roundToDouble() ? '${v.round()}' : '$v').replaceAll('.', ',');

  /// Bereich vom neuesten Laborblatt.
  static String _range(LabValue v) => switch ((v.low, v.high)) {
    (null, null) => '–',
    (final lo?, null) => 'ab ${_n(lo)}',
    (null, final hi?) => 'bis ${_n(hi)}',
    (final lo?, final hi?) => '${_n(lo)}–${_n(hi)}',
  };

  @override
  Widget build(BuildContext context) {
    final series = labSeries(all);
    final dates = {for (final s in series) for (final p in s.points) p.$1}.toList()..sort();
    // Die neuesten sechs Untersuchungen passen in die Tabelle; die Kurven zeigen alle.
    final shown = dates.length > 6 ? dates.sublist(dates.length - 6) : dates;
    const red = TextStyle(color: Color(0xFFE03131), fontWeight: FontWeight.w700);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Blutwerte im Vergleich'),
        actions: [
          if (series.isNotEmpty)
            Builder(builder: (c) => reportPdfButton(c, 'Blutwerte im Vergleich', (ai) => HealthReportPdf.lab(all, DateTime.now(), summary: ai), kind: 'compare')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (series.isEmpty) const Text('Noch keine abgelesenen Werte.'),
          if (series.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 18,
                columns: [
                  const DataColumn(label: Text('Wert')),
                  const DataColumn(label: Text('Normal')),
                  for (final d in shown) DataColumn(label: Text('${d.day}.${d.month}.${d.year % 100}${Finding.clock(d).isEmpty ? '' : '\n${Finding.clock(d)}'}')),
                  const DataColumn(label: Text('Trend')),
                ],
                rows: [
                  for (final s in series)
                    DataRow(
                      cells: [
                        DataCell(Text(s.last.unit.isEmpty ? s.name : '${s.name} (${s.last.unit})')),
                        DataCell(Text(_range(s.last))),
                        for (final d in shown)
                          DataCell(
                            switch (s.points.where((p) => p.$1 == d).lastOrNull?.$2) {
                              final v? => Text(_n(v.value), style: v.outside ? red : null),
                              null => const Text('–'),
                            },
                          ),
                        DataCell(Text(s.arrow)),
                      ],
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          for (final s in series) ...[
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(HealthExplain.sentence(s.last))),
            TrendChart(
              title: s.name,
              series: [for (final p in s.points) (p.$1, p.$2.value)],
              color: s.last.outside ? const Color(0xFFE03131) : const Color(0xFF1C7ED6),
            ),
          ],
          if (series.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text('Wofür ist welcher Wert da?', style: Theme.of(context).textTheme.titleMedium)),
            for (final s in series)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${s.name}: ${HealthExplain.labMeaning(s.name)?.what ?? 'Noch ohne Erklärung, siehe Einschätzung im Befund.'}'),
              ),
          ],
          const Text('Rot: außerhalb des Bereichs auf dem Laborblatt. ${HealthFindings.note}'),
        ],
      ),
    );
  }
}
