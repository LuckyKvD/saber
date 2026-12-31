import 'package:saber/components/ai_tier_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';

const healthAskSystem =
    '${HealthFindings.plainLanguage}'
    'Du beantwortest Fragen zu einem Gesundheitsbericht und sprichst die Person mit „du“ an. Antworte auf Deutsch, klar und höchstens 200 Wörter. '
    'Stütze dich auf den Bericht; ergänze allgemeines medizinisches Wissen nur als solches gekennzeichnet. Steht etwas nicht im Bericht, sag das. '
    'Stelle keine Diagnose, ändere keine Medikamente, erfinde nichts und nenne, wann man damit in die Praxis oder den Notruf wählen sollte.';

/// Fragen zu einem Bericht. Der Verlauf lebt nur, solange das Fenster offen ist.
Future<void> showHealthAsk(
  BuildContext context,
  String title,
  Future<String> Function() report, {
  String system = healthAskSystem,
  String? hint,
  String? info,
  Future<void> Function(String text)? onSent,
}) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (_) => HealthAskDialog(title: title, report: report, system: system, hint: hint, info: info, onSent: onSent),
);

Widget healthAskButton(BuildContext context, Future<String> Function() report) => TextButton.icon(
  key: const Key('report-question'),
  icon: const Icon(Icons.question_answer_outlined),
  label: const Text('Fragen'),
  onPressed: () => showHealthAsk(context, 'Fragen zum Bericht', report),
);

class HealthAskDialog extends StatefulWidget {
  const HealthAskDialog({super.key, required this.title, required this.report, this.system = healthAskSystem, this.hint, this.info, this.onSent});
  final String title;
  final Future<String> Function() report;
  final String system;
  final String? hint, info;
  final Future<void> Function(String text)? onSent;

  @override
  State<HealthAskDialog> createState() => _HealthAskDialogState();
}

class _HealthAskDialogState extends State<HealthAskDialog> {
  final _input = TextEditingController();
  final _turns = <(String, String)>[];
  String? _report, _error;
  var _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final question = _input.text.trim();
    if (question.isEmpty || _busy) return;
    // Zuerst merken: der Hinweis bleibt auch dann, wenn die KI nicht antwortet.
    await widget.onSent?.call(question);
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? answer, error;
    try {
      _report ??= await widget.report();
      answer = (await HealthCoach.ask(
        widget.system,
        [
          'Bericht:',
          _report!,
          for (final (q, a) in _turns) ...['Frühere Frage: $q', 'Deine Antwort: $a'],
          'Frage: $question',
        ].join('\n'),
      )).trim();
    } on AiException catch (e) {
      error = e.toString();
    } on Object {
      error = 'Die Frage konnte nicht beantwortet werden.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (answer != null) {
        _turns.add((question, answer));
        _input.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        reverse: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.info ?? (AiClient.configured ? 'Jede Frage schickt den Bericht an ${AiClient.provider.label}. Gespeichert wird nichts.' : 'Dafür fehlt ein KI-Schlüssel (Einstellungen → KI).'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (AiClient.configured) AiTierPicker(area: AiArea.health),
            for (final (q, a) in _turns) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(q, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              SelectableText(a),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!)),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
            if (_turns.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(HealthCoach.note, style: Theme.of(context).textTheme.bodySmall)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('ask-input'),
              controller: _input,
              contextMenuBuilder: federContextMenu,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(hintText: widget.hint ?? 'z. B. Was bedeutet der Befund zur P-Welle?'),
              onSubmitted: (_) => _send(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen')),
      FilledButton(key: const Key('ask-send'), onPressed: _busy ? null : _send, child: const Text('Fragen')),
    ],
  );
}
