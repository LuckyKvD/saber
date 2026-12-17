import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_apps.dart';
import 'package:saber/data/launcher/app_search.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

/// „Meine Spiele und Emulatoren“: installierte Apps, die du hier wählst und anordnest. Tippen startet die App.
class GameAppsSection extends StatefulWidget {
  const GameAppsSection({super.key});

  @override
  State<GameAppsSection> createState() => _GameAppsSectionState();
}

class _GameAppsSectionState extends State<GameAppsSection> {
  var _arrange = false;

  @override
  void initState() {
    super.initState();
    LauncherApi.apps.addListener(_changed);
    stows.gameApps.addListener(_changed);
    if (LauncherApi.apps.value.isEmpty && LauncherApi.supported) unawaited(LauncherApi.refresh());
  }

  @override
  void dispose() {
    LauncherApi.apps.removeListener(_changed);
    stows.gameApps.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<String> get _packages => GameApps.parse(stows.gameApps.value);

  void _save(List<String> l) => stows.gameApps.value = GameApps.encode(l);

  List<LauncherApp> get _mine => LauncherFavorites.favoriteApps(LauncherApi.apps.value, _packages);

  Future<void> _open(LauncherApp a) async {
    String? err;
    try {
      err = await LauncherApi.launch(a);
    } on Object {
      err = 'Die App „${a.label}“ lässt sich hier nicht starten.';
    }
    if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  Future<void> _add() async {
    final chosen = await showDialog<Set<String>>(useRootNavigator: false, context: context, builder: (_) => _GameAppPicker(already: _packages.toSet()));
    if (chosen == null || chosen.isEmpty) return;
    _save(GameApps.add(_packages, chosen));
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
          child: Row(
            children: [
              const Expanded(child: Text('Meine Spiele und Emulatoren', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              if (mine.length > 1)
                IconButton(
                  key: const Key('game-apps-arrange'),
                  tooltip: _arrange ? 'Fertig' : 'Anordnen',
                  icon: Icon(_arrange ? Icons.check : Icons.swap_vert),
                  onPressed: () => setState(() => _arrange = !_arrange),
                ),
              IconButton(key: const Key('game-apps-add'), tooltip: 'Spiel oder Emulator hinzufügen', icon: const Icon(Icons.add), onPressed: _add),
            ],
          ),
        ),
        if (mine.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Text('Noch nichts hier. Tippe auf „+“ und wähle Spiele oder Emulatoren aus deinen installierten Apps. Danach kannst du sie in die Reihenfolge bringen, die du willst.'),
          )
        else if (_arrange)
          ReorderableListView(
            key: const Key('game-apps-reorder'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (from, to) => _save(GameApps.move([for (final a in mine) a.package], from, to)),
            children: [
              for (var i = 0; i < mine.length; i++)
                ListTile(
                  key: Key('game-app-${mine[i].package}'),
                  leading: _Icon(mine[i], 40),
                  title: Text(mine[i].label),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(key: Key('game-app-remove-${mine[i].package}'), tooltip: 'Aus dem Regal nehmen', icon: const Icon(Icons.remove_circle_outline), onPressed: () => _save(GameApps.remove(_packages, mine[i].package))),
                      ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
                    ],
                  ),
                ),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
            child: Wrap(
              spacing: 4,
              runSpacing: 8,
              children: [
                for (final a in mine)
                  InkWell(
                    key: Key('game-app-${a.package}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => unawaited(_open(a)),
                    onLongPress: () => setState(() => _arrange = true),
                    child: SizedBox(
                      width: 84,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Icon(a, 52),
                          const SizedBox(height: 4),
                          Text(a.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon(this.app, this.size);

  final LauncherApp app;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: FutureBuilder(
        future: LauncherApi.icon(app).catchError((Object _) => null),
        builder: (context, snap) => snap.data == null ? Icon(Icons.sports_esports_outlined, size: size * 0.7) : Image.memory(snap.data!, gaplessPlayback: true),
      ),
    );
  }
}

class _GameAppPicker extends StatefulWidget {
  const _GameAppPicker({required this.already});

  final Set<String> already;

  @override
  State<_GameAppPicker> createState() => _GameAppPickerState();
}

class _GameAppPickerState extends State<_GameAppPicker> {
  final _chosen = <String>{};
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final seen = <String>{};
    final all = [
      for (final a in LauncherApi.apps.value)
        if (!widget.already.contains(a.package) && seen.add(a.package)) a,
    ];
    final shown = _query.trim().isEmpty ? all : [for (final a in all) if (AppSearch.rank(a.label, _query) != null) a];
    return AlertDialog(
      key: const Key('game-app-picker'),
      title: const Text('Spiele und Emulatoren wählen'),
      content: SizedBox(
        width: 400,
        height: 460,
        child: Column(
          children: [
            TextField(contextMenuBuilder: federContextMenu, key: const Key('game-app-search'), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'App suchen'), onChanged: (v) => setState(() => _query = v)),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Keine passenden Apps gefunden.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final a = shown[i];
                        return CheckboxListTile(
                          key: Key('game-pick-${a.package}'),
                          dense: true,
                          value: _chosen.contains(a.package),
                          secondary: _Icon(a, 32),
                          title: Text(a.label),
                          onChanged: (v) => setState(() => v == true ? _chosen.add(a.package) : _chosen.remove(a.package)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('game-app-picker-ok'), onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen), child: Text('Hinzufügen (${_chosen.length})')),
      ],
    );
  }
}
