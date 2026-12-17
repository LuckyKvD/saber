import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/shelf/shelf_files.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/note_cover.dart';
import 'package:saber/data/file_manager/decrypted_file_image.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/strip_hidden.dart';
import 'package:saber/pages/home/kino_started_strip.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

/// Feder-Startseite: Streifen mit den Favoriten (Notizen, Tabellen, Dokumente,
/// PDFs der Lesestube). Antippen öffnet, lange drücken nimmt den Favoriten
/// heraus (PDFs verwaltet die Lesestube selbst).
class FavoritesStrip extends StatefulWidget {
  const FavoritesStrip({super.key, this.only, this.height, this.empty});

  /// Nur diese Einträge (Schlüssel), in dieser Reihenfolge. null/leer = alle Favoriten.
  final List<String>? only;

  /// Höhe des Streifens; ohne Angabe [stripHeight].
  final double? height;

  /// Wird statt eines leeren Streifens gezeigt.
  final Widget? empty;

  @override
  State<FavoritesStrip> createState() => _FavoritesStripState();
}

class _FavoritesStripState extends State<FavoritesStrip> {
  @override
  void initState() {
    super.initState();
    Favorites.instance.addListener(_refresh);
    KinoLibrary.instance.addListener(_refresh);
    PdfLibrary.instance.addListener(_refresh);
    stows.stripHidden.addListener(_refresh);
    unawaited(KinoLibrary.instance.load());
    FavoritesSync.start();
    unawaited(_loadPdf());
  }

  Future<void> _loadPdf() async {
    try {
      await PdfLibrary.instance.load();
    } on Object {
      // Ohne Lesestube-Stand gibt es nur die eigenen Favoriten.
    }
    _refresh();
  }

  void _pdfMenu(BuildContext context, FavItem f) {
    final b = _pdfBook(f);
    if (b == null) return;
    final off = ResumeReminders.instance.isOff('p:${b.key}');
    showModalBottomSheet<void>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleMedium)),
            ListTile(
              key: const Key('fav-pdf-remove'),
              leading: const Icon(Icons.star_border),
              title: const Text('Aus Favoriten entfernen'),
              onTap: () {
                Navigator.pop(ctx);
                PdfLibrary.instance.toggleFavorite(b);
              },
            ),
            ListTile(
              leading: Icon(off ? Icons.notifications_none : Icons.notifications_off_outlined),
              title: Text(off ? 'Tägliche Erinnerung (20:00) einschalten' : 'Tägliche Erinnerung abschalten'),
              onTap: () {
                Navigator.pop(ctx);
                ResumeReminders.instance.setOff('p:${b.key}', !off);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Favorites.instance.removeListener(_refresh);
    KinoLibrary.instance.removeListener(_refresh);
    PdfLibrary.instance.removeListener(_refresh);
    stows.stripHidden.removeListener(_refresh);
    super.dispose();
  }

  static PdfBook? _pdfBook(FavItem f) => PdfLibrary.instance.byKey(f.key);

  static IconData _icon(FavKind k) => switch (k) {
    FavKind.note => Icons.edit_note,
    FavKind.sheet => Icons.table_chart,
    FavKind.doc => Icons.description,
    FavKind.pdf => Icons.menu_book,
  };

  /// Höhe des Streifens: Vorschaubild plus zwei Zeilen Titel.
  static const stripHeight = 184.0;
  static const _tileWidth = 104.0;

  Widget _preview(FavItem f, ColorScheme cs) {
    Widget placeholder(Color color) => ColoredBox(
      color: color,
      child: Center(child: Icon(_icon(f.kind), size: 40, color: cs.onSurfaceVariant)),
    );
    switch (f.kind) {
      case FavKind.note:
        final file = FileManager.getFile('${f.key}.sbn2.p');
        if (!file.existsSync()) return placeholder(cs.surfaceContainerHighest);
        return Image(
          image: DecryptedFileImage(file),
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          errorBuilder: (_, _, _) => placeholder(cs.surfaceContainerHighest),
        );
      case FavKind.pdf:
        for (final b in PdfLibrary.instance.books) {
          if (b.key == f.key) return PdfCover(book: b);
        }
        return placeholder(cs.surfaceContainerHighest);
      case FavKind.sheet:
        return placeholder(const Color(0xFFD7EBD9));
      case FavKind.doc:
        return placeholder(const Color(0xFFD8E4F5));
    }
  }

  @override
  Widget build(BuildContext context) {
    var items = Favorites.instance.all;
    final only = widget.only;
    final filtered = only != null && only.isNotEmpty;
    if (filtered) {
      final byKey = {for (final f in items) f.key: f};
      items = [for (final k in only) if (byKey[k] != null) byKey[k]!];
    }
    // Angefangene Filme/Serien (nur mit Kino-Ordner) laufen am Ende derselben wischbaren Leiste mit;
    // insgesamt höchstens 20 Plätze, mindestens 3 davon für Filme.
    final kino = !filtered && KinoLibrary.instance.loaded && KinoLibrary.instance.rootUri != null ? KinoLibrary.instance.started.where((s) => !StripHidden.isHidden('k:${s.entry.key}', s.ts)).take((20 - items.length).clamp(3, 20)).toList() : const <KinoStarted>[];
    if (items.isEmpty && kino.isEmpty) return widget.empty ?? const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final height = widget.height ?? stripHeight;
    return SizedBox(
      height: height,
      child: ListView.separated(
        key: const Key('favorites-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: items.length + kino.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i >= items.length) return KinoStartedTile(key: ValueKey('kino-started-${kino[i - items.length].entry.key}'), item: kino[i - items.length]);
          final f = items[i];
          if (f.kind == FavKind.note) {
            return SizedBox(
              width: NoteSpineArt.compactWidth,
              child: InkWell(
                key: ValueKey('fav-spine-${f.key}'),
                borderRadius: BorderRadius.circular(5),
                onTap: () => context.push(f.route),
                onLongPress: () => Favorites.instance.toggle(f.key),
                child: FavSpine(path: f.key, title: f.title, height: height - 12),
              ),
            );
          }
          return SizedBox(
            width: _tileWidth,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.push(f.route),
              onLongPress: f.kind == FavKind.pdf ? () => _pdfMenu(context, f) : () => Favorites.instance.toggle(f.key),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _preview(f, cs),
                          if (f.kind == FavKind.pdf && _pdfBook(f) != null && PdfLibrary.instance.readFraction(_pdfBook(f)!) != null)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: ColoredBox(color: Colors.black54, child: LinearProgressIndicator(key: Key('fav-pdf-progress-${f.key}'), value: PdfLibrary.instance.readFraction(_pdfBook(f)!), minHeight: 6)),
                            ),
                          Positioned(
                            left: 4,
                            bottom: f.kind == FavKind.pdf && _pdfBook(f) != null && PdfLibrary.instance.readFraction(_pdfBook(f)!) != null ? 10 : 4,
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.85), shape: BoxShape.circle),
                              child: Padding(padding: const EdgeInsets.all(3), child: Icon(_icon(f.kind), size: 14)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    f.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (f.kind == FavKind.pdf && _pdfBook(f) != null && PdfLibrary.instance.readLabel(_pdfBook(f)!) != null)
                    FittedBox(fit: BoxFit.scaleDown, child: Text(PdfLibrary.instance.readLabel(_pdfBook(f)!)!, key: Key('fav-pdf-label-${f.key}'), style: TextStyle(fontSize: 10, color: cs.primary))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Notizbuch als Buchrücken (kompakt) in der Favoriten-Leiste.
class FavSpine extends StatefulWidget {
  const FavSpine({super.key, required this.path, required this.title, this.height = _FavoritesStripState.stripHeight - 12});

  final String path;
  final String title;
  final double height;

  @override
  State<FavSpine> createState() => _FavSpineState();
}

class _FavSpineState extends State<FavSpine> {
  late NoteCover cover = NoteCover.peek(widget.path);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final loaded = await NoteCover.load(widget.path);
    if (mounted) setState(() => cover = loaded);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: NoteSpineArt(
      cover: cover,
      title: widget.title,
      height: widget.height,
      compact: true,
    ),
  );
}
