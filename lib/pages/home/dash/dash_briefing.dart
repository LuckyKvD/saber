import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_mail.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/mail/mail_ai.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Tagesbriefing aus den heutigen Terminen, fälligen Aufgaben und verpassten Anrufen.
/// Läuft nur nach Tipp auf den Knopf; nur diese Zeilen gehen an die KI.
Future<void> showDayBriefing(BuildContext context, DashHost host, {AiMailComplete? complete}) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final events = [
    for (final e in host.events)
      if (e.start.isBefore(tomorrow) && (e.allDay ? e.end.isAfter(today) : !e.end.isBefore(today))) e,
  ]..sort((a, b) => a.start.compareTo(b.start));
  final tasks = [
    for (final t in host.tasks)
      if (t.due != null && t.due!.isBefore(tomorrow)) t,
  ]..sort((a, b) => a.due!.compareTo(b.due!));
  final missed = host.callsAllowed ? [for (final c in host.calls) if (c.missed) c.label] : const <String>[];
  final user = AiMail.briefingRequest(
    today: today,
    events: [for (final e in events) '${e.allDay ? 'ganztägig' : '${_two(e.start.hour)}:${_two(e.start.minute)}'} ${e.title}'],
    tasks: [
      for (final t in tasks)
        '${t.title}${t.due!.isBefore(today) ? ' (überfällig seit ${_two(t.due!.day)}.${_two(t.due!.month)}.)' : (t.dueHasTime ? ' (bis ${_two(t.due!.hour)}:${_two(t.due!.minute)})' : '')}',
    ],
    missedCalls: missed,
  );
  final text = await aiAsk(context, title: 'Tagesbriefing', system: AiMail.briefingSystem, user: user, maxTokens: 900, complete: complete);
  if (text == null || text.isEmpty || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      key: const Key('dash-briefing-result'),
      title: const Text('Tagesbriefing'),
      content: SingleChildScrollView(child: SelectableText(text)),
      actions: [
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: text)), child: const Text('Kopieren')),
        FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
      ],
    ),
  );
}
