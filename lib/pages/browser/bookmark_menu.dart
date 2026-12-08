import 'package:material_ui/material_ui.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';
import 'package:saber/data/bookmarks/bookmarks_cache.dart';

/// Menüeinträge für den Inhalt von Ordner [folderId] (-1 = Hauptordner):
/// Unterordner klappen auf, darunter die Lesezeichen.
List<Widget> bookmarkMenuChildren(int folderId, void Function(Bookmark b) onOpen, {int depth = 0}) {
  final c = BookmarksCache.instance;
  final out = <Widget>[];
  for (final f in c.subfolders(folderId)) {
    final kids = depth >= 8 ? <Widget>[] : bookmarkMenuChildren(f.id, onOpen, depth: depth + 1);
    out.add(
      SubmenuButton(
        leadingIcon: const Icon(Icons.folder_outlined, size: 18),
        menuChildren: kids.isEmpty ? [const MenuItemButton(child: Text('(leer)'))] : kids,
        child: _label(f.title),
      ),
    );
  }
  for (final b in c.inFolder(folderId)) {
    out.add(
      MenuItemButton(
        leadingIcon: const Icon(Icons.bookmark_outline, size: 18),
        onPressed: () => onOpen(b),
        child: _label(b.title),
      ),
    );
  }
  return out;
}

Widget _label(String t) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 260),
  child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
);

/// Lesezeilen-Leiste des Browsers: Ordner des Hauptordners als Aufklapp-Menü,
/// Lesezeichen im Hauptordner als Knöpfe.
class BookmarkBar extends StatefulWidget {
  const BookmarkBar({super.key, required this.onOpen});
  final void Function(Bookmark b) onOpen;

  @override
  State<BookmarkBar> createState() => _BookmarkBarState();
}

class _BookmarkBarState extends State<BookmarkBar> {
  @override
  void initState() {
    super.initState();
    BookmarksCache.instance.ensure();
  }

  @override
  Widget build(BuildContext context) {
    final c = BookmarksCache.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final folders = c.subfolders(-1);
        final marks = c.inFolder(-1);
        return SizedBox(
          height: 40,
          child: (folders.isEmpty && marks.isEmpty)
              ? Center(
                  child: Text(
                    !BookmarksApi.configured
                        ? 'Nextcloud nicht eingerichtet'
                        : c.loading
                            ? 'Lade Lesezeichen …'
                            : (c.error ?? 'Keine Lesezeichen'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ListView(
                  key: const Key('bookmark-bar'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  children: [
                    for (final f in folders)
                      MenuAnchor(
                        menuChildren: () {
                          final k = bookmarkMenuChildren(f.id, widget.onOpen);
                          return k.isEmpty ? [const MenuItemButton(child: Text('(leer)'))] : k;
                        }(),
                        builder: (context, ctl, _) => TextButton.icon(
                          icon: const Icon(Icons.folder_outlined, size: 18),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
                        ),
                      ),
                    for (final b in marks)
                      TextButton(
                        onPressed: () => widget.onOpen(b),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          child: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}
