import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/favorites.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

/// Feder-Startseite: Streifen mit den Favoriten (Notizen, Tabellen, Dokumente,
/// PDFs der Lesestube). Antippen öffnet, lange drücken nimmt den Favoriten
/// heraus (PDFs verwaltet die Lesestube selbst).
class FavoritesStrip extends StatefulWidget {
  const FavoritesStrip({super.key});

  @override
  State<FavoritesStrip> createState() => _FavoritesStripState();
}

class _FavoritesStripState extends State<FavoritesStrip> {
  @override
  void initState() {
    super.initState();
    Favorites.instance.addListener(_refresh);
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

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Favorites.instance.removeListener(_refresh);
    super.dispose();
  }

  static IconData _icon(FavKind k) => switch (k) {
    FavKind.note => Icons.edit_note,
    FavKind.sheet => Icons.table_chart,
    FavKind.doc => Icons.description,
    FavKind.pdf => Icons.menu_book,
  };

  @override
  Widget build(BuildContext context) {
    final items = Favorites.instance.all;
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        key: const Key('favorites-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final f = items[i];
          return GestureDetector(
            onLongPress: f.kind == FavKind.pdf
                ? null
                : () async {
                    await Favorites.instance.toggle(f.key);
                  },
            child: ActionChip(
              avatar: Icon(_icon(f.kind), size: 18),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              onPressed: () => context.push(f.route),
            ),
          );
        },
      ),
    );
  }
}
