import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';

/// Das Menü einer App (langes Drücken). [onMove] und [onRemove] ergänzen je nach Ort eigene Einträge.
Future<void> showAppMenu(BuildContext context, LauncherApp a, {VoidCallback? onMove, VoidCallback? onRemove, String removeLabel = 'Entfernen'}) {
  LauncherApi.loadFavorites();
  LauncherApi.loadFolders();
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    useRootNavigator: false,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      Widget entry(String? key, IconData icon, String title, VoidCallback run) => ListTile(
        key: key == null ? null : Key(key),
        leading: Icon(icon),
        title: Text(title),
        onTap: () {
          Navigator.pop(ctx);
          run();
        },
      );
      final favorite = LauncherApi.favorites.value.contains(a.package);
      final hidden = LauncherApi.hidden.value.contains(a.package);
      // Fenster lohnen nur auf großen Bildschirmen.
      final tablet = MediaQuery.sizeOf(ctx).shortestSide >= 600;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(a.label, style: Theme.of(ctx).textTheme.titleMedium), subtitle: Text(a.package)),
              if (tablet)
                entry('app-window', Icons.picture_in_picture_alt_outlined, 'Im Fenster öffnen', () async {
                  final hint = await LauncherApi.launchInWindow(a);
                  if (hint != null) messenger.showSnackBar(SnackBar(content: Text(hint)));
                }),
              if (onMove != null) entry('app-move', Icons.open_with, 'Verschieben', onMove),
              if (onRemove != null) entry('app-remove', Icons.remove_circle_outline, removeLabel, onRemove),
              entry('app-favorite-toggle', favorite ? Icons.star : Icons.star_border, favorite ? 'Aus Favoriten entfernen' : 'Zu Favoriten hinzufügen', () {
                final cur = LauncherApi.favorites.value;
                if (!cur.contains(a.package) && cur.length >= LauncherFavorites.maxFavorites) {
                  messenger.showSnackBar(SnackBar(content: Text('Höchstens ${LauncherFavorites.maxFavorites} Favoriten. Erst einen entfernen.')));
                  return;
                }
                LauncherApi.setFavorites(LauncherFavorites.toggled(cur, a.package));
              }),
              entry('app-folder-menu', Icons.folder_outlined, AppFolders.folderOf(LauncherApi.folders.value, a.package) == null ? 'In Ordner legen …' : 'Ordner wechseln oder verlassen …', () => unawaited(_chooseFolder(context, a))),
              entry('app-playstore', Icons.shop_outlined, 'Play Store', () => unawaited(LauncherApi.playStore(a))),
              entry('app-hide-toggle', hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, hidden ? 'Wieder anzeigen' : 'Verstecken', () {
                final cur = LauncherApi.hidden.value;
                final hide = !cur.contains(a.package);
                LauncherApi.setHidden(hide ? {...cur, a.package} : ({...cur}..remove(a.package)));
                if (hide) messenger.showSnackBar(SnackBar(content: Text('„${a.label}“ ist versteckt. Oben in „Alle Apps“ kannst du sie wieder einblenden.')));
              }),
              entry(null, Icons.info_outline, 'App-Info (Systemseite)', () => unawaited(LauncherApi.appInfo(a))),
              entry(null, Icons.delete_outline, 'Deinstallieren (Systemdialog)', () => unawaited(LauncherApi.uninstall(a))),
            ],
          ),
        ),
      );
    },
  );
}

/// Fragt den Namen eines Ordners ab; `null` bei Abbruch.
Future<String?> askFolderName(BuildContext context, {required String title, required String initial}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    useRootNavigator: false,
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        contextMenuBuilder: federContextMenu,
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

Future<void> _chooseFolder(BuildContext context, LauncherApp a) async {
  if (!context.mounted) return;
  final folders = LauncherApi.folders.value;
  final current = AppFolders.folderOf(folders, a.package);
  const newFolder = '\u0000neu';
  const leave = '\u0000raus';
  final pick = await showModalBottomSheet<String>(
    useRootNavigator: false,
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
  if (pick == null || !context.mounted) return;
  if (pick == leave) {
    LauncherApi.setFolders(AppFolders.removeApp(folders, a.package));
  } else if (pick == newFolder) {
    final name = await askFolderName(context, title: 'Neuer Ordner', initial: '');
    if (name == null) return;
    final cur = LauncherApi.folders.value;
    LauncherApi.setFolders(AppFolders.create(cur, name, a.package, id: AppFolders.newId(cur)));
  } else {
    LauncherApi.setFolders(AppFolders.addApp(folders, pick, a.package));
  }
}

/// Auswahl des Symbolpakets für alle Apps.
Future<void> showIconPackPicker(BuildContext context) async {
  List<({String package, String label})> packs;
  try {
    packs = await LauncherApi.iconPacks();
  } on Object {
    packs = const [];
  }
  if (!context.mounted) return;
  final pick = await showDialog<String>(
    useRootNavigator: false,
    context: context,
    builder: (ctx) {
      Widget option(String package, String label) => ListTile(
        key: Key('icon-pack-$package'),
        leading: Icon(stows.iconPack.value == package ? Icons.radio_button_checked : Icons.radio_button_off),
        title: Text(label),
        onTap: () => Navigator.pop(ctx, package),
      );
      return SimpleDialog(
        key: const Key('icon-pack-dialog'),
        title: const Text('Symbolpaket für alle Apps'),
        children: [
          option('', 'Originalsymbole'),
          option('feder', 'Feder-Stil'),
          for (final p in packs) option(p.package, p.label),
          if (packs.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text('Kein weiteres Symbolpaket gefunden. Installiere eines aus dem Play Store und öffne diese Auswahl erneut.'),
            ),
        ],
      );
    },
  );
  if (pick != null) LauncherApi.setIconPack(pick);
}
