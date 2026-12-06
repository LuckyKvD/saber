import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Feder-Telefon: wählt direkt (Berechtigung CALL_PHONE). Verweigert der Nutzer die
/// Berechtigung oder schlägt der Anruf fehl, öffnet sich ersatzweise der normale Wähler.
class Phone {
  Phone._();

  static const _ch = MethodChannel('de.luckykvd.feder/phone');

  /// `tel:`-konforme Nummer: `#` muss als %23 kodiert werden, sonst bricht die Nummer ab.
  static String telNumber(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9+*#]'), '').replaceAll('#', '%23');

  static Future<bool> call(String number) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+*#]'), '');
    if (clean.isEmpty) return false;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final ok = await _ch.invokeMethod<bool>('call', {'number': clean});
        if (ok ?? false) return true;
      } on Object {
        // weiter mit dem Wähler
      }
    }
    return launchUrl(Uri.parse('tel:${telNumber(number)}'));
  }
}
