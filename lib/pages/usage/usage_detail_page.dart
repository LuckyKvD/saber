import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_chart_data.dart';
import 'package:saber/data/usage/usage_cost.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_photos.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/usage/usage_chart.dart';
import 'package:saber/pages/usage/usage_entry_page.dart';
import 'package:saber/pages/usage/usage_swap_dialog.dart';
import 'package:saber/pages/usage/usage_tariff_page.dart' show euro;
import 'package:saber/pages/usage/usage_widgets.dart';

/// Diagramme und alle Ablesungen einer Verbrauchsgruppe.
class UsageDetailPage extends StatefulWidget {
  const UsageDetailPage({super.key, required this.repo, required this.group});
  final MoveRepo repo;
  final UsageGroup group;

  @override
  State<UsageDetailPage> createState() => _UsageDetailPageState();
}

class _UsageDetailPageState extends State<UsageDetailPage> {
  late int _year = DateTime.now().year;
  int? _months = 12;

  /// Löschen mit „Rückgängig“; die Fotos verschwinden erst danach.
  Future<void> _delete(Reading r) async {
    final repo = widget.repo;
    if (!await repo.set('r/${r.id}', null)) return;
    if (r.photos.isNotEmpty) await repo.setAll({for (final p in r.photos) 'trash/$p': DateTime.now().millisecondsSinceEpoch});
    if (!mounted) return;
    var undone = false;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    await messenger
        .showSnackBar(
          SnackBar(
            content: Text('Ablesung vom ${usageDate(r.day)} gelöscht.'),
            duration: const Duration(seconds: 8),
            persist: false,
            action: SnackBarAction(
              label: 'Rückgängig',
              onPressed: () {
                undone = true;
                unawaited(repo.setAll({'r/${r.id}': r.toJson(), for (final p in r.photos) 'trash/$p': null}));
              },
            ),
          ),
        )
        .closed;
    if (!undone) unawaited(UsagePhotos.sweep(repo, after: const Duration(seconds: 5)));
  }

  /// Kosten mit den jeweils gültigen Preisen (brutto).
  List<Widget> _costs(Series series) {
    final theme = Theme.of(context);
    final tariffs = widget.repo.state.tariffs, gas = widget.repo.state.gasFactors;
    final feed = series.meter == UsageMeter.feed;
    final own = [
      for (final t in tariffs)
        if (t.group == series.meter.group && (feed ? t.feedPrice.isNotEmpty : t.hasPrices)) t,
    ];
    if (own.isEmpty) {
      // Ohne Einspeisevergütung gibt es zur Einlieferung nichts zu zeigen.
      return [if (!feed) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Kosten: noch keine Preise. Unter „Tarife“ eintragen oder Vertragsdaten importieren.'))];
    }
    final months = costMonthChart(tariffs, series, _year, gas: gas);
    final year = yearCost(tariffs, series, _year, gas: gas);
    final open = [
      for (var m = 1; m <= 12; m++)
        if (series.month(_year, m) != null && monthCost(tariffs, series, _year, m, gas: gas) == null) usageMonths[m - 1],
    ];
    final what = feed ? 'Gutschrift' : 'Kosten';
    return [
      const SizedBox(height: 16),
      Text('$what je Monat (brutto)', style: theme.textTheme.titleSmall),
      UsageChart(months),
      if (year != null)
        Text(
          '$_year: ${euro(year.cost.gross)} für ${year.months} ${year.months == 1 ? 'Monat' : 'Monate'}'
          '${year.amount > 0 && !feed ? ' · Ø ${usageNumber(year.cost.gross / year.amount, digits: 3)} € je ${series.meter.unit} inkl. Grundpreis' : ''}'
          '${year.cost.preliminary ? ' (vorläufig)' : ''}',
        ),
      if (open.isNotEmpty)
        Text('Ohne $what: ${open.join(', ')} $_year (Tarif, Preis oder Gas-Umrechnung fehlt).'),
      const SizedBox(height: 16),
      Text('$what je Jahr (* unvollständig)', style: theme.textTheme.titleSmall),
      UsageChart(costYearChart(tariffs, series, gas: gas)),
    ];
  }

  Widget _meter(UsageMeter m) {
    final series = widget.repo.state.series(m);
    if (series.readings.isEmpty) {
      return Padding(padding: const EdgeInsets.all(12), child: Text('${m.label}: noch keine Ablesung.'));
    }
    final theme = Theme.of(context);
    final years = [for (var y = series.readings.first.day.year; y <= DateTime.now().year; y++) y];
    if (!years.contains(_year)) _year = years.last;
    final swaps = widget.repo.state.swaps(m);
    final numbers = <String>[];
    for (final r in series.readings) {
      if (r.number.isEmpty) continue;
      if (numbers.isEmpty || numbers.last != r.number) numbers.add(r.number);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(m.label, style: theme.textTheme.titleLarge),
        ListTile(
          key: Key('usage-detail-number-${m.name}'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tag),
          title: Text(effectiveNumbers(series.readings).last.isEmpty ? 'Zählernummer nachtragen' : 'Zählernummer ${effectiveNumbers(series.readings).last}'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _editNumber(m, effectiveNumbers(series.readings).last),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Monatsvergleich', style: theme.textTheme.titleSmall),
            const SizedBox(width: 12),
            DropdownButton<int>(
              value: _year,
              items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
              onChanged: (v) => setState(() => _year = v ?? _year),
            ),
          ],
        ),
        UsageChart(monthChart(series, _year)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Verlauf je Tag', style: theme.textTheme.titleSmall),
            for (final (label, months) in const [('12 Monate', 12), ('3 Jahre', 36), ('Alles', null)])
              ChoiceChip(label: Text(label), selected: _months == months, onSelected: (_) => setState(() => _months = months)),
          ],
        ),
        UsageChart(dailyChart(series, months: _months), line: true),
        const SizedBox(height: 16),
        Text('Jahressummen (* unvollständig)', style: theme.textTheme.titleSmall),
        UsageChart(yearChart(series)),
        ..._costs(series),
        for (var i = 1; i < numbers.length; i++)
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: Text('Zählerwechsel auf ${numbers[i]}'),
            subtitle: Text(_handover(m, numbers[i - 1], numbers[i], swaps[numbers[i]])),
            onTap: () async {
              final r = await showSwapDialog(context, m, current: swaps[numbers[i]] ?? const MeterSwap());
              if (r != null) await widget.repo.saveSwap(m, numbers[i], r.swap);
            },
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  /// Die Angaben für die Meldung an den Lieferanten.
  String _handover(UsageMeter m, String old, String next, MeterSwap? swap) {
    String stand(double? v) => v == null ? 'fehlt' : '${usageNumber(v)} ${m.unit}';
    return 'Alt: $old, Endstand ${stand(swap?.end)}\nNeu: $next, Anfangsstand ${stand(swap?.start)}\n'
        'Datum: ${swap?.day == null ? 'fehlt' : usageDate(swap!.day!)}${swap?.complete ?? false ? '' : ' · antippen zum Nachtragen'}';
  }

  Future<void> _editNumber(UsageMeter m, String current) async {
    final number = await showDialog<String>(useRootNavigator: false, context: context, builder: (_) => _NumberDialog(m, current));
    if (number == null || number.isEmpty || number == current) return;
    await widget.repo.renumber(m, current, number);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repo,
    builder: (context, _) {
      final meters = [for (final m in UsageMeter.values) if (m.group == widget.group) m];
      final readings = [for (final r in widget.repo.state.readings) if (r.meter.group == widget.group) r]
        ..sort((a, b) => b.time.compareTo(a.time));
      return Scaffold(
        appBar: AppBar(title: Text(widget.group.label)),
        body: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: meters.length + 1 + readings.length,
          itemBuilder: (context, i) {
            if (i < meters.length) return _meter(meters[i]);
            if (i == meters.length) return Text('Alle Ablesungen (${readings.length})', style: Theme.of(context).textTheme.titleMedium);
            final r = readings[i - meters.length - 1];
            final time = r.minute == null ? '' : ', ${(r.minute! ~/ 60).toString().padLeft(2, '0')}:${(r.minute! % 60).toString().padLeft(2, '0')}';
            return ListTile(
              key: Key('reading-${r.id}'),
              leading: r.photos.isEmpty ? null : MeterPhoto(r.photos.first),
              title: Text('${usageNumber(r.value)} ${r.meter.unit}${widget.group == UsageGroup.power ? ' · ${r.meter.short}' : ''}'),
              subtitle: Text(
                '${usageDate(r.day)}$time${r.photos.length > 1 ? ' · ${r.photos.length} Fotos' : ''}${r.note.isEmpty ? '' : ' · ${r.note}'}',
              ),
              onTap: () => UsageEntryPage.open(context, widget.repo, edit: r),
              trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(r)),
            );
          },
        ),
      );
    },
  );
}

class _NumberDialog extends StatefulWidget {
  const _NumberDialog(this.meter, this.current);
  final UsageMeter meter;
  final String current;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _text = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.meter.label}: Zählernummer'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(key: const Key('usage-number-field'), controller: _text, autofocus: true, contextMenuBuilder: federContextMenu, decoration: const InputDecoration(labelText: 'Zählernummer')),
        const SizedBox(height: 8),
        const Text('Hier nur nachtragen oder berichtigen. Nach einem Zählertausch die neue Nummer bei der nächsten Ablesung eintragen.'),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
      FilledButton(key: const Key('usage-number-ok'), onPressed: () => Navigator.of(context).pop(_text.text.trim()), child: const Text('Speichern')),
    ],
  );
}
