import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/event_editor.dart';

/// Wohin eine Mail übernommen wird.
enum FederTarget { task, event, doc }

/// Kopf (Von, Datum, Betreff) und Text einer Mail als reiner Text, begrenzt auf 20 000 Zeichen.
String mailAsText(MailContent c, {bool withHeader = true}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final d = c.header.date;
  final head = 'Von: ${c.from}\nDatum: ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}\nBetreff: ${c.header.subject}\n\n';
  var body = c.text.trim();
  if (body.length > 20000) body = '${body.substring(0, 20000)}\n[… gekürzt]';
  return withHeader ? '$head$body' : body;
}

/// Quill-Delta für ein neues Feder-Dokument aus einer Mail: Betreff fett und groß, Kopfzeilen kursiv, dann der Text.
List<Map<String, dynamic>> mailToDocDelta(MailContent c) {
  String two(int n) => n.toString().padLeft(2, '0');
  final d = c.header.date;
  final subject = c.header.subject.isEmpty ? '(kein Betreff)' : c.header.subject;
  var body = c.text.trim();
  if (body.length > 20000) body = '${body.substring(0, 20000)}\n[… gekürzt]';
  return [
    {'insert': subject, 'attributes': {'bold': true, 'size': '18'}},
    {'insert': '\n'},
    {'insert': 'Von: ${c.from}\nDatum: ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}', 'attributes': {'italic': true}},
    {'insert': '\n\n$body\n'},
  ];
}

Future<({bool text, List<MailAttachment> attachments})?> _askParts(BuildContext context, MailContent c, FederTarget target) {
  var text = true;
  final picked = {for (final a in c.attachments) a: true};
  return showDialog<({bool text, List<MailAttachment> attachments})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(switch (target) {
          FederTarget.task => 'Als Aufgabe übernehmen',
          FederTarget.event => 'Als Termin übernehmen',
          FederTarget.doc => 'Als Dokument übernehmen',
        }),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(target == FederTarget.doc ? 'Mailtext' : 'Mailtext in die Beschreibung'),
                value: text,
                onChanged: (v) => setState(() => text = v ?? true),
              ),
              if (target != FederTarget.doc && c.attachments.isNotEmpty) ...[
                const Align(alignment: Alignment.centerLeft, child: Text('Anhänge (verschlüsselt in Feder abgelegt und verknüpft):')),
                for (final a in c.attachments)
                  CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis), value: picked[a], onChanged: (v) => setState(() => picked[a] = v ?? false)),
              ],
              if (target == FederTarget.doc && c.attachments.isNotEmpty)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('Anhänge bleiben bei der Mail. Zum Ablegen in Feder wähle „Aufgabe“ oder „Termin“.', style: TextStyle(fontSize: 12))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, (text: text, attachments: [for (final e in picked.entries) if (e.value) e.key])), child: const Text('Weiter')),
        ],
      ),
    ),
  );
}

/// Übernimmt eine Mail als Feder-Aufgabe, -Termin oder -Dokument. Aufgabe und Termin öffnen den
/// jeweiligen Editor mit Vorgaben (Betreff, Mailtext, verknüpfte Anhänge), nichts wird ungefragt angelegt.
Future<void> convertMailToFeder(BuildContext context, MailContent c, FederTarget target) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  final parts = await _askParts(context, c, target);
  if (parts == null || !context.mounted) return;
  final subject = c.header.subject.isEmpty ? '(kein Betreff)' : c.header.subject;
  try {
    if (target == FederTarget.doc) {
      final name = Attachments.clean(subject).replaceAll(RegExp(r'\s+'), ' ');
      final path = Documents.uniquePath(Documents.root, name.length > 60 ? name.substring(0, 60).trim() : name);
      final delta = parts.text
          ? mailToDocDelta(c)
          : [
              {'insert': subject, 'attributes': {'bold': true, 'size': '18'}},
              {'insert': '\n'},
            ];
      await Documents.save(path, FederDoc(delta: delta));
      final router = GoRouter.of(context);
      messenger.showSnackBar(SnackBar(content: Text('Dokument „${Documents.baseName(path)}“ angelegt.'), action: SnackBarAction(label: 'Öffnen', onPressed: () => router.push(RoutePaths.docPath(path)))));
      return;
    }
    final links = <String>[];
    for (final a in parts.attachments) {
      final bytes = c.attachmentBytes(a);
      if (bytes == null) continue;
      final p = await Attachments.add(a.name, bytes);
      links.add(FederLink(p).uri);
    }
    final desc = parts.text ? mailAsText(c) : null;
    if (!context.mounted) return;
    if (target == FederTarget.task) {
      await NextcloudDav.waitReady();
      final reason = NextcloudDav.notReadyReason();
      if (reason != null) {
        say('Aufgaben sind nicht bereit: $reason');
        return;
      }
      final lists = await NextcloudDav.fetchCollections(NcKind.task);
      if (lists.isEmpty) {
        say('Keine Aufgabenliste in Nextcloud gefunden.');
        return;
      }
      if (!context.mounted) return;
      final ok = await showFullTaskEditor(context, lists: lists, initialText: subject, initialDesc: desc, initialLinks: links);
      if (ok) say('Aufgabe angelegt.');
    } else {
      if (CalRepo.instance.calendars.where((x) => !x.readOnly).isEmpty) {
        say('Kein beschreibbarer Kalender vorhanden. Öffne einmal den Kalender und gleiche ihn ab.');
        return;
      }
      final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EventEditorPage(initialTitle: subject, initialDesc: desc, initialLinks: links, day: DateTime.now())));
      if (ok == true) say('Termin angelegt.');
    }
  } catch (e) {
    say('Übernehmen fehlgeschlagen: $e');
  }
}
