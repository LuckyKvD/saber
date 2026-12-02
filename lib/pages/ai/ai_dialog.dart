import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_tasks.dart';

/// Dialog für KI-Aufträge. Der Text verlässt das Gerät erst, wenn der Knopf
/// „Senden“ gedrückt wird. Gibt bei „Übernehmen“ den Ergebnistext zurück.
Future<String?> showAiDialog(
  BuildContext context, {
  required String text,
  required List<AiTask> tasks,
  required bool canApply,
  String wishLabel = 'Zusätzlicher Wunsch (optional)',
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AiDialog(text: text, tasks: tasks, canApply: canApply, wishLabel: wishLabel),
  );
}

class _AiDialog extends StatefulWidget {
  const _AiDialog({required this.text, required this.tasks, required this.canApply, required this.wishLabel});
  final String text;
  final List<AiTask> tasks;
  final bool canApply;
  final String wishLabel;

  @override
  State<_AiDialog> createState() => _AiDialogState();
}

class _AiDialogState extends State<_AiDialog> {
  late AiTask _task = widget.tasks.first;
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
      final r = await AiClient.complete(
        system: _task.instruction,
        user: aiUserMessage(widget.text, wish: _wish.text),
      );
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
    final p = AiClient.provider;
    if (_busy) {
      return AlertDialog(
        title: Text('Warte auf ${p.label} …'),
        content: const SizedBox(height: 56, child: Center(child: CircularProgressIndicator())),
      );
    }
    if (_result != null) {
      return AlertDialog(
        title: const Text('Vorschlag der KI'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(child: SelectableText(_result!)),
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
          TextButton(onPressed: () => setState(() => _result = null), child: const Text('Anderer Auftrag')),
          if (widget.canApply)
            FilledButton(onPressed: () => Navigator.of(context).pop(_result), child: const Text('Übernehmen')),
        ],
      );
    }
    final configured = AiClient.configured;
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
              TextField(
                controller: _wish,
                decoration: InputDecoration(labelText: widget.wishLabel, isDense: true),
                minLines: 1,
                maxLines: 3,
              ),
              const SizedBox(height: 12),
              Text(
                configured
                    ? 'Beim Senden verlässt der markierte Text (${widget.text.length} Zeichen) '
                          'das Gerät und geht an ${p.label} (${p.model}). Nichts wird automatisch gesendet.'
                    : 'Noch kein Schlüssel für ${p.label}. Eintragen unter Einstellungen → KI.',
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
