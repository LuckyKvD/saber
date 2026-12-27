import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/notify/popup_rules.dart';

/// Fenster bei neuen Artikeln; von Haus aus aus.
Future<void> showNewsPopup(String title, List<String> lines, VoidCallback open) async {
  if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value || !PopupRules.allows(PopupKind.news)) return;
  final ctx = kinoNavigatorKey.currentState?.overlay?.context;
  if (ctx == null || !ctx.mounted) return;
  final go = await showDialog<bool>(
    useRootNavigator: false,
    context: ctx,
    builder: (d) => AlertDialog(
      key: const Key('news-dialog'),
      title: Text(title),
      content: SingleChildScrollView(child: Text(lines.take(6).join('\n'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Später')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Öffnen')),
      ],
    ),
  );
  if (go == true) open();
}
