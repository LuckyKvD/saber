import 'package:material_ui/material_ui.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/backgammon_page.dart';
import 'package:saber/pages/games/card_style_dialog.dart';
import 'package:saber/pages/games/chess_page.dart';
import 'package:saber/pages/games/dame_page.dart';
import 'package:saber/pages/games/figure_style_dialog.dart';
import 'package:saber/pages/games/game_apps_section.dart';
import 'package:saber/pages/games/ludo_page.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/schebulon_page.dart';
import 'package:saber/pages/games/skat_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Auswahl der Spiele gegen den Computer bzw. allein.
class GamesPage extends StatefulWidget {
  const GamesPage({super.key});

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spiele'),
        actions: [ScrollActions(children: [
          IconButton(key: const Key('games-figures'), tooltip: 'Figuren', icon: const Icon(Icons.extension_outlined), onPressed: () => showFigureStyleDialog(context)),
          IconButton(key: const Key('games-cards'), tooltip: 'Karten', icon: const Icon(Icons.style_outlined), onPressed: () => showCardStyleDialog(context)),
          IconButton(
            key: const Key('games-sound'),
            tooltip: stows.gameSound.value ? 'Geräusche aus' : 'Geräusche an',
            icon: Icon(stows.gameSound.value ? Icons.volume_up_outlined : Icons.volume_off_outlined),
            onPressed: () => setState(() => stows.gameSound.value = !stows.gameSound.value),
          ),
          IconButton(key: const Key('games-stats'), tooltip: 'Bestenliste', icon: const Icon(Icons.emoji_events_outlined), onPressed: () => showGameStats(context))])],
      ),
      body: ListView(
        children: [
          ListTile(
            key: const Key('game-solitaer'),
            leading: const Icon(Icons.style),
            title: const Text('Solitär'),
            subtitle: const Text('Klondike, 1 oder 3 Karten ziehen'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SolitaerPage())),
          ),
          ListTile(
            key: const Key('game-maumau'),
            leading: const Icon(Icons.groups),
            title: const Text('Mau-Mau'),
            subtitle: const Text('Du gegen drei Computerspieler'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MauMauPage())),
          ),
          ListTile(
            key: const Key('game-skat'),
            leading: const Icon(Icons.diamond_outlined),
            title: const Text('Skat'),
            subtitle: const Text('Dreiertisch nach Turnierregeln, du gegen zwei Computerspieler'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SkatPage())),
          ),
          ListTile(
            key: const Key('game-schach'),
            leading: const Icon(Icons.grid_on),
            title: const Text('Schach'),
            subtitle: const Text('Gegen den Computer, drei Stufen'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ChessPage())),
          ),
          ListTile(
            key: const Key('game-dame'),
            leading: const Icon(Icons.circle_outlined),
            title: const Text('Dame'),
            subtitle: const Text('Deutsche Dame mit Schlagzwang, drei Stufen'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DamePage())),
          ),
          ListTile(
            key: const Key('game-ludo'),
            leading: const Icon(Icons.casino),
            title: const Text('Ludo'),
            subtitle: const Text('Würfelspiel für 1 bis 4 Menschen und Computer'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LudoPage())),
          ),
          ListTile(
            key: const Key('game-schebulon'),
            leading: const Icon(Icons.casino_outlined),
            title: const Text('Schebulon'),
            subtitle: const Text('Würfelblock für 1 bis 4 Spieler und Computer'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SchebulonPage())),
          ),
          ListTile(
            key: const Key('game-backgammon'),
            leading: const Icon(Icons.view_week_outlined),
            title: const Text('Backgammon'),
            subtitle: const Text('Gegen den Computer (drei Stufen) oder zu zweit'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BackgammonPage())),
          ),
          const GameAppsSection(),
        ],
      ),
    );
  }
}
