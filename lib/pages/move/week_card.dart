import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/week_plan.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/move_week.dart';

/// Wochenplan: KI-Plan dieser Woche und darunter der Rückblick auf die vorige.
class WeekPlanCard extends StatefulWidget {
  const WeekPlanCard({super.key, required this.repo, this.sources = const MoveSources()});

  final MoveRepo repo;
  final MoveSources sources;

  @override
  State<WeekPlanCard> createState() => _WeekPlanCardState();
}

class _WeekPlanCardState extends State<WeekPlanCard> {
  var _busy = false;

  Future<void> _create() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final now = widget.sources.now();
      final repo = widget.repo;
      final lines = [
        ...HealthCoach.overall(repo, await HealthFindings.list(), now),
        ...await weekContext(repo, now, sources: widget.sources),
      ];
      await HealthCoach.create(repo, lines, now, weekly: true);
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text('Die KI hat nicht geantwortet.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = widget.sources.now();
    final report = HealthCoach.reports(widget.repo).where((r) => r.id == HealthCoach.weekId(now)).firstOrNull;
    final rows = lastWeekRows(widget.repo.state, now);
    return Card(
      key: const Key('week-plan'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Wochenplan', style: theme.textTheme.titleMedium),
            ValueListenableBuilder(
              valueListenable: stows.healthAutoWeekly,
              builder: (context, on, _) => SwitchListTile(
                key: const Key('week-ai'),
                contentPadding: EdgeInsets.zero,
                title: const Text('KI-Wochenplan automatisch'),
                subtitle: const Text('Einmal je Woche gehen Aktivitäten, Gesundheitsdaten und freie Zeiten an deine KI. Keine Terminnamen.'),
                value: on,
                onChanged: (v) => stows.healthAutoWeekly.value = v,
              ),
            ),
            if (report != null) ...[
              ExpansionTile(
                key: const Key('week-report'),
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: now.weekday == DateTime.monday,
                title: Text('KI-Plan vom ${report.at.day}.${report.at.month}.'),
                children: [
                  SelectableText(report.text),
                  const SizedBox(height: 8),
                  Text(HealthCoach.note, style: theme.textTheme.bodySmall),
                ],
              ),
            ],
            if (AiClient.configured)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('week-create'),
                  onPressed: _busy ? null : () => unawaited(_create()),
                  icon: _busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome),
                  label: Text(report == null ? 'Jetzt erstellen' : 'Neu erstellen'),
                ),
              )
            else
              const Text('Für den Plan muss die KI in den Einstellungen eingerichtet sein.'),
            if (rows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Vorige Woche', style: theme.textTheme.titleSmall),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(r.$1)),
                      const SizedBox(width: 8),
                      Flexible(child: Text(r.$2, textAlign: TextAlign.end)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
