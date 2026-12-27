import 'package:material_ui/material_ui.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/data/games/game_awards.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/pages/move/trophy_shelf.dart';

/// Spielpokale als Regaleinträge, neueste zuerst.
List<ShelfEntry> gameShelfEntries(Map<String, GameAward> awards) {
  final out = <ShelfEntry>[
    for (final e in awards.entries)
      if (gameTrophyById(e.key) case final t?)
        (day: DateTime.fromMillisecondsSinceEpoch(e.value.at), trophy: t.trophy, place: e.value.place),
  ];
  return out..sort((a, b) => b.day.compareTo(a.day));
}

List<CatalogueGroup> gameCatalogue() => [
  for (final g in gameTrophies.entries) (name: g.key, items: [for (final t in g.value) (trophy: t.trophy, how: t.how)]),
];

Future<List<ShelfEntry>> _load() async {
  await GameAwards.check();
  return gameShelfEntries(await GameAwards.all());
}

Widget gameShelfPage() => TrophyShelfPage(title: 'Spiele-Pokale', load: _load, catalogue: gameCatalogue());

/// Die Feier nach einer Partie.
Future<void> showGameTrophies(BuildContext context, List<GameTrophy> got) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    key: const Key('game-trophy-dialog'),
    title: const Text('🎉 Neuer Pokal!'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final t in got) ...[
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.2, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: TrophyIconOf(t.trophy),
            ),
            if (gameNameOf(t.trophy.id) case final game?) Text(game, style: Theme.of(d).textTheme.labelLarge),
            Text(t.trophy.title, style: Theme.of(d).textTheme.titleMedium),
            Text(t.trophy.cheer, textAlign: TextAlign.center),
            TrophyButtons(t.trophy, DateTime.now()),
          ],
        ],
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Freu mich!'))],
  ),
);
