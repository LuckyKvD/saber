import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/launcher/app_search.dart';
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
    if (LauncherApi.apps.value.isEmpty) unawaited(LauncherApi.refresh());
  }

  @override
  void dispose() {
    LauncherApi.apps.removeListener(_changed);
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
                child: FutureBuilder(
                  future: LauncherApi.icon(app),
                  builder: (context, snap) {
                    final b = snap.data;
                    return b == null ? const SizedBox.shrink() : Image.memory(b, gaplessPlayback: true, filterQuality: FilterQuality.medium);
                  },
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
