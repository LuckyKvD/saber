import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/message_alert.dart';
import 'package:saber/data/notify/collected_popup.dart';
import 'package:saber/data/notify/popup_rules.dart';

/// Neue Nachrichten gewählter Apps (WhatsApp, Signal ...) im gemeinsamen Fenster: nur bei offener Feder (also auch auf dem Startbildschirm), nie bei gesperrter App,
/// nie über anderen Apps. Absender und Text bleiben im Arbeitsspeicher und werden nirgends gespeichert.
class MessagePopup {
  MessagePopup._();
  static final instance = MessagePopup._();

  final _dedupe = MessageDedupe();
  var _started = false;
  var _number = 0;

  void start() {
    if (_started) return;
    _started = true;
    LauncherApi.onMessage = _incoming;
  }

  void _incoming(MessageAlert m) {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    if (AppLock.isLocked.value || !PopupRules.allows(PopupKind.apps)) return;
    if (!_dedupe.accept(m, DateTime.now())) return;
    final app = LauncherApi.apps.value.where((a) => a.package == m.package).firstOrNull;
    final label = app?.label ?? m.package;
    unawaited(
      CollectedPopup.instance.add([
        PopupEntry(
          id: 'app-${_number++}',
          icon: Icons.chat_bubble_outline,
          title: m.title.isEmpty ? label : '${m.title} · $label',
          text: m.text,
          open: () async {
            if (app != null) await LauncherApi.launch(app);
          },
        ),
      ]),
    );
  }
}
