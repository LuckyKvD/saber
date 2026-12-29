import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';
import 'package:url_launcher/url_launcher.dart';

/// Eine SIM-Karte des Telefons (Kennung und Name von Android).
class PhoneSim {
  const PhoneSim({required this.id, required this.label});

  final String id;
  final String label;

  static PhoneSim? fromMap(Object? m) {
    if (m is! Map) return null;
    final id = m['id'];
    if (id is! String || id.isEmpty) return null;
    final label = m['label'];
    return PhoneSim(id: id, label: label is String && label.trim().isNotEmpty ? label.trim() : 'SIM');
  }
}

/// Feder-Telefon: wählt direkt (Berechtigung CALL_PHONE). Verweigert der Nutzer die
/// Berechtigung oder schlägt der Anruf fehl, öffnet sich ersatzweise der normale Wähler.
class Phone {
  Phone._();

  static const _ch = MethodChannel('de.luckykvd.feder/phone');

  /// `tel:`-konforme Nummer: `#` muss als %23 kodiert werden, sonst bricht die Nummer ab.
  static String telNumber(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9+*#]'), '').replaceAll('#', '%23');

  /// Gemerkte SIM für Anrufe aus Feder; null = Standard des Telefons.
  static String? savedSim() {
    try {
      final v = stows.dialSim.value;
      return v.isEmpty ? null : v;
    } on Object {
      return null;
    }
  }

  static void saveSim(String? id) {
    try {
      stows.dialSim.value = id ?? '';
    } on Object {
      // Einstellungen nicht verfügbar
    }
  }

  /// Anrufbereite SIM-Karten (leer ohne Berechtigung, ohne Android oder bei nur einer Karte ist es eine).
  static Future<List<PhoneSim>> sims() async {
    if (kIsWeb || !Platform.isAndroid) return const [];
    try {
      final raw = await _ch.invokeMethod<List<Object?>>('sims') ?? const [];
      return [
        for (final r in raw)
          if (PhoneSim.fromMap(r) case final PhoneSim s) s,
      ];
    } on Object {
      return const [];
    }
  }

  /// Gilt nur für den nächsten Anruf und wird nicht gespeichert.
  static var hideNextNumber = false;

  /// Netzweiter Vorsatz `#31#`: die eigene Rufnummer wird bei diesem Anruf nicht
  /// übertragen. Kurznummern (Notrufe) und Steuercodes bleiben unverändert.
  static String dialString(String clean, {required bool hide}) =>
      hide && clean.length > 4 && !clean.startsWith('*') && !clean.startsWith('#')
      ? '#31#$clean'
      : clean;

  static Future<bool> call(String number, {String? sim}) async {
    var clean = number.replaceAll(RegExp(r'[^0-9+*#]'), '');
    if (clean.isEmpty) return false;
    clean = dialString(clean, hide: hideNextNumber);
    hideNextNumber = false;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final s = sim ?? savedSim();
        final ok = await _ch.invokeMethod<bool>('call', {'number': clean, if (s != null) 'sim': s});
        if (ok ?? false) return true;
      } on Object {
        // weiter mit dem Wähler
      }
    }
    return launchUrl(Uri.parse('tel:${telNumber(clean)}'));
  }

  /// Ruft die Mailbox der gewählten (oder gemerkten) SIM an.
  static Future<bool> voicemail({String? sim}) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final s = sim ?? savedSim();
      return await _ch.invokeMethod<bool>('voicemail', {if (s != null) 'sim': s}) ?? false;
    } on Object {
      return false;
    }
  }
}
