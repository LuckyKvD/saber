import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/app_badge.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/launcher/app_search.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';

/// „Alle Apps“: alphabetisches Raster mit Buchstabenleiste und tippfehlertoleranter Suche.
class AllAppsPage extends StatefulWidget {
  const AllAppsPage({super.key, this.autofocusSearch = false});

  final bool autofocusSearch;

  @override
  State<AllAppsPage> createState() => _AllAppsPageState();
}

class _AllAppsPageState extends State<AllAppsPage> {
  static const _tile = 96.0;
  static const _rowH = 112.0;
  static const _compactW = 64.0;
  static const _compactH = 62.0;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  var _query = '';
  var _arrange = false;

  @override
  void initState() {
    super.initState();
    LauncherApi.apps.addListener(_changed);
    LauncherApi.favorites.addListener(_changed);
    LauncherApi.folders.addListener(_changed);
    LauncherApi.badges.addListener(_changed);
    LauncherApi.loadFavorites();
    LauncherApi.loadFolders();
    unawaited(LauncherApi.refreshBadges());
    if (LauncherApi.apps.value.isEmpty) unawaited(LauncherApi.refresh());
  }

  @override
  void dispose() {
    LauncherApi.apps.removeListener(_changed);
    LauncherApi.favorites.removeListener(_changed);
    LauncherApi.folders.removeListener(_changed);
    LauncherApi.badges.removeListener(_changed);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<LauncherApp> get _visible {
    final all = LauncherApi.apps.value;
    if (_query.trim().isEmpty) return all;
    final ranked = <(int, LauncherApp)>[];
    for (final a in all) {
      final r = AppSearch.rank(a.label, _query);
      if (r != null) ranked.add((r, a));
    }
    ranked.sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.label.toLowerCase().compareTo(y.$2.label.toLowerCase()));
    return [for (final r in ranked) r.$2];
  }

  /// Raster-Einträge: ohne Suche die Apps außerhalb von Ordnern; mit Suche alle Treffer flach.
  List<_Item> get _items {
    final apps = _visible;
    if (_query.trim().isNotEmpty) return [for (final a in apps) _Item.app(a)];
    final hidden = AppFolders.hidden(LauncherApi.folders.value);
    // Ordner haben eine eigene Leiste über dem Raster (siehe _strips), nicht mehr im Alphabet.
    return [for (final a in apps) if (!hidden.contains(a.package)) _Item.app(a)];
  }

  static String letterOf(String label) {
    final n = AppSearch.normalize(label).trim();
    if (n.isEmpty) return '#';
    final c = n[0].toUpperCase();
    return RegExp('[A-Z]').hasMatch(c) ? c : '#';
  }

  Future<void> _open(LauncherApp a) async {
    final err = await LauncherApi.launch(a);
    if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  void _menu(LauncherApp a) {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(a.label, style: Theme.of(ctx).textTheme.titleMedium), subtitle: Text(a.package)),
              ListTile(
                key: const Key('app-favorite-toggle'),
                leading: Icon(LauncherApi.favorites.value.contains(a.package) ? Icons.star : Icons.star_border),
                title: Text(LauncherApi.favorites.value.contains(a.package) ? 'Aus Favoriten entfernen' : 'Zu Favoriten hinzufügen'),
                onTap: () {
                  Navigator.pop(ctx);
                  final cur = LauncherApi.favorites.value;
                  if (!cur.contains(a.package) && cur.length >= LauncherFavorites.maxFavorites) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Höchstens 12 Favoriten. Erst einen entfernen.')));
                    return;
                  }
                  LauncherApi.setFavorites(LauncherFavorites.toggled(cur, a.package));
                },
              ),
              ListTile(
                key: const Key('app-folder-menu'),
                leading: const Icon(Icons.folder_outlined),
                title: Text(AppFolders.folderOf(LauncherApi.folders.value, a.package) == null ? 'In Ordner legen …' : 'Ordner wechseln oder verlassen …'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(_chooseFolder(a));
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('App-Info (Systemseite)'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(LauncherApi.appInfo(a));
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Deinstallieren (Systemdialog)'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(LauncherApi.uninstall(a));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _chooseFolder(LauncherApp a) async {
    final folders = LauncherApi.folders.value;
    final current = AppFolders.folderOf(folders, a.package);
    const newFolder = '\u0000neu';
    const leave = '\u0000raus';
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('${a.label} in Ordner', style: Theme.of(ctx).textTheme.titleMedium)),
            for (final f in folders)
              if (f.id != current?.id)
                ListTile(key: Key('folder-pick-${f.id}'), leading: const Icon(Icons.folder_outlined), title: Text(f.name), onTap: () => Navigator.pop(ctx, f.id)),
            ListTile(key: const Key('folder-pick-new'), leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Neuer Ordner …'), onTap: () => Navigator.pop(ctx, newFolder)),
            if (current != null) ListTile(key: const Key('folder-pick-leave'), leading: const Icon(Icons.output), title: Text('Aus „${current.name}“ nehmen'), onTap: () => Navigator.pop(ctx, leave)),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == leave) {
      LauncherApi.setFolders(AppFolders.removeApp(folders, a.package));
    } else if (pick == newFolder) {
      final name = await _askName(title: 'Neuer Ordner', initial: '');
      if (name == null || !mounted) return;
      final cur = LauncherApi.folders.value;
      LauncherApi.setFolders(AppFolders.create(cur, name, a.package, id: AppFolders.newId(cur)));
    } else {
      LauncherApi.setFolders(AppFolders.addApp(folders, pick, a.package));
    }
  }

  Future<String?> _askName({required String title, required String initial}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('folder-name'),
          controller: c,
          autofocus: true,
          maxLength: AppFolders.maxNameLength,
          decoration: const InputDecoration(hintText: 'Name des Ordners'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(key: const Key('folder-name-ok'), onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    );
  }

  void _openFolder(AppFolder f) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) => _FolderDialog(
          folderId: f.id,
          onOpen: (a) {
            Navigator.pop(ctx);
            unawaited(_open(a));
          },
          onMenu: _menu,
          onRename: (cur) async {
            final name = await _askName(title: 'Ordner umbenennen', initial: cur.name);
            if (name == null) return;
            LauncherApi.setFolders(AppFolders.rename(LauncherApi.folders.value, cur.id, name));
          },
          onDissolve: (cur) {
            LauncherApi.setFolders(AppFolders.delete(LauncherApi.folders.value, cur.id));
            Navigator.pop(ctx);
          },
        ),
      ),
    );
  }

  void _jump(String letter, List<_Item> list, int cols) {
    final i = list.indexWhere((a) => letterOf(a.label) == letter);
    if (i < 0 || !_scroll.hasClients) return;
    final y = (i ~/ cols) * _rowH;
    _scroll.jumpTo(y.clamp(0, _scroll.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final list = _items;
    final letters = ['#', for (var c = 65; c <= 90; c++) String.fromCharCode(c)];
    final present = {for (final a in list) letterOf(a.label)};
    return Scaffold(
      appBar: AppBar(title: const Text('Alle Apps')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                key: const Key('apps-search'),
                controller: _search,
                autofocus: widget.autofocusSearch,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Apps suchen',
                  border: const OutlineInputBorder(),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (_query.trim().isEmpty) ..._strips(),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text(LauncherApi.apps.value.isEmpty ? 'Apps werden geladen …' : 'Keine App gefunden.'))
                  : LayoutBuilder(
                      builder: (context, box) {
                        final barW = _query.isEmpty ? 28.0 : 0.0;
                        final cols = ((box.maxWidth - barW) / _tile).floor().clamp(1, 12);
                        return Row(
                          children: [
                            Expanded(
                              child: GridView.builder(
                                key: const Key('apps-grid'),
                                controller: _scroll,
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisExtent: _rowH),
                                itemCount: list.length,
                                itemBuilder: (context, i) {
                                  final it = list[i];
                                  final f = it.folder;
                                  if (f != null) return _FolderTile(folder: f, onTap: () => _openFolder(f));
                                  final a = it.app!;
                                  return _AppTile(app: a, onTap: () => _open(a), onLongPress: () => _menu(a));
                                },
                              ),
                            ),
                            if (_query.isEmpty)
                              SizedBox(
                                width: barW,
                                child: LayoutBuilder(
                                  builder: (context, c) {
                                    final h = c.maxHeight / letters.length;
                                    return GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onVerticalDragUpdate: (d) => _jumpAt(d.localPosition.dy, h, letters, present, list, cols),
                                      onTapDown: (d) => _jumpAt(d.localPosition.dy, h, letters, present, list, cols),
                                      child: Column(
                                        children: [
                                          for (final l in letters)
                                            SizedBox(
                                              height: h,
                                              child: Center(
                                                child: Text(
                                                  l,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: present.contains(l) ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _strips() {
    final apps = LauncherApi.apps.value;
    final favs = LauncherFavorites.favoriteApps(apps, LauncherApi.favorites.value);
    final hints = LauncherFavorites.hintApps(apps, LauncherApi.badges.value);
    final folders = [for (final f in LauncherApi.folders.value) if (AppFolders.appsOf(f, apps).isNotEmpty) f];
    final theme = Theme.of(context);
    Widget header(String title, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: SizedBox(
        height: 28,
        child: Row(children: [Expanded(child: Text(title, style: theme.textTheme.labelMedium)), ?trailing]),
      ),
    );
    return [
      if (hints.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header('Neu'),
            SizedBox(
              key: const Key('apps-hints'),
              height: _rowH,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                itemCount: hints.length,
                itemBuilder: (context, i) => SizedBox(width: _tile - 8, child: _AppTile(app: hints[i], onTap: () => _open(hints[i]), onLongPress: () => _menu(hints[i]))),
              ),
            ),
          ],
        ),
      if (favs.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(
              _arrange ? 'Favoriten: zum Verschieben ziehen' : 'Favoriten',
              trailing: favs.length > 1
                  ? TextButton(
                      key: const Key('apps-arrange'),
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => setState(() => _arrange = !_arrange),
                      child: Text(_arrange ? 'Fertig' : 'Anordnen'),
                    )
                  : null,
            ),
            Padding(
              key: const Key('apps-favorites'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                children: [
                  for (final a in favs)
                    _arrange
                        ? _FavDragTile(app: a, onMove: (pkg) => LauncherApi.setFavorites(LauncherFavorites.movedBefore(LauncherApi.favorites.value, pkg, a.package)))
                        : _AppTile(compact: true, app: a, onTap: () => _open(a), onLongPress: () => _menu(a)),
                  if (_arrange)
                    DragTarget<String>(
                      onAcceptWithDetails: (d) => LauncherApi.setFavorites(LauncherFavorites.movedBefore(LauncherApi.favorites.value, d.data, null)),
                      builder: (context, cand, _) => Container(
                        width: _compactW,
                        height: _compactH,
                        alignment: Alignment.center,
                        child: Icon(Icons.keyboard_double_arrow_right, color: cand.isEmpty ? theme.disabledColor : theme.colorScheme.primary),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      if (folders.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header('Ordner'),
            Padding(
              key: const Key('apps-folders'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(children: [for (final f in folders) _FolderTile(folder: f, compact: true, onTap: () => _openFolder(f))]),
            ),
          ],
        ),
      if (hints.isNotEmpty || favs.isNotEmpty || folders.isNotEmpty) const Divider(height: 1),
    ];
  }

  void _jumpAt(double dy, double h, List<String> letters, Set<String> present, List<_Item> list, int cols) {
    final i = (dy / h).floor().clamp(0, letters.length - 1);
    if (present.contains(letters[i])) _jump(letters[i], list, cols);
  }
}

/// Eintrag im Raster: eine App oder ein Ordner.
class _Item {
  _Item.app(LauncherApp a) : app = a, folder = null;
  _Item.folder(AppFolder f) : folder = f, app = null;

  final LauncherApp? app;
  final AppFolder? folder;

  String get label => app?.label ?? folder!.name;
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({required this.folder, required this.onTap, this.compact = false});

  final AppFolder folder;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final apps = AppFolders.appsOf(folder, LauncherApi.apps.value);
    final w = compact ? _AllAppsPageState._compactW : null;
    return SizedBox(
      width: w,
      child: Semantics(
      label: 'Ordner ${folder.name}',
      button: true,
      child: InkWell(
        key: Key('folder-tile-${folder.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(compact ? 2 : 6),
          child: Column(
            children: [
              Container(
                width: compact ? 32 : 56,
                height: compact ? 32 : 56,
                padding: EdgeInsets.all(compact ? 3 : 5),
                decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(compact ? 10 : 16)),
                child: GridView.count(
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 3,
                  crossAxisSpacing: 3,
                  children: [
                    for (final a in apps.take(4))
                      FutureBuilder(
                        future: LauncherApi.icon(a),
                        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.memory(snap.data!, gaplessPlayback: true),
                      ),
                  ],
                ),
              ),
              SizedBox(height: compact ? 2 : 4),
              Text(
                folder.name,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: compact ? Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10) : Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _FolderDialog extends StatelessWidget {
  const _FolderDialog({required this.folderId, required this.onOpen, required this.onMenu, required this.onRename, required this.onDissolve});

  final String folderId;
  final void Function(LauncherApp) onOpen;
  final void Function(LauncherApp) onMenu;
  final Future<void> Function(AppFolder) onRename;
  final void Function(AppFolder) onDissolve;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AppFolder>>(
      valueListenable: LauncherApi.folders,
      builder: (context, folders, _) {
        final f = folders.where((e) => e.id == folderId).firstOrNull;
        if (f == null) return const SizedBox.shrink();
        final apps = AppFolders.appsOf(f, LauncherApi.apps.value);
        return AlertDialog(
          key: const Key('folder-dialog'),
          title: Row(
            children: [
              Expanded(child: Text(f.name)),
              IconButton(key: const Key('folder-rename'), tooltip: 'Umbenennen', icon: const Icon(Icons.edit_outlined), onPressed: () => onRename(f)),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: apps.isEmpty
                ? const Text('Keine der Apps ist mehr installiert.')
                : GridView.builder(
                    shrinkWrap: true,
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 96, mainAxisExtent: 112),
                    itemCount: apps.length,
                    itemBuilder: (context, i) => _AppTile(app: apps[i], onTap: () => onOpen(apps[i]), onLongPress: () => onMenu(apps[i])),
                  ),
          ),
          actions: [
            TextButton(key: const Key('folder-dissolve'), onPressed: () => onDissolve(f), child: const Text('Ordner auflösen')),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen')),
          ],
        );
      },
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.onTap, required this.onLongPress, this.compact = false});

  final LauncherApp app;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Halbe Größe (Favoriten): 28 statt 56 dp Symbol, eine Zeile Name.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final icon = compact ? 28.0 : 56.0;
    return Semantics(
      label: app.label,
      button: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(compact ? 2 : 6),
          child: Column(
            children: [
              SizedBox.square(
                dimension: icon,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: FutureBuilder(
                        future: LauncherApi.icon(app),
                        builder: (context, snap) {
                          final b = snap.data;
                          return b == null ? const SizedBox.shrink() : Image.memory(b, gaplessPlayback: true, filterQuality: FilterQuality.medium);
                        },
                      ),
                    ),
                    ValueListenableBuilder<Map<String, int>>(
                      valueListenable: LauncherApi.badges,
                      builder: (context, m, _) {
                        final n = m[app.package] ?? 0;
                        return n > 0 ? Positioned(top: -4, right: -6, child: AppBadgeCount(count: n)) : const SizedBox.shrink();
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(height: compact ? 2 : 4),
              Text(
                app.label,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: compact ? Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10) : Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Favorit im Anordnen-Modus: ziehen, auf einem anderen Favoriten loslassen = davor einfügen.
class _FavDragTile extends StatelessWidget {
  const _FavDragTile({required this.app, required this.onMove});

  final LauncherApp app;
  final void Function(String package) onMove;

  @override
  Widget build(BuildContext context) {
    final tile = SizedBox(width: _AllAppsPageState._compactW, height: _AllAppsPageState._compactH, child: _AppTile(compact: true, app: app, onTap: () {}, onLongPress: () {}));
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != app.package,
      onAcceptWithDetails: (d) => onMove(d.data),
      builder: (context, cand, _) => Container(
        key: Key('fav-drag-${app.package}'),
        decoration: cand.isEmpty ? null : BoxDecoration(border: Border(left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3))),
        child: LongPressDraggable<String>(
          data: app.package,
          delay: const Duration(milliseconds: 120),
          feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: tile)),
          childWhenDragging: Opacity(opacity: 0.3, child: tile),
          child: tile,
        ),
      ),
    );
  }
}

/// Nur für Tests.
abstract class AllAppsPageTestHook {
  static String letterOf(String label) => _AllAppsPageState.letterOf(label);
}
