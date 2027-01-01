import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_knob.dart';
import 'package:saber/components/dock/dock_apps.dart';
import 'package:saber/components/drag_reorder.dart';
import 'package:saber/components/dock/bubble_grid.dart';
import 'package:saber/components/dock/button_scale.dart';
import 'package:saber/components/launcher/favorites_sheet.dart';
import 'package:saber/components/tasks/new_contact_dialog.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/components/tasks/voice_task_sheet.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/components/settings/dragon_settings_tile.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/event_editor.dart';
import 'package:saber/pages/home/dial_pad.dart';
import 'package:saber/pages/launcher/all_apps_page.dart';
import 'package:saber/pages/organizer/contacts_host.dart';

/// Aktionen, die die Startseite mit ihrem Stand (Kontakte, Aktualisierung) besser kann.
/// Fehlt sie, nimmt die Leiste ihre eigene Fassung.
/// Jede Taste der Knopfleiste (Apps, Telefon, Sprache) öffnet ihr Blatt nur einmal:
/// Noch einmal drücken schließt es wieder, statt ein zweites darüber zu öffnen.
abstract class DockToggle {
  static final _routes = <String, Route<dynamic>>{};
  static final _opening = <String>{};

  /// Das Blatt meldet sich aus seinem `builder` an (`DockToggle.mark('dial', context)`).
  static void mark(String key, BuildContext context) {
    final r = ModalRoute.of(context);
    if (r == null || _routes[key] == r) return;
    _routes[key] = r;
    unawaited(r.popped.whenComplete(() {
      if (_routes[key] == r) _routes.remove(key);
    }));
  }

  static bool isOpen(String key) => _routes.containsKey(key) || _opening.contains(key);

  /// Schließt das offene Blatt. `false`, wenn keins offen ist.
  static bool close(String key) {
    final r = _routes.remove(key);
    if (r == null) return false;
    r.navigator?.removeRoute(r);
    return true;
  }

  /// Öffnet über [open], außer das Blatt ist schon offen: dann wird es geschlossen.
  static Future<void> toggle(String key, Future<void> Function() open) async {
    if (close(key) || _opening.contains(key)) return;
    _opening.add(key);
    try {
      await open();
    } finally {
      _opening.remove(key);
    }
  }
}

abstract class DockActions {
  static Future<void> Function()? dial;
  static Future<void> Function()? event;
  static Future<void> Function()? task;
  static Future<void> Function()? voiceEvent;
  static Future<void> Function()? voiceTask;
  static Future<void> Function()? contact;
}

/// Zwei wählbare Formen (Einstellung „Dock unten“): aus = Knopfleiste am Rand wie bisher,
/// an = Dock am unteren Rand (Favoriten, Kamera, Sprache, Wählen, Plus).
/// Mit der Nadel angeheftet bekommt es eigenen Platz unter der App (getrennt für die Startseite und alle
/// anderen Bereiche). Sonst bleibt nur eine kleine Ecke, mit der man es jederzeit hochholt – auch bei
/// Video, Spielen und offener Tastatur, wo auch das angeheftete Dock zurücktritt.
/// Plus zeigt die Fenster-Knöpfe: auf großen Geräten als zweite Reihe im Dock, auf dem Handy frei schwebend.
abstract class FederDock {
  static OverlayEntry? _entry;
  static var _dashCount = 0;
  static final _open = ValueNotifier<bool>(false);
  static final _tick = ValueNotifier<int>(0);

  /// Maße gelten für Faktor 1 (Handy); [DockHost] setzt den Faktor je Bildschirm (Tablets 1,2).
  static double s = 1;
  static double get panelWidth => 40 * s;
  static double get handleWidth => (bottomDock ? 44 : 14) * s;
  static double get handleHeight => 18 * s;
  static bool get bottomDock => stows.dockBottom.value;
  static double get button => 32 * s;
  static double get cell => 38 * s;

  static bool get onDashboard => _dashCount > 0;

  static bool get pinned => onDashboard ? stows.dockPinDash.value : stows.dockPinOther.value;

  static var _quiet = 0;

  /// Seite der unteren Reihe: 0 wie gewohnt, 1 die weiteren Apps (seitlich wischen).
  static final page = ValueNotifier<int>(0);

  /// Video, Spiel oder Vorführung läuft: Das Dock tritt zurück, die Ecke bleibt.
  static bool get suppressed => _quiet > 0 || DynamicMaterialApp.isFullscreen;

  /// Nur Video, Spiel oder Vorführung; ohne den Vollbild-Merker, der nach einem Video stehen bleiben kann.
  static bool get playing => _quiet > 0;

  static void suppress() {
    if (_quiet++ == 0) _open.value = false;
    _update();
  }

  static void release() {
    if (_quiet > 0) _quiet--;
    _update();
  }

  /// Große Geräte nehmen die Fenster-Knöpfe ins Dock.
  static bool largeScreen(Size screen) => federButtonScale(screen) > 1;

  /// Fenster-Knöpfe im Dock: auf großen Geräten immer, auf dem Handy nach Wahl.
  static bool windowsInDock(Size screen) => largeScreen(screen) || stows.dockPhoneWindows.value;

  /// Zweite Reihe mit den Fenster-Knöpfen: auf großen Geräten fest, auf dem Handy nach Wahl und per Plus.
  static bool windowRow(Size screen) => largeScreen(screen) || (stows.dockBubbles.value && stows.dockPhoneWindows.value);

  /// Fenster, deren Knopf in den Einstellungen eingeschaltet ist.
  static List<PipKind> get shownWindows {
    final off = stows.dockWindowsOff.value.split(',').toSet();
    return [for (final k in PipKind.values) if (!off.contains(k.name)) k];
  }

  /// Schaltet den Knopf eines Fensters ein oder aus; ein offenes Fenster wird beim Abschalten geschlossen.
  static void setWindowShown(PipKind k, bool on) {
    final off = stows.dockWindowsOff.value.split(',').toSet()..remove('');
    on ? off.remove(k.name) : off.add(k.name);
    if (!on && FederPip.isOpen(k)) FederPip.close(k);
    stows.dockWindowsOff.value = off.join(',');
  }

  /// Ob das Dock eigenen Platz unter der App bekommt.
  static bool reserves(MediaQueryData media) => isInstalled && bottomDock && pinned && !suppressed && media.viewInsets.bottom == 0;

  /// Höhe des Docks ohne den Rand des Systems.
  static double barHeight(Size screen) {
    s = federButtonScale(screen);
    return 2 * cell + 8;
  }

  /// Die Startseite meldet sich an und ab (zählt, weil beim Seitenwechsel beide kurz zugleich da sind).
  static void dashboard(bool mounted) {
    _dashCount = (_dashCount + (mounted ? 1 : -1)).clamp(0, 99);
    _update();
  }

  static void _update() {
    // Anmelden und Abmelden geschieht auch mitten im Aufbau; dann erst danach neu zeichnen.
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => _tick.value++);
    } else {
      _tick.value++;
    }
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
    page.value = 0;
  }

  // ------------------------------------------------------------- Aktionen

  static BuildContext? get _ctx => kinoNavigatorKey.currentState?.overlay?.context;

  static Future<void> openApps(BuildContext context) => DockToggle.toggle('apps', () => _openApps(context));

  static Widget _allApps(BuildContext c) {
    DockToggle.mark('apps', c);
    return const AllAppsPage();
  }

  static Future<void> _openApps(BuildContext context) async {
    final nav = Navigator.of(context);
    if (LauncherFavorites.favoriteApps(LauncherApi.apps.value, LauncherApi.favorites.value).isEmpty) {
      unawaited(nav.push(MaterialPageRoute<void>(builder: _allApps)));
      return;
    }
    final all = await showFavoritesSheet(context);
    if (all == true) unawaited(nav.push(MaterialPageRoute<void>(builder: _allApps)));
  }

  static void openAllApps(BuildContext context) {
    if (DockToggle.close('apps')) return;
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: _allApps)));
  }

  static Future<void> openCamera(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await LauncherApi.openCamera()) {
      messenger.showSnackBar(const SnackBar(content: Text('Keine Kamera-App gefunden.')));
    }
  }

  static Future<void> openDial(BuildContext context) => DockToggle.toggle('dial', () => _openDial(context));

  static Future<void> _openDial(BuildContext context) async {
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

  static void _snack(BuildContext context, String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Mikrofon-Knopf: alles, was man schnell erfassen will, an einer Stelle.
  static Future<void> openCapture(BuildContext context) => DockToggle.toggle('capture', () => _openCapture(context));

  static Future<void> _openCapture(BuildContext context) async {
    final voice = Speech.supported;
    final pick = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 420),
      builder: (c) {
        DockToggle.mark('capture', c);
        return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(key: const Key('cap-note'), leading: const Icon(Icons.mic), title: const Text('Sprachnotizen'), onTap: () => Navigator.of(c).pop('note')),
              if (voice) ListTile(key: const Key('cap-event-voice'), leading: const Icon(Icons.event), title: const Text('Termin per Sprache'), onTap: () => Navigator.of(c).pop('eventVoice')),
              ListTile(key: const Key('cap-event'), leading: const Icon(Icons.edit_calendar_outlined), title: const Text('Termin tippen'), onTap: () => Navigator.of(c).pop('event')),
              if (voice) ListTile(key: const Key('cap-task-voice'), leading: const Icon(Icons.checklist), title: const Text('Aufgabe per Sprache'), onTap: () => Navigator.of(c).pop('taskVoice')),
              ListTile(key: const Key('cap-task'), leading: const Icon(Icons.playlist_add), title: const Text('Aufgabe tippen'), onTap: () => Navigator.of(c).pop('task')),
              ListTile(key: const Key('cap-contact'), leading: const Icon(Icons.person_add_alt_1), title: const Text('Kontakt neu'), onTap: () => Navigator.of(c).pop('contact')),
            ],
          ),
        ),
      );
      },
    );
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case 'note':
        await showVoiceSheet(context);
      case 'event':
        await (DockActions.event ?? () => _event(context))();
      case 'eventVoice':
        await (DockActions.voiceEvent ?? () => _eventVoice(context))();
      case 'task':
        await (DockActions.task ?? () => _task(context))();
      case 'taskVoice':
        await (DockActions.voiceTask ?? () => _taskVoice(context))();
      case 'contact':
        await (DockActions.contact ?? () => showNewContactDialog(context))();
    }
  }

  static Future<void> _event(BuildContext context, {String? title, DateTime? day}) async {
    final repo = CalRepo.instance;
    await repo.load();
    if (repo.calendars.where((c) => !c.readOnly).isEmpty) await repo.sync();
    if (repo.calendars.where((c) => !c.readOnly).isEmpty) {
      if (context.mounted) _snack(context, 'Kein beschreibbarer Kalender gefunden. Zuerst bei Nextcloud anmelden.');
      return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EventEditorPage(initialTitle: title, day: day, calendarUrl: DefaultTargets.calendar())));
  }

  static Future<void> _eventVoice(BuildContext context) async {
    final r = await listenForEvent(context);
    if (r == null || !context.mounted) return;
    await _event(context, title: r.title, day: r.day);
  }

  static Future<List<DavCollection>?> _taskLists(BuildContext context) async {
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) {
      _snack(context, reason);
      return null;
    }
    try {
      return await NextcloudDav.fetchCollections(NcKind.task);
    } catch (e) {
      if (context.mounted) _snack(context, '$e');
      return null;
    }
  }

  static Future<void> _task(BuildContext context) async {
    final lists = await _taskLists(context);
    if (lists == null || !context.mounted) return;
    await showFullTaskEditor(context, lists: lists, preferredListUrl: DefaultTargets.taskList());
  }

  static Future<void> _taskVoice(BuildContext context) async {
    final lists = await _taskLists(context);
    if (lists == null || !context.mounted) return;
    await captureTaskByVoice(context, lists: lists, preferredListUrl: DefaultTargets.taskList());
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

  /// Verschiebt alle Knöpfe um [delta] (Pixel), solange keiner den Bildschirm verlässt.
  static void moveAllBubbles(Offset delta, Size screen) {
    final maxX = (screen.width - button).clamp(1.0, double.infinity);
    final maxY = (screen.height - button).clamp(1.0, double.infinity);
    final all = bubblePositions();
    var dx = delta.dx, dy = delta.dy;
    // Abgeschaltete Knöpfe bremsen das gemeinsame Verschieben nicht.
    for (final f in [for (final k in shownWindows) all[k]!]) {
      dx = dx.clamp(-f.dx * maxX, (1 - f.dx) * maxX).toDouble();
      dy = dy.clamp(-f.dy * maxY, (1 - f.dy) * maxY).toDouble();
    }
    stows.dockBubblePos.value = jsonEncode({
      for (final e in all.entries) e.key.name: [(e.value.dx + dx / maxX).clamp(0.0, 1.0), (e.value.dy + dy / maxY).clamp(0.0, 1.0)],
    });
  }

  /// Rastet alle Knöpfe in das Gitter ein ([first] zuerst, damit er seine Wunschzelle bekommt).
  static void snapBubbles(Size screen, {PipKind? first}) {
    final all = bubblePositions();
    final shown = shownWindows;
    final snapped = BubbleGrid(screen, button).snap<PipKind>({for (final k in shown) k: all[k]!}, first: first);
    all.addAll(snapped);
    stows.dockBubblePos.value = jsonEncode({for (final e in all.entries) e.key.name: [e.value.dx, e.value.dy]});
  }

  static void setBubblePosition(PipKind k, Offset frac) {
    final all = bubblePositions()..[k] = Offset(frac.dx.clamp(0.0, 1.0), frac.dy.clamp(0.0, 1.0));
    stows.dockBubblePos.value = jsonEncode({for (final e in all.entries) e.key.name: [e.value.dx, e.value.dy]});
  }
}

Widget _mailCount(PipKind k, Widget child) => k != PipKind.mail
    ? child
    : ValueListenableBuilder<int?>(valueListenable: MailBadge.unread, builder: (_, n, _) => dockCount(n ?? 0, child));

/// Alles, wovon das Aussehen des Docks abhängt.
Listenable _dockState() => Listenable.merge([
  FederDock._open,
  FederDock._tick,
  FederDock.page,
  stows.dockBottom,
  stows.dockY,
  stows.dockPinDash,
  stows.dockPinOther,
  stows.dockBubbles,
  stows.dockBubblePos,
  stows.dockBubbleGroup,
  stows.dockLeft,
  stows.dockOrder,
  stows.dockApps,
  stows.dockPhoneWindows,
  stows.dockWindowOrder,
  stows.dockWindowsOff,
  LauncherApi.apps,
  LauncherApi.iconRev,
  stows.dragon,
  stows.popupDnd,
  ...[for (final k in PipKind.values) FederPip.notifier(k)],
  MailBadge.unread,
]);

/// Macht unter der App Platz für das angeheftete Dock. Gehört in den `builder` der App.
class DockSpace extends StatefulWidget {
  const DockSpace({super.key, required this.child});

  final Widget child;

  @override
  State<DockSpace> createState() => _DockSpaceState();
}

class _DockSpaceState extends State<DockSpace> {
  late final Listenable _all = _dockState();
  @override
  void initState() {
    super.initState();
    DynamicMaterialApp.addFullscreenListener(FederDock._update);
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(FederDock._update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _all,
    child: widget.child,
    builder: (context, child) {
      final media = MediaQuery.of(context);
      final reserve = FederDock.reserves(media);
      final height = reserve ? FederDock.barHeight(media.size) + media.viewPadding.bottom : 0.0;
      // Die App bleibt immer an derselben Stelle im Baum, damit sie beim Anheften nicht neu aufgebaut wird.
      return Stack(
        children: [
          Positioned.fill(
            bottom: height,
            child: MediaQuery(
              data: reserve ? media.removePadding(removeBottom: true).removeViewPadding(removeBottom: true) : media,
              child: child!,
            ),
          ),
          if (reserve) Positioned(left: 0, right: 0, bottom: 0, height: height, child: _DockOverlay(state: _all)),
        ],
      );
    },
  );
}

/// Eigene Ebene für das angeheftete Dock (für Hinweise und Umordnen). Jede Ebene hat ihren eigenen
/// Eintrag, denn beim Zurücktreten verschwindet sie und wird später neu gebaut.
class _DockOverlay extends StatefulWidget {
  const _DockOverlay({required this.state});

  final Listenable state;

  @override
  State<_DockOverlay> createState() => _DockOverlayState();
}

class _DockOverlayState extends State<_DockOverlay> {
  late final _entry = OverlayEntry(
    builder: (context) => ListenableBuilder(listenable: widget.state, builder: (context, _) => DockBar(docked: true)),
  );

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

/// Liegt über der App: die Ecke, das hochgeholte Dock und auf dem Handy die schwebenden Fenster-Knöpfe.
class DockHost extends StatefulWidget {
  const DockHost({super.key});

  @override
  State<DockHost> createState() => _DockHostState();
}

class _DockHostState extends State<DockHost> {
  late final Listenable _all = _dockState();
  PipKind? _dragKind;
  Offset? _drag;
  var _y0 = 0.5;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _all,
      builder: (context, _) {
        final media = MediaQuery.of(context);
        final screen = media.size;
        FederDock.s = federButtonScale(screen);
        if (!FederDock.bottomDock) return _sideStack(context, screen);
        final reserved = FederDock.reserves(media);
        final open = !reserved && FederDock._open.value;
        final bottom = media.viewInsets.bottom > 0 ? media.viewInsets.bottom : media.viewPadding.bottom;
        final left = stows.dockLeft.value;
        return Stack(
          children: [
            if (stows.dockBubbles.value && !FederDock.windowsInDock(screen) && !FederDock.suppressed)
              for (final k in FederDock.shownWindows) _bubble(context, k, screen),
            if (open)
              Positioned(left: 0, right: 0, bottom: bottom, child: DockBar(docked: false)),
            if (!reserved)
              Positioned(
                left: left ? 8 : null,
                right: left ? null : 8,
                bottom: bottom + (open ? FederDock.barHeight(screen) : 0),
                child: _handle(context, open, screen.width),
              ),
          ],
        );
      },
    );
  }

  Widget _sideStack(BuildContext context, Size screen) {
    final open = FederDock._open.value || FederDock.pinned;
    const items = 8; // Nadel + sieben Knöpfe
    final panelH = items * FederDock.cell + 8;
    final top = (stows.dockY.value * screen.height).clamp(8.0, (screen.height - panelH - 8).clamp(8.0, double.infinity)).toDouble();
    return Stack(
      children: [
        if (stows.dockBubbles.value)
          for (final k in FederDock.shownWindows) _bubble(context, k, screen),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          left: stows.dockLeft.value ? (open ? 0 : -FederDock.panelWidth) : null,
          right: stows.dockLeft.value ? null : (open ? 0 : -FederDock.panelWidth),
          top: top,
          child: _bar(context, open, panelH),
        ),
      ],
    );
  }

  Widget _bar(BuildContext context, bool open, double panelH) {
    final screenH = MediaQuery.sizeOf(context).height;
    final left = stows.dockLeft.value;
    final screenW = MediaQuery.sizeOf(context).width;
    final handle = _sideHandle(context, open, panelH, left, screenH, screenW);
    final panel = DockBar(docked: false, side: true);
    return Row(
      key: const Key('dock-bar'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: left ? [panel, handle] : [handle, panel],
    );
  }

  Widget _sideHandle(BuildContext context, bool open, double panelH, bool left, double screenH, double screenW) {
    final scheme = Theme.of(context).colorScheme;
    // Griff: Tippen schaltet um, zum Rand hin ziehen fährt ein, vom Rand weg aus.
    // Langes Drücken und ziehen verschiebt die Höhe und, über die Bildschirmmitte hinaus, den Rand (links/rechts).
    return Padding(
      padding: EdgeInsets.only(top: (panelH - 64 * FederDock.s) / 2),
      child: GestureDetector(
        key: const Key('dock-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: () => FederDock._open.value = !FederDock._open.value,
        onHorizontalDragEnd: (d) {
          final v = (d.primaryVelocity ?? 0) * (left ? -1 : 1);
          if (v < -80) FederDock._open.value = true;
          if (v > 80) FederDock._open.value = false;
        },
        onLongPressStart: (_) {
          _y0 = stows.dockY.value;
          HapticFeedback.selectionClick();
        },
        onLongPressMoveUpdate: (d) => stows.dockY.value = (_y0 + d.localOffsetFromOrigin.dy / screenH).clamp(0.02, 0.95),
        onLongPressEnd: (d) {
          final toLeft = d.globalPosition.dx < screenW / 2;
          if (toLeft != stows.dockLeft.value) {
            stows.dockLeft.value = toLeft;
            HapticFeedback.mediumImpact();
          }
        },
        child: Container(
          width: FederDock.handleWidth + 8,
          height: 64 * FederDock.s,
          alignment: left ? Alignment.centerLeft : Alignment.centerRight,
          child: Container(
            width: FederDock.handleWidth,
            height: 64 * FederDock.s,
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.92),
              borderRadius: left ? const BorderRadius.horizontal(right: Radius.circular(10)) : const BorderRadius.horizontal(left: Radius.circular(10)),
              boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x55000000))],
            ),
            child: Icon(
              (open != left) ? Icons.chevron_right : Icons.chevron_left,
              size: 14 * FederDock.s,
              color: scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  /// Die kleine Ecke: Tippen oder nach oben wischen holt das Dock, lang drücken und ziehen legt sie
  /// nach links oder rechts.
  Widget _handle(BuildContext context, bool open, double screenW) {
    final scheme = Theme.of(context).colorScheme;
    final faint = !open && FederDock.suppressed;
    return GestureDetector(
      key: const Key('dock-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: () => FederDock._open.value = !FederDock._open.value,
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -80) FederDock._open.value = true;
        if (v > 80) FederDock._open.value = false;
      },
      onLongPressStart: (_) => HapticFeedback.selectionClick(),
      onLongPressEnd: (d) => stows.dockLeft.value = d.globalPosition.dx < screenW / 2,
      child: Opacity(
        opacity: faint ? 0.35 : 1,
        child: Container(
          width: FederDock.handleWidth,
          height: FederDock.handleHeight,
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.92),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x55000000))],
          ),
          child: Icon(open ? Icons.expand_more : Icons.expand_less, size: 16 * FederDock.s, color: scheme.onSurface),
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
    // Während des Ziehens wird nichts gespeichert, erst beim Loslassen.
    final shift = _drag != null && (_dragKind == k || stows.dockBubbleGroup.value) ? _drag! : Offset.zero;
    final pos = Offset((frac.dx * maxX + shift.dx).clamp(0.0, maxX), (frac.dy * maxY + shift.dy).clamp(0.0, maxY));
    final isOpen = FederPip.isOpen(k);
    final Widget icon = Icon(k.icon, size: 17 * FederDock.s);
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: FederDock.button,
      height: FederDock.button,
      child: GestureDetector(
        key: Key('dock-bubble-${k.name}'),
        onTap: () => isOpen ? FederPip.close(k) : FederPip.open(k),
        onPanStart: (_) => setState(() {
          _dragKind = k;
          _drag = Offset.zero;
        }),
        onPanUpdate: (d) => setState(() => _drag = (_drag ?? Offset.zero) + d.delta),
        // Loslassen: speichern und auf die nächste freie Gitterzelle einrasten.
        onPanEnd: (_) {
          final delta = _drag ?? Offset.zero;
          _drag = null;
          if (stows.dockBubbleGroup.value) {
            FederDock.moveAllBubbles(delta, screen);
          } else {
            final np = Offset(frac.dx * maxX, frac.dy * maxY) + delta;
            FederDock.setBubblePosition(k, Offset(maxX == 0 ? 0 : np.dx / maxX, maxY == 0 ? 0 : np.dy / maxY));
          }
          FederDock.snapBubbles(screen, first: k);
          setState(() {});
        },
        // Lang drücken: alle zusammen ziehen oder wieder einzeln.
        onLongPress: () {
          HapticFeedback.mediumImpact();
          stows.dockBubbleGroup.value = !stows.dockBubbleGroup.value;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(stows.dockBubbleGroup.value ? 'Alle Knöpfe wandern jetzt zusammen.' : 'Jeder Knopf wandert einzeln.'), duration: const Duration(seconds: 2)),
          );
        },
        // Der Tooltip fängt sonst das lange Drücken selbst ab (Gruppenmodus käme nie an).
        child: Tooltip(
          message: k.title,
          triggerMode: TooltipTriggerMode.manual,
          child: _mailCount(k, Material(
            elevation: 6,
            shape: const CircleBorder(),
            color: Colors.transparent,
            child: Container(
              foregroundDecoration: stows.dockBubbleGroup.value ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: scheme.tertiary, width: 2)) : null,
              child: FederKnob(size: FederDock.button, active: isOpen, child: icon),
            ),
          )),
        ),
      ),
    );
  }
}

/// Die Reihe der Knöpfe; auf großen Geräten mit Plus zusätzlich die Fenster-Knöpfe darüber.
class DockBar extends StatelessWidget {
  // Bewusst nicht const: liest die Einstellungen direkt und muss bei jeder Änderung neu bauen.
  // ignore: prefer_const_constructors_in_immutables
  DockBar({super.key, required this.docked, this.side = false});

  /// Senkrechte Leiste am Rand.
  final bool side;

  /// Angeheftet unter der App (volle Breite) oder darübergelegt (schwebende Tafel).
  final bool docked;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    FederDock.s = federButtonScale(media.size);
    if (side) return _sidePanel(context);
    final windows = FederDock.windowRow(media.size);
    // Oben stehen Feders eigene Knöpfe, unten links fest die drei kleinen Schalter und daneben die
    // eigenen Apps (zwei Seiten zum Wischen).
    final perRow = DockApps.free(media.size.width - 3 * _cornerSlot, FederDock.cell, fixed: 0);
    final apps = DockApps.installed();
    final first = apps.take(perRow).toList();
    final max = 2 * perRow;
    final paged = perRow > 0 && apps.length >= perRow;
    final more = paged ? apps.skip(perRow).toList() : const <LauncherApp>[];
    final second = paged && FederDock.page.value == 1;
    final add = apps.length < max ? _addApp(context, max) : null;
    final addBelow = first.length < perRow;
    // Große Geräte haben die Fenster-Knöpfe fest im Dock, das Plus/X entfällt dort.
    final arranged = _arrange(
      context,
      apps: first,
      windows: windows,
      plus: !FederDock.largeScreen(media.size),
      split: true,
    );
    // Feders Knöpfe schrumpfen lieber etwas, als zur Seite zu rutschen; erst bei sehr vielen wird gewischt.
    final topFits = arranged.top.length * FederDock.cell * _topScale * 0.8 <= media.size.width - 16;
    Widget row(List<Widget> children) => SizedBox(
      height: FederDock.cell,
      child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: children)),
    );
    final panel = Container(
      key: const Key('dock-panel'),
      padding: EdgeInsets.fromLTRB(8, 4, 8, 4 + (docked ? media.viewPadding.bottom : 0)),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: docked ? 1 : 0.95),
        borderRadius: docked ? null : const BorderRadius.vertical(top: Radius.circular(14)),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x55000000))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (topFits)
            row(arranged.top)
          else
            SizedBox(
              height: FederDock.cell,
              child: SingleChildScrollView(
                key: const Key('dock-feder'),
                scrollDirection: Axis.horizontal,
                child: Row(children: arranged.top),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _corner(context),
              Expanded(
                child: paged
                    ? _pages(
                        context,
                        second
                            ? row([for (final a in more) _moreApp(context, a), if (more.length < perRow) _addApp(context, max)])
                            : row([...arranged.bottom, if (add != null && addBelow) add]),
                        second ? 1 : 0,
                      )
                    : row([...arranged.bottom, if (add != null && addBelow) add]),
              ),
            ],
          ),
        ],
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: docked ? panel : Center(heightFactor: 1, child: panel),
    );
  }

  /// Feders Knöpfe in der oberen Reihe sind etwas kleiner als die App-Symbole.
  static const _topScale = 0.84;

  /// Breite eines der drei kleinen Schalter unten links.
  static double get _cornerSlot => 27 * FederDock.s;

  /// Unten links, fest an seinem Platz: Nadel, „Nicht stören“ und die laufenden Figuren.
  Widget _corner(BuildContext context) {
    Widget small(Widget child) => SizedBox(
      width: _cornerSlot,
      height: FederDock.cell,
      child: FittedBox(child: child),
    );
    return Row(
      key: const Key('dock-corner'),
      mainAxisSize: MainAxisSize.min,
      children: [
        small(_pin(context)),
        small(_dnd(context)),
        small(GestureDetector(onLongPress: () => _figureSettings(context), child: _figures(context))),
      ],
    );
  }

  void _figureSettings(BuildContext context) {
    if (!FederDock.pinned) FederDock._open.value = false;
    unawaited(
      showModalBottomSheet<void>(
        useRootNavigator: false,
        context: FederDock._ctx ?? context,
        showDragHandle: true,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 420),
        builder: (c) => const SafeArea(child: SingleChildScrollView(child: DragonSettingsTile())),
      ),
    );
  }

  /// Die untere Reihe mit Wischen zwischen den Seiten; zwei Punkte zeigen, wo man ist.
  Widget _pages(BuildContext context, Widget child, int at) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return GestureDetector(
      key: const Key('dock-pages'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -80) FederDock.page.value = 1;
        if (v > 80) FederDock.page.value = 0;
      },
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          SizedBox(width: double.infinity, child: child),
          IgnorePointer(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 2; i++)
                  Container(
                    key: Key('dock-dot-$i'),
                    width: 4,
                    height: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: ink.withValues(alpha: i == at ? 0.8 : 0.25)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Ein App-Platz auf der zweiten Seite: umordnen per Ziehen, herausnehmen per langem Druck.
  Widget _moreApp(BuildContext context, LauncherApp a) => SizedBox(
    key: ValueKey('dock-slot2-${a.key}'),
    width: FederDock.cell,
    height: FederDock.cell,
    child: DragReorder(
      group: 'dock2',
      id: a.key,
      onStill: () => unawaited(_remove(FederDock._ctx ?? context, a)),
      onMove: (from, to) => DockApps.save(moveId(DockApps.keys, from, to)),
      child: _app(context, a),
    ),
  );

  Widget _sidePanel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = stows.dockLeft.value;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        key: const Key('dock-panel'),
        width: FederDock.panelWidth,
        height: 8 * FederDock.cell + 8,
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.92),
          borderRadius: left
              ? const BorderRadius.only(topRight: Radius.circular(12), bottomRight: Radius.circular(12))
              : const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)),
          boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x55000000))],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: _arrange(context, plus: true).bottom),
      ),
    );
  }

  Widget _app(BuildContext context, LauncherApp a) => DockAppButton(
    key: Key('dock-app-${a.key}'),
    app: a,
    size: FederDock.button,
    onTap: () async {
      final messenger = ScaffoldMessenger.maybeOf(FederDock._ctx ?? context);
      if (!FederDock.pinned) FederDock._open.value = false;
      FederDock.page.value = 0;
      final error = await LauncherApi.launch(a);
      if (error != null) messenger?.showSnackBar(SnackBar(content: Text(error)));
    },
  );

  /// „App ins Dock legen“, solange neben den Knöpfen Platz ist.
  Widget _addApp(BuildContext context, int max) {
    return SizedBox(
      key: const Key('dock-app-add'),
      width: FederDock.cell,
      height: FederDock.cell,
      child: IconButton(
        padding: EdgeInsets.zero,
        tooltip: 'App ins Dock legen',
        icon: Icon(Icons.add_to_home_screen, size: 18 * FederDock.s, color: Theme.of(context).colorScheme.onSurface),
        onPressed: () {
          final ctx = FederDock._ctx ?? context;
          if (!FederDock.pinned) FederDock._open.value = false;
          unawaited(showDockAppPicker(ctx, max: max));
        },
      ),
    );
  }

  Future<void> _remove(BuildContext context, LauncherApp a) async {
    final yes = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (c) => AlertDialog(
        title: Text('„${a.label}“ aus dem Dock nehmen?'),
        content: const Text('Die App bleibt installiert.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Herausnehmen')),
        ],
      ),
    );
    if (yes == true) DockApps.save(DockApps.keys..remove(a.key));
  }

  Widget _window(BuildContext context, PipKind k) {
    final isOpen = FederPip.isOpen(k);
    final Widget icon = Icon(k.icon, size: 18 * FederDock.s);
    return Semantics(
      label: k.title,
      button: true,
      child: GestureDetector(
        key: Key('dock-window-${k.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!FederDock.pinned) FederDock._open.value = false;
          isOpen ? FederPip.close(k) : FederPip.open(k);
        },
        child: SizedBox(
          width: FederDock.cell,
          height: FederDock.cell,
          child: Center(child: _mailCount(k, _round(context, icon, active: isOpen))),
        ),
      ),
    );
  }

  /// Alle Symbole des Docks in einer gemeinsamen Reihenfolge: lang drücken und ziehen ordnet sie um.
  /// Beim Dock unten ([split]) stehen Feders Knöpfe oben und die eigenen [apps] darunter.
  ({List<Widget> top, List<Widget> bottom}) _arrange(BuildContext context, {List<LauncherApp> apps = const [], bool windows = false, required bool plus, bool split = false}) {
    void closeBar() {
      if (!FederDock.pinned) FederDock._open.value = false;
    }

    final byName = {for (final k in FederDock.shownWindows) k.name: k};
    final buttons = <String, Widget>{
      if (windows)
        for (final n in applyOrder(byName.keys.toList(), stows.dockWindowOrder.value)) 'win:$n': _window(context, byName[n]!),
      // Beim Dock unten stehen Nadel, „Nicht stören“ und Figuren fest in der Ecke.
      if (!split) 'pin': _pin(context),
      if (!split) 'dnd': _dnd(context),
      'apps': _btn(context, const Key('dock-apps'), Icons.apps, 'Favoriten (lang drücken: Alle Apps)', (c) => FederDock.openApps(c), badge: true),
      'camera': _btn(context, const Key('dock-camera'), Icons.photo_camera_outlined, 'Kamera starten', FederDock.openCamera),
      'voice': _mic(context),
      'dial': _btn(context, const Key('dock-dial'), Icons.dialpad, 'Telefon: Nummer wählen', FederDock.openDial),
      if (!split) 'figures': _figures(context),
      if (plus && byName.isNotEmpty) 'plus': _plus(context),
      for (final a in apps) 'app:${a.key}': _app(context, a),
    };
    final still = <String, VoidCallback>{
      for (final a in apps) 'app:${a.key}': () => unawaited(_remove(FederDock._ctx ?? context, a)),
      'apps': () {
        closeBar();
        FederDock.openAllApps(FederDock._ctx ?? context);
      },
      'voice': () {
        closeBar();
        unawaited(showVoiceSheet(FederDock._ctx ?? context));
      },
      'figures': () => _figureSettings(context),
    };
    final order = applyOrder(buttons.keys.toList(), stows.dockOrder.value);
    final slots = [
      for (final k in order)
        SizedBox(
          key: ValueKey('dock-slot-$k'),
          width: split && !k.startsWith('app:') ? FederDock.cell * _topScale : FederDock.cell,
          height: FederDock.cell,
          child: DragReorder(
            group: 'dock',
            id: k,
            onStill: still[k],
            onMove: (from, to) => stows.dockOrder.value = jsonEncode(moveId(order, from, to)),
            child: split && !k.startsWith('app:') ? FittedBox(child: buttons[k]!) : buttons[k]!,
          ),
        ),
    ];
    if (!split) return (top: const [], bottom: slots);
    return (
      top: [for (final (i, k) in order.indexed) if (!k.startsWith('app:')) slots[i]],
      bottom: [for (final (i, k) in order.indexed) if (k.startsWith('app:')) slots[i]],
    );
  }

  Widget _pin(BuildContext context) {
    final pinned = FederDock.pinned;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: FederDock.cell,
      height: FederDock.cell,
      // Ohne Tooltip: Er finge das lange Drücken ab, mit dem sich die Nadel verschieben lässt.
      child: Semantics(
        label: pinned
            ? (side ? 'Loslösen (fährt wieder ein)' : 'Loslösen (nur noch die Ecke)')
            : (side ? 'Anheften (bleibt ausgefahren)' : 'Anheften (bekommt eigenen Platz)'),
        button: true,
        child: GestureDetector(
          key: const Key('dock-pin'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            FederDock.setPinned(!pinned);
            FederDock._open.value = side && pinned; // Seitenleiste: nach dem Loslösen offen lassen
            FederDock._update();
          },
          child: Center(child: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 18 * FederDock.s, color: pinned ? scheme.primary : scheme.onSurface)),
        ),
      ),
    );
  }

  Widget _round(BuildContext context, Widget icon, {bool active = false, Color? ground, Color? ink}) => DecoratedBox(
    decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(blurRadius: 2, color: Color(0x44000000))]),
    child: FederKnob(size: FederDock.button, active: active, ground: ground, ink: ink, child: icon),
  );

  Widget _btn(BuildContext context, Key key, IconData icon, String tip, Future<void> Function(BuildContext) run, {bool badge = false}) {
    Widget knob = _round(context, Icon(icon, size: 18 * FederDock.s));
    if (badge) {
      final plain = knob;
      knob = ValueListenableBuilder<Map<String, int>>(
        valueListenable: LauncherApi.badges,
        builder: (_, m, _) => dockCount(LauncherFavorites.total(m), plain),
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
          unawaited(run(FederDock._ctx ?? context));
        },
        child: SizedBox(width: FederDock.cell, height: FederDock.cell, child: Center(child: knob)),
      ),
    );
  }

  /// Mikrofon mit Stift: Tippen öffnet die Erfassung (Sprachnotiz, Termin, Aufgabe, Kontakt), lang drücken nimmt sofort auf.
  Widget _mic(BuildContext context) {
    final k = FederDock.s;
    return Semantics(
      label: 'Erfassen: Sprachnotiz, Termin, Aufgabe, Kontakt (lang drücken: sofort aufnehmen)',
      button: true,
      child: GestureDetector(
        key: const Key('dock-voice'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!FederDock.pinned) FederDock._open.value = false;
          unawaited(FederDock.openCapture(FederDock._ctx ?? context));
        },
        child: SizedBox(
          width: FederDock.cell,
          height: FederDock.cell,
          child: Center(
            child: _round(
              context,
              Stack(
                alignment: Alignment.center,
                children: [
                  Icon(Icons.mic, size: 19 * k),
                  Positioned(right: 3 * k, bottom: 3 * k, child: Icon(Icons.edit, size: 9 * k)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Figuren (Drache, Familie, …): Tippen schaltet alle laufenden Figuren ein oder aus, lang drücken öffnet die Einstellungen.
  Widget _figures(BuildContext context) {
    final on = stows.dragon.value;
    return Semantics(
      label: on ? 'Laufende Figuren ausschalten (lang drücken: Einstellungen)' : 'Laufende Figuren einschalten (lang drücken: Einstellungen)',
      button: true,
      child: GestureDetector(
        key: const Key('dock-figures'),
        behavior: HitTestBehavior.opaque,
        onTap: () => stows.dragon.value = !stows.dragon.value,
        child: SizedBox(
          width: FederDock.cell,
          height: FederDock.cell,
          child: Center(
            child: _round(context, Icon(on ? Icons.pets : Icons.pets_outlined, size: 18 * FederDock.s), active: on),
          ),
        ),
      ),
    );
  }

  /// „Nicht stören“: von jeder Seite aus, auch mitten im Spiel.
  Widget _dnd(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = stows.popupDnd.value;
    return Semantics(
      label: on ? 'Nicht stören ist an: Meldefenster wieder zulassen' : 'Nicht stören: keine Meldefenster',
      button: true,
      child: GestureDetector(
        key: const Key('dock-dnd'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          stows.popupDnd.value = !on;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(on ? 'Meldefenster sind wieder an.' : 'Nicht stören: keine Meldefenster von Feder.'),
              duration: const Duration(seconds: 2),
            ),
          );
        },
        child: SizedBox(
          width: FederDock.cell,
          height: FederDock.cell,
          child: Center(
            child: _round(context, Icon(on ? Icons.do_not_disturb_on : Icons.do_not_disturb_on_outlined, size: 18 * FederDock.s), ground: on ? scheme.error : null, ink: on ? scheme.onError : null),
          ),
        ),
      ),
    );
  }

  /// Plus: schaltet die Fenster-Knöpfe ein und aus.
  Widget _plus(BuildContext context) {
    final on = stows.dockBubbles.value;
    return Semantics(
      label: 'Schwebende Fenster-Knöpfe ein oder aus',
      button: true,
      child: GestureDetector(
        key: const Key('dock-plus'),
        behavior: HitTestBehavior.opaque,
        onTap: () => stows.dockBubbles.value = !stows.dockBubbles.value,
        child: SizedBox(
          width: FederDock.cell,
          height: FederDock.cell,
          child: Center(
            child: _round(context, Icon(on ? Icons.close : Icons.add, size: 18 * FederDock.s), active: on),
          ),
        ),
      ),
    );
  }
}
