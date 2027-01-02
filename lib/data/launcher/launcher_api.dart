import 'dart:convert';
import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:saber/components/theming/feder_palette.dart';
import 'package:saber/data/usage/usage_service.dart';
import 'package:saber/data/games/game_sync.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/media_state.dart';
import 'package:saber/data/launcher/launcher_state.dart';
import 'package:saber/data/launcher/launcher_sync.dart';
import 'package:saber/data/launcher/message_alert.dart';
import 'package:saber/data/prefs.dart';

/// Eine startbare App (aus `LauncherApps`, deckt Arbeitsprofile ab).
@immutable
class LauncherApp {
  const LauncherApp({required this.package, required this.cls, required this.label, required this.profile, required this.work});

  final String package;
  final String cls;
  final String label;
  final int profile;
  final bool work;

  String get key => '$package/$cls/$profile';

  Map<String, Object> toMap() => {'package': package, 'class': cls, 'label': label, 'profile': profile, 'work': work};

  factory LauncherApp.fromMap(Map<Object?, Object?> m) => LauncherApp(
    package: m['package']! as String,
    cls: m['class']! as String,
    label: m['label']! as String,
    profile: (m['profile'] as num?)?.toInt() ?? 0,
    work: m['work'] == true,
  );
}

/// Zwischenspeicher der App-Liste (Name, Paket, Klasse): nur zur schnellen Anzeige, wird sofort erneuert.
abstract final class AppListCache {
  static String encode(List<LauncherApp> apps) => jsonEncode([for (final a in apps) a.toMap()]);

  static List<LauncherApp> decode(String raw) {
    if (raw.isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is! List) return const [];
      return [
        for (final e in v)
          if (e is Map && e['package'] is String && e['class'] is String && e['label'] is String) LauncherApp.fromMap(e.cast<Object?, Object?>()),
      ];
    } on Object {
      return const [];
    }
  }
}

class HomeState {
  const HomeState({required this.enabled, required this.isDefault});
  final bool enabled;
  final bool isDefault;
}

/// Brücke zur nativen Launcher-Seite (siehe LauncherChannel.kt).
abstract class LauncherApi {
  static final _log = Logger('LauncherApi');
  static const _channel = MethodChannel('de.luckykvd.feder/launcher');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Aktuelle App-Liste (alphabetisch). Wird bei Installieren/Deinstallieren/Update automatisch neu geladen.
  static final apps = ValueNotifier<List<LauncherApp>>(const []);

  /// Home-Taste gedrückt (Feder ist Startbildschirm): offene Editoren speichern und zur Startseite gehen.
  static Future<void> Function()? onHome;

  /// Offene Hinweise je App (Paketname → Anzahl aktiver Benachrichtigungen). Leer, solange der Benachrichtigungszugriff fehlt.
  static final badges = ValueNotifier<Map<String, int>>(const {});

  /// Neue Nachricht einer gewählten App (Fenster in Feder). Wird von [MessagePopup] gesetzt.
  static void Function(MessageAlert)? onMessage;

  /// Apps, für die ein Nachrichten-Fenster erscheint (Paketnamen). Leer = aus.
  static final messageApps = ValueNotifier<List<String>>(const []);

  static void loadMessageApps() {
    messageApps.value = MessageApps.parse(stows.messageAlertApps.value);
    unawaited(_pushMessageApps());
  }

  static void setMessageApps(List<String> packages) {
    messageApps.value = packages;
    stows.messageAlertApps.value = MessageApps.encode(packages);
    unawaited(_pushMessageApps());
    _touched();
  }

  /// Aktuell sichtbare Meldungen der gewählten Apps (nur im Arbeitsspeicher, neueste zuerst).
  static Future<List<ActiveMessage>> activeMessages() async {
    if (!supported || messageApps.value.isEmpty) return const [];
    try {
      final raw = await _channel.invokeListMethod<Object?>('activeMessages') ?? const [];
      return ActiveMessage.sortedUnique([for (final r in raw) ?ActiveMessage.tryParse(r)]);
    } catch (_) {
      return const [];
    }
  }

  /// Räumt die sichtbaren Meldungen der gewählten Apps aus der Statusleiste. Gibt die Anzahl zurück.
  static Future<int> dismissMessages() async {
    if (!supported) return 0;
    try {
      return await _channel.invokeMethod<int>('dismissMessages') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Einstellungen der Meldefenster an Android (gelten auch, wenn Feder nicht vorn ist).
  static Future<void> setPopupConfig(List<String> kinds, List<String> apps, {required bool lockContent, String look = ''}) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setPopupConfig', {'kinds': kinds, 'apps': apps, 'lockContent': lockContent, 'look': look});
    } catch (_) {}
  }

  /// Was im Hintergrund-Fenster passiert ist: gewählte Mail-Aktion und ob schon ein Mail-Fenster da war.
  static Future<({String? mail, String? key, List<String> deletes, bool mailShown})> takePopupState() async {
    const nothing = (mail: null, key: null, deletes: <String>[], mailShown: false);
    if (!supported) return nothing;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('takePopupState');
      return (mail: m?['mail'] as String?, key: m?['key'] as String?, deletes: [...((m?['deletes'] as List?) ?? const []).whereType<String>()], mailShown: m?['mailShown'] == true);
    } catch (_) {
      return nothing;
    }
  }

  /// Im Fenster über anderen Apps nur diese Mails behalten.
  static Future<void> keepPopupMails(List<String> keys) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('keepPopupMails', keys);
    } catch (_) {}
  }

  static Future<bool> canOverlay() async {
    if (!supported) return true;
    try {
      return await _channel.invokeMethod<bool>('canOverlay') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openOverlaySettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openOverlaySettings');
    } catch (_) {}
  }

  static Future<void> _pushMessageApps() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setMessageApps', {'packages': messageApps.value});
    } catch (_) {}
  }

  /// Laufende Wiedergaben anderer Apps (Musik, Podcasts). Leer ohne Benachrichtigungszugriff.
  static final media = ValueNotifier<List<MediaItem>>(const []);

  static Future<void> refreshMedia() async {
    if (!supported) return;
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('mediaSessions') ?? const [];
      final list = [for (final m in raw) MediaItem.fromMap(m)];
      if (!listEquals(list, media.value)) media.value = list;
    } catch (_) {}
  }

  static Future<Uint8List?> mediaArt(String package) async {
    try {
      return await _channel.invokeMethod<Uint8List>('mediaArt', {'package': package});
    } catch (_) {
      return null;
    }
  }

  /// [action]: play, pause, next, prev.
  static Future<void> mediaControl(String package, String action) async {
    try {
      await _channel.invokeMethod<void>('mediaControl', {'package': package, 'action': action});
    } catch (_) {}
  }

  /// Favoriten (Paketnamen in Reihenfolge).
  static final favorites = ValueNotifier<List<String>>(LauncherFavorites.defaults);

  static void loadFavorites() {
    favorites.value = LauncherFavorites.parse(stows.launcherFavorites.value) ?? LauncherFavorites.defaults;
  }

  static void setFavorites(List<String> packages) {
    favorites.value = packages;
    stows.launcherFavorites.value = LauncherFavorites.encode(packages);
    _touched();
  }

  /// Favoriten wurden vom Nutzer schon einmal gewählt (sonst gelten die Standard-Favoriten).
  static bool get favoritesChosen => LauncherFavorites.parse(stows.launcherFavorites.value) != null;

  /// Wird nach jeder eigenen Änderung gerufen (Abgleich anstoßen).
  static void Function()? onLauncherChanged;

  static void _touched() {
    stows.launcherUpdated.value = DateTime.now().millisecondsSinceEpoch;
    onLauncherChanged?.call();
  }

  /// Übernimmt einen neueren Stand eines anderen Geräts. Das zählt nicht als eigene Änderung.
  static void adoptState(LauncherState s) {
    if (s.favorites != null) {
      favorites.value = s.favorites!;
      stows.launcherFavorites.value = LauncherFavorites.encode(s.favorites!);
    }
    folders.value = s.folders;
    stows.launcherFolders.value = AppFolders.encode(s.folders);
    messageApps.value = s.messageApps;
    stows.messageAlertApps.value = MessageApps.encode(s.messageApps);
    unawaited(_pushMessageApps());
    stows.launcherUpdated.value = s.updated;
  }

  /// Ordner in „Alle Apps“ (nur Name und Paketnamen, lokal).
  static final folders = ValueNotifier<List<AppFolder>>(const []);

  static void loadFolders() {
    folders.value = AppFolders.parse(stows.launcherFolders.value);
    hidden.value = _parseList(stows.launcherHidden.value);
  }

  static Set<String> _parseList(String raw) {
    if (raw.isEmpty) return const {};
    try {
      final d = jsonDecode(raw);
      return d is List ? {for (final e in d) if (e is String) e} : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Versteckte Apps: fehlen in Raster und Suche, bis man sie einblendet.
  static final hidden = ValueNotifier<Set<String>>(const {});

  static void setHidden(Set<String> v) {
    hidden.value = v;
    stows.launcherHidden.value = jsonEncode(v.toList()..sort());
  }

  /// Installierte Symbolpakete (Paketname und Anzeigename).
  static Future<List<({String package, String label})>> iconPacks() async {
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('iconPacks') ?? const [];
    return [for (final m in raw) (package: '${m['package']}', label: '${m['label']}')];
  }

  /// Wählt das Symbolpaket für alle Apps; leer = Originalsymbole.
  static void setIconPack(String pack) {
    stows.iconPack.value = pack;
    _cache.clear();
    _pending.clear();
    iconRev.value++;
    apps.value = List.of(apps.value);
  }

  /// Zählt hoch, wenn sich ein Symbol geändert hat; Kacheln laden dann neu.
  static final iconRev = ValueNotifier<int>(0);

  static void setFolders(List<AppFolder> list) {
    folders.value = list;
    stows.launcherFolders.value = AppFolders.encode(list);
    _touched();
  }

  static Map<String, int> _parseBadges(Object? raw) {
    if (raw is! Map) return const {};
    return {for (final e in raw.entries) if (e.key is String && e.value is num) e.key! as String: (e.value! as num).toInt()};
  }

  static Future<void> refreshBadges() async {
    if (!supported) return;
    try {
      badges.value = _parseBadges(await _channel.invokeMethod<Object?>('badges'));
    } catch (_) {}
  }

  /// Hat Feder den „Benachrichtigungszugriff“ (nötig für die roten Punkte)?
  static Future<bool> notificationAccess() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('notificationAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotificationAccess() => _channel.invokeMethod<void>('openNotificationAccess');

  /// App-Info von Feder selbst (dort „Eingeschränkte Einstellungen zulassen“).
  static Future<void> openOwnAppInfo() => _channel.invokeMethod<void>('openOwnAppInfo');

  /// „Zurück“, wenn nichts mehr zu schließen ist und Feder Startbildschirm ist: von einem Bereich (Dokumente, Organizer …)
  /// zurück zur Startseite, wie bei jedem Launcher. Auf der Startseite selbst passiert nichts.
  static void Function()? onBackAtRoot;

  static var _inited = false;

  /// Feder ist gerade der Standard-Startbildschirm. Dann darf „Zurück“ auf der Startseite die App nicht schließen
  /// (ein Startbildschirm hat kein „Dahinter“).
  static var homeIsDefault = false;

  static Future<void> refreshHomeState() async {
    if (!supported) return;
    try {
      homeIsDefault = (await homeState()).isDefault;
    } catch (_) {}
  }

  static Future<void> init() async {
    if (!supported || _inited) return;
    _inited = true;
    unawaited(refreshHomeState());
    loadAppCache();
    loadFavorites();
    loadFolders();
    loadMessageApps();
    LauncherSync.start();
    GameSync.start();
    MoveService.start();
    UsageService.start();
    NetStatus.start();
    unawaited(hideFromRecents(stows.hideFromRecents.value));
    stows.hideFromRecents.addListener(() => unawaited(hideFromRecents(stows.hideFromRecents.value)));
    unawaited(refreshBadges());
    unawaited(refreshMedia());
    // Erst nach dem Router registrieren: Der Router darf „Zurück“ zuerst bearbeiten (Seiten schließen, Dialoge).
    // Bleibt nichts zum Schließen übrig, verschluckt dieser Wächter die Taste, statt die App zu beenden.
    WidgetsBinding.instance.addObserver(_BackGuard());
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'appsChanged') unawaited(refresh());
      if (call.method == 'homePressed') await onHome?.call();
      if (call.method == 'badges') badges.value = _parseBadges(call.arguments);
      if (call.method == 'media') unawaited(refreshMedia());
      if (call.method == 'message') {
        final a = MessageAlert.fromMap((call.arguments as Map).cast<Object?, Object?>());
        if (!a.isEmpty) onMessage?.call(a);
      }
    });
  }

  /// Zuletzt bekannte App-Liste sofort anzeigen (nach einem Neustart von Feder), bis die frische da ist.
  static void loadAppCache() {
    if (apps.value.isNotEmpty) return;
    final cached = AppListCache.decode(stows.launcherAppCache.value);
    if (cached.isNotEmpty) apps.value = cached;
  }

  static Future<void> refresh() async {
    if (!supported) return;
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('listApps') ?? const [];
      final list = [for (final m in raw) LauncherApp.fromMap(m)]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
      apps.value = list;
      stows.launcherAppCache.value = AppListCache.encode(list);
    } catch (e) {
      _log.warning('App-Liste nicht lesbar: $e');
    }
  }

  // ---- Icons: begrenzter Speicher-Cache, geladen erst bei Bedarf --------------------------------------------------

  static const _cacheMax = 300;
  static final _cache = LinkedHashMap<String, Uint8List?>();
  static final _pending = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> icon(LauncherApp a, {int size = 144}) => _nativeIcon(a, size);

  /// Angaben zum Symbolpaket; der Feder-Stil bekommt die Farben der gewählten Farbmischung.
  static Map<String, Object> iconStyle(String pack) {
    if (pack != 'feder') return {'pack': pack};
    final p = FederPalette.current;
    return {'pack': pack, 'ground': p.bar.toARGB32(), 'ink': p.accent.toARGB32()};
  }

  static bool _paletteWatched = false;

  static void _watchPalette() {
    if (_paletteWatched) return;
    _paletteWatched = true;
    stows.federPalette.addListener(() {
      if (stows.iconPack.value == 'feder') setIconPack('feder');
    });
  }

  static Future<Uint8List?> _nativeIcon(LauncherApp a, int size) {
    _watchPalette();
    final k = '${a.key}@$size';
    if (_cache.containsKey(k)) {
      final v = _cache.remove(k);
      _cache[k] = v; // zuletzt benutzt nach hinten
      return Future.value(v);
    }
    return _pending[k] ??= () async {
      try {
        final b = await _channel.invokeMethod<Uint8List>('icon', {'package': a.package, 'class': a.cls, 'profile': a.profile, 'size': size, ...iconStyle(stows.iconPack.value)});
        _cache[k] = b;
        while (_cache.length > _cacheMax) {
          _cache.remove(_cache.keys.first);
        }
        return b;
      } finally {
        unawaited(Future<void>.microtask(() => _pending.remove(k)));
      }
    }();
  }

  // ---- Aktionen ---------------------------------------------------------------------------------------------------

  /// Startet die App. Gibt eine verständliche Fehlermeldung zurück, wenn das nicht geht, sonst `null`.
  static Future<String?> launch(LauncherApp a) async {
    try {
      await _channel.invokeMethod<void>('launch', {'package': a.package, 'class': a.cls, 'profile': a.profile});
      return null;
    } on PlatformException catch (e) {
      return 'Die App „${a.label}“ lässt sich nicht starten (${e.message ?? 'unbekannter Grund'}). Sie ist evtl. deaktiviert, pausiert oder gesperrt.';
    }
  }

  /// Startet die App in einem Fenster (Freiform). Gibt einen Hinweis zurück, wenn das nicht geht, sonst `null`.
  static Future<String?> launchInWindow(LauncherApp a) async {
    try {
      final r = await _channel.invokeMethod<String>('launchFreeform', {'package': a.package, 'class': a.cls, 'profile': a.profile});
      return windowHint(r);
    } on PlatformException catch (e) {
      return 'Die App „${a.label}“ lässt sich nicht starten (${e.message ?? 'unbekannter Grund'}).';
    }
  }

  static String? windowHint(String? result) => switch (result) {
    null => null,
    'NOFEATURE' => 'Android meldet keinen Fenstermodus. In den Entwickleroptionen „Freiform-Fenster aktivieren“ einschalten und das Gerät neu starten.',
    _ => 'Android hat das Fenster abgelehnt, die App wurde normal gestartet ($result).',
  };

  /// Play-Store-Seite der App.
  static Future<void> playStore(LauncherApp a) => _channel.invokeMethod<void>('playStore', {'package': a.package});

  static Future<void> appInfo(LauncherApp a) =>
      _channel.invokeMethod<void>('appInfo', {'package': a.package, 'class': a.cls, 'profile': a.profile});

  static Future<void> uninstall(LauncherApp a) => _channel.invokeMethod<void>('uninstall', {'package': a.package});

  static Future<HomeState> homeState() async {
    final m = await _channel.invokeMapMethod<String, Object?>('homeState');
    return HomeState(enabled: m?['enabled'] == true, isDefault: m?['isDefault'] == true);
  }

  static Future<HomeState> setHomeEnabled(bool on) async {
    final m = await _channel.invokeMapMethod<String, Object?>('setHomeEnabled', {'enabled': on});
    return HomeState(enabled: m?['enabled'] == true, isDefault: m?['isDefault'] == true);
  }

  /// Startet die Kamera-App des Geräts. `false`, wenn keine Kamera-App gefunden wurde.
  static Future<bool> openCamera() async => await _channel.invokeMethod<bool>('openCamera') ?? false;

  static Future<void> requestHome() => _channel.invokeMethod<void>('requestHome');

  /// Warum der Prozess von Feder zuletzt beendet wurde (neueste zuerst; leer unter Android 11).
  static Future<List<ExitReason>> exitReasons() async {
    try {
      final l = await _channel.invokeMethod<List<Object?>>('exitReasons') ?? const [];
      return [for (final m in l) ?ExitReason.fromMap(m)];
    } catch (_) {
      return const [];
    }
  }

  /// Blendet Feder in der App-Übersicht aus (nur wirksam, wenn Feder Startbildschirm ist).
  static Future<bool> hideFromRecents(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('hideFromRecents', {'on': on}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openHomeSettings() => _channel.invokeMethod<void>('openHomeSettings');

  /// Dart ist gestartet: der Absturzzähler wird zurückgesetzt.
  static Future<void> markReady() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('markReady');
    } catch (_) {}
  }
}

class _BackGuard with WidgetsBindingObserver {
  @override
  Future<bool> didPopRoute() async {
    if (!LauncherApi.homeIsDefault) return false;
    LauncherApi.onBackAtRoot?.call();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(LauncherApi.refreshHomeState());
      unawaited(LauncherApi.refreshBadges());
      unawaited(LauncherApi.refreshMedia());
    }
  }
}


/// Ein Eintrag der Beendigungsgründe, die Android zu Feders Prozess führt.
class ExitReason {
  const ExitReason({required this.time, required this.reason, required this.description, required this.rssKb});
  final DateTime time;
  final String reason;
  final String description;
  final int rssKb;

  static ExitReason? fromMap(Object? m) {
    if (m is! Map) return null;
    final t = m['time'];
    final r = m['reason'];
    if (t is! int || r is! String) return null;
    final d = m['description'];
    final rss = m['rssKb'];
    return ExitReason(time: DateTime.fromMillisecondsSinceEpoch(t), reason: r, description: d is String ? d : '', rssKb: rss is int ? rss : 0);
  }

  /// Eine Zeile zum Lesen, z. B. „13.12. 21:04 · Zu wenig Speicher (vom System beendet) · 812 MB“.
  String get line {
    String two(int v) => v.toString().padLeft(2, '0');
    final when = '${time.day}.${time.month}. ${two(time.hour)}:${two(time.minute)}';
    final mem = rssKb > 0 ? ' · ${(rssKb / 1024).round()} MB belegt' : '';
    final desc = description.isEmpty ? '' : '\n$description';
    return '$when · $reason$mem$desc';
  }
}
