import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/whisper_models.dart';

/// Einstellungen für die Spracherkennung beim Abschreiben von Sprachnotizen:
/// Android-Dienst oder Offline-Erkennung (Whisper, Modell wird einmalig auf Wunsch geladen).
class SpeechSettingsTile extends StatefulWidget {
  const SpeechSettingsTile({super.key});

  @override
  State<SpeechSettingsTile> createState() => _SpeechSettingsTileState();
}

class _SpeechSettingsTileState extends State<SpeechSettingsTile> {
  final _ready = <WhisperSize, bool>{};
  WhisperSize? _loading;
  double _progress = 0;
  var _cancel = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    for (final s in WhisperSize.values) {
      _ready[s] = await WhisperModels.pathIfReady(s) != null;
    }
    if (mounted) setState(() {});
  }

  Future<void> _download(WhisperSize s) async {
    setState(() {
      _loading = s;
      _progress = 0;
      _cancel = false;
      _error = null;
    });
    try {
      await WhisperModels.download(
        s,
        cancelled: () => _cancel,
        onProgress: (got, total) {
          if (mounted && total > 0) setState(() => _progress = got / total);
        },
      );
      stows.speechEngine.value = WhisperModels.engineOf(s);
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = null);
      await _refresh();
    }
  }

  Future<void> _delete(WhisperSize s) async {
    await WhisperModels.delete(s);
    if (stows.speechEngine.value == WhisperModels.engineOf(s)) stows.speechEngine.value = 'android';
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (!Speech.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: stows.speechEngine,
      builder: (context, _) {
        final engine = stows.speechEngine.value;
        return Column(
          children: [
            const SettingsSubtitle(subtitle: 'Spracherkennung'),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Womit Sprachnotizen abgeschrieben werden. Whisper läuft komplett auf dem Gerät: kein Google, '
                'keine Netzverbindung beim Abschreiben. Das Modell wird einmalig geladen (Quelle: Hugging Face, MIT-Lizenz).',
              ),
            ),
            RadioGroup<String>(
              groupValue: engine,
              onChanged: (v) {
                if (v != null) stows.speechEngine.value = v;
              },
              child: Column(
                children: [
                  const RadioListTile<String>(
                    key: Key('speech-engine-android'),
                    value: 'android',
                    title: Text('Android-Dienst'),
                    subtitle: Text('Systemspracherkennung; je nach Gerät mit Google, bei Aufnahmen nicht immer zuverlässig.'),
                  ),
                  for (final s in WhisperSize.values)
                    RadioListTile<String>(
                      key: Key('speech-engine-${s.name}'),
                      value: WhisperModels.engineOf(s),
                      enabled: _ready[s] == true,
                      title: Text(WhisperModels.label(s)),
                      subtitle: Text(_ready[s] == true ? 'Geladen' : 'Noch nicht geladen'),
                      secondary: _loading == s
                          ? SizedBox(
                              width: 96,
                              child: Row(
                                children: [
                                  Expanded(child: LinearProgressIndicator(value: _progress == 0 ? null : _progress)),
                                  IconButton(
                                    tooltip: 'Abbrechen',
                                    icon: const Icon(Icons.close),
                                    onPressed: () => setState(() => _cancel = true),
                                  ),
                                ],
                              ),
                            )
                          : (_ready[s] == true
                                ? IconButton(
                                    key: Key('whisper-delete-${s.name}'),
                                    tooltip: 'Modell löschen',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => unawaited(_delete(s)),
                                  )
                                : IconButton(
                                    key: Key('whisper-download-${s.name}'),
                                    tooltip: 'Modell laden',
                                    icon: const Icon(Icons.download),
                                    onPressed: _loading == null ? () => unawaited(_download(s)) : null,
                                  )),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        );
      },
    );
  }
}
