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
import 'package:saber/data/notify/popup_mails.dart';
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

enum MailChoice { reply, forward, open, delete, later }

/// Fenster bei neuer E-Mail: Antworten, Weiterleiten, Öffnen, Löschen oder Später. Nur bei offener, entsperrter Feder.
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

  /// Legt die Mail in den Papierkorb; ohne Papierkorb wird vor dem endgültigen Löschen gefragt.
  Future<void> _trash(BuildContext context, MailDb db, List<MailAccount> accounts, MailHeader h) async {
    final account = accounts.where((a) => a.id == h.acc).firstOrNull;
    if (account == null) return;
    final messenger = ScaffoldMessenger.of(context);
    void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
    try {
      final plan = await planMailAction(context, MailAction.trash, h, account, db.folders(account.id));
      if (plan == null) return;
      await plan.run(MailSync(account, db));
      say(plan.doneText);
    } catch (_) {
      say('Die Mail konnte nicht gelöscht werden.');
    }
  }

  Future<void> check(MailDb db, List<MailAccount> accounts) async {
    // Im Hintergrund nichts abhaken: so kommt das Fenster beim Zurückkehren.
    if (_showing || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value) return;
    // Je Konto getrennt, damit ein ruhiges Konto nicht aus der Liste fällt.
    final state = await LauncherApi.takePopupState();
    if (_showing) return;
    final inbox = [for (final a in accounts) ...db.unifiedInbox([a.id], limit: 20)];
    var fresh = _tracker.fresh(inbox);
    if (state.deletes.isNotEmpty) {
      // Im Sammelfenster gelöscht: jetzt ausführen, genau die gewählten Mails.
      final all = [for (final a in accounts) ...db.unifiedInbox([a.id], limit: 200)];
      for (final h in all.where((h) => state.deletes.contains(popupMailKey(h)))) {
        final ctx = kinoNavigatorKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) break;
        await _trash(ctx, db, accounts, h);
      }
      fresh = [for (final h in fresh) if (!state.deletes.contains(popupMailKey(h))) h];
    }
    if (state.mail != null && state.key != null) {
      final h = [for (final a in accounts) ...db.unifiedInbox([a.id], limit: 200)].where((h) => popupMailKey(h) == state.key).firstOrNull;
      if (h != null) await _openMail(db, accounts, h, state.mail == 'forward' ? ComposeKind.weiterleiten : ComposeKind.antwort);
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
        if (choice == MailChoice.delete) {
          if (ctx.mounted) await _trash(ctx, db, accounts, h);
          continue;
        }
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
        TextButton(key: const Key('mail-delete'), onPressed: () => Navigator.pop(context, MailChoice.delete), child: Text('Löschen', style: TextStyle(color: cs.error))),
        TextButton(key: const Key('mail-later'), onPressed: () => Navigator.pop(context, MailChoice.later), child: const Text('Später')),
        TextButton(key: const Key('mail-forward'), onPressed: () => Navigator.pop(context, MailChoice.forward), child: const Text('Weiterleiten')),
        TextButton(key: const Key('mail-reply'), onPressed: () => Navigator.pop(context, MailChoice.reply), child: const Text('Antworten')),
        FilledButton(key: const Key('mail-open'), onPressed: () => Navigator.pop(context, MailChoice.open), child: const Text('Öffnen')),
      ],
    );
  }
}
