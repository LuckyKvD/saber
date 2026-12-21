import 'package:logging/logging.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/search/mail_text_index.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/prefs.dart';

final _log = Logger('MailBackground');

/// Name des Hintergrundauftrags für den Mail-Abruf.
const mailTaskName = 'feder-mail';

/// Feste Id der Sammelmeldung für neue Mails.
const mailNoticeId = 2;

/// Text der Sammelmeldung. Ohne [withContent] nur die Anzahl.
({String title, String body, List<String> lines}) mailNoticeText(List<MailHeader> fresh, {required bool withContent, int maxLines = 6}) {
  final n = fresh.length;
  if (!withContent) return (title: n == 1 ? 'Neue E-Mail' : '$n neue E-Mails', body: 'Feder-Post', lines: const []);
  if (n == 1) {
    final h = fresh.first;
    return (title: h.fromLabel, body: h.subject.isEmpty ? '(kein Betreff)' : h.subject, lines: const []);
  }
  return (
    title: '$n neue E-Mails',
    body: 'Feder-Post',
    lines: [for (final h in fresh.take(maxLines)) '${h.fromLabel}: ${h.subject.isEmpty ? '(kein Betreff)' : h.subject}'],
  );
}

/// Hintergrundlauf: Posteingänge aller Konten abgleichen und neue Mails melden.
/// `false` = WorkManager soll später erneut versuchen.
Future<bool> runMailBackground() async {
  try {
    await prepareNoticeIsolate();
    await Future.wait([
      stows.mailAccounts.waitUntilRead(),
      stows.mailFetchMin.waitUntilRead(),
      stows.mailNotify.waitUntilRead(),
      stows.mailNotifyContent.waitUntilRead(),
      stows.mailPrefetch.waitUntilRead(),
      stows.mailCacheMb.waitUntilRead(),
    ]);
    if (!FederSession.isUnlocked) return true;
    final accounts = await MailAccounts.load();
    if (accounts.isEmpty) return true;
    final db = await MailDb.instance();
    try {
      await db.sendDue(accounts); // zeitversetzt geplante Mails
    } on Object catch (e) {
      _log.warning('Geplanter Versand fehlgeschlagen: $e');
    }
    try {
      // Suchindex über den Text der schon gespeicherten Mails weiterführen (rein lokal, ohne Netz).
      final idx = await MailTextIndex.open();
      await idx.update(db, await MailCache.instance(), budget: const Duration(seconds: 40), maxNew: 3000);
    } on Object catch (e) {
      _log.warning('Mailtext-Index: $e');
    }
    if (stows.mailFetchMin.value <= 0) return true;
    final fresh = <MailHeader>[];
    final errors = <String>[];
    for (final a in accounts) {
      try {
        fresh.addAll(await MailSync(a, db).checkNewInInbox());
      } on Object catch (e) {
        errors.add('$e');
        _log.warning('Abruf eines Kontos fehlgeschlagen: $e');
      }
    }
    // Für die Anzeige in „Abruf und Meldungen“ (Einstellungen sind hier nur lesbar).
    db.setValue('bg:last', '${DateTime.now().millisecondsSinceEpoch}|${fresh.length}|${errors.isEmpty ? '' : errors.first}');
    if (fresh.isEmpty || !stows.mailNotify.value) return true;
    await showMailNotice(fresh);
    return true;
  } on Object catch (e, st) {
    _log.warning('Mail-Abruf im Hintergrund fehlgeschlagen: $e', e, st);
    return false;
  }
}
