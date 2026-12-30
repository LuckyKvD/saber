import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

/// Eigene App-Auswahl fürs Dock unten (getrennt von den Favoriten, je Gerät, ohne Abgleich).
abstract class DockApps {
  static List<String> parse(String raw) {
    if (raw.isEmpty) return const [];
    try {
      return [...(jsonDecode(raw) as List).whereType<String>()];
    } catch (_) {
      return const [];
    }
  }

  static List<String> get keys => parse(stows.dockApps.value);

  static void save(List<String> keys) => stows.dockApps.value = keys.isEmpty ? '' : jsonEncode(keys);

  /// Gewählte und noch installierte Apps in der gespeicherten Reihenfolge.
  static List<LauncherApp> installed() {
    final byKey = {for (final a in LauncherApi.apps.value) a.key: a};
    return [for (final k in keys) ?byKey[k]];
  }

  /// Plätze in einer Reihe neben [fixed] festen Knöpfen.
  static int free(double width, double cell, {int fixed = 8}) => (((width - 16) / cell).floor() - fixed).clamp(0, 99);
}

/// Zahl der Benachrichtigungen oben rechts am Dock-Symbol.
Widget dockCount(int n, Widget child) => Badge(isLabelVisible: n > 0, backgroundColor: Colors.red, textColor: Colors.white, label: Text(n > 99 ? '99+' : '$n'), child: child);

/// Ein App-Symbol im Dock: Antippen startet. Lang drücken und ziehen oder ohne Ziehen loslassen regelt das Dock.
class DockAppButton extends StatefulWidget {
  const DockAppButton({super.key, required this.app, required this.size, required this.onTap});

  final LauncherApp app;
  final double size;
  final VoidCallback onTap;

  @override
  State<DockAppButton> createState() => _DockAppButtonState();
}

class _DockAppButtonState extends State<DockAppButton> {
  late Future<Uint8List?> _icon = LauncherApi.icon(widget.app);

  @override
  void didUpdateWidget(DockAppButton old) {
    super.didUpdateWidget(old);
    if (old.app.key != widget.app.key) _icon = LauncherApi.icon(widget.app);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${widget.app.label} (lang drücken: verschieben oder herausnehmen)',
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Center(
        child: SizedBox.square(
          dimension: widget.size,
          child: ValueListenableBuilder<Map<String, int>>(
            valueListenable: LauncherApi.badges,
            builder: (context, badges, icon) => dockCount(badges[widget.app.package] ?? 0, icon!),
            child: FutureBuilder(
              future: _icon,
              builder: (context, snap) => snap.data == null ? Icon(Icons.android, size: widget.size * 0.8) : Image.memory(snap.data!, gaplessPlayback: true),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Auswahlblatt: höchstens [max] Apps ankreuzen.
Future<void> showDockAppPicker(BuildContext context, {required int max}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: false,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 480),
  builder: (context) => _DockAppPicker(max: max),
);

class _DockAppPicker extends StatefulWidget {
  const _DockAppPicker({required this.max});

  final int max;

  @override
  State<_DockAppPicker> createState() => _DockAppPickerState();
}

class _DockAppPickerState extends State<_DockAppPicker> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final chosen = DockApps.installed().map((a) => a.key).toList();
    final apps = [for (final a in LauncherApi.apps.value) if (a.label.toLowerCase().contains(_query.toLowerCase())) a];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Text('Apps im Dock: ${chosen.length} von ${widget.max}', style: Theme.of(context).textTheme.titleMedium),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                contextMenuBuilder: federContextMenu,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'App suchen'),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: apps.length,
                itemBuilder: (context, i) {
                  final a = apps[i];
                  final on = chosen.contains(a.key);
                  return CheckboxListTile(
                    key: Key('dock-pick-${a.key}'),
                    title: Text(a.work ? '${a.label} (Arbeit)' : a.label),
                    value: on,
                    onChanged: !on && chosen.length >= widget.max
                        ? null
                        : (v) => setState(() => DockApps.save(v == true ? [...chosen, a.key] : [for (final k in chosen) if (k != a.key) k])),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
