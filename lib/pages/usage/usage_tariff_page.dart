import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/calendar/event_editor.dart';
import 'package:saber/pages/usage/usage_forms.dart';
import 'package:saber/pages/usage/usage_tariff_edit_page.dart';
import 'package:saber/pages/usage/usage_widgets.dart';

String euro(double v) => '${usageNumber(v, digits: 2)} €';

/// „Gekündigt“ oder „Vertrag behalten“ festhalten; gilt auf allen Geräten.
Future<void> contractAction(BuildContext context, MoveRepo repo, Tariff t, String action) async {
  final today = dayOf(DateTime.now());
  final status = contractStatus(t.contract, today);
  if (action == 'keep') {
    if (status.end == null) return;
    await repo.saveTariff(t.withContract(t.contract.copyWith(kept: [...t.contract.kept, dayKey(status.end!)])));
    return;
  }
  var day = today;
  var confirmed = false;
  final ok = await showDialog<bool>(
    useRootNavigator: false,
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text('${t.group.label}: gekündigt'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DayTile(label: 'Gekündigt am', value: day, optional: false, onChanged: (x) => set(() => day = x ?? day)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Bestätigung erhalten'), value: confirmed, onChanged: (v) => set(() => confirmed = v)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Speichern')),
        ],
      ),
    ),
  );
  if (ok == true) await repo.saveTariff(t.withContract(t.contract.copyWith(cancelled: day, confirmed: confirmed)));
}

/// Tarife, Kosten, Rechnungen, Brennwert und Stand zum Stichtag.
class UsageTariffPage extends StatelessWidget {
  const UsageTariffPage({super.key, required this.repo});
  final MoveRepo repo;

  Future<void> _edit(BuildContext context, UsageGroup group, [Tariff? t]) => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => UsageTariffEditPage(repo: repo, tariff: t, group: group)),
  );

  Future<bool> _sure(BuildContext context, String what) async =>
      await showDialog<bool>(
        useRootNavigator: false,
        context: context,
        builder: (d) => AlertDialog(
          title: Text('$what löschen?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Löschen')),
          ],
        ),
      ) ??
      false;

  List<Widget> _tariff(BuildContext context, Tariff t, DateTime today) {
    final state = repo.state;
    final series = state.series(t.group == UsageGroup.gas ? UsageMeter.gas : (t.group == UsageGroup.water ? UsageMeter.water : UsageMeter.draw));
    final o = costOverview(t, series, today, gas: state.gasFactors);
    final missing = priceMissingFrom(t, today);
    final lines = <String>[
      if (missing != null)
        'Preis fehlt ab ${usageDate(missing)}${t.carryOn ? ': es wird mit den letzten Preisen weitergerechnet (vorläufig).' : '.'}',
      if (!t.hasPrices)
        'Noch keine Preise eingetragen.'
      else if (o.soFar == null)
        'Kosten noch nicht berechenbar (Ablesungen${t.group == UsageGroup.gas ? ', Brennwert und Zustandszahl' : ''}).'
      else ...[
        'Kosten seit ${usageDate(o.start)}: ${euro(o.soFar!.gross)}${o.soFar!.preliminary ? ' (vorläufig)' : ''}',
        if (t.hasInstallments) 'Abschläge bisher: ${euro(o.paid)}',
        if (o.balance != null)
          'Voraussichtlich ${o.balance! >= 0 ? 'Guthaben' : 'Nachzahlung'}: ${euro(o.balance!.abs())}'
        else if (o.forecast == null)
          'Keine belastbare Hochrechnung (dafür fehlt das Vorjahr).',
      ],
      if (t.group == UsageGroup.power && t.feedPrice.isNotEmpty)
        if (tariffCost(t, state.series(UsageMeter.feed), usageTime(o.start), state.series(UsageMeter.feed).readings.lastOrNull?.time ?? 0, feed: true) case final credit?)
          'Gutschrift Einlieferung: ${euro(credit.gross)}',
      for (final b in t.boni)
        if (b.overdue(today)) 'Bonus ${euro(b.amount)} ist überfällig.',
      if (t.group != UsageGroup.water && t.activeOn(today)) contractLine(t, today),
    ];
    final status = contractStatus(t.contract, today);
    return [
      ListTile(
        title: Text(t.provider.isEmpty ? 'Tarif' : t.provider),
        subtitle: Text(['${usageDate(t.from)} – ${t.to == null ? 'offen' : usageDate(t.to!)}', ...lines].join('\n')),
        onTap: () => unawaited(_edit(context, t.group, t)),
        trailing: IconButton(
          tooltip: 'Tarif löschen',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            if (await _sure(context, 'Tarif')) await repo.set('t/${t.id}', null);
          },
        ),
      ),
      if (missing != null && !t.carryOn)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => unawaited(repo.saveTariff(Tariff.fromJson(t.id, {...t.toJson(), 'co': true})!)),
            child: const Text('Mit letzten Preisen weiterrechnen'),
          ),
        ),
      if (t.group != UsageGroup.water && status.state == ContractState.open)
        Wrap(
          spacing: 8,
          children: [
            TextButton(onPressed: () => unawaited(contractAction(context, repo, t, 'cancel')), child: const Text('Gekündigt')),
            TextButton(onPressed: () => unawaited(contractAction(context, repo, t, 'keep')), child: const Text('Vertrag behalten')),
            TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => EventEditorPage(day: status.lastDay!.toLocalDay(), initialTitle: '${t.group.label}-Vertrag: letzter Kündigungstag', initialAllDay: true),
                ),
              ),
              child: const Text('In den Kalender eintragen'),
            ),
          ],
        ),
    ];
  }

  Future<void> _factor(BuildContext context) async {
    final heat = TextEditingController(), state = TextEditingController();
    DateTime? from;
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Brennwert und Zustandszahl'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DayTile(label: 'Gültig ab', value: from, onChanged: (x) => set(() => from = x)),
              textField(heat, 'Brennwert (kWh je m³)', number: true),
              textField(state, 'Zustandszahl', number: true),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    final h = parseReadingValue(heat.text), z = parseReadingValue(state.text);
    if (ok == true && h != null && z != null && from != null) {
      await repo.saveGasFactors([...repo.state.gasFactors.where((f) => f.from != from), GasFactor(from!, h, z)]);
    }
  }

  Future<void> _stand(BuildContext context) async {
    final d = await showDatePicker(useRootNavigator: false, context: context, firstDate: DateTime(1990), lastDate: DateTime.now());
    if (d == null || !context.mounted) return;
    final lines = [
      for (final m in UsageMeter.values)
        if (repo.state.series(m).readings.isNotEmpty)
          switch (standAt(repo.state.series(m), dayOf(d))) {
            null => '${m.label}: nicht berechenbar',
            final s => '${m.label}: ${usageNumber(s.value, digits: 3)} ${m.unit}${s.estimated ? ' (geschätzt)' : ''}',
          },
    ];
    await showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Stand am ${usageDate(dayOf(d))}'),
        content: Text(lines.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _bill(BuildContext context, [Bill? old]) async {
    var meter = old?.meter ?? UsageMeter.draw;
    DateTime? from = old?.from, to = old?.to;
    final start = TextEditingController(text: plain(old?.startValue)), end = TextEditingController(text: plain(old?.endValue));
    final quantity = TextEditingController(text: plain(old?.quantity)), amount = TextEditingController(text: plain(old?.amount));
    var startEstimated = old?.startEstimated ?? false, endEstimated = old?.endEstimated ?? false, bonus = old?.bonusListed ?? false;
    var replaces = old?.replaces ?? '';
    final others = [for (final b in repo.state.bills) if (b.id != old?.id) b];
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Rechnung prüfen'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<UsageMeter>(
                value: meter,
                isExpanded: true,
                items: [for (final m in UsageMeter.values) if (m != UsageMeter.feed) DropdownMenuItem(value: m, child: Text(m.label))],
                onChanged: (v) => set(() => meter = v!),
              ),
              DayTile(label: 'Von', value: from, onChanged: (x) => set(() => from = x)),
              DayTile(label: 'Bis', value: to, onChanged: (x) => set(() => to = x)),
              textField(start, 'Anfangsstand laut Rechnung', number: true),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Anfangsstand geschätzt'), value: startEstimated, onChanged: (v) => set(() => startEstimated = v)),
              textField(end, 'Endstand laut Rechnung', number: true),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Endstand geschätzt'), value: endEstimated, onChanged: (v) => set(() => endEstimated = v)),
              textField(quantity, 'Abgerechneter Verbrauch (leer = Differenz)', number: true),
              textField(amount, 'Rechnungsbetrag in €', number: true),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Bonus steht auf der Rechnung'), value: bonus, onChanged: (v) => set(() => bonus = v)),
              if (others.isNotEmpty)
                DropdownButton<String>(
                  value: others.any((b) => b.id == replaces) ? replaces : '',
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Ersetzt keine Rechnung')),
                    for (final b in others) DropdownMenuItem(value: b.id, child: Text('Ersetzt ${b.meter.short} ${usageDate(b.from)} – ${usageDate(b.to)}')),
                  ],
                  onChanged: (v) => set(() => replaces = v ?? ''),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final a = parseReadingValue(start.text), e = parseReadingValue(end.text);
    if (a == null || e == null || from == null || to == null || !to!.isAfter(from!)) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nicht gespeichert: Zeitraum und beide Stände fehlen oder passen nicht.')));
      return;
    }
    await repo.saveBill(
      Bill(
        id: old?.id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        meter: meter,
        from: from!,
        to: to!,
        startValue: a,
        endValue: e,
        startEstimated: startEstimated,
        endEstimated: endEstimated,
        quantity: parseReadingValue(quantity.text),
        amount: parseReadingValue(amount.text),
        bonusListed: bonus,
        replaces: replaces,
      ),
    );
  }

  Widget _billTile(BuildContext context, Bill b) {
    final state = repo.state;
    final replaced = state.bills.any((x) => x.replaces == b.id);
    final tariff = state.tariffs.where((t) => t.group == b.meter.group && t.activeOn(b.to)).lastOrNull;
    final r = checkBill(b, state.series(b.meter), tariff: tariff, gas: state.gasFactors, others: state.bills);
    final lines = <String>[
      if (replaced) 'Durch eine Korrektur ersetzt.',
      if (!replaced && r.difference != null)
        'Abgerechnet ${usageNumber(b.billed, digits: 2)}, selbst ${usageNumber(r.own!, digits: 2)} ${b.meter.unit}: ${r.difference! >= 0 ? '+' : ''}${usageNumber(r.difference!, digits: 2)} (${usageNumber(r.percent!, digits: 1)} %)${r.kwh == null ? '' : ', ${usageNumber(r.kwh!, digits: 0)} kWh'}${r.euro == null ? '' : ', ${euro(r.euro!)}'}',
      if (!replaced) ...r.notes,
    ];
    return ListTile(
      title: Row(
        children: [
          Expanded(child: Text('${b.meter.short} ${usageDate(b.from)} – ${usageDate(b.to)}')),
          if (!replaced) LightChip(Rating(r.light, '')),
        ],
      ),
      subtitle: Text(lines.join('\n')),
      onTap: () => unawaited(_bill(context, b)),
      trailing: IconButton(
        tooltip: 'Rechnung löschen',
        icon: const Icon(Icons.delete_outline),
        onPressed: () async {
          if (await _sure(context, 'Rechnung')) await repo.set('bill/${b.id}', null);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repo,
    builder: (context, _) {
      final today = dayOf(DateTime.now());
      final state = repo.state;
      final head = Theme.of(context).textTheme.titleLarge;
      return Scaffold(
        appBar: AppBar(title: const Text('Tarife und Rechnungen')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final g in UsageGroup.values) ...[
                Text(g.label, style: head),
                for (final t in state.tariffs)
                  if (t.group == g) ..._tariff(context, t, today),
                TextButton.icon(key: Key('usage-tariff-add-${g.name}'), icon: const Icon(Icons.add), label: Text('Tarif für ${g.label}'), onPressed: () => unawaited(_edit(context, g))),
                const Divider(),
              ],
              Text('Rechnungen', style: head),
              for (final b in state.bills) _billTile(context, b),
              TextButton.icon(icon: const Icon(Icons.add), label: const Text('Rechnung prüfen'), onPressed: () => unawaited(_bill(context))),
              const Divider(),
              Text('Gas: Brennwert und Zustandszahl', style: head),
              for (final f in state.gasFactors)
                ListTile(
                  title: Text('ab ${usageDate(f.from)}: ${usageNumber(f.heat)} · ${usageNumber(f.state)}'),
                  trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => repo.saveGasFactors([...state.gasFactors.where((x) => x.from != f.from)])),
                ),
              TextButton.icon(icon: const Icon(Icons.add), label: const Text('Werte eintragen'), onPressed: () => unawaited(_factor(context))),
              const Divider(),
              TextButton.icon(icon: const Icon(Icons.event_available), label: const Text('Stand zum Stichtag'), onPressed: () => unawaited(_stand(context))),
            ],
          ),
        ),
      );
    },
  );
}

extension on DateTime {
  DateTime toLocalDay() => DateTime(year, month, day);
}
