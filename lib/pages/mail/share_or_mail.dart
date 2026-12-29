import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_player_service.dart' show kinoNavigatorKey;
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:share_plus/share_plus.dart';

Future<List<MailAccount>> _accounts() async {
  try {
    return await MailAccounts.load();
  } on Object {
    return const [];
  }
}

/// Vor jedem Teilen: als neue Mail mit Anhang oder wie bisher über Android.
/// Ohne Mailkonto wird nicht gefragt. [system] ersetzt das Teilen über Android.
Future<void> shareOrMail(BuildContext? context, ShareParams params, {Future<void> Function()? system}) async {
  Future<void> android() async {
    if (system != null) return system();
    await SharePlus.instance.share(params);
  }

  final accounts = await _accounts();
  final ctx = context != null && context.mounted ? context : kinoNavigatorKey.currentContext;
  if (accounts.isEmpty || ctx == null || !ctx.mounted) return android();
  final way = await showDialog<String>(
    context: ctx,
    useRootNavigator: false,
    builder: (d) => SimpleDialog(
      title: const Text('Wie weitergeben?'),
      children: [
        ListTile(key: const Key('share-mail'), leading: const Icon(Icons.mail_outline), title: const Text('Per E-Mail senden'), onTap: () => Navigator.pop(d, 'mail')),
        ListTile(key: const Key('share-system'), leading: const Icon(Icons.share_outlined), title: const Text('Teilen …'), onTap: () => Navigator.pop(d, 'share')),
      ],
    ),
  );
  if (way == null) return;
  if (way == 'share') return android();
  if (!ctx.mounted) return;
  final files = <ComposeAttachment>[];
  for (final f in params.files ?? const <XFile>[]) {
    files.add(ComposeAttachment(f.name, await f.readAsBytes(), mime: f.mimeType));
  }
  if (!ctx.mounted) return;
  await _compose(ctx, accounts, files, subject: params.subject, text: params.text);
}

/// Neue Mail mit den Dateien unter [paths] als Anhang (z. B. aus einer anderen App an Feder geteilt).
Future<void> mailFiles(BuildContext context, List<String> paths) async {
  final accounts = await _accounts();
  if (!context.mounted) return;
  if (accounts.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Es ist noch kein Mailkonto eingerichtet.')));
    return;
  }
  final files = <ComposeAttachment>[];
  try {
    for (final path in paths) {
      files.add(ComposeAttachment(path.split('/').last, await File(path).readAsBytes()));
    }
  } on FileSystemException {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Die Datei ließ sich nicht lesen.')));
    return;
  }
  if (context.mounted) await _compose(context, accounts, files);
}

Future<void> _compose(BuildContext context, List<MailAccount> accounts, List<ComposeAttachment> files, {String? subject, String? text}) async {
  final db = await MailDb.instance();
  if (!context.mounted) return;
  await openMailCompose(
    context,
    accounts: accounts,
    db: db,
    draft: ComposeDraft(
      accountId: accounts.first.id,
      subject: subject ?? (files.isEmpty ? '' : files.first.name.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '')),
      deltaJson: text == null || text.isEmpty
          ? null
          : jsonEncode([
              {'insert': '$text\n'},
            ]),
      attachments: files,
    ),
  );
}
