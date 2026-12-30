import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/launcher/media_popup.dart';
import 'package:saber/components/navbar/global_nav.dart';

/// Vollbild eines Webvideos: hält die Ansicht der Webseite und blendet die Leisten aus.
class WebFullscreenController extends ChangeNotifier {
  Widget? _view;
  void Function()? _done;

  Widget? get view => _view;

  void show(Widget view, void Function() onDone) {
    final was = _view != null;
    _view = view;
    _done = onDone;
    if (!was) {
      NavSuppress.enter();
      FederDock.suppress();
      MediaPopup.hide();
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    }
    notifyListeners();
  }

  /// Die Webseite hat das Vollbild selbst beendet.
  void hide() {
    if (_view == null) return;
    _restore();
    notifyListeners();
  }

  /// Zurück-Taste: Leisten holen und der Webseite Bescheid geben.
  void exit() {
    final done = _done;
    hide();
    done?.call();
  }

  /// Beim Schließen des Browsers, ohne neu zu zeichnen.
  void release() {
    if (_view != null) _restore();
  }

  void _restore() {
    _view = null;
    _done = null;
    scheduleMicrotask(NavSuppress.exit);
    FederDock.release();
    MediaPopup.unhide();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
}

/// Legt das Vollbild über [child], ohne die Seite darunter neu aufzubauen.
/// Die Zurück-Taste beendet zuerst nur das Vollbild.
class WebFullscreenScope extends StatelessWidget {
  const WebFullscreenScope({super.key, required this.controller, required this.canPop, required this.onBack, required this.child});

  final WebFullscreenController controller;

  /// Darf die Zurück-Taste die Seite schließen? Sonst wird [onBack] gerufen.
  final bool canPop;
  final Future<void> Function() onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => PopScope(
      canPop: controller.view == null && canPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (controller.view != null) {
          controller.exit();
        } else {
          await onBack();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (controller.view case final view?) Positioned.fill(key: const Key('web-fullscreen'), child: ColoredBox(color: Colors.black, child: view)),
        ],
      ),
    ),
  );
}
