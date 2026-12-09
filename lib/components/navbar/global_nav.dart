import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/browser/feder_browser.dart';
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

/// Welcher Reiter der Leiste zu einer Adresse oder einem Seitennamen gehört (`-1` = keiner).
int navIndexFor(String path, List<HomeRoute> routes) {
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
  } else if (path.startsWith('${RoutePaths.prefixOfHome}/')) {
    return routes.indexWhere((r) => r.path == path);
  } else {
    return -1;
  }
  return routes.indexWhere((r) => r.path.endsWith('/$sub'));
}

/// Merkt sich, welche Seite (kein Dialog, kein Menü) gerade oben liegt. Die Leiste richtet sich
/// danach und nicht nach der Router-Adresse: Notizen, Dokumente, Tabellen werden per „push“
/// geöffnet und Kino-Details als eigene Seite, dabei ändert sich die Adresse nicht.
class NavTopObserver extends NavigatorObserver {
  NavTopObserver();

  static final instance = NavTopObserver();

  final List<Route<dynamic>> _stack = [];

  /// Zählt hoch, wenn sich die oberste Seite ändern kann.
  final ValueNotifier<int> changed = ValueNotifier(0);

  /// Oberste Seite. Auch die Route von `OpenContainer` (Notizbuch aus Notizen/Regal) zählt:
  /// sie ist eine `ModalRoute`, keine `PageRoute`, trägt aber den Namen `/edit?…`.
  ModalRoute<dynamic>? get topPage {
    for (var i = _stack.length - 1; i >= 0; i--) {
      final r = _stack[i];
      if (r is PageRoute) return r;
      if (r is ModalRoute && isOpenContainerPage(r)) return r;
    }
    return null;
  }

  void _bump() {
    SchedulerBinding.instance.addPostFrameCallback((_) => changed.value++);
    SchedulerBinding.instance.scheduleFrame();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _bump();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _bump();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _bump();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (i >= 0) {
      if (newRoute != null) {
        _stack[i] = newRoute;
      } else {
        _stack.removeAt(i);
      }
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    _bump();
  }
}

/// Ob die Seite eine Startseite ist (die hat ihre eigene Leiste) oder Login/Protokoll.
bool isOpenContainerPage(Route<dynamic> r) {
  final name = r.settings.name;
  return name != null && name.startsWith(RoutePaths.edit);
}

bool isOwnNavPage(ModalRoute<dynamic> top) {
  final name = top.settings.name;
  final args = top.settings.arguments;
  if (name == RoutePaths.home || name == RoutePaths.login || name == RoutePaths.logs) return true;
  if (top.settings is Page && args is Map && args.containsKey('subpage')) return true;
  return false;
}

/// Legt die obere Leiste über alle Seiten, die nicht ohnehin eine haben.
class GlobalNav extends StatefulWidget {
  GlobalNav({super.key, required this.router, required this.child, NavTopObserver? observer})
    : observer = observer ?? _defaultObserver;

  static final _defaultObserver = NavTopObserver.instance;

  final GoRouter router;
  final NavTopObserver observer;
  final Widget child;

  @override
  State<GlobalNav> createState() => _GlobalNavState();
}

class _GlobalNavState extends State<GlobalNav> {
  /// Geöffnetes Office-Menü (Ankerfläche des Reiters und Zielseiten), sonst null.
  ({Rect anchor, List<int> group})? _office;

  void _openOffice(Rect anchor, List<int> group) {
    setState(() => _office = _office == null ? (anchor: anchor, group: group) : null);
  }

  Widget _officeMenu(List<HomeRoute> routes) {
    final o = _office!;
    final w = 200.0;
    final screen = MediaQuery.sizeOf(context).width;
    final left = o.anchor.left.clamp(4.0, (screen - w - 4).clamp(4.0, double.infinity));
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const Key('office-menu-barrier'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _office = null),
          ),
        ),
        Positioned(
          left: left,
          top: o.anchor.bottom + 2,
          width: w,
          child: Material(
            key: const Key('office-menu'),
            elevation: 6,
            borderRadius: BorderRadius.circular(8),
            color: Theme.of(context).colorScheme.surfaceContainer,
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final i in o.group)
                  ListTile(
                    key: Key('office-menu-${routes[i].destination.label}'),
                    dense: true,
                    leading: routes[i].destination.icon,
                    title: Text(routes[i].destination.label),
                    onTap: () {
                      setState(() => _office = null);
                      unawaited(_go(routes[i].path));
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_rebuild);
    widget.observer.changed.addListener(_rebuild);
    NavSuppress.count.addListener(_rebuild);
    stows.navBarMode.addListener(_rebuild);
    stows.navBarCollapsed.addListener(_rebuild);
    DynamicMaterialApp.addFullscreenListener(_rebuild);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_rebuild);
    widget.observer.changed.removeListener(_rebuild);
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

  void _openBrowser() {
    final nav = widget.router.routerDelegate.navigatorKey.currentState;
    if (nav == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Browser lässt sich gerade nicht öffnen.')));
      return;
    }
    unawaited(nav.push(federBrowserRoute()));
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
    // Seiten, die per Navigator.push über der Startseite liegen (Kino-Details, Kino-Player,
    // Mediathek …), bleiben bei router.go() sonst liegen: erst alle solchen Seiten schließen.
    widget.router.routerDelegate.navigatorKey.currentState?.popUntil((r) => r.isFirst || r.settings is Page);
    widget.router.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final mode = stows.navBarMode.value;
    final routes = HomeRoutes.routes;
    final top = widget.observer.topPage;
    final suppressed = NavSuppress.count.value > 0 || DynamicMaterialApp.isFullscreen;
    final show = top != null && !isOwnNavPage(top) && mode != NavBarMode.off && !suppressed;
    var index = -1;
    if (show) {
      final name = top!.settings.name;
      index = name == null ? -1 : navIndexFor(name, routes);
      // Eigene Seite über einer Startseite (z. B. Film-Details): Reiter der Startseite darunter.
      if (index < 0) index = navIndexFor(_path, routes);
    }
    final browserOpen = show && top?.settings.name == federBrowserRouteName;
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
                browserActive: browserOpen,
                onSelect: (i) => unawaited(_go(routes[i].path)),
                onOpenBrowser: _openBrowser,
                onOfficeMenu: _openOffice,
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
        if (bar && _office != null) _officeMenu(routes) else const SizedBox.shrink(),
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
  const _BarHost({
    required this.height,
    required this.index,
    required this.onSelect,
    required this.onOpenBrowser,
    required this.onOfficeMenu,
    this.browserActive = false,
  });

  final double height;
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenBrowser;
  final void Function(Rect anchor, List<int> group) onOfficeMenu;
  final bool browserActive;

  @override
  State<_BarHost> createState() => _BarHostState();
}

class _BarHostState extends State<_BarHost> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: TopAdwaitaNavbar(
        selectedIndex: widget.index,
        onDestinationSelected: widget.onSelect,
        onOpenBrowser: widget.onOpenBrowser,
        onOfficeMenu: widget.onOfficeMenu,
        browserActive: widget.browserActive,
      ),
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
