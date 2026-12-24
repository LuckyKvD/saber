import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/archive/archive_viewer_page.dart';

/// Übersicht: wie viele PDFs und Seiten ohne (brauchbaren) Text es gibt.
class ArchiveOverviewPage extends StatelessWidget {
  const ArchiveOverviewPage({super.key, required this.session});
  final ArchiveSession session;

  static String listText(TextClass c, List<ArchiveDoc> docs) =>
      '${c.label}: ${docs.length} Dokumente\n${docs.map((d) => '${d.path}\t${d.pages} Seiten, davon ${d.withText} mit Text').join('\n')}\n';

  @override
  Widget build(BuildContext context) {
    if (!session.unlocked) return const Scaffold();
    final sum = session.catalog.textSummary();
    return Scaffold(
      appBar: AppBar(title: const Text('PDFs ohne Text')),
      body: ListView(
        children: [
          for (final c in const [TextClass.none, TextClass.partial, TextClass.doubtful, TextClass.full])
            ListTile(
              key: Key('archive-class-${c.name}'),
              title: Text(c.label),
              subtitle: Text('${sum[c]!.docs} Dokumente · ${sum[c]!.pages} Seiten'),
              trailing: const Icon(Icons.chevron_right),
              onTap: sum[c]!.docs == 0 ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _ClassList(session: session, cls: c))),
            ),
          const Padding(padding: EdgeInsets.all(16), child: Text(ArchiveText.rule)),
        ],
      ),
    );
  }
}

class _ClassList extends StatelessWidget {
  const _ClassList({required this.session, required this.cls});
  final ArchiveSession session;
  final TextClass cls;

  Future<void> _export(BuildContext context, List<ArchiveDoc> docs) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Liste als Textdatei'),
        content: const Text('Die Datei enthält die Dateinamen unverschlüsselt. Lösche sie, wenn du sie nicht mehr brauchst.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final bytes = Uint8List.fromList(utf8.encode(ArchiveOverviewPage.listText(cls, docs)));
    await session.external(() async => await FileManager.exportFile('archiv-${cls.name}.txt', bytes, context: context));
  }

  @override
  Widget build(BuildContext context) {
    if (!session.unlocked) return const Scaffold();
    final docs = session.catalog.byClass(cls);
    return Listener(
      onPointerDown: (_) => session.touch(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(cls.label),
          actions: [IconButton(tooltip: 'Als Textdatei speichern', onPressed: () => _export(context, docs), icon: const Icon(Icons.save_alt))],
        ),
        body: ListView.builder(
          itemCount: docs.length,
          itemBuilder: (context, i) => ListTile(
            title: Text(docs[i].name),
            subtitle: Text('${docs[i].folder.isEmpty ? '' : '${docs[i].folder} · '}${docs[i].withText} von ${docs[i].pages} Seiten mit Text'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ArchiveViewerPage(session: session, doc: docs[i]))),
          ),
        ),
      ),
    );
  }
}
