import 'dart:convert';
import 'package:stow_plain/stow_plain.dart';
import 'package:saber/components/drag_reorder.dart';
import 'package:saber/components/launcher/app_menu.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_apps.dart';
import 'package:saber/data/launcher/app_search.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

/// Die drei App-Regale: Spiele, Streamingdienste, Lese-Apps.
enum AppShelfKind {
  games('game', 'Meine Spiele und Emulatoren', 'Spiel oder Emulator hinzufügen', 'Spiele und Emulatoren wählen', 'Spiele oder Emulatoren', Icons.sports_esports_outlined),
  kino('kino', 'Meine Streamingdienste', 'Streaming-App hinzufügen', 'Streaming-Apps wählen', 'Streaming-Apps', Icons.live_tv_outlined),
  reading('read', 'Meine Lese-Apps', 'Lese-App hinzufügen', 'Lese-Apps wählen', 'Lese-Apps', Icons.menu_book_outlined);

  const AppShelfKind(this.id, this.title, this.addTip, this.pickTitle, this.what, this.icon);
  final String id, title, addTip, pickTitle, what;
  final IconData icon;

  PlainStow<String> get stow => switch (this) {
    games => stows.gameApps,
    kino => stows.kinoApps,
    reading => stows.readApps,
  };
}

/// Oben [child] (scrollt selbst), unten fest das App-Regal mit höchstens drei
/// Reihen, das selbst weiterscrollt.
class AppShelfLayout extends StatelessWidget {
  const AppShelfLayout({super.key, required this.kind, required this.child});

  final AppShelfKind kind;
  final Widget child;

  static const _header = 53.0;

  @override
  Widget build(BuildContext context) {
    final row = 62 + MediaQuery.textScalerOf(context).scale(12) * 2.6;
    final three = row * 3 + 2 * 8 + 16;
    return LayoutBuilder(
      builder: (context, box) {
        // Bei offener Tastatur bliebe oben nichts übrig.
        final show = box.maxHeight >= 300;
        // Auf niedrigen Bildschirmen (Telefon quer) höchstens die Hälfte.
        final room = box.maxHeight * 0.5 - _header;
        return Column(
          children: [
            Expanded(child: child),
            if (show) AppShelf(kind: kind, maxBody: room < three ? room : three),
          ],
        );
      },
    );
  }
}

/// Installierte Apps, die du hier wählst und anordnest. Tippen startet die App.
class AppShelf extends StatefulWidget {
  const AppShelf({super.key, required this.kind, required this.maxBody});

  final AppShelfKind kind;

  /// Höhe, ab der die App-Liste scrollt.
  final double maxBody;

  @override
  State<AppShelf> createState() => _AppShelfState();
}

class _AppShelfState extends State<AppShelf> {
  AppShelfKind get kind => widget.kind;
  var _arrange = false;
  String? _moving;

  void _menu(LauncherApp a, int count) {
    unawaited(
      showAppMenu(
        context,
        a,
        onMove: count > 1 ? () => setState(() => _moving = a.package) : null,
        onRemove: () => _save(GameApps.remove(_packages, a.package)),
        removeLabel: 'Aus dem Regal nehmen',
      ),
    );
  }

  void _place(String target) {
    final from = _moving;
    setState(() => _moving = null);
    if (from != null) _save(moveId([for (final x in _mine) x.package], from, target));
  }

  @override
  void initState() {
    super.initState();
    LauncherApi.apps.addListener(_changed);
    kind.stow.addListener(_changed);
    if (LauncherApi.apps.value.isEmpty && LauncherApi.supported) unawaited(LauncherApi.refresh());
  }

  @override
  void dispose() {
    LauncherApi.apps.removeListener(_changed);
    kind.stow.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<String> get _packages => GameApps.parse(kind.stow.value);

  void _save(List<String> l) => kind.stow.value = GameApps.encode(l);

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
    final chosen = await showDialog<Set<String>>(useRootNavigator: false, context: context, builder: (_) => _GameAppPicker(kind: kind, already: _packages.toSet()));
    if (chosen == null || chosen.isEmpty) return;
    _save(GameApps.add(_packages, chosen));
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
          child: Row(
            children: [
              Expanded(child: Text(_moving == null ? kind.title : 'Verschieben: Zielplatz antippen', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              if (_moving != null)
                TextButton(key: Key('${kind.id}-apps-move-cancel'), onPressed: () => setState(() => _moving = null), child: const Text('Abbrechen')),
              if (mine.length > 1 && _moving == null)
                IconButton(
                  key: Key('${kind.id}-apps-arrange'),
                  tooltip: _arrange ? 'Fertig' : 'Anordnen',
                  icon: Icon(_arrange ? Icons.check : Icons.swap_vert),
                  onPressed: () => setState(() => _arrange = !_arrange),
                ),
              IconButton(key: Key('${kind.id}-apps-add'), tooltip: kind.addTip, icon: const Icon(Icons.add), onPressed: _add),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxBody),
          child: mine.isEmpty
          ? SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Text('Noch nichts hier. Tippe auf „+“ und wähle ${kind.what} aus deinen installierten Apps.'),
          )
        : _arrange
          ? ReorderableListView(
            key: Key('${kind.id}-apps-reorder'),
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            onReorder: (from, to) => _save(GameApps.move([for (final a in mine) a.package], from, to)),
            children: [
              for (var i = 0; i < mine.length; i++)
                ListTile(
                  key: Key('${kind.id}-app-${mine[i].package}'),
                  leading: _Icon(mine[i], 40, kind.icon),
                  title: Text(mine[i].label),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(key: Key('${kind.id}-app-remove-${mine[i].package}'), tooltip: 'Aus dem Regal nehmen', icon: const Icon(Icons.remove_circle_outline), onPressed: () => _save(GameApps.remove(_packages, mine[i].package))),
                      ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
                    ],
                  ),
                ),
            ],
          )
          : SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 8,
              children: [
                for (final a in mine)
                  Opacity(
                    opacity: _moving == a.package ? 0.35 : 1,
                    child: InkWell(
                      key: Key('${kind.id}-app-${a.package}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _moving == null ? unawaited(_open(a)) : _place(a.package),
                      onLongPress: () => _menu(a, mine.length),
                      child: SizedBox(
                        width: 84,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Icon(a, 52, kind.icon),
                            const SizedBox(height: 4),
                            Text(a.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon(this.app, this.size, this.fallback);

  final IconData fallback;

  final LauncherApp app;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: FutureBuilder(
        future: LauncherApi.icon(app).catchError((Object _) => null),
        builder: (context, snap) => snap.data == null ? Icon(fallback, size: size * 0.7) : Image.memory(snap.data!, gaplessPlayback: true),
      ),
    );
  }
}

class _GameAppPicker extends StatefulWidget {
  const _GameAppPicker({required this.kind, required this.already});

  final AppShelfKind kind;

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
      key: Key('${widget.kind.id}-app-picker'),
      title: Text(widget.kind.pickTitle),
      content: SizedBox(
        width: 400,
        height: 460,
        child: Column(
          children: [
            TextField(contextMenuBuilder: federContextMenu, key: Key('${widget.kind.id}-app-search'), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'App suchen'), onChanged: (v) => setState(() => _query = v)),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Keine passenden Apps gefunden.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final a = shown[i];
                        return CheckboxListTile(
                          key: Key('${widget.kind.id}-pick-${a.package}'),
                          dense: true,
                          value: _chosen.contains(a.package),
                          secondary: _Icon(a, 32, widget.kind.icon),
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
        FilledButton(key: Key('${widget.kind.id}-app-picker-ok'), onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen), child: Text('Hinzufügen (${_chosen.length})')),
      ],
    );
  }
}
