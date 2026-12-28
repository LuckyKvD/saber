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
import 'package:saber/data/notify/collected_popup.dart';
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

/// Neue E-Mails im gemeinsamen Fenster: Antworten, Weiterleiten, Öffnen, Löschen. Nur bei offener, entsperrter Feder.
class MailPopup {
  MailPopup._();
  static final instance = MailPopup._();

  final _tracker = NewMailTracker();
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
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value) return;
    // Je Konto getrennt, damit ein ruhiges Konto nicht aus der Liste fällt.
    final state = await LauncherApi.takePopupState();
    final inbox = [for (final a in accounts) ...db.unifiedInbox([a.id], limit: 20)];
    // Erledigtes auch aus den wartenden Fenstern nehmen, hier und über anderen Apps.
    CollectedPopup.instance.prune();
    unawaited(LauncherApi.keepPopupMails([
      for (final a in accounts)
        for (final h in db.unifiedInbox([a.id], limit: 200))
          if (!h.seen && !h.answered) popupMailKey(h),
    ]));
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
    fresh = mailForNotice(fresh, accounts);
    if (fresh.isEmpty || !PopupRules.allows(PopupKind.mail) || (MailService.instance.mailVisible?.call() ?? false)) return;
    unawaited(
      CollectedPopup.instance.add([
        for (final h in fresh.reversed)
          PopupEntry(
            id: popupMailKey(h),
            icon: Icons.mail_outline,
            title: h.fromLabel,
            text: h.subject.isEmpty ? '(ohne Betreff)' : h.subject,
            open: () => _openMail(db, accounts, h, null),
            reply: () => _openMail(db, accounts, h, ComposeKind.antwort),
            forward: () => _openMail(db, accounts, h, ComposeKind.weiterleiten),
            delete: (context) => _trash(context, db, accounts, h),
            stillNew: () => db.unifiedInbox([h.acc], limit: 200).any((x) => !x.seen && !x.answered && popupMailKey(x) == popupMailKey(h)),
          ),
      ]),
    );
  }
}
