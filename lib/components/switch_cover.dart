import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Leere Fläche beim Wechsel zwischen Dateien der Ablage, damit nicht kurz die
/// Dateiübersicht erscheint, während die nächste Datei vorbereitet wird.
abstract class SwitchCover {
  static Route<void>? _route;
  static NavigatorState? _navigator;

  /// Zählt die Wechsel; das Speichern der verlassenen Datei bleibt dann still.
  static var switches = 0;

  static void show(NavigatorState navigator) {
    hide();
    final route = PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => const Scaffold(
        key: Key('switch-cover'),
        body: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      ),
    );
    _route = route;
    _navigator = navigator;
    unawaited(navigator.push(route));
  }

  static void hide() {
    final route = _route, navigator = _navigator;
    _route = null;
    _navigator = null;
    if (route != null && navigator != null && navigator.mounted && route.isActive) navigator.removeRoute(route);
  }
}
