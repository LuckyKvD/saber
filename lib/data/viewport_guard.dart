import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/prefs.dart';

/// Gegenmittel gegen den halben Bildschirm nach der Rückkehr aus einer anderen App: Android meldet Feder dann
/// einen Rand unten (der Inhalt schrumpft), obwohl keine Tastatur offen ist; eine Drehung behebt es.
/// Feder prüft im Vordergrund alle 3 Sekunden. Steht der Rand zweimal hintereinander ohne Eingabefeld mit
/// Fokus, verlangt Feder von Android die Ränder neu. Sagt Android selbst, dass keine Tastatur zu sehen ist,
/// rechnet Feder den Rand außerdem nicht mehr ein (auch wenn noch ein Eingabefeld den Fokus hat). Jede Prüfung nach der Rückkehr und jeder Eingriff stehen im Protokoll.
abstract class ViewportGuard {
  const ViewportGuard._();

  static const _channel = MethodChannel('de.luckykvd.feder/watchdog');
  static final _log = Logger('ViewportGuard');
  static Timer? _timer;
  static var _stuckCount = 0;
  static var _attempts = 0;
  static _Observer? _observer;

  static const interval = Duration(seconds: 3);

  /// Wahr, solange Android einen Rand unten meldet, obwohl keine Tastatur zu sehen ist.
  static final phantom = ValueNotifier(false);

  /// Höchstens so viele Eingriffe nacheinander, danach nur noch Protokoll (gegen Schleifen).
  static const maxAttempts = 3;

  static bool get supported => !kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Steckt der Rand fest? Ein Rand unten ohne Eingabefeld mit Fokus ist verdächtig.
  /// [imeVisible] ist Androids Auskunft zur Tastatur (null: keine Auskunft).
  static bool isStuck({required double insetBottom, required bool textFieldFocused, bool? imeVisible}) =>
      insetBottom > 0.5 && (imeVisible == false || !textFieldFocused);

  /// Nimmt den Rand unten aus den Maßen, solange er als Geisterrand erkannt ist. Der Aufbau bleibt immer gleich,
  /// damit beim Umschalten keine Seite ihren Zustand verliert.
  static Widget wrap(Widget child) => ValueListenableBuilder<bool>(
    valueListenable: phantom,
    child: child,
    builder: (context, hide, child) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: hide ? media.copyWith(viewInsets: media.viewInsets.copyWith(bottom: 0), padding: media.viewPadding) : media,
        child: child!,
      );
    },
  );

  static bool _textFieldFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static Future<void> start() async {
    if (!supported || _timer != null) return;
    await stows.watchdog.waitUntilRead();
    _observer = _Observer();
    WidgetsBinding.instance.addObserver(_observer!);
    // Neuer Fokus kann die Tastatur öffnen: dann sofort wieder mit dem echten Rand rechnen.
    FocusManager.instance.addListener(() => phantom.value = false);
    _timer = Timer.periodic(interval, (_) => check());
  }

  static ui.FlutterView? get _view => WidgetsBinding.instance.platformDispatcher.views.firstOrNull;

  /// Beschreibung der aktuellen Maße fürs Protokoll.
  static String describe() {
    final v = _view;
    if (v == null) return 'keine Ansicht';
    String px(double d) => d.round().toString();
    return 'Größe ${px(v.physicalSize.width)}x${px(v.physicalSize.height)}, Rand unten (Tastatur) ${px(v.viewInsets.bottom)}, '
        'Systemrand unten ${px(v.padding.bottom)}, Dichte ${v.devicePixelRatio.toStringAsFixed(2)}';
  }

  static Future<bool?> _imeVisible() async {
    try {
      return await _channel.invokeMethod<bool>('imeVisible');
    } catch (_) {
      return null;
    }
  }

  static Future<void> check() async {
    if (!stows.watchdog.value) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final v = _view;
    if (v == null) return;
    final imeVisible = v.viewInsets.bottom > 0.5 ? await _imeVisible() : null;
    final stuck = isStuck(insetBottom: v.viewInsets.bottom, textFieldFocused: _textFieldFocused(), imeVisible: imeVisible);
    if (!stuck) {
      phantom.value = false;
      _stuckCount = 0;
      _attempts = 0;
      return;
    }
    _stuckCount++;
    if (_stuckCount < 2) return;
    if (imeVisible == false && !phantom.value) {
      phantom.value = true;
      _log.warning('Rand unten ohne sichtbare Tastatur (${describe()}); Feder rechnet ihn nicht mehr ein.');
    }
    if (_attempts >= maxAttempts) return;
    _attempts++;
    _log.warning('Rand unten steckt fest (${describe()}); Ränder werden neu angefordert (Versuch $_attempts).');
    unawaited(_refresh());
  }

  static Future<void> _refresh() async {
    try {
      await _channel.invokeMethod<void>('refreshInsets');
    } catch (e) {
      _log.warning('refreshInsets fehlgeschlagen: $e');
    }
  }

  /// Nach der Rückkehr in den Vordergrund: Maße ins Protokoll (kurz danach noch einmal), damit ein Fehler Spuren hinterlässt.
  static void onResumed() {
    _stuckCount = 0;
    _log.info('Zurück im Vordergrund: ${describe()}');
    Timer(const Duration(milliseconds: 1500), () {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _log.info('1,5 s nach Rückkehr: ${describe()}');
      }
    });
  }
}

class _Observer with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ViewportGuard.onResumed();
  }

  @override
  void didChangeMetrics() => ViewportGuard.phantom.value = false;
}
