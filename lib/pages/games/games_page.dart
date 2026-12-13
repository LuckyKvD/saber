import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/games/solitaer_page.dart';

/// Auswahl der Spiele gegen den Computer bzw. allein.
class GamesPage extends StatelessWidget {
  const GamesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Spiele')),
      body: ListView(
        children: [
          ListTile(
            key: const Key('game-solitaer'),
            leading: const Icon(Icons.style),
            title: const Text('Solitär'),
            subtitle: const Text('Klondike, 1 oder 3 Karten ziehen'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SolitaerPage())),
          ),
          const ListTile(
            leading: Icon(Icons.hourglass_empty),
            title: Text('Mau-Mau'),
            subtitle: Text('Folgt'),
            enabled: false,
          ),
        ],
      ),
    );
  }
}
