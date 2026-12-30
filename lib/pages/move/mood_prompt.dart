import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/move/mood_notice.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/mood_page.dart';

/// Befinden-Fenster in Feder selbst: Eine fällige, offene Abfrage erscheint auch dann,
/// wenn die Benachrichtigung ausbleibt. Nach „Später“ fragt es nach einer halben Stunde erneut.
abstract class MoodPrompt {
  static const again = Duration(minutes: 30);
  static final _later = <int, DateTime>{};
  static var _started = false, _busy = false;

  static void start() {
    if (_started) return;
    _started = true;
    void soon() => Timer(const Duration(seconds: 2), () => unawaited(check()));
    WidgetsBinding.instance.addObserver(_Resume(soon));
    Timer.periodic(const Duration(minutes: 1), (_) => unawaited(check()));
    Timer(const Duration(seconds: 8), () => unawaited(check()));
  }

  @visibleForTesting
  static void reset() => _later.clear();

  static Future<void> check({MoveRepo? repo, BuildContext? context, DateTime? now}) async {
    if (_busy || stows.popupDnd.value || FederDock.suppressed) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _busy = true;
    try {
      final r = repo ?? MoveService.repo;
      await r.load();
      if (!r.loaded) return;
      final at = now ?? DateTime.now();
      final due = MoodNotices.due(r, at);
      if (due == null || (_later[due.id]?.isAfter(at) ?? false)) return;
      final ctx = context ?? kinoNavigatorKey.currentState?.overlay?.context;
      if (ctx == null || !ctx.mounted) return;
      _later[due.id] = at.add(again);
      await showMoodDialog(ctx, r, due.day, due.slot);
    } on Object {
      // Nächster Versuch beim nächsten Takt.
    } finally {
      _busy = false;
    }
  }
}

class _Resume extends WidgetsBindingObserver {
  _Resume(this.run);
  final void Function() run;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) run();
  }
}
