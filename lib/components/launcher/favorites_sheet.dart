import 'package:saber/components/dock/feder_dock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/drag_reorder.dart';
import 'package:saber/components/launcher/app_badge.dart';
import 'package:saber/components/launcher/app_menu.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';

/// Schnellauswahl am Apps-Button: die Favoriten zum Antippen und „Alle Apps“.
/// Gibt true zurück, wenn „Alle Apps“ gewählt wurde.
Future<bool?> showFavoritesSheet(BuildContext context) => showModalBottomSheet<bool>(useRootNavigator: false, 
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (ctx) {
    DockToggle.mark('apps', ctx);
    return const SafeArea(child: FavoritesSheet());
  },
);

class FavoritesSheet extends StatefulWidget {
  const FavoritesSheet({super.key});

  static const tileW = 76.0;

  @override
  State<FavoritesSheet> createState() => _FavoritesSheetState();
}

class _FavoritesSheetState extends State<FavoritesSheet> {
  String? _moving;

  void _menu(LauncherApp a, int count) {
    showAppMenu(context, a, onMove: count > 1 ? () => setState(() => _moving = a.package) : null);
  }

  void _place(String target) {
    final from = _moving;
    setState(() => _moving = null);
    if (from != null) LauncherApi.setFavorites(moveId(LauncherApi.favorites.value, from, target));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: LauncherApi.favorites,
      builder: (context, packages, _) {
        final favs = LauncherFavorites.favoriteApps(LauncherApi.apps.value, packages);
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_moving != null)
                  Row(
                    children: [
                      const Expanded(child: Text('Verschieben: Zielplatz antippen')),
                      TextButton(key: const Key('fav-sheet-move-cancel'), onPressed: () => setState(() => _moving = null), child: const Text('Abbrechen')),
                    ],
                  ),
                Wrap(
                  key: const Key('favorites-sheet'),
                  alignment: WrapAlignment.start,
                  children: [
                    // Auf dem Telefon steht „Alle Apps“ vorn, dort erreicht man es schneller.
                    if (MediaQuery.sizeOf(context).shortestSide < 600) _AllTile(onTap: () => Navigator.pop(context, true)),
                    for (final a in favs)
                      Opacity(
                        opacity: _moving == a.package ? 0.35 : 1,
                        child: _Tile(app: a, onTap: () => _moving == null ? _launch(context, a) : _place(a.package), onLongPress: () => _menu(a, favs.length)),
                      ),
                    if (MediaQuery.sizeOf(context).shortestSide >= 600) _AllTile(onTap: () => Navigator.pop(context, true)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<void> _launch(BuildContext context, LauncherApp a) async {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context, false);
    final err = await LauncherApi.launch(a);
    if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.app, required this.onTap, required this.onLongPress});

  final LauncherApp app;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: FavoritesSheet.tileW,
      height: 84,
      child: InkWell(
        key: Key('fav-sheet-${app.package}'),
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              SizedBox.square(
                dimension: 44,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: FutureBuilder(
                        future: LauncherApi.icon(app),
                        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Image.memory(snap.data!, gaplessPlayback: true),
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
              Text(app.label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _AllTile extends StatelessWidget {
  const _AllTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: FavoritesSheet.tileW,
      height: 84,
      child: InkWell(
        key: const Key('fav-sheet-all'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.apps, color: cs.onSecondaryContainer),
              ),
              const SizedBox(height: 4),
              Text('Alle Apps', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}
