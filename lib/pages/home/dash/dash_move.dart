import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/move/move_week.dart';
import 'package:saber/pages/organizer/organizer_page.dart';

/// Widget „Bewegung“: Stand der Woche und die nächste geplante Bewegung.
void registerDashMove() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.bewegung,
      name: 'Bewegung',
      description: 'Stand der Woche und nächste geplante Bewegung. Antippen öffnet die Wochenansicht.',
      icon: Icons.directions_walk,
      minW: 2,
      minH: 1,
      defW: 4,
      defH: 1,
      maxW: 12,
      maxH: 3,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => DashMoveCard(key: ValueKey('bewegung-${item.id}'), editing: host.editing);

class DashMoveCard extends StatefulWidget {
  const DashMoveCard({super.key, this.editing = false, this.repo, this.sources = const MoveSources()});

  final bool editing;

  /// Für Tests.
  final MoveRepo? repo;
  final MoveSources sources;

  @override
  State<DashMoveCard> createState() => _DashMoveCardState();
}

class _DashMoveCardState extends State<DashMoveCard> {
  late final repo = widget.repo ?? MoveService.repo;
  String _status = 'Bewegung';
  String _next = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    repo.addListener(_reload);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _reload());
    _reload();
  }

  @override
  void dispose() {
    repo.removeListener(_reload);
    _timer?.cancel();
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    try {
      if (!repo.loaded) await repo.load();
      if (!repo.state.hasSetup) {
        if (mounted) setState(() { _status = 'Bewegung einrichten'; _next = 'Antippen'; });
        return;
      }
      final data = await readMoveWeek(repo, widget.sources);
      final now = widget.sources.now();
      final next = [for (final e in data.view.planned) if (e.end.isAfter(now)) e]..sort((a, b) => a.start.compareTo(b.start));
      final status = [for (final p in data.plans) '${p.goal.name} ${p.done}/${p.goal.perWeek}'].join(' · ');
      var line = 'Noch nichts geplant';
      if (next.isNotEmpty) {
        final e = next.first;
        final name = repo.state.goals.where((g) => g.id == e.goal).firstOrNull?.name ?? 'Bewegung';
        line = '${moveWeekdays[e.start.weekday - 1]} ${moveClock(e.start.hour * 60 + e.start.minute)} $name';
      }
      if (mounted) setState(() { _status = status.isEmpty ? 'Bewegung' : status; _next = line; });
    } on Object {
      if (mounted) setState(() { _status = 'Bewegung'; _next = 'Stand nicht lesbar'; });
    }
  }

  void _open() {
    OrganizerPage.open(OrganizerTab.move);
    GoRouter.of(context).go(pathToFunction(RoutePaths.home)({'subpage': HomePage.calendarSubpage}));
  }

  @override
  Widget build(BuildContext context) => InkWell(
    key: const Key('dash-move'),
    onTap: widget.editing ? null : _open,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_status, style: Theme.of(context).textTheme.titleSmall),
            Text(_next, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    ),
  );
}
