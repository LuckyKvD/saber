import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/mail/server_check_page.dart';

/// Chip „E-Mail“ im Organizer. Phase 1 beginnt mit dem Server-Check;
/// Konten und Posteingang folgen.
class MailHome extends StatelessWidget {
  const MailHome({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mail_outline, size: 48),
          const SizedBox(height: 12),
          const Text(
            'E-Mail folgt. Hier erscheinen später deine privaten IMAP-Postfächer.',
            key: Key('org-mail-soon'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('mail-server-check'),
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Server prüfen'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerCheckPage())),
          ),
        ],
      ),
    ),
  );
}
