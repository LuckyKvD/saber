import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/favorites_sheet.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/dial_pad.dart';
import 'package:saber/pages/launcher/all_apps_page.dart';
import 'package:saber/pages/organizer/contacts_host.dart';

/// Aktionen, die nur die Startseite kennt (Wähltastatur mit ihren Kontakten, „Neu anlegen“).
/// Fehlt sie, bietet die Leiste eine eigene Fassung bzw. nichts an.
abstract class DockActions {
  static Future<void> Function()? dial;
  static Future<void> Function()? add;
}

/// Knopfleiste am rechten Rand über der ganzen App (Apps, Kamera, Sprache, Wählen, Plus).
/// Eingefahren ist nur ein kleiner Griff zu sehen; Tippen oder Ziehen fährt sie aus und ein.
/// Mit der Nadel bleibt sie ausgefahren (getrennt für die Startseite und für alle anderen Bereiche).
/// Der Plus-Knopf schaltet vier frei setzbare Knöpfe für die schwebenden Fenster
/// (E-Mail, Kalender, To-Do, Kontakte) ein und aus.
abstract class FederDock {
  static OverlayEntry? _entry;
  static var _dashCount = 0;
  static final _open = ValueNotifier<bool>(false);
  static final _tick = ValueNotifier<int>(0);

  /// Breite, die die Startseite rechts freihalten soll (angeheftet und auf der Startseite).
  static final reserve = ValueNotifier<double>(0);

  static const panelWidth = 40.0;
  static const handleWidth = 14.0;
  static const button = 32.0;

  static bool get onDashboard => _dashCount > 0;

  static bool get pinned => onDashboard ? stows.dockPinDash.value : stows.dockPinOther.value;

  /// Die Startseite meldet sich an und ab (zählt, weil beim Seitenwechsel beide kurz zugleich da sind).
  static void dashboard(bool mounted) {
    _dashCount = (_dashCount + (mounted ? 1 : -1)).clamp(0, 99);
    _update();
  }

  static void _update() {
    reserve.value = onDashboard && pinned ? panelWidth + handleWidth : 0;
    _tick.value++;
  }

  static void setPinned(bool v) {
    (onDashboard ? stows.dockPinDash : stows.dockPinOther).value = v;
    _update();
  }

  static bool get isInstalled => _entry != null;

  /// Setzt die Leiste in die Oberfläche der App; mehrfach aufrufbar.
  static bool install() {
    if (_entry != null) return true;
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return false;
    _entry = OverlayEntry(builder: (_) => const DockHost());
    overlay.insert(_entry!);
    _update();
    return true;
  }

  static void uninstall() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _open.value = false;
  }

  // ------------------------------------------------------------- Aktionen

  static BuildContext? get _ctx => kinoNavigatorKey.currentState?.overlay?.context;

  static Future<void> openApps(BuildContext context) async {
    final nav = Navigator.of(context);
    if (LauncherFavorites.favoriteApps(LauncherApi.apps.value, LauncherApi.favorites.value).isEmpty) {
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const AllAppsPage())));
      return;
    }
    final all = await showFavoritesSheet(context);
    if (all == true) unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const AllAppsPage())));
  }

  static void openAllApps(BuildContext context) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllAppsPage())));

  static Future<void> openCamera(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await LauncherApi.openCamera()) {
      messenger.showSnackBar(const SnackBar(content: Text('Keine Kamera-App gefunden.')));
    }
  }

  static Future<void> openDial(BuildContext context) async {
    final d = DockActions.dial;
    if (d != null) return d();
    if (ContactsHost.cache.isEmpty) {
      try {
        await ContactsHost.load();
      } catch (_) {
        // Ohne Nextcloud bleibt die Tastatur zum Eintippen von Nummern.
      }
    }
    if (!context.mounted) return;
    await showDialPad(
      context,
      contacts: ContactsHost.cache,
      onCallNumber: Phone.call,
      onCallContact: (DavContact c) async {
        if (c.phones.isNotEmpty) await Phone.call(c.phones.first.number);
      },
    );
  }

  static Future<void> addNew(BuildContext context) async {
    final a = DockActions.add;
    if (a != null) return a();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('„Neu anlegen“ gibt es auf der Startseite.')));
  }

  // ------------------------------------------------- Lage der Fenster-Knöpfe

  static Map<PipKind, Offset> bubblePositions() {
    final out = <PipKind, Offset>{};
    try {
      final raw = stows.dockBubblePos.value;
      if (raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        for (final k in PipKind.values) {
          final v = m[k.name];
          if (v is List && v.length == 2) out[k] = Offset((v[0] as num).toDouble().clamp(0.0, 1.0), (v[1] as num).toDouble().clamp(0.0, 1.0));
        }
      }
    } on Object {
      // Defekter Eintrag: Standardlage.
    }
    for (final k in PipKind.values) {
      out.putIfAbsent(k, () => Offset(0.78, 0.18 + 0.1 * k.index));
    }
    return out;
  }

  static void setBubblePosition(PipKind k, Offset frac) {
    final all = bubblePositions()..[k] = Offset(frac.dx.clamp(0.0, 1.0), frac.dy.clamp(0.0, 1.0));
    stows.dockBubblePos.value = jsonEncode({for (final e in all.entries) e.key.name: [e.value.dx, e.value.dy]});
  }
}

class DockHost extends StatefulWidget {
  const DockHost({super.key});

  @override
  State<DockHost> createState() => _DockHostState();
}

class _DockHostState extends State<DockHost> {
  var _y0 = 0.5;

  late final Listenable _all = Listenable.merge([
    FederDock._open,
    FederDock._tick,
    stows.dockPinDash,
    stows.dockPinOther,
    stows.dockY,
    stows.dockBubbles,
    stows.dockBubblePos,
    ...[for (final k in PipKind.values) FederPip.notifier(k)],
    MailBadge.unread,
  ]);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _all,
      builder: (context, _) {
        final screen = MediaQuery.sizeOf(context);
        final open = FederDock._open.value || FederDock.pinned;
        const items = 7; // Nadel + fünf Knöpfe + Abstand
        final panelH = items * 38.0 + 8;
        final top = (stows.dockY.value * screen.height).clamp(8.0, (screen.height - panelH - 8).clamp(8.0, double.infinity)).toDouble();
        return Stack(
          children: [
            if (stows.dockBubbles.value)
              for (final k in PipKind.values) _bubble(context, k, screen),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              right: open ? 0 : -FederDock.panelWidth,
              top: top,
              child: _bar(context, open, panelH),
            ),
          ],
        );
      },
    );
  }

  Widget _bar(BuildContext context, bool open, double panelH) {
    final scheme = Theme.of(context).colorScheme;
    final screenH = MediaQuery.sizeOf(context).height;
    return Row(
      key: const Key('dock-bar'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Griff: Tippen schaltet um, nach links ziehen fährt aus, nach rechts ein; langes Drücken und ziehen verschiebt die Höhe.
        Padding(
          padding: EdgeInsets.only(top: (panelH - 64) / 2),
          child: GestureDetector(
            key: const Key('dock-handle'),
            behavior: HitTestBehavior.opaque,
            onTap: () => FederDock._open.value = !FederDock._open.value,
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v < -80) FederDock._open.value = true;
              if (v > 80) FederDock._open.value = false;
            },
            onLongPressStart: (_) {
              _y0 = stows.dockY.value;
              HapticFeedback.selectionClick();
            },
            onLongPressMoveUpdate: (d) => stows.dockY.value = (_y0 + d.localOffsetFromOrigin.dy / screenH).clamp(0.02, 0.95),
            child: Container(
              width: FederDock.handleWidth + 8,
              height: 64,
              alignment: Alignment.centerRight,
              child: Container(
                width: FederDock.handleWidth,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.92),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
                  boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x55000000))],
                ),
                child: Icon(open ? Icons.chevron_right : Icons.chevron_left, size: 14, color: scheme.onSecondaryContainer),
              ),
            ),
          ),
        ),
        Container(
          key: const Key('dock-panel'),
          width: FederDock.panelWidth,
          height: panelH,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.92),
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)),
            boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x55000000))],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _pin(context),
              _btn(context, const Key('dock-apps'), Icons.apps, 'Favoriten (lang drücken: Alle Apps)', (c) => FederDock.openApps(c), long: FederDock.openAllApps, badge: true),
              _btn(context, const Key('dock-camera'), Icons.photo_camera_outlined, 'Kamera starten', FederDock.openCamera),
              _btn(context, const Key('dock-voice'), Icons.mic, 'Schnelle Sprachaufnahme', (c) async => showVoiceSheet(c, autoStart: true)),
              _btn(context, const Key('dock-dial'), Icons.dialpad, 'Telefon: Nummer wählen', FederDock.openDial),
              _plus(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pin(BuildContext context) {
    final pinned = FederDock.pinned;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 38,
      height: 38,
      child: IconButton(
        key: const Key('dock-pin'),
        padding: EdgeInsets.zero,
        tooltip: pinned ? 'Loslösen (fährt wieder ein)' : 'Anheften (bleibt ausgefahren)',
        icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 18, color: pinned ? scheme.primary : scheme.onSecondaryContainer),
        onPressed: () {
          FederDock.setPinned(!pinned);
          if (!pinned) FederDock._open.value = true;
        },
      ),
    );
  }

  Widget _round(BuildContext context, Widget icon, {Color? color}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: FederDock.button,
      height: FederDock.button,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color ?? scheme.primaryContainer, shape: BoxShape.circle, boxShadow: const [BoxShadow(blurRadius: 2, color: Color(0x44000000))]),
      child: icon,
    );
  }

  Widget _btn(BuildContext context, Key key, IconData icon, String tip, Future<void> Function(BuildContext) run, {void Function(BuildContext)? long, bool badge = false}) {
    final scheme = Theme.of(context).colorScheme;
    Widget ic = Icon(icon, size: 18, color: scheme.onPrimaryContainer);
    if (badge) {
      ic = ValueListenableBuilder<Map<String, int>>(
        valueListenable: LauncherApi.badges,
        builder: (_, m, _) => Badge(isLabelVisible: LauncherFavorites.total(m) > 0, smallSize: 8, backgroundColor: Colors.red, child: Icon(icon, size: 18, color: scheme.onPrimaryContainer)),
      );
    }
    return Semantics(
      label: tip,
      button: true,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!FederDock.pinned) FederDock._open.value = false;
          unawaited(run(context));
        },
        onLongPress: long == null
            ? null
            : () {
                if (!FederDock.pinned) FederDock._open.value = false;
                long(context);
              },
        child: SizedBox(width: 38, height: 38, child: Center(child: _round(context, ic))),
      ),
    );
  }

  /// Plus: schaltet die vier Fenster-Knöpfe ein und aus; langes Drücken: Termin, Aufgabe oder Kontakt anlegen.
  Widget _plus(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = stows.dockBubbles.value;
    return Semantics(
      label: 'Schwebende Fenster-Knöpfe ein oder aus (lang drücken: Neu anlegen)',
      button: true,
      child: GestureDetector(
        key: const Key('dock-plus'),
        behavior: HitTestBehavior.opaque,
        onTap: () => stows.dockBubbles.value = !stows.dockBubbles.value,
        onLongPress: () {
          if (!FederDock.pinned) FederDock._open.value = false;
          unawaited(FederDock.addNew(context));
        },
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: _round(context, Icon(on ? Icons.close : Icons.add, size: 18, color: on ? scheme.onPrimary : scheme.onPrimaryContainer), color: on ? scheme.primary : null),
          ),
        ),
      ),
    );
  }

  /// Frei setzbarer Knopf für ein schwebendes Fenster: antippen öffnet/schließt es, ziehen verschiebt den Knopf.
  Widget _bubble(BuildContext context, PipKind k, Size screen) {
    final scheme = Theme.of(context).colorScheme;
    final frac = FederDock.bubblePositions()[k]!;
    final maxX = (screen.width - FederDock.button).clamp(0.0, double.infinity);
    final maxY = (screen.height - FederDock.button).clamp(0.0, double.infinity);
    final pos = Offset(frac.dx * maxX, frac.dy * maxY);
    final isOpen = FederPip.isOpen(k);
    Widget icon = Icon(k.icon, size: 17, color: isOpen ? scheme.onPrimary : scheme.onPrimaryContainer);
    if (k == PipKind.mail) {
      icon = ValueListenableBuilder<int?>(
        valueListenable: MailBadge.unread,
        builder: (_, n, _) => Badge(isLabelVisible: (n ?? 0) > 0, smallSize: 8, child: Icon(k.icon, size: 17, color: isOpen ? scheme.onPrimary : scheme.onPrimaryContainer)),
      );
    }
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: FederDock.button,
      height: FederDock.button,
      child: GestureDetector(
        key: Key('dock-bubble-${k.name}'),
        onTap: () => isOpen ? FederPip.close(k) : FederPip.open(k),
        onPanUpdate: (d) {
          final np = pos + d.delta;
          FederDock.setBubblePosition(k, Offset(maxX == 0 ? 0 : np.dx / maxX, maxY == 0 ? 0 : np.dy / maxY));
        },
        child: Tooltip(
          message: k.title,
          child: Material(
            elevation: 6,
            shape: const CircleBorder(),
            color: isOpen ? scheme.primary : scheme.primaryContainer,
            child: Center(child: icon),
          ),
        ),
      ),
    );
  }
}
