import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/app_badge.dart';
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

  final _search = TextEditingController();
  final _scroll = ScrollController();
  var _query = '';

  @override
  void initState() {
    super.initState();
    LauncherApi.apps.addListener(_changed);
    LauncherApi.favorites.addListener(_changed);
    LauncherApi.badges.addListener(_changed);
    LauncherApi.loadFavorites();
    unawaited(LauncherApi.refreshBadges());
    if (LauncherApi.apps.value.isEmpty) unawaited(LauncherApi.refresh());
  }

  @override
  void dispose() {
    LauncherApi.apps.removeListener(_changed);
    LauncherApi.favorites.removeListener(_changed);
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

  void _jump(String letter, List<LauncherApp> list, int cols) {
    final i = list.indexWhere((a) => letterOf(a.label) == letter);
    if (i < 0 || !_scroll.hasClients) return;
    final y = (i ~/ cols) * _rowH;
    _scroll.jumpTo(y.clamp(0, _scroll.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;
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
                                itemBuilder: (context, i) => _AppTile(app: list[i], onTap: () => _open(list[i]), onLongPress: () => _menu(list[i])),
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
    Widget strip(String title, List<LauncherApp> items, Key key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 0),
          child: Text(title, style: Theme.of(context).textTheme.labelMedium),
        ),
        SizedBox(
          key: key,
          height: _rowH,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            itemCount: items.length,
            itemBuilder: (context, i) => SizedBox(
              width: _tile - 8,
              child: _AppTile(app: items[i], onTap: () => _open(items[i]), onLongPress: () => _menu(items[i])),
            ),
          ),
        ),
      ],
    );
    return [
      if (hints.isNotEmpty) strip('Neu', hints, const Key('apps-hints')),
      if (favs.isNotEmpty) strip('Favoriten', favs, const Key('apps-favorites')),
      if (hints.isNotEmpty || favs.isNotEmpty) const Divider(height: 1),
    ];
  }

  void _jumpAt(double dy, double h, List<String> letters, Set<String> present, List<LauncherApp> list, int cols) {
    final i = (dy / h).floor().clamp(0, letters.length - 1);
    if (present.contains(letters[i])) _jump(letters[i], list, cols);
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.onTap, required this.onLongPress});

  final LauncherApp app;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: app.label,
      button: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              SizedBox.square(
                dimension: 56,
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
              const SizedBox(height: 4),
              Text(app.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nur für Tests.
abstract class AllAppsPageTestHook {
  static String letterOf(String label) => _AllAppsPageState.letterOf(label);
}
