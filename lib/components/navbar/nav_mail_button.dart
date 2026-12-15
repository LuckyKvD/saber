import 'package:material_ui/material_ui.dart';
import 'package:saber/components/mail_pip.dart';
import 'package:saber/data/mail/mail_badge.dart';

/// Mail-Knopf für die obere Leiste: öffnet und schließt das Mail-Schwebefenster.
/// Die Zahl zeigt die ungelesenen Mails; ohne eingerichtetes Postfach bleibt der Knopf unsichtbar.
class NavMailButton extends StatelessWidget {
  const NavMailButton({super.key, this.color = const Color(0xFFD9DFEA)});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int?>(
      valueListenable: MailBadge.unread,
      builder: (_, unread, __) {
        if (unread == null) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: MailPip.openNotifier,
          builder: (_, open, __) => IconButton(
            key: const Key('nav-mail'),
            tooltip: open ? 'Mail-Fenster schließen' : 'Mail-Fenster öffnen',
            visualDensity: VisualDensity.compact,
            onPressed: MailPip.toggle,
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: Icon(open ? Icons.mail : Icons.mail_outline, color: color),
            ),
          ),
        );
      },
    );
  }
}
