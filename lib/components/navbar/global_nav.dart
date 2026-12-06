import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/home.dart';

/// Feder: Seiten mit ungespeicherten Änderungen melden sich hier an. Vor einem
/// Wechsel über die obere Leiste wird [confirmLeave] aufgerufen; liefert eine
/// Seite `false` (z. B. Speichern fehlgeschlagen), bleibt man dort.
abstract class NavGuard {
  static final _guards = <Future<bool> Function()>[];

  static void add(Future<bool> Function() g) => _guards.add(g);
  static void remove(Future<bool> Function() g) => _guards.remove(g);

  static Future<bool> confirmLeave() async {
    for (final g in List.of(_guards)) {
      if (!await g()) return false;
    }
    return true;
  }
}

/// Vollbild-Seiten (Kamera, Film) schalten die Leiste hier aus, solange sie offen sind.
abstract class NavSuppress {
  static final ValueNotifier<int> count = ValueNotifier(0);

  static void enter() => count.value++;
  static void exit() {
    if (count.value > 0) count.value--;
  }
}

/// Einstellung „Obere Leiste auf allen Seiten“.
abstract class NavBarMode {
  static const off = 0, on = 1, always = 2;
}

/// Welcher Reiter der Leiste zu einer Adresse gehört (`-1` = keiner), `null` = keine Leiste.
int? navIndexFor(String path, List<HomeRoute> routes) {
  String? sub;
  if (path == RoutePaths.edit || path == RoutePaths.split || path == RoutePaths.search) {
    sub = HomePage.browseSubpage;
  } else if (path == RoutePaths.doc) {
    sub = HomePage.documentsSubpage;
  } else if (path == RoutePaths.sheet) {
    sub = HomePage.sheetsSubpage;
  } else if (path == RoutePaths.pdfRead || path == RoutePaths.pdfSplit) {
    sub = HomePage.pdfSubpage;
  } else if (path == RoutePaths.kino) {
    sub = HomePage.kinoSubpage;
  } else if (path == RoutePaths.calc) {
    sub = HomePage.calcSubpage;
  } else {
    return null; // Startseiten haben ihre eigene Leiste; Login/Protokoll keine
  }
  return routes.indexWhere((r) => r.path.endsWith('/$sub'));
}

/// Legt die obere Leiste über alle Seiten, die nicht ohnehin eine haben.
class GlobalNav extends StatefulWidget {
  const GlobalNav({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  State<GlobalNav> createState() => _GlobalNavState();
}

class _GlobalNavState extends State<GlobalNav> {
  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_rebuild);
    NavSuppress.count.addListener(_rebuild);
    stows.navBarMode.addListener(_rebuild);
    stows.navBarCollapsed.addListener(_rebuild);
    DynamicMaterialApp.addFullscreenListener(_rebuild);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_rebuild);
    NavSuppress.count.removeListener(_rebuild);
    stows.navBarMode.removeListener(_rebuild);
    stows.navBarCollapsed.removeListener(_rebuild);
    DynamicMaterialApp.removeFullscreenListener(_rebuild);
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  void _rebuild() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle || phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      // Mitten im Aufbau (z. B. eine Seite öffnet sich): erst danach neu zeichnen.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  /// Strg+Umschalt+M blendet die Leiste ein/aus (nur bei „An“, nicht bei „Dauerhaft“).
  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyM) return false;
    final k = HardwareKeyboard.instance;
    if (!k.isControlPressed || !k.isShiftPressed) return false;
    if (stows.navBarMode.value != NavBarMode.on) return false;
    stows.navBarCollapsed.value = !stows.navBarCollapsed.value;
    return true;
  }

  String get _path {
    try {
      return widget.router.routerDelegate.currentConfiguration.uri.path;
    } on Object {
      return '';
    }
  }

  Future<void> _go(String route) async {
    final ok = await NavGuard.confirmLeave();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Speichern war nicht möglich. Du bleibst in der Notiz.')),
      );
      return;
    }
    widget.router.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final mode = stows.navBarMode.value;
    final routes = HomeRoutes.routes;
    final index = navIndexFor(_path, routes);
    final suppressed = NavSuppress.count.value > 0 || DynamicMaterialApp.isFullscreen;
    final show = index != null && mode != NavBarMode.off && !suppressed;
    final collapsed = show && mode == NavBarMode.on && stows.navBarCollapsed.value;
    final bar = show && !collapsed;

    // Der Aufbau bleibt immer gleich (Stack > Column > Expanded > Seite), damit beim
    // Ein-/Ausblenden der Leiste der Navigator samt geöffneter Seiten erhalten bleibt.
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bar)
              _BarHost(
                height: MediaQuery.paddingOf(context).top + 46,
                index: index,
                onSelect: (i) => unawaited(_go(routes[i].path)),
              )
            else
              const SizedBox.shrink(),
            if (bar && mode == NavBarMode.on)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => stows.navBarCollapsed.value = true,
                child: const SizedBox(
                  height: 10,
                  width: double.infinity,
                  child: ColoredBox(
                    color: Color(0xFF0B1A33),
                    child: Icon(Icons.keyboard_arrow_up, size: 10, color: Color(0xFFD9DFEA)),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            Expanded(
              // Mit Leiste ist die Statusleiste schon von ihr belegt.
              child: MediaQuery.removePadding(context: context, removeTop: bar, child: widget.child),
            ),
          ],
        ),
        if (collapsed)
          // Schmaler Griff am oberen Rand: Tippen blendet die Leiste ein.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 14,
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => stows.navBarCollapsed.value = false,
                child: Container(
                  width: 72,
                  height: 14,
                  decoration: const BoxDecoration(
                    color: Color(0xCC0B1A33),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
                  ),
                  child: const Icon(Icons.keyboard_arrow_down, size: 14, color: Color(0xFFD9DFEA)),
                ),
              ),
            ),
          )
        else
          const SizedBox.shrink(),
      ],
    );
  }
}

/// Die Leiste sitzt über dem Navigator der App und hat deshalb kein eigenes Overlay
/// (Hinweisfenster der Symbole würden sonst fehlschlagen). Hier bekommt sie eines.
class _BarHost extends StatefulWidget {
  const _BarHost({required this.height, required this.index, required this.onSelect});

  final double height;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<_BarHost> createState() => _BarHostState();
}

class _BarHostState extends State<_BarHost> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: TopAdwaitaNavbar(selectedIndex: widget.index, onDestinationSelected: widget.onSelect),
    ),
  );

  @override
  void didUpdateWidget(_BarHost old) {
    super.didUpdateWidget(old);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _entry.mounted) _entry.markNeedsBuild();
    });
  }

  @override
  void dispose() {
    try {
      _entry
        ..remove()
        ..dispose();
    } on Object {
      // Schon mit dem Overlay entfernt.
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: Overlay(initialEntries: [_entry]),
    );
  }
}
