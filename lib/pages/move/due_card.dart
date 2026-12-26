import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/move/move_repo.dart';

/// Karte mit fälligen Terminen: übernehmen (wird Aufgabe) oder löschen.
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

  Future<void> _take(DueSuggestion d) async {
    setState(() => _busy = true);
    String note;
    try {
      await HealthDue.createTask('Gesundheit: ${d.title} (${d.when(widget.now)})', d.taskDue(widget.now));
      await widget.repo.setAll(HealthDue.done(widget.repo.state, d));
      note = 'Als Aufgabe übernommen.';
    } on Object {
      note = 'Die Aufgabe konnte nicht angelegt werden. Ist eine Aufgabenliste eingerichtet?';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = note;
      });
    }
  }

  Future<void> _dismiss(DueSuggestion d) async {
    await widget.repo.setAll(HealthDue.done(widget.repo.state, d));
    if (mounted) setState(() => _note = null);
  }

  @override
  Widget build(BuildContext context) {
    final list = HealthDue.of(widget.repo.state, _findings, widget.now);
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
            for (final (i, d) in list.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(d.title),
                subtitle: Text('${d.when(widget.now)} · aus: ${d.from}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(key: Key('due-take-$i'), tooltip: 'Als Aufgabe übernehmen', icon: const Icon(Icons.add_task), onPressed: _busy ? null : () => unawaited(_take(d))),
                    IconButton(key: Key('due-drop-$i'), tooltip: 'Vorschlag löschen', icon: const Icon(Icons.delete_outline), onPressed: _busy ? null : () => unawaited(_dismiss(d))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
