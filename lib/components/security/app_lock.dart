import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';

/// Sperrt Feder per Biometrie oder Geräte-PIN.
///
/// - Kaltstart: gesperrt, wenn die Sperre aktiviert ist.
/// - Hintergrund: gesperrt, wenn laut Einstellung wieder gefragt werden muss
///   (sofort, nach 5/15/60 Minuten seit der letzten Entsperrung oder einmal am Tag).
/// - Solange gesperrt, wird der Inhalt nicht gezeichnet ([Offstage]).
/// - Android: `FLAG_SECURE` verbirgt den Inhalt in der App-Übersicht und
///   sperrt Bildschirmfotos (solange die Sperre aktiv ist).
///
/// Ist auf dem Gerät keine Bildschirmsperre eingerichtet, kann nicht
/// authentifiziert werden. Dann wird nicht gesperrt (sonst wäre man
/// ausgesperrt) und das Aktivieren der Sperre wird abgelehnt.
class AppLock extends StatefulWidget {
  const new({super.key, required this.child});

  final Widget child;

  /// Muss jetzt wieder entsperrt werden? [interval]: 0 = immer, Minuten, -1 = einmal pro Kalendertag.
  static bool due({required int interval, required int lastUnlockMs, required DateTime now}) {
    if (interval == 0 || lastUnlockMs <= 0) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(lastUnlockMs);
    if (interval < 0) {
      return !(last.year == now.year && last.month == now.month && last.day == now.day);
    }
    final d = now.difference(last);
    return d.isNegative || d >= Duration(minutes: interval);
  }

  static bool get _due => due(
    interval: stows.appLockInterval.value,
    lastUnlockMs: stows.appLockLastUnlock.value,
    now: DateTime.now(),
  );

  /// Feder: für die Startgrafik, die erst nach dem Entsperren erscheint.
  static final isLocked = ValueNotifier<bool>(false);

  static final _log = Logger('AppLock');
  static final _auth = LocalAuthentication();
  static const _secureChannel = MethodChannel('de.luckykvd.feder/secure');

  /// Ob das Gerät Biometrie oder eine Geräte-PIN/-Muster/-Passwort hat.
  static Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (e) {
      _log.warning('isDeviceSupported failed', e);
      return false;
    }
  }

  /// Fragt den Nutzer. Gibt `false` bei Abbruch oder Fehler zurück.
  static Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      _log.info('authenticate failed or cancelled', e);
      return false;
    }
  }

  /// Ob Bildschirmfotos und Inhalt in der App-Übersicht gesperrt sein sollen (FLAG_SECURE).
  static bool secureWanted({required bool lock, required bool allowScreenshots}) => lock && !allowScreenshots;

  static Future<void> _setSecure(bool secure) async {
    try {
      await _secureChannel.invokeMethod<void>('setSecure', secure);
    } catch (e) {
      _log.warning('setSecure failed', e);
    }
  }

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  var _lockedValue = false;
  bool get _locked => _lockedValue;
  set _locked(bool value) {
    _lockedValue = value;
    AppLock.isLocked.value = value;
  }
  var _authenticating = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stows.appLockEnabled.addListener(_onPrefChanged);
    stows.allowScreenshots.addListener(_onShotsChanged);
    unawaited(AppLock._setSecure(AppLock.secureWanted(lock: stows.appLockEnabled.value, allowScreenshots: stows.allowScreenshots.value)));
    if (stows.appLockEnabled.value && AppLock._due) {
      _locked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _prompt());
    }
  }

  @override
  void dispose() {
    stows.appLockEnabled.removeListener(_onPrefChanged);
    stows.allowScreenshots.removeListener(_onShotsChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onShotsChanged() => unawaited(AppLock._setSecure(AppLock.secureWanted(lock: stows.appLockEnabled.value, allowScreenshots: stows.allowScreenshots.value)));

  void _onPrefChanged() {
    final enabled = stows.appLockEnabled.value;
    unawaited(AppLock._setSecure(AppLock.secureWanted(lock: enabled, allowScreenshots: stows.allowScreenshots.value)));
    if (!enabled && _locked) {
      setState(() => _locked = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!stows.appLockEnabled.value) return;
    // Der Dialog der Biometrie selbst löst Lifecycle-Wechsel aus.
    if (_authenticating) return;

    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _backgroundedAt ??= DateTime.now();
      case AppLifecycleState.resumed:
        final since = _backgroundedAt;
        _backgroundedAt = null;
        if (since != null && AppLock._due) {
          unawaited(_lockAndPrompt());
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _lockAndPrompt() async {
    // Ohne Bildschirmsperre kann niemand entsperren: nicht aussperren.
    if (!await AppLock.isAvailable()) return;
    if (!mounted) return;
    setState(() => _locked = true);
    await _prompt();
  }

  Future<void> _prompt() async {
    if (_authenticating || !mounted) return;
    if (!await AppLock.isAvailable()) {
      if (mounted) setState(() => _locked = false);
      return;
    }
    _authenticating = true;
    try {
      final ok = await AppLock.authenticate('Feder entsperren');
      if (ok) stows.appLockLastUnlock.value = DateTime.now().millisecondsSinceEpoch;
      if (ok && mounted) setState(() => _locked = false);
    } finally {
      _authenticating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Offstage(offstage: _locked, child: widget.child),
        if (_locked) Positioned.fill(child: _LockScreen(onUnlock: _prompt)),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const new({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Feder ist gesperrt', style: theme.textTheme.titleLarge),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onUnlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Entsperren'),
            ),
            const SizedBox(height: 16),
            Text(
              const String.fromEnvironment('FEDER_BUILD', defaultValue: 'lokaler Build'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'Wird der Fingerabdruck nicht erkannt, bietet das System '
                'die PIN, das Muster oder das Passwort des Geräts an.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
