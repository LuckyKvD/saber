import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/home.dart';

/// Erinnert beim Start an die Gesamtsicherung, wenn die letzte länger als eingestellt zurückliegt.
abstract final class GesamtsicherungReminder {
  /// Wahlmöglichkeiten in Tagen; 0 = aus.
  static const choices = [0, 7, 14, 30, 90];

  /// Ob erinnert werden soll. [last] und [asked] sind ISO-Zeiten (UTC) oder leer.
  /// Nie öfter als einmal in 24 Stunden; ohne bisherige Sicherung zählt die Erinnerung ab dem ersten Start.
  static bool due({required String last, required String asked, required DateTime now, required int days}) {
    if (days <= 0) return false;
    final askedAt = DateTime.tryParse(asked);
    if (askedAt != null && now.difference(askedAt) < const Duration(hours: 24)) return false;
    final lastAt = DateTime.tryParse(last);
    if (lastAt == null) return true;
    return now.difference(lastAt) >= Duration(days: days);
  }

  static String label(int days) => days <= 0 ? 'Aus' : 'Nach $days Tagen';

  static var _done = false;

  /// Einmal pro App-Start, nach dem Aufbau der Oberfläche.
  static Future<void> check() async {
    if (_done) return;
    await Future.wait([stows.gesamtRemindDays.waitUntilRead(), stows.gesamtLast.waitUntilRead(), stows.gesamtRemindAsked.waitUntilRead()]);
    _done = true;
    // Ohne Anmeldung und entsperrten Schlüssel gibt es keine Sicherung zu erinnern.
    if (!stows.loggedIn || !FederSession.isUnlocked) return;
    final now = DateTime.now().toUtc();
    if (!due(last: stows.gesamtLast.value, asked: stows.gesamtRemindAsked.value, now: now, days: stows.gesamtRemindDays.value)) return;
    final ctx = kinoNavigatorKey.currentState?.overlay?.context;
    if (ctx == null || !ctx.mounted) return;
    stows.gesamtRemindAsked.value = now.toIso8601String();
    final last = DateTime.tryParse(stows.gesamtLast.value);
    final text = last == null ? 'Es gibt noch keine Gesamtsicherung.' : 'Die letzte Gesamtsicherung ist ${now.difference(last).inDays} Tage alt.';
    final go = await showDialog<bool>(useRootNavigator: false, 
      context: ctx,
      builder: (c) => AlertDialog(
        key: const Key('gesamt-reminder'),
        icon: const Icon(Icons.enhanced_encryption),
        title: const Text('Gesamtsicherung'),
        content: Text('$text Jetzt eine verschlüsselte Sicherung erstellen?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Später')),
          FilledButton(key: const Key('gesamt-reminder-go'), onPressed: () => Navigator.pop(c, true), child: const Text('Zu den Einstellungen')),
        ],
      ),
    );
    if (go == true && ctx.mounted) GoRouter.of(ctx).go('${RoutePaths.prefixOfHome}/${HomePage.settingsSubpage}');
  }
}
