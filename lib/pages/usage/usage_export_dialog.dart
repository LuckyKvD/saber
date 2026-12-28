import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_pdf.dart';
import 'package:saber/data/usage/usage_report.dart';
import 'package:saber/data/usage/usage_tariff.dart';

/// Export: Zeitraum, Gruppen, Format, dann verschlüsselt ablegen oder extern teilen.
class UsageExportDialog extends StatefulWidget {
  const UsageExportDialog({super.key, required this.repo});
  final MoveRepo repo;

  static Future<void> show(BuildContext context, MoveRepo repo) async {
    final messenger = ScaffoldMessenger.of(context);
    final note = await showDialog<String>(useRootNavigator: false, context: context, barrierDismissible: false, builder: (_) => UsageExportDialog(repo: repo));
    if (note != null && note.isNotEmpty) messenger.showSnackBar(SnackBar(content: Text(note)));
  }

  @override
  State<UsageExportDialog> createState() => _UsageExportDialogState();
}

class _UsageExportDialogState extends State<UsageExportDialog> {
  var _range = 'year';
  var _year = DateTime.now().year;
  DateTimeRange? _free;
  final _groups = {...UsageGroup.values};
  var _costs = true, _pdf = true, _photos = true, _busy = false, _cancel = false;
  (int, int)? _progress;

  UsageReport get _report {
    final now = dayOf(DateTime.now());
    final (DateTime? from, DateTime to) = switch (_range) {
      'year' => (usageDay(_year, 1, 1), _year == now.year ? now : usageDay(_year, 12, 31)),
      'months' => (usageDay(now.year, now.month - 11, 1), now),
      'free' => (_free == null ? null : dayOf(_free!.start), _free == null ? now : dayOf(_free!.end)),
      _ => (null, now),
    };
    return UsageReport.of(widget.repo.state, groups: _groups, from: from, to: to, withCosts: _costs);
  }

  Future<void> _go(bool share) async {
    if (!share && (!AblageService.unlocked || !AblageService.hasLocation)) {
      Navigator.of(context).pop('Die Ablage ist noch nicht eingerichtet oder gesperrt (Einstellungen → Ablage).');
      return;
    }
    setState(() {
      _busy = true;
      _cancel = false;
      _progress = null;
    });
    String? note;
    try {
      final report = _report;
      var missing = 0;
      final bytes = _pdf
          ? await usagePdf(
              report,
              photos: _photos,
              cancelled: () => _cancel || !mounted,
              missing: (n) => missing = n,
              onProgress: (done, total) {
                if (mounted) setState(() => _progress = (done, total));
              },
            )
          : report.xlsx();
      if (!mounted) return;
      if (missing > 0) {
        final go = await showDialog<bool>(
          useRootNavigator: false,
          context: context,
          builder: (d) => AlertDialog(
            content: Text('$missing Foto(s) sind nicht verfügbar. In der PDF steht an ihrer Stelle ein Hinweis.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
              FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Trotzdem weiter')),
            ],
          ),
        );
        if (go != true || !mounted) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      final name = 'Verbrauch ${report.range.replaceAll('–', 'bis')}.${_pdf ? 'pdf' : 'xlsx'}';
      if (share) {
        await FileManager.exportFile(name, bytes, context: context);
        note = '';
      } else {
        final store = await AblageService.open();
        final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
        await AblageFeder.put(store, name: name, bytes: bytes, folder: 'Verbrauch', existing: docs);
        note = 'Verschlüsselt in der Ablage, Ordner „Verbrauch“.';
      }
    } on UsagePdfCancelled {
      if (mounted) setState(() => _busy = false);
      return;
    } on Object {
      note = 'Die Datei konnte nicht erstellt oder abgelegt werden.';
    }
    if (mounted) Navigator.of(context).pop(note);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final count = _pdf && !_busy ? _report.photos.length : 0;
    final progress = _progress;
    return AlertDialog(
      title: const Text('Exportieren'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: _busy
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(progress == null ? 'Wird erstellt …' : 'Foto ${progress.$1} von ${progress.$2}'),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (key, label) in const [('year', 'Jahr'), ('months', 'Letzte 12 Monate'), ('all', 'Alles'), ('free', 'Frei')])
                          ChoiceChip(
                            label: Text(label),
                            selected: _range == key,
                            onSelected: (_) async {
                              if (key == 'free') {
                                final picked = await showDateRangePicker(useRootNavigator: false, context: context, firstDate: DateTime(1970), lastDate: now, initialDateRange: _free);
                                if (picked == null) return;
                                _free = picked;
                              }
                              if (mounted) setState(() => _range = key);
                            },
                          ),
                      ],
                    ),
                    if (_range == 'year')
                      DropdownButton<int>(
                        value: _year,
                        items: [for (var y = now.year; y >= now.year - 25; y--) DropdownMenuItem(value: y, child: Text('$y'))],
                        onChanged: (v) => setState(() => _year = v ?? _year),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final g in UsageGroup.values)
                          FilterChip(label: Text(g.label), selected: _groups.contains(g), onSelected: (on) => setState(() => on ? _groups.add(g) : _groups.remove(g))),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(label: const Text('PDF'), selected: _pdf, onSelected: (_) => setState(() => _pdf = true)),
                        ChoiceChip(label: const Text('Excel'), selected: !_pdf, onSelected: (_) => setState(() => _pdf = false)),
                      ],
                    ),
                    if (widget.repo.state.tariffs.isNotEmpty)
                      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Kosten mitnehmen'), value: _costs, onChanged: (v) => setState(() => _costs = v)),
                    if (_pdf)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Zählerfotos mitnehmen'),
                        subtitle: Text('$count Fotos, etwa ${usageNumber(count * 0.15, digits: 1)} MB'),
                        value: _photos,
                        onChanged: (v) => setState(() => _photos = v),
                      ),
                    const Text('In der Ablage liegt die Datei verschlüsselt. Beim Teilen nach außen ist sie unverschlüsselt. Auf den Fotos kann die Zählernummer zu sehen sein.'),
                  ],
                ),
        ),
      ),
      actions: _busy
          ? [TextButton(onPressed: () => _cancel = true, child: const Text('Abbrechen'))]
          : [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
              TextButton(onPressed: _groups.isEmpty ? null : () => unawaited(_go(true)), child: const Text('Extern teilen')),
              FilledButton(onPressed: _groups.isEmpty ? null : () => unawaited(_go(false)), child: const Text('Verschlüsselt ablegen')),
            ],
    );
  }
}
