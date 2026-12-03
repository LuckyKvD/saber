import 'package:material_ui/material_ui.dart';
import 'package:saber/data/favorites.dart';

/// Feder: markiert die gewählten Notizen als Favorit bzw. nimmt sie heraus.
class FavoriteNoteButton extends StatelessWidget {
  const FavoriteNoteButton({
    super.key,
    required this.files,
    required this.unselectNotes,
  });

  final List<String> files;
  final void Function() unselectNotes;

  @override
  Widget build(BuildContext context) {
    final fav = Favorites.instance;
    final allFav = files.isNotEmpty && files.every(fav.isFav);
    return IconButton(
      padding: EdgeInsets.zero,
      tooltip: allFav ? 'Aus Favoriten nehmen' : 'Zu Favoriten',
      onPressed: () async {
        for (final f in files) {
          if (fav.isFav(f) == allFav) await fav.toggle(f);
        }
        unselectNotes();
      },
      icon: Icon(allFav ? Icons.star : Icons.star_border),
    );
  }
}
