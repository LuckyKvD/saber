import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/app_shelf.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/pdf_library/pdf_cover_cache.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/epub_sync.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/news/news_badge.dart';
import 'package:saber/pages/news/news_page.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';

/// Feder-Rubrik „PDF“: Regale und Bücher aus den gewählten Ordnern (Phase 1).
class PdfLibraryPage extends StatefulWidget {
  const PdfLibraryPage({super.key});

  @override
  State<PdfLibraryPage> createState() => _PdfLibraryPageState();
}

class _PdfLibraryPageState extends State<PdfLibraryPage> with WidgetsBindingObserver {
  final lib = PdfLibrary.instance;
  String? _shelfId;
  var _sub = <String>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lib.addListener(_changed);
    unawaited(NewsBadge.refresh());
    () async {
      await lib.load();
      PdfStateSync.start();
      EpubSync.start();
      if (lib.roots.isNotEmpty) await lib.rescan();
    }();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lib.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      PdfStateSync.schedule(delay: const Duration(seconds: 2));
      EpubSync.schedule(delay: const Duration(seconds: 2));
      if (lib.roots.isNotEmpty) lib.rescan();
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _addRoot() async {
    try {
      final err = await lib.addRoot();
      if (err != null && mounted) _snack(err);
    } on PlatformException catch (e) {
      if (mounted) _snack('Ordner konnte nicht gewählt werden: ${e.message ?? e.code}');
    }
  }

  PdfShelf? _currentShelf(List<PdfShelf> shelves) {
    if (shelves.isEmpty) return null;
    for (final s in shelves) {
      if (s.id == _shelfId) return s;
    }
    return shelves.length > 1 && lib.favorites.isEmpty ? shelves[1] : shelves.first;
  }

  void _openBook(PdfBook b) => context.push('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(b.key)}');

  Future<void> _bookMenu(PdfBook b) async {
    final fav = lib.isFavorite(b);
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis)),
            ListTile(
              leading: Icon(fav ? Icons.star : Icons.star_border),
              title: Text(fav ? 'Aus Favoriten entfernen' : 'Zu Favoriten hinzufügen'),
              onTap: () => Navigator.of(c).pop('fav'),
            ),
            if (lib.readFraction(b) != null)
              ListTile(
                key: const Key('pdf-remind'),
                leading: Icon(ResumeReminders.instance.isOff('p:${b.key}') ? Icons.notifications_none : Icons.notifications_off_outlined),
                title: Text(ResumeReminders.instance.isOff('p:${b.key}') ? 'Tägliche Erinnerung (20:00) einschalten' : 'Tägliche Erinnerung abschalten'),
                onTap: () => Navigator.of(c).pop('remind'),
              ),
            ListTile(
              key: const Key('pdf-to-ablage'),
              leading: const Icon(Icons.folder_copy_outlined),
              title: const Text('Kopie in die Ablage'),
              onTap: () => Navigator.of(c).pop('ablage'),
            ),
            ListTile(
              key: const Key('pdf-move-ablage'),
              leading: const Icon(Icons.drive_file_move_outlined),
              title: const Text('In die Ablage verschieben'),
              onTap: () => Navigator.of(c).pop('move'),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Info'),
              onTap: () => Navigator.of(c).pop('info'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'ablage' && mounted) await copyBookToAblage(context, b);
    if (choice == 'move' && mounted) await copyBookToAblage(context, b, move: true);
    if (choice == 'fav') await lib.toggleFavorite(b);
    if (choice == 'remind') await ResumeReminders.instance.setOff('p:${b.key}', !ResumeReminders.instance.isOff('p:${b.key}'));
    if (choice == 'info' && mounted) {
      final mb = b.size / (1024 * 1024);
      final d = b.modified > 0 ? DateTime.fromMillisecondsSinceEpoch(b.modified) : null;
      await showDialog<void>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: Text(b.title),
          content: Text(
            'Ordner: ${b.rootName}${b.folder.isEmpty ? '' : '/${b.folder}'}\n'
            'Größe: ${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB\n'
            'Geändert: ${d == null ? '–' : '${d.day}.${d.month}.${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'}',
          ),
          actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<void> _rootsDialog() async {
    await showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Bibliotheksordner'),
          content: SizedBox(
            width: 420,
            child: lib.roots.isEmpty
                ? const Text('Noch kein Ordner gewählt.')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final r in lib.roots)
                        ListTile(
                          dense: true,
                          title: Text(r.name),
                          subtitle: lib.unavailableRoots.contains(r.name) ? const Text('nicht verfügbar (SD-Karte?)') : null,
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Ordner entfernen (Dateien bleiben unberührt)',
                            onPressed: () async {
                              await lib.removeRoot(r);
                              set(() {});
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.of(c).pop();
                final cc = PdfCoverCache.instance;
                await cc.init();
                final n = cc.startBatch(lib.books);
                _snack(n == 0 ? 'Alle Vorschaubilder sind schon da.' : '$n Vorschaubilder werden erzeugt (App im Vordergrund lassen).');
              },
              child: const Text('Vorschaubilder erzeugen'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(c).pop();
                await _addRoot();
              },
              child: const Text('Ordner hinzufügen'),
            ),
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Schließen')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!lib.loaded) return const Center(child: CircularProgressIndicator());
    return AppShelfLayout(
      kind: AppShelfKind.reading,
      child: lib.roots.isEmpty
          ? Column(
              children: [
                Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(right: 4, top: 4), child: _newsButton())),
                Expanded(child: _emptyState(cs)),
              ],
            )
          : _shelves(cs),
    );
  }

  Widget _newsButton() => ValueListenableBuilder<int?>(
    valueListenable: NewsBadge.unread,
    builder: (context, n, _) => IconButton(
      key: const Key('pdf-news-btn'),
      icon: Badge(
        key: const Key('pdf-news-badge'),
        isLabelVisible: n != null && n > 0,
        label: Text(n != null && n > 99 ? '99+' : '$n'),
        child: const Icon(Icons.newspaper),
      ),
      tooltip: n == null
          ? 'Nachrichten (Nextcloud News)'
          : (n > 0 ? 'Nachrichten: $n ungelesen' : 'Nachrichten: alles gelesen'),
      onPressed: () async {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewsPage()));
      },
    ),
  );

  Widget _emptyState(ColorScheme cs) {
    {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.picture_as_pdf, size: 56, color: cs.outline),
              const SizedBox(height: 12),
              const Text('Wähle einen Ordner mit PDFs, am besten auf der SD-Karte.\nDie Dateien bleiben dort und werden nicht kopiert.', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(key: const Key('pdf-add-root'), onPressed: _addRoot, icon: const Icon(Icons.folder_open), label: const Text('Ordner wählen')),
            ],
          ),
        ),
      );
    }
  }

  Widget _shelves(ColorScheme cs) {
    final shelves = lib.shelves();
    final shelf = _currentShelf(shelves)!;
    final folder = [if (shelf.folder.isNotEmpty) shelf.folder, ..._sub].join('/');

    final List<PdfBook> shown;
    final missing = <String>[];
    final subfolders = <String, List<PdfBook>>{};
    final favFolders = <({String root, String path, List<PdfBook> books})>[];
    if (shelf.favorites) {
      for (final fk in lib.favoriteFolders.toList()..sort()) {
        for (final r in lib.roots) {
          if (!fk.startsWith('${r.name}/')) continue;
          final fp = fk.substring(r.name.length + 1);
          final bs = lib.books.where((b) => b.rootName == r.name && (b.folder == fp || b.folder.startsWith('$fp/'))).toList();
          if (bs.isNotEmpty) favFolders.add((root: r.name, path: fp, books: lib.sorted(bs)));
          break;
        }
      }
      shown = lib.sorted([for (final k in lib.favorites) ?lib.byKey(k)]);
      for (final k in lib.favorites) {
        if (lib.byKey(k) == null) missing.add(k);
      }
    } else {
      final inShelf = lib.books.where((b) => b.rootName == shelf.rootName).toList();
      final here = <PdfBook>[];
      for (final b in inShelf) {
        if (b.folder == folder) {
          here.add(b);
        } else if (folder.isNotEmpty && b.folder.startsWith('$folder/')) {
          (subfolders[b.folder.substring(folder.length + 1).split('/').first] ??= []).add(b);
        }
      }
      shown = lib.sorted(here);
    }

    final tiles = <Widget>[
      for (final ff in favFolders)
        _FolderTile(
          name: ff.path.split('/').last,
          books: ff.books,
          favorite: true,
          onTap: () {
            final seg = ff.path.split('/');
            setState(() {
              _shelfId = '${ff.root}|${seg.first}';
              _sub = seg.skip(1).toList();
            });
          },
          onLong: () => lib.toggleFavoriteFolder('${ff.root}/${ff.path}'),
        ),
      for (final f in subfolders.keys.toList()..sort())
        _FolderTile(
          name: f,
          books: lib.sorted(subfolders[f]!),
          favorite: lib.isFavoriteFolder('${shelf.rootName}/${[folder, f].where((e) => e.isNotEmpty).join('/')}'),
          onTap: () => setState(() => _sub = [..._sub, f]),
          onLong: () => lib.toggleFavoriteFolder('${shelf.rootName}/${[folder, f].where((e) => e.isNotEmpty).join('/')}'),
        ),
      for (final b in shown)
        _BookTile(book: b, favorite: lib.isFavorite(b), onTap: () => _openBook(b), onLong: () => _bookMenu(b)),
      for (final k in missing)
        _MissingTile(name: k.split('/').last, onRemove: () async {
          await lib.removeFavoriteKey(k);
        }),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
          child: Row(
            children: [
              Expanded(
                // Lang drücken und ziehen ordnet die Regale um.
                child: SizedBox(
                  height: 48,
                  child: ReorderableListView.builder(
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    onReorder: (from, to) => unawaited(lib.moveShelf(from, to)),
                    itemCount: shelves.length,
                    itemBuilder: (context, i) {
                      final s = shelves[i];
                      final chip = Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('pdf-shelf-${s.id}'),
                          label: Text(s.title),
                          selected: s == shelf,
                          onSelected: (_) => setState(() {
                            _shelfId = s.id;
                            _sub = [];
                          }),
                        ),
                      );
                      return s.favorites
                          ? KeyedSubtree(key: ValueKey(s.id), child: chip)
                          : ReorderableDelayedDragStartListener(key: ValueKey(s.id), index: i, child: chip);
                    },
                  ),
                ),
              ),
              PopupMenuButton<PdfSort>(
                icon: const Icon(Icons.sort),
                tooltip: 'Sortieren',
                onSelected: lib.setSort,
                itemBuilder: (c) => [
                  CheckedPopupMenuItem(value: PdfSort.name, checked: lib.sort == PdfSort.name, child: const Text('Name')),
                  CheckedPopupMenuItem(value: PdfSort.lastOpened, checked: lib.sort == PdfSort.lastOpened, child: const Text('Zuletzt geöffnet')),
                  CheckedPopupMenuItem(value: PdfSort.modified, checked: lib.sort == PdfSort.modified, child: const Text('Zuletzt geändert')),
                ],
              ),
              IconButton(icon: const Icon(Icons.folder_open), tooltip: 'Bibliotheksordner', onPressed: _rootsDialog),
              _newsButton(),
            ],
          ),
        ),
        if (!shelf.favorites && folder.isNotEmpty)
          Row(
            children: [
              if (_sub.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() => _sub = _sub.sublist(0, _sub.length - 1)),
                  icon: const Icon(Icons.arrow_back),
                  label: Text('Zurück (${_sub.join(' / ')})'),
                ),
              const Spacer(),
              TextButton.icon(
                key: const Key('pdf-folder-fav'),
                onPressed: () => lib.toggleFavoriteFolder('${shelf.rootName}/$folder'),
                icon: Icon(lib.isFavoriteFolder('${shelf.rootName}/$folder') ? Icons.star : Icons.star_border),
                label: Text(lib.isFavoriteFolder('${shelf.rootName}/$folder') ? 'Ordner ist Favorit' : 'Ordner als Favorit'),
              ),
            ],
          ),
        ListenableBuilder(
          listenable: PdfCoverCache.instance,
          builder: (c, _) {
            final cc = PdfCoverCache.instance;
            if (!cc.batchRunning) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Vorschaubilder ${cc.batchDone} / ${cc.batchTotal}', style: Theme.of(c).textTheme.bodySmall),
                        const SizedBox(height: 2),
                        LinearProgressIndicator(value: cc.batchTotal == 0 ? null : cc.batchDone / cc.batchTotal),
                      ],
                    ),
                  ),
                  TextButton(onPressed: cc.cancelBatch, child: const Text('Abbrechen')),
                ],
              ),
            );
          },
        ),
        if (lib.unavailableRoots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Nicht verfügbar: ${lib.unavailableRoots.join(', ')}. Letzte bekannte Liste wird angezeigt.', style: TextStyle(color: cs.error)),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: lib.rescan,
            child: tiles.isEmpty
                ? ListView(children: [Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(lib.scanning ? 'Lese Ordner …' : (shelf.favorites ? 'Noch keine Favoriten. Langdruck auf ein Buch.' : 'Keine PDFs in diesem Regal.'))))])
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, childAspectRatio: 0.6, crossAxisSpacing: 14, mainAxisSpacing: 14),
                    itemCount: tiles.length,
                    itemBuilder: (c, i) => tiles[i],
                  ),
          ),
        ),
      ],
    );
  }
}

class _BookTile extends StatelessWidget {
  const _BookTile({required this.book, required this.favorite, required this.onTap, required this.onLong});

  final PdfBook book;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onLong;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('pdf-book-${book.key}'),
      onTap: onTap,
      onLongPress: onLong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                PdfCover(book: book),
                if (favorite) const Positioned(top: 4, right: 4, child: Icon(Icons.star, color: Color(0xFFE0B030), size: 22)),
              ],
            ),
          ),
          if (PdfLibrary.instance.readFraction(book) != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(key: Key('pdf-progress-${book.key}'), value: PdfLibrary.instance.readFraction(book), minHeight: 5)),
            ),
          const SizedBox(height: 4),
          Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          if (PdfLibrary.instance.readLabel(book) != null)
            FittedBox(fit: BoxFit.scaleDown, child: Text(PdfLibrary.instance.readLabel(book)!, key: Key('pdf-label-${book.key}'), style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.primary))),
        ],
      ),
    );
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({required this.name, required this.books, required this.onTap, required this.onLong, this.favorite = false});

  final String name;
  final List<PdfBook> books;
  final VoidCallback onTap;
  final VoidCallback onLong;
  final bool favorite;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tx = Theme.of(context).textTheme;
    const back = Color(0xFF1B2F55);
    const front = Color(0xFF26407A);
    final peek = books.take(3).toList();
    const angles = [-0.07, 0.0, 0.07];
    return InkWell(
      onTap: onTap,
      onLongPress: onLong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (c, box) {
                final w = box.maxWidth;
                final h = box.maxHeight;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Rückwand mit Reiter
                    Positioned(
                      left: 0, top: h * 0.06, width: w * 0.42, height: h * 0.12,
                      child: const DecoratedBox(decoration: BoxDecoration(color: back, borderRadius: BorderRadius.vertical(top: Radius.circular(6)))),
                    ),
                    Positioned(
                      left: 0, right: 0, top: h * 0.14, bottom: 0,
                      child: const DecoratedBox(decoration: BoxDecoration(color: back, borderRadius: BorderRadius.only(topRight: Radius.circular(6), bottomLeft: Radius.circular(6), bottomRight: Radius.circular(6)))),
                    ),
                    // Bücher schauen oben aus der Mappe
                    for (var i = 0; i < peek.length; i++)
                      Positioned(
                        left: w * (0.10 + 0.24 * i), width: w * 0.46, top: h * 0.02, height: h * 0.62,
                        child: Transform.rotate(
                          angle: angles[peek.length == 1 ? 1 : (peek.length == 2 ? (i == 0 ? 0 : 2) : i)],
                          alignment: Alignment.bottomCenter,
                          child: PdfCover(book: peek[i]),
                        ),
                      ),
                    // Vorderseite
                    Positioned(
                      left: 0, right: 0, top: h * 0.40, bottom: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: front,
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: const [BoxShadow(blurRadius: 5, offset: Offset(0, 2), color: Color(0x55000000))],
                        ),
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Text('${favorite ? '★ ' : ''}${books.length}', style: tx.labelMedium?.copyWith(color: const Color(0xFFE0B030), fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: tx.bodySmall?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _MissingTile extends StatelessWidget {
  const _MissingTile({required this.name, required this.onRemove});

  final String name;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onRemove,
      child: Opacity(
        opacity: 0.5,
        child: Column(
          children: [
            Expanded(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: cs.outline), borderRadius: BorderRadius.circular(4)), child: const Center(child: Icon(Icons.cloud_off, size: 40)))),
            const SizedBox(height: 6),
            Text('$name\nauf diesem Gerät nicht vorhanden (antippen: entfernen)', maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
