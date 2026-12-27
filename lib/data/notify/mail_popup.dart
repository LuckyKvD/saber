import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_read_page.dart';

/// Merkt je Konto die höchste schon bekannte Nummer; neu ist, was ungelesen darüber liegt.
class NewMailTracker {
  final _seen = <String, int>{};
  var _primed = false;

  /// Beim ersten Aufruf wird nur der Stand gemerkt.
  List<MailHeader> fresh(List<MailHeader> inbox) {
    final out = !_primed ? <MailHeader>[] : [for (final h in inbox) if (!h.seen && h.uid > (_seen[h.acc] ?? 0)) h];
    _primed = true;
    for (final h in inbox) {
      if (h.uid > (_seen[h.acc] ?? 0)) _seen[h.acc] = h.uid;
    }
    return out;
  }
}

enum MailChoice { reply, forward, open, later }

/// Fenster bei neuer E-Mail: Antworten, Weiterleiten, Öffnen oder Später. Nur bei offener, entsperrter Feder.
class MailPopup {
  MailPopup._();
  static final instance = MailPopup._();

  final _tracker = NewMailTracker();
  var _showing = false;

  Future<void> _openMail(MailDb db, List<MailAccount> accounts, MailHeader h, ComposeKind? reply) async {
    final account = accounts.where((a) => a.id == h.acc).firstOrNull;
    if (account == null) return;
    final sync = MailSync(account, db);
    final plan = await kinoNavigatorKey.currentState?.push<PlannedMailAction>(
      MaterialPageRoute(builder: (_) => MailReadPage(sync: sync, header: h, initialReply: reply)),
    );
    if (plan != null) await plan.run(sync);
  }

  Future<void> check(MailDb db, List<MailAccount> accounts) async {
    // Im Hintergrund nichts abhaken: so kommt das Fenster beim Zurückkehren.
    if (_showing || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value) return;
    // Je Konto getrennt, damit ein ruhiges Konto nicht aus der Liste fällt.
    final state = await LauncherApi.takePopupState();
    if (_showing) return;
    final inbox = [for (final a in accounts) ...db.unifiedInbox([a.id], limit: 20)];
    var fresh = _tracker.fresh(inbox);
    if (state.mail != null && inbox.isNotEmpty) {
      // „Antworten“/„Weiterleiten“ aus dem Hintergrund-Fenster: neueste ungelesene Mail.
      final sorted = [...inbox]..sort((a, b) => b.date.compareTo(a.date));
      final h = sorted.firstWhere((h) => !h.seen, orElse: () => sorted.first);
      await _openMail(db, accounts, h, state.mail == 'forward' ? ComposeKind.weiterleiten : ComposeKind.antwort);
      return;
    }
    // Schon im Hintergrund-Fenster gezeigt: nicht noch einmal.
    if (state.mailShown) fresh = const [];
    if (fresh.isEmpty || !PopupRules.allows(PopupKind.mail) || (MailService.instance.mailVisible?.call() ?? false)) return;
    _showing = true;
    try {
      // Höchstens drei Fenster nacheinander, der Rest steht im Posteingang.
      for (final h in fresh.take(3)) {
        final ctx = kinoNavigatorKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) return;
        final choice = await showDialog<MailChoice>(
          useRootNavigator: false,
          context: ctx,
          barrierDismissible: false,
          builder: (_) => MailDialog(header: h, more: fresh.length - 1),
        );
        if (choice == null || choice == MailChoice.later) continue;
        final kind = switch (choice) {
          MailChoice.reply => ComposeKind.antwort,
          MailChoice.forward => ComposeKind.weiterleiten,
          _ => null,
        };
        await _openMail(db, accounts, h, kind);
        return;
      }
    } finally {
      _showing = false;
    }
  }
}

class MailDialog extends StatelessWidget {
  const MailDialog({super.key, required this.header, this.more = 0});

  final MailHeader header;
  final int more;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('mail-dialog'),
      icon: Icon(Icons.mail_outline, color: cs.primary, size: 32),
      title: Text(header.fromLabel, textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(header.subject.isEmpty ? '(ohne Betreff)' : header.subject, textAlign: TextAlign.center, maxLines: 6, overflow: TextOverflow.ellipsis),
          if (more > 0) Text('und $more weitere', style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
      actions: [
        TextButton(key: const Key('mail-later'), onPressed: () => Navigator.pop(context, MailChoice.later), child: const Text('Später')),
        TextButton(key: const Key('mail-forward'), onPressed: () => Navigator.pop(context, MailChoice.forward), child: const Text('Weiterleiten')),
        TextButton(key: const Key('mail-reply'), onPressed: () => Navigator.pop(context, MailChoice.reply), child: const Text('Antworten')),
        FilledButton(key: const Key('mail-open'), onPressed: () => Navigator.pop(context, MailChoice.open), child: const Text('Öffnen')),
      ],
    );
  }
}
