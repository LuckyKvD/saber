import 'package:logging/logging.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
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
    if (stows.mailFetchMin.value <= 0 || !FederSession.isUnlocked) return true;
    final accounts = await MailAccounts.load();
    if (accounts.isEmpty) return true;
    final db = await MailDb.instance();
    final fresh = <MailHeader>[];
    for (final a in accounts) {
      try {
        fresh.addAll(await MailSync(a, db).checkNewInInbox());
      } on Object catch (e) {
        _log.warning('Abruf eines Kontos fehlgeschlagen: $e');
      }
    }
    if (fresh.isEmpty || !stows.mailNotify.value) return true;
    fresh.sort((a, b) => b.date.compareTo(a.date));
    final t = mailNoticeText(fresh, withContent: stows.mailNotifyContent.value);
    final platform = Notices.instance.platform;
    await platform.init();
    await platform.show(
      NoticeRequest(id: mailNoticeId, title: t.title, body: t.body, lines: t.lines, channel: NoticeChannel.mail, payload: const {'k': 'm'}),
    );
    return true;
  } on Object catch (e, st) {
    _log.warning('Mail-Abruf im Hintergrund fehlgeschlagen: $e', e, st);
    return false;
  }
}
