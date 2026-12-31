import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_mail.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/event_editor.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_to_feder.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Schnittstelle zur KI, für Tests austauschbar.
typedef AiMailComplete = Future<String> Function({required String system, required String user, int maxTokens});

Future<String> _defaultComplete({required String system, required String user, int maxTokens = 4096}) =>
    AiClient.complete(system: system, user: user, maxTokens: maxTokens, area: AiArea.mail);

String _who() {
  try {
    return AiClient.provider.label;
  } catch (_) {
    return 'dem KI-Anbieter';
  }
}

bool _configured() {
  try {
    return AiClient.configured;
  } catch (_) {
    return false;
  }
}

/// Zeigt einen Wartedialog, ruft die KI und gibt die Antwort zurück (null = Abbruch oder Fehler, Fehler wird gemeldet).
Future<String?> aiAsk(BuildContext context, {required String title, required String system, required String user, int maxTokens = 2048, AiMailComplete? complete}) async {
  if (complete == null && !_configured()) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Keine KI eingerichtet (Einstellungen → KI).')));
    return null;
  }
  final messenger = ScaffoldMessenger.of(context);
  var cancelled = false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      key: const Key('mail-ai-wait'),
      title: Text(title),
      content: Row(children: [const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 16), Expanded(child: Text('Warte auf ${_who()} …'))]),
      actions: [
        TextButton(
          key: const Key('mail-ai-cancel'),
          onPressed: () {
            cancelled = true;
            Navigator.pop(c);
          },
          child: const Text('Abbrechen'),
        ),
      ],
    ),
  );
  try {
    final r = await (complete ?? _defaultComplete)(system: system, user: user, maxTokens: maxTokens);
    if (cancelled) return null;
    if (context.mounted) Navigator.of(context).pop();
    return r.trim();
  } catch (e) {
    if (!cancelled) {
      if (context.mounted) Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('KI-Fehler: $e')));
    }
    return null;
  }
}

/// Mail zusammenfassen (nur nach Tipp auf den Menüpunkt).
Future<void> showMailSummary(BuildContext context, MailContent c, {AiMailComplete? complete}) async {
  final text = await aiAsk(context, title: 'Mail zusammenfassen', system: AiMail.summarySystem, user: AiMail.summaryRequest(mailAsText(c)), complete: complete);
  if (text == null || text.isEmpty || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('mail-ai-summary'),
      title: const Text('Zusammenfassung'),
      content: SingleChildScrollView(child: SelectableText(contextMenuBuilder: federContextMenu, text)),
      actions: [
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: text)), child: const Text('Kopieren')),
        FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
      ],
    ),
  );
}

/// Antwortentwurf: fragt kurz nach dem Wunsch (darf leer bleiben), öffnet dann das Schreibfenster mit dem Entwurf.
/// Gesendet wird nichts; du prüfst und sendest selbst.
Future<void> draftMailReply(BuildContext context, MailContent c, {required MailAccount account, required List<MailAccount> accounts, required MailDb db, AiMailComplete? complete}) async {
  final wish = TextEditingController();
  final go = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('mail-ai-reply-ask'),
      title: const Text('Antwort entwerfen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(contextMenuBuilder: federContextMenu, key: const Key('mail-ai-reply-wish'), controller: wish, autofocus: true, minLines: 2, maxLines: 5, decoration: const InputDecoration(hintText: 'Was soll in der Antwort stehen? (darf leer bleiben)')),
          const SizedBox(height: 8),
          Text('Mailtext und dein Wunsch gehen an ${_who()}. Es wird nichts gesendet.', style: Theme.of(d).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('mail-ai-reply-go'), onPressed: () => Navigator.pop(d, true), child: const Text('Entwerfen')),
      ],
    ),
  );
  final w = wish.text;
  wish.dispose();
  if (go != true || !context.mounted) return;
  final text = await aiAsk(context, title: 'Antwort entwerfen', system: AiMail.replySystem, user: AiMail.replyRequest(mailAsText(c), w), maxTokens: 1500, complete: complete);
  if (text == null || text.isEmpty || !context.mounted) return;
  final draft = draftFromMail(c, account, ComposeKind.antwort, attach: const {});
  draft.deltaJson = jsonEncode(AiMail.replyDelta(text));
  await openMailCompose(context, accounts: accounts, db: db, draft: draft);
}

/// Termine und Aufgaben in der Mail suchen und als Vorschläge anzeigen. Jeder Vorschlag öffnet erst den
/// Editor mit Vorgaben; angelegt wird nur, was du dort speicherst.
Future<void> findMailItems(BuildContext context, MailContent c, {AiMailComplete? complete}) async {
  final answer = await aiAsk(context, title: 'Termine und Aufgaben suchen', system: AiMail.extractSystem(DateTime.now()), user: AiMail.extractRequest(mailAsText(c)), maxTokens: 2000, complete: complete);
  if (answer == null || !context.mounted) return;
  final found = AiMail.parseFindings(answer);
  if (found.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Die KI hat in dieser Mail keine Termine oder Aufgaben gefunden.')));
    return;
  }
  await showDialog<void>(context: context, builder: (_) => MailFindingsDialog(mail: c, found: found));
}

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class MailFindingsDialog extends StatefulWidget {
  const MailFindingsDialog({super.key, required this.mail, required this.found});
  final MailContent mail;
  final AiMailFindings found;

  @override
  State<MailFindingsDialog> createState() => _MailFindingsDialogState();
}

class _MailFindingsDialogState extends State<MailFindingsDialog> {
  final _done = <Object>{};

  Future<void> _event(AiEventIdea e) async {
    if (CalRepo.instance.calendars.where((x) => !x.readOnly).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kein beschreibbarer Kalender vorhanden. Öffne einmal den Kalender und gleiche ihn ab.')));
      return;
    }
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EventEditorPage(
          initialTitle: e.title,
          day: e.start,
          initialEnd: e.end,
          initialAllDay: e.allDay,
          initialLocation: e.place,
          initialDesc: e.note.isEmpty ? null : e.note,
        ),
      ),
    );
    if (ok == true && mounted) setState(() => _done.add(e));
  }

  Future<void> _task(AiTaskIdea t) async {
    await NextcloudDav.waitReady();
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Aufgaben sind nicht bereit: $reason')));
      return;
    }
    final lists = await NextcloudDav.fetchCollections(NcKind.task);
    if (lists.isEmpty || !mounted) return;
    final ok = await showFullTaskEditor(context, lists: lists, initialText: t.title, initialDesc: t.note.isEmpty ? null : t.note, initialDue: t.due, initialDueHasTime: t.dueHasTime);
    if (ok && mounted) setState(() => _done.add(t));
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.found;
    return AlertDialog(
      key: const Key('mail-ai-findings'),
      title: const Text('Gefunden in der Mail'),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            if (f.events.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 4, bottom: 2), child: Text('Termine', style: TextStyle(fontWeight: FontWeight.w600))),
            for (final e in f.events)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(e.title),
                subtitle: Text('${_day(e.start)}${e.allDay ? '' : ' ${_time(e.start)}'}${e.place.isEmpty ? '' : ' · ${e.place}'}'),
                trailing: _done.contains(e) ? const Icon(Icons.check) : TextButton(onPressed: () => _event(e), child: const Text('Anlegen')),
              ),
            if (f.tasks.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8, bottom: 2), child: Text('Aufgaben', style: TextStyle(fontWeight: FontWeight.w600))),
            for (final t in f.tasks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(t.title),
                subtitle: t.due == null ? null : Text('fällig ${_day(t.due!)}${t.dueHasTime ? ' ${_time(t.due!)}' : ''}'),
                trailing: _done.contains(t) ? const Icon(Icons.check) : TextButton(onPressed: () => _task(t), child: const Text('Anlegen')),
              ),
            const SizedBox(height: 6),
            Text('Die KI kann sich irren: prüfe Datum und Uhrzeit im Editor, bevor du speicherst.', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen'))],
    );
  }
}
