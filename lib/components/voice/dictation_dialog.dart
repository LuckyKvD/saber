import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/voice_notes.dart';

/// Diktat: Knopf „Aufnahme starten“, sprechen, „Stopp“ – dann wird automatisch abgeschrieben
/// (Wartefenster mit Fortschritt und Abbrechen). Gibt den erkannten Text zurück, `null` bei Abbruch.
/// Die Aufnahme startet nie von selbst und wird nicht als Sprachnotiz abgelegt.
Future<String?> dictateText(BuildContext context, {String title = 'Diktieren'}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: false,
    builder: (_) => _DictationDialog(title: title),
  );
}

enum _Phase { idle, recording, working, failed }

class _DictationDialog extends StatefulWidget {
  const _DictationDialog({required this.title});

  final String title;

  @override
  State<_DictationDialog> createState() => _DictationDialogState();
}

class _DictationDialogState extends State<_DictationDialog> {
  var _phase = _Phase.idle;
  var _elapsed = Duration.zero;
  Timer? _tick;
  String _progress = 'Aufnahme wird vorbereitet …';
  String? _message;
  var _cancelled = false;

  @override
  void dispose() {
    _tick?.cancel();
    if (VoiceNotes.isRecording) unawaited(VoiceNotes.cancelDictation());
    super.dispose();
  }

  String _mmss(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _start() async {
    final err = await VoiceNotes.startDictation();
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _phase = _Phase.failed;
        _message = err;
      });
      return;
    }
    setState(() {
      _phase = _Phase.recording;
      _elapsed = Duration.zero;
      _message = null;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });
  }

  Future<void> _stop() async {
    _tick?.cancel();
    setState(() {
      _phase = _Phase.working;
      _progress = 'Aufnahme wird vorbereitet …';
      _cancelled = false;
    });
    try {
      final text = await VoiceNotes.finishDictation(onProgress: (d, t) {
        if (mounted) setState(() => _progress = t == 100 ? '$d %' : 'Abschnitt ${d + 1} von $t');
      });
      if (!mounted) return;
      if (_cancelled) {
        Navigator.of(context).pop();
        return;
      }
      Navigator.of(context).pop(text.trim());
    } on StateError catch (e) {
      _fail(e.message);
    } on Object catch (e) {
      _fail('Abschreiben fehlgeschlagen: $e');
    }
  }

  void _fail(String m) {
    if (!mounted) return;
    if (_cancelled) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _phase = _Phase.failed;
      _message = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('dictation-dialog'),
      title: Text(_phase == _Phase.working ? 'Schreibe ab …' : widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: switch (_phase) {
          _Phase.idle => const Text('Tippe auf „Aufnahme starten“, sprich deinen Text und tippe auf „Stopp“. Danach wird er automatisch abgeschrieben.'),
          _Phase.recording => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.fiber_manual_record, color: cs.error),
              const SizedBox(width: 8),
              Text('Aufnahme läuft  ${_mmss(_elapsed)}', key: const Key('dictation-time')),
            ],
          ),
          _Phase.working => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              Text('Bitte warten. $_progress', key: const Key('dictation-progress')),
            ],
          ),
          _Phase.failed => Text(_message ?? 'Das hat nicht geklappt.', key: const Key('dictation-error')),
        },
      ),
      actions: switch (_phase) {
        _Phase.idle => [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton.icon(key: const Key('dictation-start'), onPressed: _start, icon: const Icon(Icons.mic), label: const Text('Aufnahme starten')),
        ],
        _Phase.recording => [
          TextButton(
            onPressed: () async {
              _tick?.cancel();
              await VoiceNotes.cancelDictation();
              if (mounted) Navigator.of(context).pop();
            },
            child: const Text('Verwerfen'),
          ),
          FilledButton.icon(
            key: const Key('dictation-stop'),
            style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
            onPressed: _stop,
            icon: const Icon(Icons.stop),
            label: const Text('Stopp'),
          ),
        ],
        _Phase.working => [
          TextButton(
            onPressed: () {
              _cancelled = true;
              unawaited(Speech.cancelTranscribe());
            },
            child: const Text('Abbrechen'),
          ),
        ],
        _Phase.failed => [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Schließen')),
          FilledButton(onPressed: () => setState(() => _phase = _Phase.idle), child: const Text('Noch einmal')),
        ],
      },
    );
  }
}
