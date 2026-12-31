import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_contract.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_photos.dart';
import 'package:saber/data/usage/usage_service.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/usage/usage_contract_import_page.dart';
import 'package:saber/pages/usage/usage_detail_page.dart';
import 'package:saber/pages/usage/usage_entry_page.dart';
import 'package:saber/pages/usage/usage_export_dialog.dart';
import 'package:saber/pages/usage/usage_settings_page.dart';
import 'package:saber/pages/usage/usage_import_page.dart';
import 'package:saber/pages/usage/usage_table_page.dart';
import 'package:saber/pages/usage/usage_tariff_page.dart';
import 'package:saber/pages/usage/usage_widgets.dart';

/// Bereich „Verbrauch“ im Organizer.
class UsagePage extends StatefulWidget {
  const UsagePage({super.key, this.repo});

  /// Für Tests.
  final MoveRepo? repo;

  @override
  State<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends State<UsagePage> {
  late final MoveRepo _repo = widget.repo ?? UsageService.repo;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    await _repo.load();
    if (widget.repo != null) return;
    unawaited(UsageService.syncNow().then((_) => UsagePhotos.sweep(_repo, after: const Duration(minutes: 10))).catchError((Object _) {}));
  }

  void _menu(String v) {
    switch (v) {
      case 'settings':
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => UsageSettingsPage(repo: _repo))));
      case 'tariffs':
        unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => UsageTariffPage(repo: _repo))));
      case 'export':
        unawaited(UsageExportDialog.show(context, _repo));
      case 'table':
        unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => UsageTablePage(repo: _repo))));
      case 'import':
        unawaited(UsageImportPage.pick(context, _repo));
      case 'undo-import':
        unawaited(_undoImport());
      case 'undo-contracts':
        unawaited(UsageContractImportPage.undo(context, _repo));
    }
  }

  Future<void> _undoImport() async {
    final last = _repo.state.value('import/last');
    final list = [for (final r in _repo.state.readings) if (r.imported == last && last != null) r];
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Es gibt keinen Import zum Zurücknehmen.')));
      return;
    }
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Letzten Import zurücknehmen?'),
        content: Text('${list.length} importierte Ablesungen werden auf allen Geräten gelöscht. Selbst erfasste bleiben.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Zurücknehmen')),
        ],
      ),
    );
    if (ok != true) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _repo.setAll({
      for (final r in list) 'r/${r.id}': null,
      for (final r in list)
        for (final p in r.photos) 'trash/$p': now,
      'import/last': null,
    });
  }

  Widget _card(UsageGroup group) {
    final theme = Theme.of(context);
    final meters = [for (final m in UsageMeter.values) if (m.group == group) m];
    final all = _repo.state.readings;
    return Card(
      child: InkWell(
        key: Key('usage-card-${group.name}'),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => UsageDetailPage(repo: _repo, group: group))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(group.label, style: theme.textTheme.titleLarge),
              for (final m in meters) ...[
                if (meters.length > 1) Padding(padding: const EdgeInsets.only(top: 8), child: Text(m.short, style: theme.textTheme.titleSmall)),
                ..._meter(_repo.state.series(m, all)),
              ],
              // Ohne Tarife bleibt dieser Teil unsichtbar.
              for (final t in _repo.state.tariffs)
                if (t.group == group && group != UsageGroup.water && t.activeOn(dayOf(DateTime.now())))
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(contractLine(t, dayOf(DateTime.now())))),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _meter(Series s) {
    final last = s.readings.lastOrNull;
    if (last == null) return const [Text('Noch keine Ablesung.')];
    final result = s.result();
    return [
      Text('Stand ${usageNumber(last.value)} ${s.meter.unit} am ${usageDate(last.day)}', style: Theme.of(context).textTheme.titleMedium),
      if (effectiveNumbers(s.readings).last case final number when number.isNotEmpty) SelectableText('Zählernummer $number'),
      if (result != null) ResultView(s.meter, result) else const Text('Für eine Auswertung fehlt ein zweiter Stand oder die Angaben zum Zählerwechsel.'),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _repo,
    builder: (context, _) {
      final empty = _repo.state.readings.isEmpty;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Verbrauch'),
          actions: [
            PopupMenuButton<String>(
              key: const Key('usage-menu'),
              onSelected: _menu,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'settings', child: Text('Einstellungen')),
                PopupMenuItem(value: 'tariffs', child: Text('Tarife, Kosten und Rechnungen')),
                PopupMenuItem(value: 'export', child: Text('Exportieren …')),
                PopupMenuItem(value: 'table', child: Text('Vergangenheit nacherfassen …')),
                PopupMenuItem(value: 'import', child: Text('CSV-Datei importieren …')),
                PopupMenuItem(value: 'undo-import', child: Text('Letzten Import zurücknehmen …')),
                PopupMenuItem(value: 'undo-contracts', child: Text('Letzten Vertragsimport zurücknehmen …')),
              ],
            ),
          ],
        ),
        body: !_repo.loaded
            ? Center(child: _repo.error == null ? const CircularProgressIndicator() : Text(_repo.error!))
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (_repo.error != null) Text(_repo.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  FilledButton.icon(
                    key: const Key('usage-add'),
                    icon: const Icon(Icons.add),
                    label: const Text('Ablesung erfassen'),
                    onPressed: () => UsageEntryPage.open(context, _repo),
                  ),
                  if (empty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Noch keine Ablesungen. Erfasse den ersten Stand oder lies über das Menü oben deine CSV-Datei ein.'),
                    )
                  else
                    for (final g in UsageGroup.values) _card(g),
                  const SizedBox(height: 80),
                ],
              ),
      );
    },
  );
}
