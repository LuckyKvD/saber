import 'package:saber/components/ai_tier_picker.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_tasks.dart';

/// Nur für Tests: ersetzt den Netzaufruf der KI.
@visibleForTesting
Future<String> Function({required String system, required String user})? aiCompleteOverride;

/// Dialog für KI-Aufträge. Der Text verlässt das Gerät erst, wenn der Knopf
/// „Senden“ gedrückt wird. Gibt bei „Übernehmen“ den Ergebnistext zurück.
Future<String?> showAiDialog(
  BuildContext context, {
  required String text,
  required List<AiTask> tasks,
  required bool canApply,
  String wishLabel = 'Zusätzlicher Wunsch (optional)',
  AiArea area = AiArea.documents,
}) async {
  final r = await showAiTaskDialog(context, text: text, tasks: tasks, canApply: canApply, wishLabel: wishLabel, area: area);
  return r?.text;
}

/// Wie [showAiDialog], liefert aber auch den gewählten Auftrag. Bei Formel-Aufträgen
/// ([AiKind.formula]) zeigt der Dialog nur die Formel (mit Ergebnis-Vorschau über
/// [formulaPreview]) und übergibt beim „Einsetzen“ genau diese Formel; bei
/// [AiKind.cells] die Zellen. [applyLabel] beschriftet den Übernehmen-Knopf je Auftrag.
Future<AiOutcome?> showAiTaskDialog(
  BuildContext context, {
  required String text,
  required List<AiTask> tasks,
  required bool canApply,
  String wishLabel = 'Zusätzlicher Wunsch (optional)',
  String? initialTaskId,
  String Function(AiTask task)? applyLabel,
  String? Function(String formula)? formulaPreview,
  String? formulaContext,
  Future<String> Function({required String system, required String user})? complete,
  AiArea area = AiArea.documents,
}) {
  return showDialog<AiOutcome>(useRootNavigator: false, 
    context: context,
    barrierDismissible: false,
    builder: (_) => _AiDialog(
      text: text,
      tasks: tasks,
      canApply: canApply,
      wishLabel: wishLabel,
      initialTaskId: initialTaskId,
      applyLabel: applyLabel,
      formulaPreview: formulaPreview,
      formulaContext: formulaContext,
      complete: complete,
      area: area,
    ),
  );
}

class _AiDialog extends StatefulWidget {
  const _AiDialog({
    required this.text,
    required this.tasks,
    required this.canApply,
    required this.wishLabel,
    this.initialTaskId,
    this.applyLabel,
    this.formulaPreview,
    this.formulaContext,
    this.complete,
    this.area = AiArea.documents,
  });
  final String text;
  final List<AiTask> tasks;
  final bool canApply;
  final String wishLabel;
  final String? initialTaskId;
  final String Function(AiTask task)? applyLabel;
  final String? Function(String formula)? formulaPreview;
  final String? formulaContext;
  final Future<String> Function({required String system, required String user})? complete;
  final AiArea area;

  @override
  State<_AiDialog> createState() => _AiDialogState();
}

class _AiDialogState extends State<_AiDialog> {
  late AiTask _task = widget.tasks.firstWhere((t) => t.id == widget.initialTaskId, orElse: () => widget.tasks.first);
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
      final base = aiUserMessage(widget.text, wish: _wish.text);
      final ctx = widget.formulaContext;
      final user = _task.kind == AiKind.formula && ctx != null ? '$ctx\n\n$base' : base;
      final inject = widget.complete ?? aiCompleteOverride;
      final r = inject != null
          ? await inject(system: _task.instruction, user: user)
          : await AiClient.complete(system: _task.instruction, user: user, area: widget.area);
      if (!mounted) return;
      setState(() => _result = r);
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Anbietername; ohne geladene Einstellungen (Tests) ein Ersatztext.
  String _who({bool model = true}) {
    try {
      final p = AiClient.provider;
      return model ? '${p.label} (${p.modelOf(widget.area.tier)})' : p.label;
    } catch (_) {
      return 'dem KI-Anbieter';
    }
  }

  bool get _configured {
    if (widget.complete != null || aiCompleteOverride != null) return true;
    try {
      return AiClient.configured;
    } catch (_) {
      return false;
    }
  }

  Widget _formulaResult(BuildContext context, AiFormula f) {
    final t = Theme.of(context);
    final preview = widget.formulaPreview?.call(f.formula);
    final bad = preview != null && preview.startsWith('#');
    return SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: t.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
              child: SelectableText(contextMenuBuilder: federContextMenu, f.formula, key: const Key('ai-formula'), style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
            ),
            if (preview != null) ...[
              const SizedBox(height: 8),
              Text(
                bad ? 'Ergibt in deiner Tabelle einen Fehler: $preview' : 'Ergebnis in deiner Tabelle: $preview',
                key: const Key('ai-formula-preview'),
                style: TextStyle(color: bad ? t.colorScheme.error : null, fontWeight: FontWeight.bold),
              ),
            ],
            if (f.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(f.note, key: const Key('ai-formula-note')),
            ],
            const SizedBox(height: 8),
            Text('Die KI kann sich irren. Prüfe das Ergebnis.', style: t.textTheme.bodySmall),
          ],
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
    if (_result != null) {
      final formula = _task.kind == AiKind.formula ? AiFormula.parse(_result!) : null;
      final copyText = formula?.formula ?? _result!;
      final applyText = widget.applyLabel?.call(_task) ?? 'Übernehmen';
      return AlertDialog(
        title: Text(formula != null ? 'Formel der KI' : 'Vorschlag der KI'),
        content: formula != null
            ? _formulaResult(context, formula)
            : SizedBox(
                width: 520,
                child: SingleChildScrollView(child: SelectableText(contextMenuBuilder: federContextMenu, _result!, key: const Key('ai-result'))),
              ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verwerfen')),
          TextButton(
            key: const Key('ai-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: copyText));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(formula != null ? 'Formel kopiert.' : 'Kopiert.')),
                );
              }
            },
            child: Text(formula != null ? 'Formel kopieren' : 'Kopieren'),
          ),
          TextButton(onPressed: () => setState(() => _result = null), child: const Text('Anderer Auftrag')),
          if (widget.canApply && (_task.kind == AiKind.text || _task.kind == AiKind.cells || formula != null))
            FilledButton(
              key: const Key('ai-apply'),
              onPressed: () => Navigator.of(context).pop(AiOutcome(_task, copyText)),
              child: Text(applyText),
            ),
        ],
      );
    }
    final configured = _configured;
    return AlertDialog(
      title: const Text('KI'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final t in widget.tasks)
                RadioListTile<AiTask>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: t,
                  groupValue: _task,
                  title: Text(t.label),
                  onChanged: (v) => setState(() => _task = v!),
                ),
              TextField(contextMenuBuilder: federContextMenu, 
                controller: _wish,
                decoration: InputDecoration(labelText: widget.wishLabel, isDense: true),
                minLines: 1,
                maxLines: 3,
              ),
              const SizedBox(height: 8),
              if (configured && widget.complete == null && aiCompleteOverride == null) AiTierPicker(area: widget.area, onChanged: () => setState(() {})),
              const SizedBox(height: 8),
              Text(
                configured
                    ? 'Beim Senden verlässt der markierte Text (${widget.text.length} Zeichen) '
                          'das Gerät und geht an ${_who()}. Nichts wird automatisch gesendet.'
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
        FilledButton(onPressed: configured ? _send : null, child: const Text('Senden')),
      ],
    );
  }
}
