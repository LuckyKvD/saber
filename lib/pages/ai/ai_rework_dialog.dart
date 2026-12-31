import 'package:saber/components/ai_tier_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_rework.dart';
import 'package:saber/data/sheet/sheet_model.dart';

typedef AiComplete = Future<String> Function({required String system, required String user});

String _who() {
  try {
    final p = AiClient.provider;
    return '${p.label} (${p.modelOf(AiArea.documents.tier)})';
  } catch (_) {
    return 'dem KI-Anbieter';
  }
}

bool _configured(bool injected) {
  if (injected) return true;
  try {
    return AiClient.configured;
  } catch (_) {
    return false;
  }
}

String _short(String t, [int max = 140]) {
  final s = t.replaceAll('\uFFFC', '').trim();
  return s.length <= max ? s : '${s.substring(0, max)} …';
}

/// Schnellwahl für den Auftrag; füllt das Textfeld.
class _Presets extends StatelessWidget {
  const _Presets({required this.items, required this.onPick});
  final List<String> items;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final p in items) ActionChip(label: Text(p), onPressed: () => onPick(p)),
    ],
  );
}

// ------------------------------------------------------------------ Dokument

/// Dialog „KI überarbeitet das Dokument“. Liefert die bestätigten Änderungen (oder null).
Future<DocEdits?> showAiReworkDocDialog(
  BuildContext context, {
  required List<String> paragraphs,
  AiComplete? complete,
}) {
  return showDialog<DocEdits>(
    useRootNavigator: false,
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReworkDocDialog(paragraphs: paragraphs, complete: complete),
  );
}

class _ReworkDocDialog extends StatefulWidget {
  const _ReworkDocDialog({required this.paragraphs, this.complete});
  final List<String> paragraphs;
  final AiComplete? complete;

  @override
  State<_ReworkDocDialog> createState() => _ReworkDocDialogState();
}

class _ReworkDocDialogState extends State<_ReworkDocDialog> {
  final _wish = TextEditingController();
  bool _busy = false;
  String? _error;
  DocEdits? _edits;

  static const _presets = [
    'Rechtschreibung und Grammatik korrigieren',
    'Verständlicher und flüssiger formulieren',
    'Auf das Wesentliche kürzen',
    'Förmlicher und höflicher',
    'Besser gliedern, passende Zwischenüberschriften ergänzen',
  ];

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final paras = widget.paragraphs;
    if (AiRework.docChars(paras) > AiRework.maxDocChars) {
      setState(() => _error = 'Das Dokument ist zu lang für einen Durchgang (über ${AiRework.maxDocChars ~/ 1000} 000 Zeichen). '
          'Markiere einen Abschnitt und bearbeite ihn mit der KI.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = AiRework.docRequest(paras, _wish.text);
      final r = widget.complete != null
          ? await widget.complete!(system: AiRework.docSystem, user: user)
          : await AiClient.complete(system: AiRework.docSystem, user: user, maxTokens: 8000);
      if (!mounted) return;
      final e = AiRework.parseDoc(r, paras);
      setState(() {
        if (e.isEmpty) {
          _error = 'Die KI hat nichts geändert. Formuliere den Auftrag genauer.';
        } else {
          _edits = e;
        }
      });
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_busy) {
      return const AlertDialog(
        title: Text('Warte auf die KI …'),
        content: SizedBox(height: 56, child: Center(child: CircularProgressIndicator())),
      );
    }
    final e = _edits;
    if (e != null) {
      final paras = widget.paragraphs;
      final idx = <int>{...e.replace.keys, ...e.delete, ...e.insertAfter.keys}.toList()..sort();
      return AlertDialog(
        title: const Text('Vorschlag der KI'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${e.replace.length} Absätze geändert, ${e.delete.length} entfernt, '
                  '${e.insertAfter.values.fold<int>(0, (a, b) => a + b.length)} neu.',
                  key: const Key('ai-doc-count'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final i in idx.take(12)) ...[
                  Text('Absatz ${i + 1}', style: theme.textTheme.labelMedium),
                  if (e.delete.contains(i))
                    Text('Entfernt: ${_short(paras[i])}', style: TextStyle(color: theme.colorScheme.error))
                  else if (e.replace.containsKey(i)) ...[
                    Text(_short(paras[i]), style: TextStyle(color: theme.hintColor, decoration: TextDecoration.lineThrough)),
                    Text(_short(e.replace[i]!)),
                  ],
                  for (final t in e.insertAfter[i] ?? const <String>[]) Text('Neu: ${_short(t)}'),
                  const SizedBox(height: 8),
                ],
                if (idx.length > 12) Text('… und ${idx.length - 12} weitere Absätze'),
                const SizedBox(height: 4),
                Text(
                  'Zeichenformate (fett, kursiv) in geänderten Absätzen gehen verloren, Überschriften, Listen, '
                  'Bilder und Tabellen bleiben. Rückgängig geht in einem Schritt.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verwerfen')),
          TextButton(key: const Key('ai-doc-again'), onPressed: () => setState(() => _edits = null), child: const Text('Auftrag ändern')),
          FilledButton(key: const Key('ai-doc-apply'), onPressed: () => Navigator.of(context).pop(e), child: const Text('Übernehmen')),
        ],
      );
    }
    final configured = _configured(widget.complete != null);
    return AlertDialog(
      title: const Text('KI: Dokument überarbeiten'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Presets(items: _presets, onPick: (p) => setState(() => _wish.text = p)),
              const SizedBox(height: 12),
              TextField(
                contextMenuBuilder: federContextMenu,
                key: const Key('ai-doc-wish'),
                controller: _wish,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Was soll überarbeitet werden?'),
              ),
              const SizedBox(height: 8),
              if (configured && widget.complete == null) AiTierPicker(area: AiArea.documents, onChanged: () => setState(() {})),
              Text(
                configured
                    ? 'Beim Senden verlässt der gesamte Text des Dokuments das Gerät und geht an ${_who()}. '
                          'Nichts wird automatisch gesendet, übernommen wird erst nach deiner Bestätigung.'
                    : 'Noch kein Schlüssel hinterlegt. Eintragen unter Einstellungen → KI.',
                style: theme.textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('ai-doc-send'),
          onPressed: configured && _wish.text.trim().isNotEmpty ? _send : null,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- Tabelle

/// Ergebnis: neue Zeilen und ob sie die Auswahl ersetzen oder in ein neues Blatt gehen.
class AiReworkSheetChoice {
  const AiReworkSheetChoice(this.rows, {required this.replace});
  final List<List<String>> rows;
  final bool replace;
}

/// Dialog „KI arbeitet die Tabelle um“. Rechnet das Ergebnis in einer Kopie der Arbeitsmappe,
/// zeigt die geänderten Zellen und meldet neue Formelfehler.
Future<AiReworkSheetChoice?> showAiReworkSheetDialog(
  BuildContext context, {
  required String workbookJson,
  required int sheetIndex,
  required int col,
  required int row,
  required List<List<String>> rows,
  required bool wholeSheet,
  bool canReplace = true,
  AiComplete? complete,
}) {
  return showDialog<AiReworkSheetChoice>(
    useRootNavigator: false,
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReworkSheetDialog(
      workbookJson: workbookJson,
      si: sheetIndex,
      col: col,
      row: row,
      rows: rows,
      wholeSheet: wholeSheet,
      canReplace: canReplace,
      complete: complete,
    ),
  );
}

class _ReworkSheetDialog extends StatefulWidget {
  const _ReworkSheetDialog({
    required this.workbookJson,
    required this.si,
    required this.col,
    required this.row,
    required this.rows,
    required this.wholeSheet,
    required this.canReplace,
    this.complete,
  });
  final String workbookJson;
  final int si, col, row;
  final List<List<String>> rows;
  final bool wholeSheet, canReplace;
  final AiComplete? complete;

  @override
  State<_ReworkSheetDialog> createState() => _ReworkSheetDialogState();
}

class _ReworkSheetDialogState extends State<_ReworkSheetDialog> {
  final _wish = TextEditingController();
  bool _busy = false, _repaired = false;
  String? _error;
  List<List<String>>? _result;
  List<CellChange> _changes = const [];
  List<String> _errors = const [];
  Workbook? _calc;

  static const _presets = [
    'Alle berechenbaren Werte als Formeln statt fester Zahlen',
    'Summenzeile und Summenspalte ergänzen',
    'Nach der ersten Spalte sortieren',
    'Texte korrigieren und einheitlich schreiben',
    'Übersichtlicher aufbauen, Kopfzeile ergänzen',
  ];

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  late final String _sheetName = Workbook.fromJsonString(widget.workbookJson).sheets[widget.si].name;

  void _evaluate(List<List<String>> rows) {
    final wb = Workbook.fromJsonString(widget.workbookJson);
    wb.sheets[widget.si].protected = false;
    final h = widget.rows.length;
    final w = h == 0 ? 0 : widget.rows.first.length;
    final changes = AiRework.apply(wb, widget.si, widget.col, widget.row, h, w, rows);
    _calc = wb;
    _changes = changes;
    _errors = AiRework.newErrors(wb, widget.si, changes);
    _result = rows;
  }

  Future<void> _run(String system, String user, {bool repair = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = widget.complete != null
          ? await widget.complete!(system: system, user: user)
          : await AiClient.complete(system: system, user: user, maxTokens: 8000);
      if (!mounted) return;
      final rows = AiRework.parseSheet(r);
      setState(() {
        if (rows == null) {
          _error = 'Die KI hat keine Tabelle geliefert. Formuliere den Auftrag genauer.';
        } else {
          _evaluate(rows);
          _repaired = repair;
          if (_changes.isEmpty) {
            _result = null;
            _error = 'Die KI hat nichts geändert.';
          }
        }
      });
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(
    AiRework.sheetSystem,
    AiRework.sheetRequest(_wish.text, sheetName: _sheetName, col: widget.col, row: widget.row, rows: widget.rows),
  );

  Future<void> _repair() => _run(
    AiRework.sheetRepairSystem,
    'Tabelle:\n${AiRework.tsv(_result!)}\n\nFehlerhafte Formeln:\n${_errors.join('\n')}',
    repair: true,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_busy) {
      return const AlertDialog(
        title: Text('Warte auf die KI …'),
        content: SizedBox(height: 56, child: Center(child: CircularProgressIndicator())),
      );
    }
    final rows = _result;
    if (rows != null) {
      final calc = _calc!;
      return AlertDialog(
        title: const Text('Vorschlag der KI'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_changes.length} Zelle${_changes.length == 1 ? '' : 'n'} ändern sich '
                  '(neu ${rows.length} Zeilen × ${rows.first.length} Spalten).',
                  key: const Key('ai-sheet-count'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final c in _changes.take(14))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${c.name}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                          if (c.before.isNotEmpty)
                            TextSpan(
                              text: '${_short(c.before, 60)}  ',
                              style: TextStyle(color: theme.hintColor, decoration: TextDecoration.lineThrough),
                            ),
                          TextSpan(text: c.after.isEmpty ? '(leer)' : _short(c.after, 80)),
                          if (c.after.startsWith('='))
                            TextSpan(text: '  → ${calc.displayAt(widget.si, c.col, c.row)}', style: TextStyle(color: theme.hintColor)),
                        ],
                      ),
                    ),
                  ),
                if (_changes.length > 14) Text('… und ${_changes.length - 14} weitere Zellen'),
                const SizedBox(height: 8),
                if (_errors.isEmpty)
                  Text('Alle neuen Formeln lassen sich in Feder berechnen. Prüfe trotzdem die Ergebnisse.',
                      key: const Key('ai-sheet-ok'), style: theme.textTheme.bodySmall)
                else ...[
                  Text(
                    '${_errors.length} Formel${_errors.length == 1 ? '' : 'n'} ergeben einen Fehler:',
                    key: const Key('ai-sheet-errors'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  for (final e in _errors.take(8)) Text(e, style: theme.textTheme.bodySmall),
                  if (_repaired)
                    Text('Auch nach der Korrektur bleiben Fehler. Du kannst die Formeln nach dem Übernehmen von Hand ändern.',
                        style: theme.textTheme.bodySmall),
                ],
                const SizedBox(height: 4),
                Text(
                  'Formate (Farben, Zahlenformate) bleiben an den Zellen; Spalten- und Zeilenbreiten ändern sich nicht. '
                  'Verweise aus anderen Blättern auf dieses Blatt werden nicht angepasst. '
                  '„Als neues Blatt“ lässt dein Blatt unberührt.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verwerfen')),
          TextButton(key: const Key('ai-sheet-again'), onPressed: () => setState(() => _result = null), child: const Text('Auftrag ändern')),
          if (_errors.isNotEmpty && !_repaired)
            TextButton(key: const Key('ai-sheet-repair'), onPressed: _repair, child: const Text('Fehler korrigieren lassen')),
          TextButton(
            key: const Key('ai-sheet-new'),
            onPressed: () => Navigator.of(context).pop(AiReworkSheetChoice(rows, replace: false)),
            child: const Text('Als neues Blatt'),
          ),
          if (widget.canReplace)
            FilledButton(
              key: const Key('ai-sheet-replace'),
              onPressed: () => Navigator.of(context).pop(AiReworkSheetChoice(rows, replace: true)),
              child: Text(widget.wholeSheet ? 'Blatt ersetzen' : 'Auswahl ersetzen'),
            ),
        ],
      );
    }
    final configured = _configured(widget.complete != null);
    final h = widget.rows.length, w = h == 0 ? 0 : widget.rows.first.length;
    return AlertDialog(
      title: const Text('KI: Tabelle umarbeiten'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.wholeSheet ? 'Bearbeitet wird das ganze Blatt ($h × $w Zellen).' : 'Bearbeitet wird die Auswahl ($h × $w Zellen).',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _Presets(items: _presets, onPick: (p) => setState(() => _wish.text = p)),
              const SizedBox(height: 12),
              TextField(
                contextMenuBuilder: federContextMenu,
                key: const Key('ai-sheet-wish'),
                controller: _wish,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Wie soll die Tabelle umgearbeitet werden?'),
              ),
              const SizedBox(height: 8),
              if (configured && widget.complete == null) AiTierPicker(area: AiArea.documents, onChanged: () => setState(() {})),
              Text(
                configured
                    ? 'Beim Senden verlässt der Inhalt dieser Zellen (Werte und Formeln) das Gerät und geht an ${_who()}. '
                          'Nichts wird automatisch gesendet, übernommen wird erst nach deiner Bestätigung.'
                    : 'Noch kein Schlüssel hinterlegt. Eintragen unter Einstellungen → KI.',
                style: theme.textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('ai-sheet-send'),
          onPressed: configured && _wish.text.trim().isNotEmpty ? _send : null,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}
