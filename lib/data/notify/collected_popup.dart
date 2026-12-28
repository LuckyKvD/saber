import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/notify/later_dialog.dart';
import 'package:saber/data/prefs.dart';

/// Eine Zeile im gemeinsamen Fenster.
class PopupEntry {
  const PopupEntry({required this.id, required this.icon, required this.title, required this.text, required this.open, this.reply, this.forward, this.delete, this.stillNew});

  final String id, title, text;
  final IconData icon;
  final Future<void> Function() open;
  final Future<void> Function()? reply, forward;

  /// Löscht sofort, das Fenster bleibt offen.
  final Future<void> Function(BuildContext context)? delete;

  /// `false`: inzwischen gelesen oder gelöscht, fällt beim erneuten Zeigen weg.
  final bool Function()? stillNew;
}

/// Alle neuen Nachrichten stehen in EINEM Fenster; Neues kommt unten in die offene Liste dazu.
class CollectedPopup {
  CollectedPopup._();
  static final instance = CollectedPopup._();
  static const max = 200;

  final entries = ValueNotifier<List<PopupEntry>>(const []);
  var _showing = false;
  Timer? _again;
  DateTime? _due;

  /// Für das nächste „Später“ gewählt.
  Duration remindIn = const Duration(minutes: 30);

  /// Darf das Fenster jetzt erscheinen (entsperrt, nicht „Nicht stören“)?
  static bool Function() allowed = () => !AppLock.isLocked.value && !stows.popupDnd.value;

  /// Gelesene, beantwortete und gelöschte Mails fliegen raus.
  void prune() {
    final rest = [for (final e in entries.value) if (e.stillNew?.call() ?? true) e];
    if (rest.length != entries.value.length) entries.value = rest;
  }

  void _stop() {
    _again?.cancel();
    _again = null;
  }

  void _remind() {
    _stop();
    if (entries.value.isEmpty) return;
    _due = DateTime.now().add(remindIn);
    remindIn = const Duration(minutes: 30);
    // Mit der Uhr verglichen: ein langer Schlaf des Geräts verschiebt nichts.
    _again = Timer.periodic(const Duration(seconds: 20), (_) {
      if (DateTime.now().isBefore(_due!) || !allowed()) return;
      _stop();
      prune();
      if (entries.value.isNotEmpty) unawaited(add(const []));
    });
  }

  void remove(String id) => entries.value = [for (final e in entries.value) if (e.id != id) e];

  Future<void> add(Iterable<PopupEntry> more) async {
    final ids = {for (final e in more) e.id};
    final all = [for (final e in entries.value) if (!ids.contains(e.id)) e, ...more];
    entries.value = all.length > max ? all.sublist(all.length - max) : all;
    if (_showing) return;
    _stop();
    _showing = true;
    try {
      while (entries.value.isNotEmpty) {
        final ctx = kinoNavigatorKey.currentState?.overlay?.context;
        if (ctx == null || !ctx.mounted) return;
        final action = await showDialog<Future<void> Function()>(
          useRootNavigator: false,
          context: ctx,
          barrierDismissible: false,
          builder: (_) => const CollectedDialog(),
        );
        // „Später“ (oder weggetippt): Einträge bleiben und melden sich wieder.
        if (action == null) return _remind();
        await action();
      }
    } finally {
      _showing = false;
    }
  }
}

class CollectedDialog extends StatelessWidget {
  const CollectedDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final popup = CollectedPopup.instance;
    final theme = Theme.of(context);
    void act(PopupEntry e, Future<void> Function() action) {
      popup.remove(e.id);
      Navigator.pop(context, action);
    }

    return ValueListenableBuilder(
      valueListenable: popup.entries,
      builder: (context, list, _) => AlertDialog(
        key: const Key('collected-dialog'),
        title: Text(list.length == 1 ? '1 neue Nachricht' : '${list.length} neue Nachrichten'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in list.reversed.indexed) ...[
                  if (i > 0) const Divider(),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(e.icon, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.title, style: theme.textTheme.titleSmall),
                            if (e.text.isNotEmpty) Text(e.text, maxLines: 3, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      IconButton(key: Key('popup-remove-$i'), tooltip: 'Wegdrücken', icon: const Icon(Icons.close), onPressed: () {
                        popup.remove(e.id);
                        if (popup.entries.value.isEmpty) Navigator.pop(context);
                      }),
                    ],
                  ),
                  Wrap(
                    children: [
                      TextButton(key: Key('popup-open-$i'), onPressed: () => act(e, e.open), child: const Text('Öffnen')),
                      if (e.reply case final reply?) TextButton(key: Key('popup-reply-$i'), onPressed: () => act(e, reply), child: const Text('Antworten')),
                      if (e.forward case final forward?) TextButton(key: Key('popup-forward-$i'), onPressed: () => act(e, forward), child: const Text('Weiterleiten')),
                      if (e.delete case final delete?)
                        TextButton(
                          key: Key('popup-delete-$i'),
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            popup.remove(e.id);
                            final empty = popup.entries.value.isEmpty;
                            await delete(context);
                            if (empty && navigator.mounted) navigator.pop();
                          },
                          child: Text('Löschen', style: TextStyle(color: theme.colorScheme.error)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('popup-clear'),
            onPressed: () {
              popup.entries.value = const [];
              Navigator.pop(context);
            },
            child: const Text('Alle wegdrücken'),
          ),
          FilledButton(
            key: const Key('popup-later'),
            onPressed: () async {
              final navigator = Navigator.of(context);
              final wait = await showLaterDialog(context);
              if (wait == null) return;
              popup.remindIn = wait;
              navigator.pop();
            },
            child: const Text('Später'),
          ),
        ],
      ),
    );
  }
}
