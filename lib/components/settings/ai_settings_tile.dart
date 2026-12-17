import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen für die KI-Funktion (Dokumente und Tabellen).
class AiSettingsTile extends StatelessWidget {
  const AiSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.aiProvider, stows.aiKeyMistral, stows.aiKeyClaude, stows.aiKeyGemini]),
      builder: (context, _) {
        final p = AiClient.provider;
        return ListTile(
          leading: const Icon(Icons.auto_awesome),
          title: const Text('KI (Korrigieren, Umschreiben)'),
          subtitle: Text(
            AiClient.configured
                ? '${p.label}, Modell ${p.model}. Text wird nur auf Knopfdruck gesendet.'
                : 'Nicht eingerichtet. Antippen, um einen Anbieter und Schlüssel einzutragen.',
          ),
          onTap: () => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _AiSettingsDialog()),
        );
      },
    );
  }
}

class _AiSettingsDialog extends StatefulWidget {
  const _AiSettingsDialog();
  @override
  State<_AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<_AiSettingsDialog> {
  late AiProvider _p = AiClient.provider;
  final _key = TextEditingController();
  final _model = TextEditingController();
  bool _show = false;
  bool _testing = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _key.text = _p.key;
    _model.text = _p.model;
    _status = null;
  }

  void _save() {
    _p.key = _key.text.trim();
    final m = _model.text.trim();
    if (m.isNotEmpty) _p.model = m;
    stows.aiProvider.value = _p.id;
  }

  Future<void> _test() async {
    _save();
    setState(() {
      _testing = true;
      _status = null;
    });
    try {
      final r = await AiClient.complete(
        system: 'Antworte nur mit dem Wort OK.',
        user: 'Test',
        maxTokens: 16,
        use: _p,
      );
      if (mounted) setState(() => _status = 'Verbindung steht (Antwort: $r).');
    } on AiException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('KI-Anbieter'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final p in AiProvider.values)
                RadioListTile<AiProvider>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: p,
                  groupValue: _p,
                  title: Text(p.label),
                  onChanged: (v) => setState(() {
                    _save();
                    _p = v!;
                    _load();
                  }),
                ),
              TextField(contextMenuBuilder: federContextMenu, 
                controller: _key,
                obscureText: !_show,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'API-Schlüssel ${_p.label}',
                  helperText: 'Erzeugen: ${_p.keyUrl}',
                  suffixIcon: IconButton(
                    icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  final d = await Clipboard.getData(Clipboard.kTextPlain);
                  if (d?.text != null) setState(() => _key.text = d!.text!.trim());
                },
                icon: const Icon(Icons.paste, size: 18),
                label: const Text('Aus Zwischenablage einfügen'),
              ),
              TextField(contextMenuBuilder: federContextMenu, 
                controller: _model,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Modell',
                  helperText: 'Kleines, günstiges Modell als Vorgabe; bei Bedarf ändern.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Der Schlüssel liegt verschlüsselt im Android-Keystore dieses Geräts und wird nicht '
                'mit Nextcloud abgeglichen. Beim Benutzen verlässt der markierte Text das Gerät und '
                'geht an den Anbieter. Guthaben vorher aufladen (Prepaid): ist es leer, stoppt der Dienst. '
                'Kostenlose Tarife einiger Anbieter dürfen Eingaben zum Training nutzen.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(_status!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _testing || _key.text.trim().isEmpty ? null : _test,
          child: Text(_testing ? 'Teste …' : 'Testen'),
        ),
        FilledButton(
          onPressed: () {
            _save();
            Navigator.of(context).pop();
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
