import 'package:saber/components/ai_tier_picker.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_create.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Art eines Textauftrags (Brief, freier Text) mit der passenden Anweisung.
class AiWriteKind {
  const AiWriteKind(this.id, this.label, this.system, this.hint);
  final String id;
  final String label;
  final String system;
  final String hint;
}

const aiWriteKinds = <AiWriteKind>[
  AiWriteKind(
    'letter',
    'Brief',
    AiCreate.letterSystem,
    'z. B. „Kündigung meines Stromliefervertrags zum 31.03., Kundennummer folgt, '
        'freundlich, mit Bitte um Bestätigung“',
  ),
  AiWriteKind(
    'text',
    'Freier Text',
    AiCreate.textSystem,
    'z. B. „Kurze Einladung zum Vereinsabend am Freitag, locker im Ton“',
  ),
];

/// Name des gewählten Anbieters; ohne geladene Einstellungen (Tests) ein Ersatztext.
String _who({bool model = true, AiArea area = AiArea.documents}) {
  try {
    final p = AiClient.provider;
    return model ? '${p.label} (${p.modelOf(area.tier)})' : p.label;
  } catch (_) {
    return 'dem KI-Anbieter';
  }
}

String _senderNote(bool configured, AiArea area) => configured
    ? 'Beim Senden verlässt nur dein Auftrag das Gerät und geht an ${_who(area: area)}. Nichts wird automatisch gesendet.'
    : 'Noch kein Schlüssel für ${_who(model: false)}. Eintragen unter Einstellungen → KI.';

bool _configured(bool injected) {
  if (injected) return true;
  try {
    return AiClient.configured;
  } catch (_) {
    return false;
  }
}

/// Dialog „KI schreibt einen Text“. Gibt bei „Einfügen“ den Text zurück.
/// [complete] ist nur für Tests austauschbar.
Future<String?> showAiWriteDialog(
  BuildContext context, {
  Future<String> Function({required String system, required String user})? complete,
  AiArea area = AiArea.documents,
}) {
  return showDialog<String>(useRootNavigator: false, 
    context: context,
    barrierDismissible: false,
    builder: (_) => _AiWriteDialog(complete: complete, area: area),
  );
}

class _AiWriteDialog extends StatefulWidget {
  const _AiWriteDialog({this.complete, this.area = AiArea.documents});
  final AiArea area;
  final Future<String> Function({required String system, required String user})? complete;

  @override
  State<_AiWriteDialog> createState() => _AiWriteDialogState();
}

class _AiWriteDialogState extends State<_AiWriteDialog> {
  AiWriteKind _kind = aiWriteKinds.first;
  final _wish = TextEditingController();
  bool _busy = false;
  String? _result;
  String? _error;

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = 'Auftrag: ${_wish.text.trim()}';
      final r = widget.complete != null
          ? await widget.complete!(system: _kind.system, user: user)
          : await AiClient.complete(system: _kind.system, user: user, maxTokens: 3000, area: widget.area);
      if (!mounted) return;
      setState(() => _result = r);
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return AlertDialog(
        title: Text('Warte auf ${_who(model: false)} …'),
        content: const SizedBox(height: 56, child: Center(child: CircularProgressIndicator())),
      );
    }
    if (_result != null) {
      return AlertDialog(
        title: const Text('Vorschlag der KI'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(child: SelectableText(contextMenuBuilder: federContextMenu, _result!, key: const Key('ai-write-result'))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verwerfen')),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _result!));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kopiert.')));
              }
            },
            child: const Text('Kopieren'),
          ),
          TextButton(
            key: const Key('ai-write-again'),
            onPressed: () => setState(() => _result = null),
            child: const Text('Auftrag ändern'),
          ),
          FilledButton(
            key: const Key('ai-write-apply'),
            onPressed: () => Navigator.of(context).pop(_result),
            child: const Text('Einfügen'),
          ),
        ],
      );
    }
    final configured = _configured(widget.complete != null);
    return AlertDialog(
      title: const Text('KI: Text schreiben'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final k in aiWriteKinds)
                    ChoiceChip(
                      key: Key('ai-kind-${k.id}'),
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('ai-write-wish'),
                controller: _wish,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: 'Was soll geschrieben werden?', hintText: _kind.hint),
              ),
              const SizedBox(height: 12),
              if (configured && widget.complete == null) AiTierPicker(area: widget.area, onChanged: () => setState(() {})),
              Text(
                _senderNote(configured, widget.area),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Fehlende Angaben (Name, Datum, Adresse …) setzt die KI als [Platzhalter] ein. '
                'Prüfe den Text vor dem Verschicken.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('ai-write-send'),
          onPressed: configured && _wish.text.trim().isNotEmpty ? _send : null,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}

/// Ergebnis des Tabellen-Dialogs: die Zeilen und wohin sie sollen.
class AiTableChoice {
  const AiTableChoice(this.rows, {required this.newSheet});
  final List<List<String>> rows;
  final bool newSheet;
}

/// Dialog „KI erstellt eine Tabelle“. Zeigt die berechnete Tabelle als Vorschau,
/// meldet fehlerhafte Formeln und fügt erst nach Bestätigung ein.
/// [insertLabel] ist gesetzt, wenn ab der Auswahl eingefügt werden kann.
Future<AiTableChoice?> showAiTableDialog(
  BuildContext context, {
  String? insertLabel,
  String selection = '',
  Future<String> Function({required String system, required String user})? complete,
}) {
  return showDialog<AiTableChoice>(useRootNavigator: false, 
    context: context,
    barrierDismissible: false,
    builder: (_) => _AiTableDialog(insertLabel: insertLabel, selection: selection, complete: complete),
  );
}

class _AiTableDialog extends StatefulWidget {
  const _AiTableDialog({this.insertLabel, this.selection = '', this.complete});
  final String? insertLabel;
  final String selection;
  final Future<String> Function({required String system, required String user})? complete;

  @override
  State<_AiTableDialog> createState() => _AiTableDialogState();
}

class _AiTableDialogState extends State<_AiTableDialog> {
  final _wish = TextEditingController();
  bool _busy = false;
  bool _useSelection = false;
  String? _error;
  List<List<String>>? _rows;
  Workbook? _wb;
  List<String> _errors = const [];
  bool _repaired = false;

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  Future<String> _call(String system, String user) => widget.complete != null
      ? widget.complete!(system: system, user: user)
      : AiClient.complete(system: system, user: user, maxTokens: 6000);

  void _show(String answer) {
    final rows = AiCreate.parseTable(answer);
    if (rows.isEmpty) {
      _error = 'Die KI hat keine Tabelle geliefert. Formuliere den Auftrag genauer.';
      _rows = null;
      return;
    }
    final wb = AiCreate.toWorkbook(rows);
    _rows = rows;
    _wb = wb;
    _errors = AiCreate.formulaErrors(wb, rows);
  }

  Future<void> _run(String system, String user, {bool repair = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await _call(system, user);
      if (!mounted) return;
      setState(() {
        _show(r);
        _repaired = repair;
      });
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(
    AiCreate.sheetSystem,
    AiCreate.request(_wish.text, context: _useSelection ? widget.selection : ''),
  );

  Future<void> _repair() => _run(
    AiCreate.sheetRepairSystem,
    AiCreate.repairRequest(_rows!, _errors),
    repair: true,
  );

  Widget _preview(BuildContext context) {
    final rows = _rows!;
    final wb = _wb!;
    final scheme = Theme.of(context).colorScheme;
    final cols = rows.first.length;
    return Container(
      key: const Key('ai-table-preview'),
      height: 280,
      decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant)),
      child: Scrollbar(
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: scheme.outlineVariant, width: 0.5),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: scheme.surfaceContainerHighest),
                  children: [
                    const SizedBox.shrink(),
                    for (var c = 0; c < cols; c++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Text(colNameOf(c), style: Theme.of(context).textTheme.labelSmall),
                      ),
                  ],
                ),
                for (var r = 0; r < rows.length; r++)
                  TableRow(
                    children: [
                      Container(
                        color: scheme.surfaceContainerHighest,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Text('${r + 1}', style: Theme.of(context).textTheme.labelSmall),
                      ),
                      for (var c = 0; c < cols; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          child: Builder(
                            builder: (_) {
                              final shown = wb.displayAt(0, c, r);
                              final bad = rows[r][c].startsWith('=') && shown.startsWith('#');
                              return Text(
                                shown,
                                style: TextStyle(
                                  fontWeight: r == 0 ? FontWeight.bold : FontWeight.normal,
                                  color: bad ? scheme.error : null,
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return AlertDialog(
        title: Text('Warte auf ${_who(model: false)} …'),
        content: const SizedBox(height: 56, child: Center(child: CircularProgressIndicator())),
      );
    }
    if (_rows != null) {
      final rows = _rows!;
      return AlertDialog(
        title: const Text('Vorschau der Tabelle'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${rows.length} Zeilen × ${rows.first.length} Spalten', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                _preview(context),
                const SizedBox(height: 8),
                if (_errors.isEmpty)
                  Text(
                    'Alle Formeln lassen sich in Feder berechnen. Prüfe trotzdem die Ergebnisse.',
                    key: const Key('ai-table-ok'),
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else ...[
                  Text(
                    '${_errors.length} Formel${_errors.length == 1 ? '' : 'n'} ergeben einen Fehler:',
                    key: const Key('ai-table-errors'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                  for (final e in _errors.take(8)) Text(e, style: Theme.of(context).textTheme.bodySmall),
                  if (_errors.length > 8) Text('… und ${_errors.length - 8} weitere'),
                  if (_repaired)
                    Text(
                      'Auch nach der Korrektur bleiben Fehler. Du kannst die Tabelle trotzdem einfügen und '
                      'die Formeln von Hand ändern.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verwerfen')),
          TextButton(
            key: const Key('ai-table-again'),
            onPressed: () => setState(() => _rows = null),
            child: const Text('Auftrag ändern'),
          ),
          if (_errors.isNotEmpty && !_repaired)
            TextButton(key: const Key('ai-table-repair'), onPressed: _repair, child: const Text('Fehler korrigieren lassen')),
          if (widget.insertLabel != null)
            TextButton(
              key: const Key('ai-table-here'),
              onPressed: () => Navigator.of(context).pop(AiTableChoice(rows, newSheet: false)),
              child: Text(widget.insertLabel!),
            ),
          FilledButton(
            key: const Key('ai-table-new'),
            onPressed: () => Navigator.of(context).pop(AiTableChoice(rows, newSheet: true)),
            child: const Text('Neues Blatt'),
          ),
        ],
      );
    }
    final configured = _configured(widget.complete != null);
    return AlertDialog(
      title: const Text('KI: Tabelle erstellen'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('ai-table-wish'),
                controller: _wish,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Was für eine Tabelle?',
                  hintText: 'z. B. „Haushaltsbuch fürs Jahr: Monate als Zeilen, Einnahmen, Ausgaben, Saldo, '
                      'Summenzeile“',
                ),
              ),
              if (widget.selection.trim().isNotEmpty)
                CheckboxListTile(
                  key: const Key('ai-table-use-selection'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _useSelection,
                  onChanged: (v) => setState(() => _useSelection = v ?? false),
                  title: const Text('Markierte Zellen als Grundlage mitsenden'),
                ),
              const SizedBox(height: 8),
              if (configured && widget.complete == null) AiTierPicker(area: AiArea.documents, onChanged: () => setState(() {})),
              Text(
                configured
                    ? 'Beim Senden verlässt dein Auftrag${_useSelection ? ' und die markierten Zellen' : ''} '
                          'das Gerät und geht an ${_who()}. Nichts wird automatisch gesendet. '
                          'Eingefügt wird erst nach deiner Bestätigung, vorhandene Zellen werden nie überschrieben.'
                    : 'Noch kein Schlüssel für ${_who(model: false)}. Eintragen unter Einstellungen → KI.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('ai-table-send'),
          onPressed: configured && _wish.text.trim().isNotEmpty ? _send : null,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}
