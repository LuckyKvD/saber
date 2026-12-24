import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/attachments.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Geteilte Dateien an einen vorhandenen Termin oder eine Aufgabe hängen.
/// Die Datei wird verschlüsselt in Feder abgelegt und verknüpft.
Future<void> attachShared(BuildContext context, List<String> paths, {required bool task}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
  try {
    final files = [for (final path in paths) File(path)];
    if (files.any((f) => f.lengthSync() > Attachments.maxBytes)) {
      say('Anhänge dürfen höchstens ${Attachments.maxBytes ~/ (1024 * 1024)} MB groß sein.');
      return;
    }
    final List<({String title, String subtitle, Future<void> Function(List<String> links) save})> targets;
    if (task) {
      final lists = await NextcloudDav.fetchCollections(NcKind.task);
      targets = [
        for (final list in lists)
          for (final t in await NextcloudDav.fetchOpenTasks(list))
            if (t.href != null)
              (
                title: t.title,
                subtitle: [list.name, if (t.due != null) 'fällig ${_day(t.due!)}'].join(' · '),
                save: (links) => NextcloudDav.saveTask(t.copyWith(links: [...t.links, ...links])),
              ),
      ];
    } else {
      final repo = CalRepo.instance;
      await repo.load();
      if (repo.calendars.isEmpty) await repo.sync();
      final now = DateTime.now();
      final seen = <String>{};
      targets = [
        for (final o in repo.occurrences(now.subtract(const Duration(days: 30)), now.add(const Duration(days: 365)), onlyVisible: false))
          if (!repo.isTaskEvent(o.event) && repo.calendars.any((c) => c.url == o.event.calendarUrl && !c.readOnly) && seen.add('${o.event.calendarUrl}|${o.event.uid}'))
            (
              title: o.event.title.isEmpty ? '(ohne Titel)' : o.event.title,
              subtitle: '${_day(o.start)} · ${repo.calendar(o.event.calendarUrl)?.name ?? ''}',
              save: (links) => repo.attach(o.event, links),
            ),
      ];
    }
    if (!context.mounted) return;
    if (targets.isEmpty) {
      say(task ? 'Keine offene Aufgabe gefunden.' : 'Kein Termin im Zeitraum gefunden.');
      return;
    }
    var query = '';
    final picked = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final shown = [
            for (var i = 0; i < targets.length; i++)
              if (targets[i].title.toLowerCase().contains(query)) i,
          ];
          return AlertDialog(
            title: Text(task ? 'An welche Aufgabe?' : 'An welchen Termin?'),
            content: SizedBox(
              width: 480,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    key: const Key('attach-search'),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Suchen'),
                    onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(targets[shown[i]].title),
                        subtitle: Text(targets[shown[i]].subtitle),
                        onTap: () => Navigator.pop(context, shown[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
          );
        },
      ),
    );
    if (picked == null) return;
    final links = [
      for (final f in files) FederLink(await Attachments.add(p.basename(f.path), await f.readAsBytes())).uri,
    ];
    await targets[picked].save(links);
    say('Angehängt an „${targets[picked].title}“.');
  } on Object {
    say('Das Anhängen hat nicht geklappt. Ist Nextcloud eingerichtet und erreichbar?');
  }
}

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
