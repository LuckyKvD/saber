import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Unterscheidet „Netz ist weg oder langsam“ von echten Fehlern. Beim Netzproblem zeigt Feder keine rote
/// Fehlermeldung, sondern einen ruhigen Hinweis, behält den letzten Stand und versucht es später von selbst.
abstract class NetErrors {
  const NetErrors._();

  static bool isOffline(Object e) {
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
