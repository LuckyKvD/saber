import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/tv_ratings.dart';

/// Wertung unter einem Beitrag; bleibt leer, solange es keine gibt.
class TvRatingLine extends StatefulWidget {
  const TvRatingLine({super.key, required this.item});

  final MediathekItem item;

  @override
  State<TvRatingLine> createState() => _TvRatingLineState();
}

class _TvRatingLineState extends State<TvRatingLine> {
  final lib = KinoLibrary.instance;
  TvRating? _rating;
  RatingQuery? _asked;
  var _key = '';

  @override
  void initState() {
    super.initState();
    lib.addListener(_ask);
    _ask();
  }

  @override
  void didUpdateWidget(TvRatingLine old) {
    super.didUpdateWidget(old);
    _ask();
  }

  @override
  void dispose() {
    lib.removeListener(_ask);
    super.dispose();
  }

  void _ask() {
    final q = TvRatings.queryFor(widget.item);
    if (q == _asked && lib.tmdbKey == _key) return;
    _asked = q;
    _key = lib.tmdbKey;
    if (_rating != null) setState(() => _rating = null);
    if (q == null) return;
    unawaited(
      TvRatings.instance.lookup(q, lib.tmdbKey).then((r) {
        if (mounted && q == _asked && r != null) setState(() => _rating = r);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _rating;
    if (r == null) return const SizedBox.shrink();
    return Text(TvRatings.label(r), style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.primary));
  }
}
