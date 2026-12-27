import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/components/notify/due_dialog.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/prefs.dart';

/// Feder: Zeigt bei offener App ein Fenster in der Mitte, sobald ein Termin oder eine Aufgabe
/// fällig wird (zusätzlich zur Systemmeldung). Prüft alle 20 Sekunden und beim Zurückkehren in die App.
class DuePopup with WidgetsBindingObserver {
  DuePopup._();
  static final instance = DuePopup._();
  static final _log = Logger('DuePopup');

  Timer? _timer;
  var _showing = false;
  var _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(check()));
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _arm();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Zeigt fällige Erinnerungen nacheinander. Gleichzeitig nur ein Fenster.
  Future<void> check() async {
    if (_showing || !stows.noticeDialog.value || stows.popupDnd.value) return;
    _showing = true;
    try {
      final n = Notices.instance;
      for (var guard = 0; guard < 8; guard++) {
        final due = [
          for (final d in await n.dueNow())
            if (PopupRules.allows(d.isTask ? PopupKind.task : PopupKind.event)) d,
        ];
        if (due.isEmpty) return;
        final ctx = kinoNavigatorKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) return;
        final item = due.first;
        final choice = await showDueDialog(ctx, item);
        switch (choice) {
          case DueDone():
            await n.answerDue(item, done: true);
          case DueSnooze(:final by):
            await n.snoozeDue(item, by);
          case DueOk():
          case null:
            await n.answerDue(item);
        }
      }
    } on Object catch (e, st) {
      _log.warning('Erinnerungsfenster: $e', e, st);
    } finally {
      _showing = false;
    }
  }
}
