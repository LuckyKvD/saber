import 'package:saber/components/ai_tier_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/prefs.dart';

/// Schnelle Frage an die eingerichtete KI (schwebendes Fenster „KI“). Gesendet wird nur auf Knopfdruck,
/// gespeichert wird nichts: Mit dem Schließen des Fensters ist der Verlauf weg.
class AiAskPage extends StatefulWidget {
  const AiAskPage({super.key, this.ask});

  /// Für Tests: ersetzt die Anfrage beim Anbieter.
  final Future<String> Function(AiProvider provider, String user)? ask;

  static const system =
      'Beantworte die Frage kurz und direkt in der Sprache der Frage, als reinen Text ohne Markdown. '
      'Du hast keinen Internetzugriff: Sag es, wenn die Antwort veraltet sein kann oder du etwas nicht sicher weißt.';

  /// So viele frühere Fragen samt Antwort gehen als Zusammenhang mit.
  static const context_ = 3;

  static String withHistory(List<({String q, String a})> turns, String question) {
    if (turns.isEmpty) return question;
    final last = turns.length > context_ ? turns.sublist(turns.length - context_) : turns;
    return 'Bisheriger Verlauf:\n${last.map((t) => 'Frage: ${t.q}\nAntwort: ${t.a}').join('\n\n')}\n\nNeue Frage: $question';
  }

  @override
  State<AiAskPage> createState() => _AiAskPageState();
}

class _AiAskPageState extends State<AiAskPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <({String q, String a, String who})>[];
  var _busy = false;
  String? _error;

  AiProvider get _provider {
    final chosen = stows.aiAskProvider.value;
    final p = chosen.isEmpty ? AiClient.provider : AiProvider.byId(chosen);
    if (p.key.trim().isNotEmpty) return p;
    return AiProvider.values.firstWhere((x) => x.key.trim().isNotEmpty, orElse: () => p);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final q = _input.text.trim();
    if (q.isEmpty || _busy) return;
    final p = _provider;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = AiAskPage.withHistory([for (final t in _turns) (q: t.q, a: t.a)], q);
      final a = await (widget.ask?.call(p, user) ?? AiClient.complete(system: AiAskPage.system, user: user, maxTokens: 2048, use: p, area: AiArea.ask));
      if (!mounted) return;
      setState(() {
        _turns.add((q: q, a: a, who: p.label));
        _input.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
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
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([stows.aiTiers, stows.aiAskProvider, stows.aiProvider, stows.aiKeyMistral, stows.aiKeyClaude, stows.aiKeyGemini]),
        builder: (context, _) {
          final p = _provider;
          final ready = p.key.trim().isNotEmpty;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButton<AiProvider>(
                        key: const Key('ai-ask-provider'),
                        isExpanded: true,
                        value: p,
                        onChanged: (v) => stows.aiAskProvider.value = v!.id,
                        items: [
                          for (final x in AiProvider.values)
                            DropdownMenuItem(
                              value: x,
                              enabled: x.key.trim().isNotEmpty,
                              child: Text(x.key.trim().isEmpty ? '${x.label} (kein Schlüssel)' : '${x.label} · ${x.modelOf(AiArea.ask.tier)}', overflow: TextOverflow.ellipsis),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('ai-ask-clear'),
                      tooltip: 'Neu anfangen',
                      icon: const Icon(Icons.delete_sweep_outlined),
                      onPressed: _turns.isEmpty
                          ? null
                          : () => setState(() {
                              _turns.clear();
                              _error = null;
                            }),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: AiTierPicker(area: AiArea.ask, provider: p),
              ),
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (!ready) const Text('Noch keine KI eingerichtet (Einstellungen → KI).'),
                    for (final t in _turns) ...[
                      Text(t.q, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      SelectableText(t.a, contextMenuBuilder: federContextMenu),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Kopieren'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: t.a));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Antwort kopiert.'), duration: Duration(seconds: 2)));
                            }
                          },
                        ),
                      ),
                    ],
                    if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ),
              ),
              if (_busy) const LinearProgressIndicator(minHeight: 3),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 40, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        contextMenuBuilder: federContextMenu,
                        key: const Key('ai-ask-input'),
                        controller: _input,
                        autofocus: true,
                        enabled: ready,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(hintText: 'Kurze Frage'),
                      ),
                    ),
                    IconButton(key: const Key('ai-ask-send'), tooltip: 'Fragen', icon: const Icon(Icons.send), onPressed: ready && !_busy ? _send : null),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
