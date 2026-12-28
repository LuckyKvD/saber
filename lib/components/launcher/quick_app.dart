import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/launcher/app_search.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:stow_plain/stow_plain.dart';

/// Die beiden Schnellstart-Knöpfe der Startseite. Jedes Gerät merkt sich seine Wahl selbst.
enum QuickSlot {
  pay('Bezahlen', 'Bezahl-App wählen', Icons.contactless_outlined),
  cards('Kundenkarten', 'Karten-App wählen', Icons.wallet_outlined);

  const QuickSlot(this.label, this.title, this.icon);

  final String label;
  final String title;
  final IconData icon;

  PlainStow<String> get stow => this == pay ? stows.payApp : stows.cardsApp;
}

/// Die App hinter einem Knopf. Gemerkt wird nur ihr Schlüssel.
abstract final class QuickApp {
  /// Die gemerkte App. Nach einem App-Update kann sich die Startklasse ändern: dann zählt das Paket.
  static LauncherApp? find(String key, List<LauncherApp> apps) {
    if (key.isEmpty) return null;
    for (final a in apps) {
      if (a.key == key) return a;
    }
    final p = key.split('/');
    for (final a in apps) {
      if (a.package == p.first && '${a.profile}' == p.last) return a;
    }
    return null;
  }

  static Future<List<LauncherApp>> _apps() async {
    if (LauncherApi.apps.value.isEmpty) await LauncherApi.refresh();
    return LauncherApi.apps.value;
  }

  /// Auswahl öffnen und die gewählte App merken.
  static Future<LauncherApp?> choose(BuildContext context, QuickSlot slot) async {
    final apps = await _apps();
    if (!context.mounted) return null;
    final a = await showDialog<LauncherApp>(useRootNavigator: false, context: context, builder: (_) => _Picker(slot: slot, apps: apps));
    if (a != null) slot.stow.value = a.key;
    return a;
  }

  /// Ein Tippen: gemerkte App starten; ist keine (mehr) da, erst wählen.
  static Future<void> open(BuildContext context, QuickSlot slot) async {
    final messenger = ScaffoldMessenger.of(context);
    var a = find(slot.stow.value, await _apps());
    if (!context.mounted) return;
    a ??= await choose(context, slot);
    if (a == null) return;
    final err = await LauncherApi.launch(a);
    if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
  }
}

/// Knopf: Tippen startet, langes Drücken ändert die Auswahl.
class QuickAppButton extends StatelessWidget {
  const QuickAppButton(this.slot, {super.key});

  final QuickSlot slot;

  @override
  Widget build(BuildContext context) => IconButton(
    key: Key('dash-quick-${slot.name}'),
    icon: Icon(slot.icon, semanticLabel: '${slot.label} (lange drücken: App ändern)'),
    onPressed: () => unawaited(QuickApp.open(context, slot)),
    onLongPress: () => unawaited(QuickApp.choose(context, slot)),
  );
}

class _Picker extends StatefulWidget {
  const _Picker({required this.slot, required this.apps});

  final QuickSlot slot;
  final List<LauncherApp> apps;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final shown = [for (final a in widget.apps) if (_query.trim().isEmpty || AppSearch.rank(a.label, _query) != null) a];
    return AlertDialog(
      key: const Key('quick-picker'),
      title: Text(widget.slot.title),
      content: SizedBox(
        width: 360,
        height: 440,
        child: Column(
          children: [
            TextField(
              contextMenuBuilder: federContextMenu,
              key: const Key('quick-picker-search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Apps suchen', isDense: true, border: OutlineInputBorder()),
              onChanged: (v) => setState(() => _query = v),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final a = shown[i];
                  return ListTile(
                    key: Key('quick-pick-${a.package}'),
                    dense: true,
                    selected: a.key == widget.slot.stow.value,
                    leading: SizedBox.square(
                      dimension: 32,
                      child: FutureBuilder(
                        future: LauncherApi.icon(a),
                        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.memory(snap.data!, gaplessPlayback: true),
                      ),
                    ),
                    title: Text(a.work ? '${a.label} (Arbeit)' : a.label),
                    onTap: () => Navigator.pop(context, a),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
    );
  }
}
