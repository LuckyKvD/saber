import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:saber/data/dash/dash_store.dart';
import 'package:saber/data/dash/widget_ids.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

/// Ein auf dem Gerät installiertes Widget einer anderen App.
@immutable
class HostWidgetInfo {
  const HostWidgetInfo({
    required this.package,
    required this.className,
    required this.label,
    required this.app,
    required this.minW,
    required this.minH,
  });

  final String package, className, label, app;

  /// Mindestgröße in dp, wie vom Widget angegeben.
  final int minW, minH;

  factory HostWidgetInfo.fromMap(Map<Object?, Object?> m) => HostWidgetInfo(
    package: (m['package'] as String?) ?? '',
    className: (m['class'] as String?) ?? '',
    label: (m['label'] as String?) ?? '',
    app: (m['app'] as String?) ?? '',
    minW: (m['minW'] as num?)?.toInt() ?? 0,
    minH: (m['minH'] as num?)?.toInt() ?? 0,
  );

  /// Suche nach App- oder Widget-Name; leer findet alles.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty || label.toLowerCase().contains(q) || app.toLowerCase().contains(q);
  }
}

/// Anbindung an den Android-Widget-Host (AppWidgetHost). Nur auf Android; sonst leer.
abstract final class WidgetHostApi {
  static const _channel = MethodChannel('de.luckykvd.feder/widgethost');

  static Future<List<HostWidgetInfo>> list() async {
    if (!LauncherApi.supported) return const [];
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('list') ?? const [];
      return [for (final m in raw) HostWidgetInfo.fromMap(m)];
    } catch (_) {
      return const [];
    }
  }

  static Future<Uint8List?> preview(HostWidgetInfo w) async {
    if (!LauncherApi.supported) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('preview', {'package': w.package, 'class': w.className});
    } catch (_) {
      return null;
    }
  }

  /// Bindet das Widget (das System fragt einmal nach) und startet ggf. dessen Einrichtung.
  /// Gibt die Widget-ID zurück, null bei Abbruch oder Fehler.
  static Future<int?> bind(HostWidgetInfo w) async {
    if (!LauncherApi.supported) return null;
    try {
      final id = await _channel.invokeMethod<int>('bind', {'package': w.package, 'class': w.className});
      if (id != null) _remember(id);
      return id;
    } catch (_) {
      return null;
    }
  }

  static void _remember(int id) {
    stows.hostWidgetIds.value = WidgetIds.encode([...WidgetIds.parse(stows.hostWidgetIds.value), id]);
  }

  /// Gibt vergebene Widget-IDs frei, die in keinem Layout mehr stehen (gelöschte Kacheln, entfernte Seiten).
  /// Läuft beim Start, nicht während der Sitzung, damit „Rückgängig“ nach dem Löschen funktioniert.
  /// Ist ein gespeichertes Layout nicht lesbar, passiert nichts. Gibt die Zahl freigegebener IDs zurück.
  static Future<int> cleanup(DashStore store) async {
    if (!LauncherApi.supported) return 0;
    await stows.hostWidgetIds.waitUntilRead();
    await stows.dashLayouts.waitUntilRead();
    final all = store.loadAll();
    if (!all.complete) return 0;
    final allocated = WidgetIds.parse(stows.hostWidgetIds.value);
    final used = WidgetIds.referenced(all.layouts);
    final stale = WidgetIds.stale(allocated, used);
    if (stale.isEmpty) return 0;
    for (final id in stale) {
      await release(id);
    }
    stows.hostWidgetIds.value = WidgetIds.encode(allocated.where(used.contains));
    return stale.length;
  }

  static Future<void> release(int id) async {
    if (!LauncherApi.supported) return;
    try {
      await _channel.invokeMethod<void>('release', {'id': id});
    } catch (_) {}
  }

  /// Ob das System die Widget-ID noch kennt (nicht mehr nach Neuinstallation oder Deinstallation der App).
  static Future<bool> isValid(int id) async {
    if (!LauncherApi.supported) return false;
    try {
      return await _channel.invokeMethod<bool>('valid', {'id': id}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
