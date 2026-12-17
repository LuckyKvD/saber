import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/app_badge.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/prefs.dart';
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
    LauncherApi.hidden.addListener(_changed);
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
    LauncherApi.hidden.removeListener(_changed);
    LauncherApi.badges.removeListener(_changed);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _showHidden = false;

  List<LauncherApp> get _visible {
    final hid = LauncherApi.hidden.value;
    final all = _showHidden ? LauncherApi.apps.value : [for (final a in LauncherApi.apps.value) if (!hid.contains(a.package)) a];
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
      showModalBottomSheet<void>(useRootNavigator: false, 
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
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Höchstens ${LauncherFavorites.maxFavorites} Favoriten. Erst einen entfernen.')));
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
                key: const Key('app-freeform'),
                leading: const Icon(Icons.web_asset),
                title: const Text('Freiform-Fenster'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(_freeform(a));
                },
              ),
              ListTile(
                key: const Key('app-playstore'),
                leading: const Icon(Icons.shop_outlined),
                title: const Text('Play Store'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(LauncherApi.playStore(a));
                },
              ),
              ListTile(
                key: const Key('app-icon-change'),
                leading: const Icon(Icons.brush_outlined),
                title: const Text('Symbol ändern'),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(_changeIcon(a));
                },
              ),
              if (LauncherApi.customIcons.value.contains(a.package))
                ListTile(
                  key: const Key('app-icon-reset'),
                  leading: const Icon(Icons.restore),
                  title: const Text('Originalsymbol wiederherstellen'),
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(LauncherApi.setCustomIcon(a.package, null));
                  },
                ),
              ListTile(
                key: const Key('app-hide-toggle'),
                leading: Icon(LauncherApi.hidden.value.contains(a.package) ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                title: Text(LauncherApi.hidden.value.contains(a.package) ? 'Wieder anzeigen' : 'Verstecken'),
                onTap: () {
                  Navigator.pop(ctx);
                  final cur = LauncherApi.hidden.value;
                  final hide = !cur.contains(a.package);
                  LauncherApi.setHidden(hide ? {...cur, a.package} : ({...cur}..remove(a.package)));
                  if (hide) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('„${a.label}“ ist versteckt. Oben in „Alle Apps“ kannst du sie wieder einblenden.')));
                  }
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

  Future<void> _freeform(LauncherApp a) async {
    final err = await LauncherApi.launchFreeform(a);
    if (err != null && mounted) {
      final text = err == 'NOFEATURE'
          ? 'Falls kein Fenster erschien: Dein Tablet hat Freiform-Fenster nicht eingeschaltet. Entwickleroptionen → „Freiform-Fenster aktivieren“ (bzw. „Desktop-Modus erzwingen“) einschalten und neu starten.'
          : 'Fenstermodus nicht möglich ($err). Die App wurde normal gestartet.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 12), content: Text(text)));
    }
  }

  Future<void> _changeIcon(LauncherApp a) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp']);
      if (file == null) return;
      final raw = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(raw, targetWidth: 192);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('png');
      await LauncherApi.setCustomIcon(a.package, png.buffer.asUint8List());
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Das Bild konnte nicht gelesen werden.')));
    }
  }

  Future<void> _chooseFolder(LauncherApp a) async {
    final folders = LauncherApi.folders.value;
    final current = AppFolders.folderOf(folders, a.package);
    const newFolder = '\u0000neu';
    const leave = '\u0000raus';
    final pick = await showModalBottomSheet<String>(useRootNavigator: false, 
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
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, 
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

  /// Neuer Ordner: erst der Name, dann die Apps wählen. Ohne Apps wird kein Ordner angelegt.
  Future<void> _newFolder() async {
    final name = await _askName(title: 'Neuer Ordner', initial: '');
    if (name == null || !mounted) return;
    final picked = await _pickApps(title: 'Apps für „${AppFolders.cleanName(name)}“', exclude: const {});
    if (picked == null || picked.isEmpty || !mounted) return;
    var cur = LauncherApi.folders.value;
    cur = AppFolders.create(cur, name, picked.first, id: AppFolders.newId(cur));
    final id = cur.last.id;
    for (final p in picked.skip(1)) {
      cur = AppFolders.addApp(cur, id, p);
    }
    LauncherApi.setFolders(cur);
  }

  /// Mehrfachauswahl installierter Apps (mit Suche). Gibt die gewählten Paketnamen zurück, null bei Abbruch.
  Future<List<String>?> _pickApps({required String title, required Set<String> exclude}) {
    final seen = <String>{};
    final all = [for (final a in LauncherApi.apps.value) if (!exclude.contains(a.package) && seen.add(a.package)) a];
    return showDialog<List<String>>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => _AppPickerDialog(title: title, apps: all),
    );
  }

  Future<void> _addToFolder(AppFolder f) async {
    final picked = await _pickApps(title: 'Apps zu „${f.name}“ hinzufügen', exclude: {...f.packages});
    if (picked == null || picked.isEmpty) return;
    var cur = LauncherApi.folders.value;
    for (final p in picked) {
      cur = AppFolders.addApp(cur, f.id, p);
    }
    LauncherApi.setFolders(cur);
  }

  void _openFolder(AppFolder f) {
    unawaited(
      showDialog<void>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => _FolderDialog(
          folderId: f.id,
          onOpen: (a) {
            Navigator.pop(ctx);
            unawaited(_open(a));
          },
          onMenu: _menu,
          onAdd: _addToFolder,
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
    final groups = _railGroups;
    final present = {for (final a in list) letterOf(a.label)};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alle Apps'),
        actions: [
          IconButton(
            key: const Key('apps-rail-side'),
            tooltip: stows.launcherRailLeft.value ? 'Leiste nach rechts' : 'Leiste nach links',
            icon: Icon(stows.launcherRailLeft.value ? Icons.align_horizontal_right : Icons.align_horizontal_left),
            onPressed: () => setState(() => stows.launcherRailLeft.value = !stows.launcherRailLeft.value),
          ),
          if (LauncherApi.hidden.value.isNotEmpty)
            IconButton(
              key: const Key('apps-show-hidden'),
              tooltip: _showHidden ? 'Versteckte Apps ausblenden' : 'Versteckte Apps anzeigen',
              icon: Icon(_showHidden ? Icons.visibility : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _showHidden = !_showHidden),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(contextMenuBuilder: federContextMenu, 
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
                        final barW = _query.isEmpty ? 56.0 : 0.0; // breit genug für den Daumen
                        final cols = ((box.maxWidth - barW) / _tile).floor().clamp(1, 12);
                        final railLeft = stows.launcherRailLeft.value;
                        final rail = _query.isEmpty ? _rail(groups, present, list, cols, barW) : null;
                        return Stack(
                          children: [
                            Row(
                          children: [
                            if (railLeft && rail != null) rail,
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
                            if (!railLeft && rail != null) rail,
                          ],
                            ),
                            if (_bubble != null)
                              IgnorePointer(
                                child: Center(
                                  child: Container(
                                    key: const Key('apps-rail-bubble'),
                                    width: 96,
                                    height: 96,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Text(
                                      _bubble!,
                                      style: TextStyle(
                                        fontSize: 56,
                                        fontWeight: FontWeight.w700,
                                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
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

  /// Handy (z. B. S26): Favoriten und Ordner in je einer Zeile.
  static bool _phone(BuildContext context) => MediaQuery.sizeOf(context).shortestSide < 520;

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
              height: _compactH,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: hints.length,
                itemBuilder: (context, i) => _AppTile(compact: true, app: hints[i], onTap: () => _open(hints[i]), onLongPress: () => _menu(hints[i])),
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
            if (_arrange)
              Padding(
                key: const Key('apps-favorites'),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  children: [
                    for (final a in favs)
                      _FavDragTile(app: a, onMove: (pkg) => LauncherApi.setFavorites(LauncherFavorites.movedBefore(LauncherApi.favorites.value, pkg, a.package))),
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
              )
            else
              LayoutBuilder(
                builder: (context, box) {
                  // Bis zu zwei Reihen; was nicht passt, scrollt seitlich. Feste Kachelgröße, gleiche Abstände.
                  final perRow = ((box.maxWidth - 16) / _compactW).floor().clamp(1, 100);
                  // Auf dem Handy immer eine Zeile (seitlich verschiebbar), damit unten mehr Platz für die Apps bleibt.
                  final rows = !_phone(context) && favs.length > perRow ? 2 : 1;
                  return SizedBox(
                    key: const Key('apps-favorites'),
                    height: rows * _compactH,
                    child: GridView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: rows, mainAxisExtent: _compactW),
                      itemCount: favs.length,
                      itemBuilder: (context, i) => _AppTile(compact: true, app: favs[i], onTap: () => _open(favs[i]), onLongPress: () => _menu(favs[i])),
                    ),
                  );
                },
              ),
          ],
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header(
            'Ordner',
            trailing: IconButton(
              key: const Key('folder-add'),
              tooltip: 'Neuer Ordner',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.create_new_folder_outlined, size: 20),
              onPressed: () => unawaited(_newFolder()),
            ),
          ),
          if (folders.isNotEmpty)
            Padding(
              key: const Key('apps-folders'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _phone(context)
                  ? SizedBox(
                      height: _compactH,
                      child: ListView(scrollDirection: Axis.horizontal, children: [for (final f in folders) _FolderTile(folder: f, compact: true, onTap: () => _openFolder(f))]),
                    )
                  : Wrap(children: [for (final f in folders) _FolderTile(folder: f, compact: true, onTap: () => _openFolder(f))]),
            ),
        ],
      ),
      const Divider(height: 1),
    ];
  }

  /// 14 Zeilen statt 27: Doppelbuchstaben sind groß genug für den Daumen; die genaue Stelle in der Zeile wählt den Buchstaben.
  static const _railGroups = ['#A', 'BC', 'DE', 'FG', 'HI', 'JK', 'LM', 'NO', 'PQ', 'RS', 'TU', 'VW', 'XY', 'Z'];
  String? _bubble;

  Widget _rail(List<String> groups, Set<String> present, List<_Item> list, int cols, double width) {
    return SizedBox(
      width: width,
      child: LayoutBuilder(
        builder: (context, c) {
          final h = c.maxHeight / groups.length;
          final scheme = Theme.of(context).colorScheme;
          return Listener(
            key: const Key('apps-rail'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _railTouch(e.localPosition.dy, h, groups, present, list, cols),
            onPointerMove: (e) => _railTouch(e.localPosition.dy, h, groups, present, list, cols),
            onPointerUp: (_) => setState(() => _bubble = null),
            onPointerCancel: (_) => setState(() => _bubble = null),
            child: Container(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  for (final g in groups)
                    SizedBox(
                      height: h,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            g.split('').join(' '),
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: g.split('').any(present.contains) ? scheme.primary : Theme.of(context).disabledColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _railTouch(double dy, double h, List<String> groups, Set<String> present, List<_Item> list, int cols) {
    final all = [for (final g in groups) ...g.split('')];
    final gi = (dy / h).floor().clamp(0, groups.length - 1);
    final chars = groups[gi].split('');
    final within = ((dy - gi * h) / h).clamp(0.0, 0.999);
    final want = all.indexOf(chars[(within * chars.length).floor()]);
    // Gewählter Buchstabe, sonst der nächste vorhandene danach, sonst der letzte davor.
    var target = -1;
    for (var i = want; i < all.length; i++) {
      if (present.contains(all[i])) {
        target = i;
        break;
      }
    }
    if (target < 0) {
      for (var i = want; i >= 0; i--) {
        if (present.contains(all[i])) {
          target = i;
          break;
        }
      }
    }
    if (target < 0) return;
    final letter = all[target];
    if (_bubble != letter) {
      setState(() => _bubble = letter);
      _jump(letter, list, cols);
    }
  }
}

/// Mehrfachauswahl von Apps mit Suche.
class _AppPickerDialog extends StatefulWidget {
  const _AppPickerDialog({required this.title, required this.apps});

  final String title;
  final List<LauncherApp> apps;

  @override
  State<_AppPickerDialog> createState() => _AppPickerDialogState();
}

class _AppPickerDialogState extends State<_AppPickerDialog> {
  final _chosen = <String>[];
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final shown = [for (final a in widget.apps) if (_query.trim().isEmpty || AppSearch.rank(a.label, _query) != null) a];
    return AlertDialog(
      key: const Key('app-picker'),
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        height: 440,
        child: Column(
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('app-picker-search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Apps suchen', isDense: true, border: OutlineInputBorder()),
              onChanged: (v) => setState(() => _query = v),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final a = shown[i];
                  return CheckboxListTile(
                    key: Key('app-pick-${a.package}'),
                    dense: true,
                    value: _chosen.contains(a.package),
                    secondary: SizedBox.square(
                      dimension: 32,
                      child: FutureBuilder(
                        future: LauncherApi.icon(a),
                        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.memory(snap.data!, gaplessPlayback: true),
                      ),
                    ),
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
        FilledButton(key: const Key('app-picker-ok'), onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen), child: Text('Fertig (${_chosen.length})')),
      ],
    );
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
      height: compact ? _AllAppsPageState._compactH : null,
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
  const _FolderDialog({required this.folderId, required this.onOpen, required this.onMenu, required this.onAdd, required this.onRename, required this.onDissolve});

  final String folderId;
  final void Function(LauncherApp) onOpen;
  final void Function(LauncherApp) onMenu;
  final Future<void> Function(AppFolder) onAdd;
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
              IconButton(key: const Key('folder-add-apps'), tooltip: 'Apps hinzufügen', icon: const Icon(Icons.add), onPressed: () => onAdd(f)),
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
    final tile = _tileBody(context, icon);
    // Kompakte Kacheln haben feste Größe, damit der Abstand nicht von der Länge des Namens abhängt.
    return compact ? SizedBox(width: _AllAppsPageState._compactW, height: _AllAppsPageState._compactH, child: tile) : tile;
  }

  Widget _tileBody(BuildContext context, double icon) {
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
                      child: ValueListenableBuilder<int>(
                        valueListenable: LauncherApi.iconRev,
                        builder: (context, rev, child) => FutureBuilder(
                          future: LauncherApi.icon(app),
                          builder: (context, snap) {
                            final b = snap.data;
                            return b == null ? const SizedBox.shrink() : Image.memory(b, gaplessPlayback: true, filterQuality: FilterQuality.medium);
                          },
                        ),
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
