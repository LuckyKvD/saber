import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/wheel_picker.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/move/move_repo.dart';

/// Karte mit fälligen Terminen: als Aufgabe übernehmen, verschieben oder löschen.
class DueCard extends StatefulWidget {
  const DueCard({super.key, required this.repo, required this.now});
  final MoveRepo repo;
  final DateTime now;

  @override
  State<DueCard> createState() => _DueCardState();
}

class _DueCardState extends State<DueCard> {
  List<Finding> _findings = const [];
  var _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    HealthFolders.changed.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    HealthFolders.changed.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    try {
      final all = await HealthFindings.list();
      if (mounted) setState(() => _findings = all);
    } on Object {
      // Ohne lesbare Befunde bleiben die Termine aus der Akte.
    }
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    String? note;
    try {
      note = await action();
    } on Object {
      note = 'Das hat nicht geklappt. Ist eine Aufgabenliste eingerichtet?';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = note;
      });
    }
  }

  Future<String?> _take(DueItem d) async {
    final lists = await HealthDue.lists();
    if (lists.isEmpty) return 'Es gibt noch keine Aufgabenliste.';
    if (!mounted) return null;
    final list = await showDialog<DueList>(
      context: context,
      useRootNavigator: false,
      builder: (c) => SimpleDialog(
        title: const Text('In welche Aufgabenliste?'),
        children: [
          for (final (i, l) in lists.indexed) SimpleDialogOption(key: Key('due-list-$i'), onPressed: () => Navigator.pop(c, l), child: Text(l.name)),
        ],
      ),
    );
    if (list == null) return null;
    await HealthDue.take(widget.repo, d, list, widget.now);
    return 'Als Aufgabe in „${list.name}“ eingetragen.';
  }

  Future<String?> _move(DueItem d) async {
    final tomorrow = DateTime(widget.now.year, widget.now.month, widget.now.day + 1);
    final to = await wheelDate(
      context: context,
      initialDate: DateTime(widget.now.year, widget.now.month + 1, widget.now.day),
      firstDate: tomorrow,
      lastDate: DateTime(widget.now.year + 5, 12, 31),
      helpText: 'Verschieben auf',
    );
    if (to == null) return null;
    await HealthDue.move(widget.repo, d, to);
    return 'Verschoben auf ${DueItem.day(to)}.';
  }

  @override
  Widget build(BuildContext context) {
    final list = HealthDue.open(widget.repo.state, _findings, widget.now);
    if (list.isEmpty && _note == null) return const SizedBox.shrink();
    return Card(
      key: const Key('due-card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Darum solltest du dich kümmern', style: Theme.of(context).textTheme.titleMedium),
            if (_busy) const LinearProgressIndicator(),
            if (_note != null) Text(_note!),
            for (final (i, d) in list.indexed) ...[
              ListTile(contentPadding: EdgeInsets.zero, title: Text(d.title), subtitle: Text('${d.when(widget.now)} · aus: ${d.from}')),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(key: Key('due-take-$i'), icon: const Icon(Icons.add_task), label: const Text('Übernehmen'), onPressed: _busy ? null : () => unawaited(_run(() => _take(d)))),
                  TextButton.icon(key: Key('due-move-$i'), icon: const Icon(Icons.event_repeat), label: const Text('Verschieben'), onPressed: _busy ? null : () => unawaited(_run(() => _move(d)))),
                  TextButton.icon(
                    key: Key('due-drop-$i'),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Löschen'),
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                            _run(() async {
                              await HealthDue.drop(widget.repo, d);
                              return null;
                            }),
                          ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
