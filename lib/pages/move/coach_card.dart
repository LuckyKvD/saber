import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_rest.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/week_plan.dart';
import 'package:saber/pages/move/health_ask.dart';
import 'package:saber/pages/move/move_week.dart';

const coachAskSystem =
    '${HealthFindings.plainLanguage}'
    'Du bist ein herzlicher Gesundheitscoach und sprichst die Person mit „du“ an. Du bekommst die erfassten Angaben, den letzten Vorschlag und eine Rückfrage oder einen Hinweis. '
    'Antworte auf Deutsch, höchstens 200 Wörter: erst die Antwort, dann unter „Angepasster Vorschlag“ höchstens drei konkrete Schritte, die den Hinweis einarbeiten. '
    'Urteile selbst aus den Erholungswerten, den aktiven Tagen und dem Befinden, ob ein Ruhetag sinnvoll ist, und sage woran du das festmachst. Stelle keine Diagnose, ändere keine Medikamente, erfinde nichts; '
    'bei Schmerzen oder auffälligen Beschwerden rate zum Arzt.';

/// Coach oben unter „Gesundheit“: Ruhetag, letzter Vorschlag, Rückfragen und gemerkte Hinweise.
class CoachCard extends StatefulWidget {
  const CoachCard({super.key, required this.repo, this.sources = const MoveSources()});

  final MoveRepo repo;
  final MoveSources sources;

  @override
  State<CoachCard> createState() => _CoachCardState();
}

class _CoachCardState extends State<CoachCard> {
  var _busy = false;

  Future<List<String>> _lines() async {
    final now = widget.sources.now();
    return [
      ...HealthCoach.overall(widget.repo, await HealthFindings.list(), now),
      ...await weekContext(widget.repo, now, sources: widget.sources),
    ];
  }

  Future<void> _ask() => showHealthAsk(
    context,
    'Frag deinen Coach',
    () async {
      final last = HealthCoach.reports(widget.repo).where((r) => !r.lab && !r.verdict).firstOrNull;
      return [...await _lines(), if (last != null) 'Letzter Vorschlag:\n${last.text}'].join('\n');
    },
    system: coachAskSystem,
    hint: 'z. B. Mein Knie zwickt, was passt heute?',
    info: 'Deine Angaben und deine Frage gehen an ${AiClient.configured ? AiClient.provider.label : 'die KI'}. '
        'Was du schreibst, merkt sich Feder für künftige Vorschläge (löschbar).',
    onSent: (text) => addHealthWish(widget.repo, text, widget.sources.now()),
  );

  Future<void> _plan() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await HealthCoach.create(widget.repo, await _lines(), widget.sources.now(), weekly: true);
      messenger.showSnackBar(const SnackBar(content: Text('Der Wochenplan ist neu.')));
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text('Die KI hat nicht geantwortet.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rest = restHint(widget.repo.state, widget.sources.now());
    final wishes = healthWishes(widget.repo.state);
    return Card(
      key: const Key('health-coach'),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dein Coach', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: rest != null ? Text('🛌 $rest', key: const Key('health-rest')) : Text(recoveryStatus(widget.repo.state, widget.sources.now()), key: const Key('health-recovery')),
            ),
            const SizedBox(height: 8),
            if (AiClient.configured)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(key: const Key('coach-ask'), icon: const Icon(Icons.question_answer_outlined), label: const Text('Rückfrage stellen'), onPressed: () => unawaited(_ask())),
                  OutlinedButton.icon(
                    key: const Key('coach-plan'),
                    onPressed: _busy ? null : () => unawaited(_plan()),
                    icon: _busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome),
                    label: const Text('Wochenplan neu'),
                  ),
                ],
              )
            else
              const Text('Für Rückfragen muss die KI in den Einstellungen eingerichtet sein.'),
            if (wishes.isNotEmpty)
              ExpansionTile(
                key: const Key('coach-wishes'),
                tilePadding: EdgeInsets.zero,
                title: Text('Gemerkte Hinweise (${wishes.length})'),
                children: [
                  for (final w in wishes)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(w.text),
                      subtitle: Text('${w.at.day}.${w.at.month}.${w.at.year}'),
                      trailing: IconButton(tooltip: 'Vergessen', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(removeHealthWish(widget.repo, w.id))),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
