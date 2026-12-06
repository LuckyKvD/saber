import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Aufgabe per Sprache: zuhören, Text anzeigen, dann im Aufgaben-Editor prüfen und speichern.
/// Datum, Uhrzeit, Dringlichkeit und #Tags aus dem Gesprochenen werden dort automatisch erkannt.
/// Gibt `true` zurück, wenn eine Aufgabe angelegt wurde.
Future<bool> captureTaskByVoice(
  BuildContext context, {
  required List<DavCollection> lists,
  String? preferredListUrl,
}) async {
  final text = await showModalBottomSheet<String>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => const _VoiceSheet(),
  );
  if (text == null || text.trim().isEmpty || !context.mounted) return false;
  return showFullTaskEditor(context, lists: lists, preferredListUrl: preferredListUrl, initialText: text.trim());
}

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet();

  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  var _partial = '';
  String? _error;
  var _listening = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    if (_listening) Speech.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _listening = true;
      _error = null;
      _partial = '';
    });
    try {
      final t = await Speech.listen(onPartial: (p) {
        if (mounted) setState(() => _partial = p);
      });
      _listening = false;
      if (mounted) Navigator.of(context).pop(t);
    } catch (e) {
      _listening = false;
      if (mounted) {
        setState(() => _error = e is StateError ? e.message : '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_error == null ? Icons.mic : Icons.mic_off, size: 48, color: _error == null ? scheme.primary : scheme.error),
            const SizedBox(height: 12),
            Text(
              _error ?? (_partial.isEmpty ? 'Sprich deine Aufgabe …' : _partial),
              key: const Key('voice-task-text'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: _error == null ? null : scheme.error),
            ),
            if (_error == null && _partial.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('z. B. „Angebot schreiben bis Freitag 14 Uhr dringend“', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () {
                    if (_listening) Speech.cancel();
                    _listening = false;
                    Navigator.of(context).pop();
                  },
                  child: const Text('Abbrechen'),
                ),
                const SizedBox(width: 8),
                if (_error != null)
                  FilledButton(onPressed: _start, child: const Text('Nochmal'))
                else
                  FilledButton(onPressed: Speech.stop, child: const Text('Fertig')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
