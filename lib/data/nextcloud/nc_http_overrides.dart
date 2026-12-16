import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/net_policy.dart';
import 'package:saber/data/prefs.dart';

class NcHttpOverrides extends HttpOverrides {
  static String? temporarilyExemptHost;

  /// Temporarily accept a self-signed certificate from [uri]
  /// (if [stows.allowInsecureConnections] is true),
  /// before you set Prefs.url.
  static void tempAcceptBadCertificateFrom(Uri uri) {
    temporarilyExemptHost = uri.host;
  }

  static final log = Logger('NcHttpOverrides');

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = badCertificateCallback
      ..connectionFactory = connect;
  }

  /// Baut die Verbindung auf, außer die Netz-Einstellung sperrt die aktuelle Verbindung
  /// (Mobilfunk oder Roaming). Das eigene Netz (Handy selbst, WLAN-Geräte) ist nie gesperrt.
  static Future<ConnectionTask<Socket>> connect(Uri uri, String? proxyHost, int? proxyPort) {
    final host = proxyHost ?? uri.host;
    if (!NetPolicy.isLocalHost(host)) {
      final why = NetPolicy.blockedReason();
      if (why != null) {
        NetPolicy.announce(why);
        return Future.error(NetBlocked('$why (Einstellungen, Abschnitt Netzwerk)'));
      }
    }
    return Socket.startConnect(host, proxyPort ?? uri.port);
  }

  // Called when encountering a self-signed certificate.
  // Returns true if the certificate should be accepted,
  // false if it should be rejected.
  static bool badCertificateCallback(
    X509Certificate cert,
    String host,
    int port,
  ) {
    if (!stows.allowInsecureConnections.loaded || !stows.url.loaded) {
      log.severe(
        'The Prefs [allowInsecureConnections] or [url] are not loaded yet. Make sure to await pref.waitUntilRead() for both.',
      );
      return false;
    }

    if (host == Uri.tryParse(stows.url.value)?.host ||
        host == temporarilyExemptHost) {
      // Allow self-signed certificates for self-hosted Nextcloud servers
      return stows.allowInsecureConnections.value;
    } else {
      // Reject insecure certificates from other hosts
      return false;
    }
  }
}
