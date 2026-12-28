import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';

/// Je Konto: Zähler oben sowie Sammeleingang mit Meldungen. Speichert sofort, ohne neue Anmeldung.
Future<void> showMailCounts(BuildContext context) async {
  var list = await MailAccounts.load();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        void change(MailAccount a) {
          setState(() => list = [for (final x in list) x.id == a.id ? a : x]);
          unawaited(MailAccounts.save(list));
        }

        return AlertDialog(
          key: const Key('mail-counts'),
          title: const Text('Zähler und Meldungen'),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final a in list) ...[
                  Text(a.label, style: Theme.of(c).textTheme.titleSmall),
                  SwitchListTile(
                    key: Key('count-badge-${a.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Zähler oben'),
                    value: a.countBadge,
                    onChanged: (v) => change(a.copyWith(countBadge: v)),
                  ),
                  SwitchListTile(
                    key: Key('count-unified-${a.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sammeleingang und Meldungen'),
                    value: a.inUnified,
                    onChanged: (v) => change(a.copyWith(inUnified: v)),
                  ),
                  const Divider(),
                ],
              ],
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Fertig'))],
        );
      },
    ),
  );
}
