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

  /// Farbe je Art, damit man Mail und Nachricht auf einen Blick trennt.
  static Color colorOf(IconData icon) => switch (icon) {
    Icons.mail_outline => const Color(0xFF3B7DDD),
    Icons.chat_bubble_outline => const Color(0xFF2E9E6B),
    _ => const Color(0xFFD9822B),
  };

  @override
  Widget build(BuildContext context) {
    final popup = CollectedPopup.instance;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    void act(PopupEntry e, Future<void> Function() action) {
      popup.remove(e.id);
      Navigator.pop(context, action);
    }

    const compact = ButtonStyle(visualDensity: VisualDensity.compact);
    Widget card(int i, PopupEntry e) {
      final color = colorOf(e.icon);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: cs.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: cs.outlineVariant)),
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4))),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(radius: 18, backgroundColor: color.withValues(alpha: 0.16), child: Icon(e.icon, size: 20, color: color)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            if (e.text.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(e.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: Key('popup-remove-$i'),
                        tooltip: 'Wegdrücken',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          popup.remove(e.id);
                          if (popup.entries.value.isEmpty) Navigator.pop(context);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      FilledButton.tonalIcon(key: Key('popup-open-$i'), style: compact, onPressed: () => act(e, e.open), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Öffnen')),
                      if (e.reply case final reply?)
                        TextButton.icon(key: Key('popup-reply-$i'), style: compact, onPressed: () => act(e, reply), icon: const Icon(Icons.reply, size: 16), label: const Text('Antworten')),
                      if (e.forward case final forward?)
                        TextButton.icon(key: Key('popup-forward-$i'), style: compact, onPressed: () => act(e, forward), icon: const Icon(Icons.forward, size: 16), label: const Text('Weiterleiten')),
                      if (e.delete case final delete?)
                        TextButton.icon(
                          key: Key('popup-delete-$i'),
                          style: TextButton.styleFrom(foregroundColor: cs.error, visualDensity: VisualDensity.compact),
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            popup.remove(e.id);
                            final empty = popup.entries.value.isEmpty;
                            await delete(context);
                            if (empty && navigator.mounted) navigator.pop();
                          },
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: const Text('Löschen'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ValueListenableBuilder(
      valueListenable: popup.entries,
      builder: (context, list, _) => AlertDialog(
        key: const Key('collected-dialog'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        title: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [cs.primary, cs.tertiary], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Icon(Icons.notifications_active_outlined, size: 22, color: cs.onPrimary),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(list.length == 1 ? '1 neue Nachricht' : '${list.length} neue Nachrichten', style: theme.textTheme.titleLarge)),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final (i, e) in list.reversed.indexed) card(i, e)],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            key: const Key('popup-clear'),
            onPressed: () {
              popup.entries.value = const [];
              Navigator.pop(context);
            },
            icon: const Icon(Icons.done_all, size: 18),
            label: const Text('Alle wegdrücken'),
          ),
          FilledButton.icon(
            key: const Key('popup-later'),
            onPressed: () async {
              final navigator = Navigator.of(context);
              final wait = await showLaterDialog(context);
              if (wait == null) return;
              popup.remindIn = wait;
              navigator.pop();
            },
            icon: const Icon(Icons.schedule, size: 18),
            label: const Text('Später'),
          ),
        ],
      ),
    );
  }
}
