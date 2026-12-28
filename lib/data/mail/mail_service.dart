import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/notify/popup_mails.dart';
import 'package:saber/data/notify/mail_popup.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_background.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';

/// Feder-Post im laufenden Programm: gleicht die Posteingänge beim Start, beim
/// Zurückkehren in die App und regelmäßig (alle [interval]) ab, unabhängig davon,
/// welche Seite offen ist. Aktualisiert den roten Zähler und meldet neue Mails,
/// außer die Mail-Liste ist gerade auf dem Bildschirm.
class MailService with WidgetsBindingObserver {
  MailService._();
  static final instance = MailService._();

  static final _log = Logger('MailService');
  static const interval = Duration(minutes: 3);

  /// Zählt hoch, wenn neue Daten in der Mail-Datenbank liegen (die Liste lädt dann neu).
  final changed = ValueNotifier<int>(0);

  /// Von der Mail-Liste gesetzt: Ist sie gerade sichtbar, gibt es keine Meldung (man sieht die Mail ja).
  bool Function()? mailVisible;

  Timer? _timer;
  var _running = false;
  var _started = false;
  var _foreground = true;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(interval, (_) => unawaited(poll()));
    unawaited(_initialBadge().then((_) => poll()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(poll());
  }

  Future<void> _initialBadge() async {
    try {
      if (!FederSession.isUnlocked) return;
      final accounts = await MailAccounts.load();
      if (accounts.isEmpty) return;
      MailSync.updateBadge(await MailDb.instance(), accounts);
    } on Object catch (e) {
      _log.fine('Zähler beim Start nicht gesetzt: $e');
    }
  }

  /// Der Sofort-Abruf hat die Datenbank geändert: Zähler und Liste neu.
  Future<void> refreshFromDb() async {
    try {
      final accounts = await MailAccounts.load();
      if (accounts.isEmpty || !FederSession.isUnlocked) return;
      final db = await MailDb.instance();
      MailSync.updateBadge(db, accounts);
      changed.value++;
      unawaited(MailPopup.instance.check(db, accounts));
    } on Object catch (_) {}
  }

  /// Ein Abgleich aller Posteingänge. Läuft nie doppelt.
  Future<void> poll() async {
    if (_running) return;
    _running = true;
    try {
      if (!FederSession.isUnlocked) return;
      final accounts = await MailAccounts.load();
      if (accounts.isEmpty) return;
      final db = await MailDb.instance();
      // Vor dem Abruf den bekannten Stand merken.
      unawaited(MailPopup.instance.check(db, accounts));
      try {
        await db.sendDue(accounts); // zeitversetzt geplante Mails
      } on Object catch (e) {
        _log.info('Geplanter Versand fehlgeschlagen: $e');
      }
      if (stows.mailFetchMin.value <= 0) return;
      final fresh = <MailHeader>[];
      for (final a in accounts) {
        try {
          fresh.addAll(await MailSync(a, db).checkNewInInbox());
        } on Object catch (e) {
          _log.info('Abgleich ${a.label} fehlgeschlagen: $e');
        }
      }
      MailSync.updateBadge(db, accounts);
      changed.value++;
      unawaited(MailPopup.instance.check(db, accounts));
      // Läuft der Sofort-Abruf, meldet er selbst (sonst kämen Meldungen doppelt).
      if (fresh.isNotEmpty && stows.mailNotify.value && !stows.mailPush.value && !(_foreground && (mailVisible?.call() ?? false))) {
        await showMailNotice(fresh);
      }
    } on Object catch (e) {
      _log.info('Mail-Abgleich fehlgeschlagen: $e');
    } finally {
      _running = false;
    }
  }
}

/// Konten außerhalb des Sammeleingangs melden sich nicht.
List<MailHeader> mailForNotice(List<MailHeader> fresh, List<MailAccount> accounts) {
  final quiet = {for (final a in accounts) if (!a.inUnified) a.id};
  return [for (final h in fresh) if (!quiet.contains(h.acc)) h];
}

/// Sammelmeldung für neue Mails (auch aus dem Hintergrundlauf genutzt).
Future<void> showMailNotice(List<MailHeader> all) async {
  final fresh = mailForNotice(all, await MailAccounts.load());
  if (fresh.isEmpty) return;
  fresh.sort((a, b) => b.date.compareTo(a.date));
  final t = mailNoticeText(fresh, withContent: stows.mailNotifyContent.value);
  final platform = Notices.instance.platform;
  await platform.init();
  await writePopupMails(fresh, withContent: stows.mailNotifyContent.value);
  await platform.show(
    NoticeRequest(id: mailNoticeId, title: t.title, body: t.body, lines: t.lines, channel: NoticeChannel.mail, payload: const {'k': 'm'}),
  );
}
