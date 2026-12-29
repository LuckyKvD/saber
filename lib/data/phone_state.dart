import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum CallState { idle, ringing, active }

/// Antwort auf die Anfrage „Feder als Telefon-App festlegen“.
enum PhoneRoleResult { held, asked, unavailable, error }

/// Anrufstatus des Telefons (Android: TelephonyCallback). Feder zeigt damit eine Leiste mit
/// Annehmen/Auflegen. Berechtigungen (READ_PHONE_STATE, ANSWER_PHONE_CALLS) werden erst beim
/// ersten Öffnen der Wähltastatur abgefragt; vorher hört Feder nur zu, wenn sie schon erteilt sind.
class PhoneState extends ChangeNotifier {
  PhoneState._();
  static final instance = PhoneState._();

  static const _ch = MethodChannel('de.luckykvd.feder/callstate');

  CallState state = CallState.idle;
  DateTime? since;
  var _started = false;
  var granted = false;

  /// Feder ist Telefon-App und die Mini-Leiste über anderen Apps ist erlaubt: dann übernimmt Android-seitig
  /// die native Oberfläche das Gespräch, und Feders eigene Leiste zeigt nur noch klingelnde Anrufe.
  var nativeUi = false;

  static CallState fromNative(int? s) => switch (s) {
    1 => CallState.ringing,
    2 => CallState.active,
    _ => CallState.idle,
  };

  void apply(CallState s) {
    if (s == state) return;
    state = s;
    since = s == CallState.active ? DateTime.now() : null;
    notifyListeners();
  }

  /// [ask] = true fragt fehlende Berechtigungen ab.
  Future<bool> start({bool ask = false}) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    unawaited(loadNative());
    if (!_started) {
      _started = true;
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'state') apply(fromNative(call.arguments as int?));
      });
    }
    try {
      granted = await _ch.invokeMethod<bool>('start', {'ask': ask}) ?? false;
      if (granted) apply(fromNative(await _ch.invokeMethod<int>('state')));
    } on Object {
      granted = false;
    }
    return granted;
  }

  /// Fragt den aktuellen Zustand direkt beim Telefon ab (statt sich auf Meldungen zu verlassen):
  /// beendet eine Leiste, die nach dem Gespräch stehen geblieben ist.
  Future<void> refresh() async {
    if (kIsWeb || !Platform.isAndroid) return;
    unawaited(loadNative());
    if (!granted) return;
    try {
      apply(fromNative(await _ch.invokeMethod<int>('state')));
    } on Object {
      // Zustand bleibt, wie er war.
    }
  }

  Future<bool> answer() async {
    try {
      return await _ch.invokeMethod<bool>('answer') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> hangup() async {
    try {
      return await _ch.invokeMethod<bool>('hangup') ?? false;
    } on Object {
      return false;
    }
  }

  /// Prüft Rolle und Mini-Leiste und merkt sich das Ergebnis in [nativeUi].
  Future<void> loadNative() async {
    final v = await roleHeld() && await overlayAllowed();
    if (v != nativeUi) {
      nativeUi = v;
      notifyListeners();
    }
  }

  /// Darf Feder über anderen Apps einblenden (Mini-Leiste)?
  Future<bool> overlayAllowed() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('overlayAllowed') ?? false;
    } on Object {
      return false;
    }
  }

  /// Öffnet Androids Seite „Über anderen Apps einblenden“ für Feder.
  Future<bool> openOverlaySettings() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('openOverlaySettings') ?? false;
    } on Object {
      return false;
    }
  }

  /// Ist Feder die Standard-Telefon-App (Rolle „Telefon“)? Dann zeigt Feder Anrufe mit eigenem Bildschirm.
  Future<bool> roleHeld() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('roleHeld') ?? false;
    } on Object {
      return false;
    }
  }

  /// Bittet Android um die Rolle „Telefon“. Android zeigt dazu selbst eine Bestätigung.
  Future<PhoneRoleResult> requestRole() async {
    if (kIsWeb || !Platform.isAndroid) return PhoneRoleResult.unavailable;
    try {
      return switch (await _ch.invokeMethod<String>('requestRole')) {
        'held' => PhoneRoleResult.held,
        'asked' => PhoneRoleResult.asked,
        'unavailable' => PhoneRoleResult.unavailable,
        _ => PhoneRoleResult.error,
      };
    } on Object {
      return PhoneRoleResult.error;
    }
  }

  /// Androids Liste gesperrter Nummern, dort auch „unbekannte Anrufer sperren“.
  Future<bool> blockNumber(String number) async {
    try {
      return await _ch.invokeMethod<bool>('blockNumber', {'number': number}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Ob Anrufe ohne Rufnummer klingeln und angezeigt werden.
  Future<bool> hiddenCallsAccepted() async {
    try {
      return await _ch.invokeMethod<bool>('hiddenCalls') ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> setHiddenCallsAccepted(bool accept) async {
    try {
      return await _ch.invokeMethod<bool>('setHiddenCalls', {'accept': accept}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Die fünf eigenen SMS-Texte zum Ablehnen.
  Future<List<String>?> rejectReplies() async {
    try {
      return (await _ch.invokeMethod<List<Object?>>('replies'))?.map((e) => e is String ? e : '').toList();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> saveRejectReplies(List<String> texts) async {
    try {
      return await _ch.invokeMethod<bool>('setReplies', {'texts': texts}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> openBlockedNumbers() => _open('openBlockedNumbers');

  /// Die Anrufeinstellungen des Telefons (Anrufer-ID, Rufumleitung, Anklopfen).
  Future<bool> openCallSettings() => _open('openCallSettings');

  Future<bool> _open(String what) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>(what) ?? false;
    } on Object {
      return false;
    }
  }

  /// Öffnet Androids Seite „Standard-Apps“, dort lässt sich die Telefon-App zurückgeben.
  Future<bool> openDefaultApps() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('openDefaultApps') ?? false;
    } on Object {
      return false;
    }
  }

  static String duration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
  }
}
