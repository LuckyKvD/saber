import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Auswahl der Spiele gegen den Computer bzw. allein.
class GamesPage extends StatelessWidget {
  const GamesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spiele'),
        actions: [IconButton(key: const Key('games-stats'), tooltip: 'Bestenliste', icon: const Icon(Icons.emoji_events_outlined), onPressed: () => showGameStats(context))],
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
        ],
      ),
    );
  }
}
