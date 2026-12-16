import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/prefs.dart';

/// Sperre für das Netz: Feder lädt nur über die erlaubten Verbindungen (WLAN immer, Mobilfunk und
/// Roaming nur, wenn es in den Einstellungen erlaubt ist). Der Fehler ist eine [SocketException],
/// damit alle Stellen ihn wie „kein Netz“ behandeln (ruhiger Hinweis, vormerken, später erneut).
class NetBlocked extends SocketException {
  NetBlocked(super.message);
}

abstract class NetPolicy {
  const NetPolicy._();

  /// Für Tests austauschbar.
  static DateTime Function() clock = DateTime.now;

  static DateTime? _allowUntil;

  /// Text des Hinweises, der unten eingeblendet wird (oder `null`).
  static final banner = ValueNotifier<String?>(null);
  static DateTime? _lastBanner;

  /// Entscheidung nach Verbindungsart: `null` heißt erlaubt, sonst der Grund.
  /// [kind] ist `wifi`, `cell`, `roaming`, `other`, `none` oder `unknown`.
  static String? decide({required String kind, required bool mobile, required bool roaming}) {
    switch (kind) {
      case 'cell':
        return mobile ? null : 'Mobilfunk ist für Feder gesperrt.';
      case 'roaming':
        if (!mobile) return 'Mobilfunk ist für Feder gesperrt.';
        return roaming ? null : 'Roaming ist für Feder gesperrt.';
      default:
        return null;
    }
  }

  /// Verbindungen im eigenen Netz (Handy selbst, WLAN-Geräte) kosten kein Datenvolumen.
  static bool isLocalHost(String host) {
    if (host == 'localhost') return true;
    final a = InternetAddress.tryParse(host);
    if (a == null) return false;
    if (a.isLoopback || a.isLinkLocal) return true;
    if (a.type != InternetAddressType.IPv4) return false;
    final b = a.rawAddress;
    return b[0] == 10 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31);
  }

  static bool get tempAllowed => _allowUntil != null && clock().isBefore(_allowUntil!);

  /// Grund, warum gerade nicht geladen werden darf, oder `null`.
  static String? blockedReason() {
    if (tempAllowed) return null;
    return decide(kind: NetStatus.kind.value, mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value);
  }

  /// Wirft [NetBlocked], wenn nicht geladen werden darf.
  static void ensure() {
    final r = blockedReason();
    if (r == null) return;
    announce(r);
    throw NetBlocked('$r (Einstellungen, Abschnitt Netzwerk)');
  }

  /// Blendet den Hinweis ein (höchstens einmal pro Minute, damit es nicht ständig aufpoppt).
  static void announce(String reason) {
    final now = clock();
    if (_lastBanner != null && now.difference(_lastBanner!) < const Duration(seconds: 60)) return;
    _lastBanner = now;
    banner.value = reason;
  }

  /// Für eine begrenzte Zeit trotz Sperre laden.
  static void allowFor(Duration d) {
    _allowUntil = clock().add(d);
    banner.value = null;
  }

  static void dismiss() => banner.value = null;

  /// Für Tests.
  static void reset() {
    _allowUntil = null;
    _lastBanner = null;
    banner.value = null;
  }
}
