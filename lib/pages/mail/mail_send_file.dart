import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';

/// Öffnet eine neue Mail mit [bytes] als Anhang (z. B. eine unterschriebene PDF aus der Lesestube).
/// Betreff und Dateiname stammen aus [name]; den Empfänger trägt der Nutzer ein.
Future<void> sendFileByMail(BuildContext context, String name, Uint8List bytes, {String mime = 'application/pdf'}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final accounts = await MailAccounts.load();
  if (accounts.isEmpty) {
    messenger?.showSnackBar(const SnackBar(content: Text('Es ist noch kein Mailkonto eingerichtet.')));
    return;
  }
  final db = await MailDb.instance();
  if (!context.mounted) return;
  final fileName = name.contains('.') ? name : '$name.pdf';
  await openMailCompose(
    context,
    accounts: accounts,
    db: db,
    draft: ComposeDraft(
      accountId: accounts.first.id,
      subject: fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), ''),
      attachments: [ComposeAttachment(fileName, bytes, mime: mime)],
    ),
  );
}
