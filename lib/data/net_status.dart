import 'dart:async';
import 'dart:io';

import 'package:feder_net/feder_net.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/offline/offline_queue.dart';

/// Merkt selbst, ob das Gerät online ist (Flugmodus, keine SIM, Roaming aus …), statt es bei jeder Aktion
/// erst mit einer Zeitüberschreitung herauszufinden. Offline: [NetErrors.recentlyOffline] bleibt gesetzt,
/// alle Stellen gehen sofort in den Offline-Weg (vormerken). Wieder online: [onReconnect] läuft einmal.
abstract class NetStatus {
  static final _log = Logger('NetStatus');
  static const _channel = MethodChannel('de.luckykvd.feder/launcher');

  /// `true` solange das System meldet, dass keine nutzbare Verbindung besteht.
  static final offline = ValueNotifier<bool>(false);

  /// Wird nach dem Wechsel von offline auf online aufgerufen (Warteschlange und geplante Mails abarbeiten).
  static Future<void> Function()? onReconnect = catchUp;

  /// `wifi`, `cell`, `roaming`, `other`, `none` oder `unknown` (noch nicht geprüft).
  static final kind = ValueNotifier<String>('unknown');

  /// Getaktete Verbindung (Handy-Hotspot, als „Mobile Daten“ eingestuftes WLAN).
  static final metered = ValueNotifier<bool>(false);

  /// Ländercode des Mobilfunknetzes der Daten-SIM (klein); leer = unbekannt.
  static final country = ValueNotifier<String>('');

  static Timer? _timer;

  static void start() {
    if (_timer != null || kIsWeb || !Platform.isAndroid) return;
    unawaited(check());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(check()));
  }

  /// Fragt das System; ein Fehler gilt als „online“ (lieber versuchen als fälschlich sperren).
  static Future<void> check() async {
    var online = true;
    try {
      final info = await FederNet.info();
      final countryBefore = country.value;
      final String t;
      if (info != null) {
        t = info.type;
        metered.value = info.metered;
        country.value = info.country;
      } else {
        t = await _channel.invokeMethod<String>('netType') ?? 'other';
      }
      final changed = kind.value != t || (info != null && countryBefore != info.country);
      kind.value = t;
      online = t != 'none';
      if (changed && NetJobs.list.value.isNotEmpty) unawaited(NetJobs.retryAllowed());
    } on Object {
      online = true;
    }
    apply(online);
  }

  /// Übernimmt einen Befund (auch für Tests).
  static void apply(bool online) {
    final was = offline.value;
    if (!online) {
      NetErrors.markOffline(); // hält die Sperre frisch, solange das System „offline“ sagt
      offline.value = true;
      return;
    }
    if (was) {
      offline.value = false;
      NetErrors.markOnline();
      _log.info('Wieder online');
      final f = onReconnect;
      if (f != null) unawaited(f().catchError((Object e) => _log.warning('Nachholen fehlgeschlagen: $e')));
    }
  }
}

/// Nach dem Wiederverbinden: wartende Änderungen übertragen und vorgemerkte Mails senden.
Future<void> catchUp() async {
  await OfflineQueue.instance.flush();
  try {
    final cal = CalRepo.instance;
    await cal.load();
    if (cal.pendingCount > 0) await cal.sync();
  } on Object {
    // Kalender noch nicht bereit: der normale Abgleich holt es später nach
  }
  try {
    final db = await MailDb.instance();
    await db.sendDue(await MailAccounts.load());
  } on Object {
    // Mail noch gesperrt oder kein Konto: später über den Hintergrunddienst
  }
}
