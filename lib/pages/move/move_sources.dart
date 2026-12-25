import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/health_steps.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';

String _shown(MoveGroup g, Object? v) {
  if (v is num) return g == MoveGroup.sleep ? '${v ~/ 60} h ${(v % 60).round()} min' : '$v';
  if (v is List) return g == MoveGroup.walks ? '${v.length} Einträge' : v.join('/');
  return '';
}

/// „Bewegung → Quellen“: je Datenart die Rangfolge. Oben zählt; darunter springt ein, wenn oben an dem Tag nichts hat.
class MoveSourcesPage extends StatefulWidget {
  const MoveSourcesPage({super.key, required this.repo});

  final MoveRepo repo;

  @override
  State<MoveSourcesPage> createState() => _MoveSourcesPageState();
}

class _MoveSourcesPageState extends State<MoveSourcesPage> {
  var _busy = false;
  String? _note;

  MoveRepo get repo => widget.repo;

  Future<void> _read({bool ask = false}) async {
    setState(() => _busy = true);
    if (ask) await HealthSteps.moveRequest();
    final ok = await MoveHealthService.refresh(repo, force: true);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = ok ? 'Gelesen.' : 'Health Connect konnte nicht gelesen werden.';
    });
  }

  Future<void> _up(MoveGroup g, List<MoveSource> list, int i) async {
    final ids = [for (final s in list) s.id];
    ids.insert(i - 1, ids.removeAt(i));
    await repo.set('src/${g.name}', ids);
    await MoveHealthService.pushRanking(repo, DateTime.now());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quellen')),
    body: ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final health = MoveHealth(repo.state);
        final theme = Theme.of(context);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(key: const Key('move-hc-allow'), onPressed: _busy ? null : () => unawaited(_read(ask: true)), child: const Text('Zugriff erlauben')),
                OutlinedButton(key: const Key('move-hc-read'), onPressed: _busy ? null : () => unawaited(_read()), child: const Text('30 Tage neu lesen')),
                const OutlinedButton(onPressed: HealthSteps.openHealthConnect, child: Text('Health Connect öffnen')),
              ],
            ),
            if (_note case final n?) Padding(padding: const EdgeInsets.only(top: 8), child: Text(n)),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Je Tag zählt genau eine Quelle: die oberste, die etwas geliefert hat. Nichts wird zusammengezählt.'),
            ),
            for (final g in MoveGroup.values) ...[
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(g.label, style: theme.textTheme.titleSmall)),
              if (health.sources(g).isEmpty) const ListTile(dense: true, title: Text('Noch keine Werte')),
              for (final list in [health.sources(g)])
                for (var i = 0; i < list.length; i++)
                  ListTile(
                    key: Key('move-source-${g.name}-$i'),
                    dense: true,
                    leading: Text('${i + 1}.'),
                    title: Text('${repo.state.deviceName(list[i].device)} · ${health.appLabel(list[i].app)}'),
                    subtitle: Text('${_shown(g, list[i].lastValue)} · Stand ${list[i].lastDay}'),
                    trailing: i == 0 ? null : IconButton(tooltip: 'Nach oben', icon: const Icon(Icons.arrow_upward), onPressed: () => unawaited(_up(g, list, i))),
                  ),
            ],
          ],
        );
      },
    ),
  );
}
