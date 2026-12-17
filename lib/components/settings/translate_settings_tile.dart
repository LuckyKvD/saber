import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/browser/link_router.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/translate/translator.dart';

/// Einstellungen für Übersetzung (DeepL, sonst KI) und Link-Verhalten.
class TranslateSettingsTile extends StatelessWidget {
  const TranslateSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.deeplKey, stows.translateAuto]),
      builder: (context, _) {
        return ListTile(
          leading: const Icon(Icons.translate),
          title: const Text('Übersetzer (DeepL)'),
          subtitle: Text(
            Translator.deeplConfigured
                ? 'DeepL aktiv. Text wird nur auf Knopfdruck${stows.translateAuto.value ? ' bzw. automatisch bei fremdsprachigen Mails' : ''} gesendet.'
                : Translator.available
                    ? 'Kein DeepL-Schlüssel – Übersetzung läuft über die KI.'
                    : 'Nicht eingerichtet. Antippen, um einen DeepL-Schlüssel einzutragen.',
          ),
          onTap: () => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _TranslateDialog()),
        );
      },
    );
  }
}

/// Schalter: Links im Feder-Browser oder extern öffnen.
class LinkBrowserTile extends StatelessWidget {
  const LinkBrowserTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: stows.linksInFeder,
      builder: (context, _) => SwitchListTile(
        secondary: const Icon(Icons.public),
        title: const Text('Links im Feder-Browser öffnen'),
        subtitle: Text(
          stows.linksInFeder.value
              ? 'News, Mails und Lesezeichen öffnen in Feder.'
              : 'Links öffnen im externen Browser.',
        ),
        value: stows.linksInFeder.value,
        onChanged: (v) => stows.linksInFeder.value = v,
      ),
    );
  }
}

class _TranslateDialog extends StatefulWidget {
  const _TranslateDialog();
  @override
  State<_TranslateDialog> createState() => _TranslateDialogState();
}

class _TranslateDialogState extends State<_TranslateDialog> {
  final _key = TextEditingController(text: stows.deeplKey.value);
  bool _show = false;
  bool _testing = false;
  String? _status;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = null;
    });
    try {
      final r = await Translator.translate('Hello world', deeplKeyOverride: _key.text.trim());
      if (mounted) setState(() => _status = 'Verbindung steht („Hello world“ → „$r“).');
    } on TranslateException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Übersetzer'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ein Translator-Pro-Abo enthält nicht automatisch einen API-Schlüssel. '
                'Den gibt es im DeepL-Konto unter „API-Schlüssel“ (Tarif „DeepL API“, '
                'der Free-Tarif endet auf :fx). Ohne Schlüssel übersetzt die KI.',
              ),
              const SizedBox(height: 12),
              TextField(contextMenuBuilder: federContextMenu, 
                controller: _key,
                obscureText: !_show,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'DeepL-API-Schlüssel',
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
              DropdownButtonFormField<String>(
                initialValue: Translator.target,
                decoration: const InputDecoration(labelText: 'Übersetzen nach'),
                items: [
                  for (final e in Translator.languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  if (v != null) stows.translateTarget.value = v;
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fremdsprachige Mails automatisch übersetzen'),
                subtitle: const Text('Aus Datenschutzgründen standardmäßig aus: der Mailtext geht beim Öffnen an den Übersetzer.'),
                value: stows.translateAuto.value,
                onChanged: (v) => setState(() => stows.translateAuto.value = v),
              ),
              if (_status != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_status!)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _testing ? null : _test, child: Text(_testing ? 'Teste …' : 'Testen')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            stows.deeplKey.value = _key.text.trim();
            Navigator.pop(context);
          },
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

/// Wahl der Suchmaschine für die Adressleiste des Feder-Browsers.
Future<void> chooseSearchEngine(BuildContext context) async {
  final r = await showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Suchmaschine'),
      children: [
        for (final e in BrowserInput.engines.entries)
          ListTile(
            title: Text(e.value.$1),
            trailing: stows.searchEngine.value == e.key ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, e.key),
          ),
      ],
    ),
  );
  if (r != null) stows.searchEngine.value = r;
}

class SearchEngineTile extends StatelessWidget {
  const SearchEngineTile({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stows.searchEngine,
    builder: (context, _) => ListTile(
      leading: const Icon(Icons.search),
      title: const Text('Suchmaschine im Browser'),
      subtitle: Text((BrowserInput.engines[stows.searchEngine.value] ?? BrowserInput.engines['duckduckgo']!).$1),
      onTap: () => chooseSearchEngine(context),
    ),
  );
}
