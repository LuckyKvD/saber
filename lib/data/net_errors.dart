import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:saber/data/net/net_blocked.dart';

/// Unterscheidet „Netz ist weg oder langsam“ von echten Fehlern. Beim Netzproblem zeigt Feder keine rote
/// Fehlermeldung, sondern einen ruhigen Hinweis, behält den letzten Stand und versucht es später von selbst.
abstract class NetErrors {
  const NetErrors._();

  static DateTime? _failedAt;

  /// Für Tests austauschbar.
  static DateTime Function() clock = DateTime.now;

  /// Wie lange nach einem festgestellten Netzausfall gar nicht erst versucht wird, ins Netz zu gehen.
  static const pause = Duration(seconds: 20);

  /// Das Netz ist gerade (vor Kurzem) ausgefallen: Aufrufer gehen sofort in den Offline-Weg,
  /// statt bei jedem Versuch auf eine Zeitüberschreitung zu warten.
  static bool get recentlyOffline => _failedAt != null && clock().difference(_failedAt!) < pause;

  static void markOffline() => _failedAt = clock();

  static void markOnline() => _failedAt = null;

  static bool isOffline(Object e) {
    if (e is NetBlockedException) return true; // gesperrt = wartet, kein roter Fehler
    if (e is TimeoutException || e is SocketException || e is http.ClientException || e is HandshakeException || e is TlsException) return true;
    // Umgehüllte Fehler (Nextcloud-Bibliothek, Mail-Bibliothek) tragen die Ursache nur im Text.
    final s = e.toString().toLowerCase();
    return const [
      'socketexception',
      'failed host lookup',
      'connection refused',
      'connection reset',
      'connection closed',
      'connection timed out',
      'network is unreachable',
      'timeoutexception',
      'handshakeexception',
      'clientexception',
      'software caused connection abort',
      'broken pipe',
    ].any(s.contains);
  }

  /// Ruhiger Hinweistext; [stand] ist der Zeitpunkt des letzten erfolgreichen Abrufs oder `null`.
  static String note(DateTime? stand, {String what = 'Nextcloud'}) {
    if (stand == null) return 'Gerade kein Netz zu $what. Es wird automatisch erneut versucht.';
    final t = '${stand.hour.toString().padLeft(2, '0')}:${stand.minute.toString().padLeft(2, '0')}';
    return 'Gerade kein Netz zu $what. Angezeigt wird der Stand von $t. Es wird automatisch erneut versucht.';
  }
}
