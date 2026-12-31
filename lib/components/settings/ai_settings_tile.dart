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
        final keys = ListTile(
          leading: const Icon(Icons.auto_awesome),
          title: const Text('KI (Korrigieren, Umschreiben)'),
          subtitle: Text(
            AiClient.configured
                ? '${p.label}. Text wird nur auf Knopfdruck gesendet.'
                : 'Nicht eingerichtet. Antippen, um einen Anbieter und Schlüssel einzutragen.',
          ),
          onTap: () => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _AiSettingsDialog()),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            keys,
            ListTile(
              key: const Key('settings-ai-behaviour'),
              leading: const Icon(Icons.tune),
              title: const Text('KI: Anweisungen und Modell je Aufgabe'),
              subtitle: const Text('Was die KI immer beachten soll (z. B. dein Schreibstil) und welche Stufe wofür gilt.'),
              onTap: () => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const AiBehaviourDialog()),
            ),
          ],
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
  final _small = TextEditingController();
  final _medium = TextEditingController();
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
    _small.text = _p.modelOf(AiTier.small);
    _medium.text = _p.modelOf(AiTier.medium);
    _status = null;
  }

  void _save() {
    _p.key = _key.text.trim();
    final m = _model.text.trim();
    if (m.isNotEmpty) _p.model = m;
    if (_small.text.trim().isNotEmpty) _p.setModelOf(AiTier.small, _small.text.trim());
    if (_medium.text.trim().isNotEmpty) _p.setModelOf(AiTier.medium, _medium.text.trim());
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
        plain: true,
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
    _small.dispose();
    _medium.dispose();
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
              for (final (c, label, help) in [
                (_small, 'Modell klein', 'Günstig und schnell'),
                (_medium, 'Modell mittel', 'Ausgewogen'),
                (_model, 'Modell groß', 'Am gründlichsten, am teuersten'),
              ])
                TextField(
                  contextMenuBuilder: federContextMenu,
                  controller: c,
                  autocorrect: false,
                  decoration: InputDecoration(labelText: label, helperText: help),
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

/// Eigene Anweisungen für alle KI-Funktionen und die Modellstufe je Aufgabe.
class AiBehaviourDialog extends StatefulWidget {
  const AiBehaviourDialog({super.key});
  @override
  State<AiBehaviourDialog> createState() => _AiBehaviourDialogState();
}

class _AiBehaviourDialogState extends State<AiBehaviourDialog> {
  late final _text = TextEditingController(text: stows.aiInstructions.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AiClient.provider;
    return AlertDialog(
      title: const Text('KI: Anweisungen und Modelle'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('ai-instructions'),
                contextMenuBuilder: federContextMenu,
                controller: _text,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(
                  labelText: 'Das soll die KI immer beachten',
                  hintText: 'z. B. Duze mich. Keine Floskeln. So schreibe ich Mails: …',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Der Text geht mit jeder KI-Anfrage an den Anbieter. Schreib deshalb nichts Vertrauliches hinein.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final a in AiArea.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(a.label)),
                      DropdownButton<AiTier>(
                        key: Key('ai-area-${a.name}'),
                        value: a.tier,
                        items: [for (final t in AiTier.values) DropdownMenuItem(value: t, child: Text(p.tierName(t)))],
                        onChanged: (t) => setState(() => a.tier = t!),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('ai-behaviour-save'),
          onPressed: () {
            stows.aiInstructions.value = _text.text.trim();
            Navigator.pop(context);
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
