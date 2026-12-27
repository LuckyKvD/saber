import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/message_alert.dart';
import 'package:saber/data/notify/popup_rules.dart';

/// Großes Fenster bei neuer Nachricht einer vom Nutzer gewählten App (WhatsApp, Signal ...), wie das
/// Erinnerungsfenster: nur bei offener Feder (also auch auf dem Startbildschirm), nie bei gesperrter App,
/// nie über anderen Apps. Absender und Text bleiben im Arbeitsspeicher und werden nirgends gespeichert.
class MessagePopup {
  MessagePopup._();
  static final instance = MessagePopup._();

  final _dedupe = MessageDedupe();
  final _queue = <MessageAlert>[];
  var _showing = false;
  var _started = false;

  void start() {
    if (_started) return;
    _started = true;
    LauncherApi.onMessage = _incoming;
  }

  void _incoming(MessageAlert m) {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    if (AppLock.isLocked.value || !PopupRules.allows(PopupKind.apps)) return;
    if (!_dedupe.accept(m, DateTime.now())) return;
    if (_queue.length >= 5) _queue.removeAt(0);
    _queue.add(m);
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_showing) return;
    _showing = true;
    try {
      while (_queue.isNotEmpty) {
        final m = _queue.removeAt(0);
        final ctx = kinoNavigatorKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) return;
        final open = await showDialog<bool>(useRootNavigator: false, 
          context: ctx,
          barrierDismissible: false,
          builder: (_) => MessageDialog(alert: m),
        );
        if (open == true) {
          for (final a in LauncherApi.apps.value) {
            if (a.package == m.package) {
              await LauncherApi.launch(a);
              break;
            }
          }
        }
      }
    } finally {
      _showing = false;
    }
  }
}

class MessageDialog extends StatelessWidget {
  const MessageDialog({super.key, required this.alert});

  final MessageAlert alert;

  String get _appLabel {
    for (final a in LauncherApi.apps.value) {
      if (a.package == alert.package) return a.label;
    }
    return alert.package;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('message-dialog'),
      icon: Icon(Icons.chat_bubble_outline, color: cs.primary, size: 32),
      title: Text(alert.title.isEmpty ? _appLabel : alert.title, textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_appLabel, style: Theme.of(context).textTheme.labelMedium),
          if (alert.text.isNotEmpty) ...[
            const SizedBox(height: 12),
            Flexible(child: SingleChildScrollView(child: Text(alert.text, maxLines: 12, overflow: TextOverflow.ellipsis))),
          ],
        ],
      ),
      actions: [
        TextButton(key: const Key('message-later'), onPressed: () => Navigator.pop(context, false), child: const Text('Später')),
        FilledButton(key: const Key('message-open'), onPressed: () => Navigator.pop(context, true), child: const Text('Öffnen')),
      ],
    );
  }
}
