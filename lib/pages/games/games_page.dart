import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/dock_quiet.dart';
import 'package:saber/components/drag_reorder.dart';
import 'package:saber/components/app_shelf.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/data/games/game_awards.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/game_shelf.dart';
import 'package:saber/pages/games/backgammon_page.dart';
import 'package:saber/pages/games/card_style_dialog.dart';
import 'package:saber/pages/games/chess_page.dart';
import 'package:saber/pages/games/dame_page.dart';
import 'package:saber/pages/games/figure_style_dialog.dart';
import 'package:saber/pages/games/game_icons.dart';
import 'package:saber/pages/games/ludo_page.dart';
import 'package:saber/pages/games/pyrojet_page.dart';
import 'package:saber/pages/games/tiefenlicht/tl_page.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/schebulon_page.dart';
import 'package:saber/pages/games/offiziersskat_page.dart';
import 'package:saber/pages/games/skat_page.dart';
import 'package:saber/pages/games/solitaer_page.dart';
import 'package:saber/pages/games/sperrstein_page.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Auswahl der Spiele gegen den Computer bzw. allein.
class GamesPage extends StatefulWidget {
  const GamesPage({super.key});

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  /// Pokale aus dem Flugspiel: erst nach dem Flug feiern, nicht mitten hinein.
  final _later = <GameTrophy>[];

  @override
  void initState() {
    super.initState();
    stows.gameStats.addListener(_statsChanged);
    // Legt beim ersten Mal fest, was früher schon erreicht war.
    unawaited(_award());
  }

  @override
  void dispose() {
    stows.gameStats.removeListener(_statsChanged);
    super.dispose();
  }

  void _statsChanged() => unawaited(_award());

  Future<void> _award() async {
    final got = await GameAwards.check();
    if (!mounted || got.isEmpty) return;
    bool flying(GameTrophy t) => t.trophy.id.startsWith('g_pyro') || t.trophy.id.startsWith('g_tl_');
    _later.addAll(got.where(flying));
    final now = [...got.where((t) => !flying(t))];
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      now.addAll(_later);
      _later.clear();
    }
    if (now.isEmpty) return;
    // Kurz warten, damit der Gewinn-Bildschirm zuerst steht.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (mounted) await showGameTrophies(context, now);
  }

  Future<void> _open(Widget Function() page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page()));
    if (!mounted || _later.isEmpty) return;
    final got = [..._later];
    _later.clear();
    await showGameTrophies(context, got);
  }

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
          IconButton(key: const Key('games-shelf'), tooltip: 'Pokalregal', icon: const Icon(Icons.military_tech_outlined), onPressed: () => unawaited(_open(gameShelfPage))),
          IconButton(key: const Key('games-stats'), tooltip: 'Bestenliste', icon: const Icon(Icons.emoji_events_outlined), onPressed: () => showGameStats(context))])],
      ),
      body: AppShelfLayout(
        kind: AppShelfKind.games,
        child: LayoutBuilder(
        builder: (context, box) {
          const cols = 2;
          const gap = 12.0;
          final tileW = (box.maxWidth - gap * (cols + 1)) / cols;
          Widget tile(String key, GameIconKind icon, String title, String sub, Color c1, Color c2, Widget Function() page) {
            return SizedBox(
              width: tileW,
              height: 84,
              child: Material(
                key: Key('game-$key'),
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: Ink(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c1, c2]),
                  ),
                  child: InkWell(
                    onTap: () => unawaited(_open(page)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x22000000)),
                            child: GameIcon(icon, size: 14),
                          ),
                          const SizedBox(height: 2),
                          Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 2),
                          Text(sub, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.15)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final tiles = <String, Widget>{
            'solitaer': tile('solitaer', GameIconKind.solitaer, 'Solitär', 'Klondike, 1 oder 3 Karten ziehen', const Color(0xFF2E7D32), const Color(0xFF1B5E20), () => const DockQuiet(child: SolitaerPage())),
            'maumau': tile('maumau', GameIconKind.maumau, 'Mau-Mau', 'Du gegen drei Computerspieler', const Color(0xFF00897B), const Color(0xFF00574B), () => const DockQuiet(child: MauMauPage())),
            'skat': tile('skat', GameIconKind.skat, 'Skat', 'Dreiertisch nach Turnierregeln', const Color(0xFF1565C0), const Color(0xFF0D3C7A), () => const DockQuiet(child: SkatPage())),
            'offskat': tile('offskat', GameIconKind.offiziersskat, 'Offiziersskat', 'Zu zweit mit offener Auslage', const Color(0xFF3949AB), const Color(0xFF1A237E), () => const DockQuiet(child: OffiziersskatPage())),
            'schach': tile('schach', GameIconKind.schach, 'Schach', 'Gegen den Computer, drei Stufen', const Color(0xFF455A64), const Color(0xFF263238), () => const DockQuiet(child: ChessPage())),
            'dame': tile('dame', GameIconKind.dame, 'Dame', 'Deutsche Dame, drei Stufen', const Color(0xFF8D6E63), const Color(0xFF4E342E), () => const DockQuiet(child: DamePage())),
            'ludo': tile('ludo', GameIconKind.ludo, 'Ludo', 'Würfelspiel für 1 bis 4', const Color(0xFFE53935), const Color(0xFF8E1B1B), () => const DockQuiet(child: LudoPage())),
            'sperrstein': tile('sperrstein', GameIconKind.sperrstein, 'Sperrstein', 'Brettspiel für 1 bis 4, als Erster ins Ziel', const Color(0xFFC2185B), const Color(0xFF7B1250), () => const DockQuiet(child: SperrsteinPage())),
            'schebulon': tile('schebulon', GameIconKind.schebulon, 'Schebulon', 'Würfelblock für 1 bis 4', const Color(0xFF8E24AA), const Color(0xFF52146A), () => const DockQuiet(child: SchebulonPage())),
            'backgammon': tile('backgammon', GameIconKind.backgammon, 'Backgammon', 'Gegen den Computer oder zu zweit', const Color(0xFFEF6C00), const Color(0xFF8F3D00), () => const DockQuiet(child: BackgammonPage())),
            'pyrojet': tile('pyrojet', GameIconKind.pyrojet, 'Pyrojet', 'Flugspiel im Stil der 80er', const Color(0xFFD84315), const Color(0xFF6D1B00), () => const DockQuiet(child: PyrojetPage())),
            'tiefenlicht': tile('tiefenlicht', GameIconKind.tiefenlicht, 'Tiefenlicht', 'Retten in der Tiefe', const Color(0xFF00695C), const Color(0xFF062F35), () => const DockQuiet(child: TiefenlichtPage())),
          };
          final order = applyOrder(tiles.keys.toList(), stows.gameOrder.value);
          return SingleChildScrollView(
            padding: const EdgeInsets.all(gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    // Lang drücken und ziehen ordnet die Spiele um.
                    for (final k in order)
                      SizedBox(
                        key: ValueKey('game-slot-$k'),
                        width: tileW,
                        child: DragReorder(
                          group: 'games',
                          id: k,
                          onMove: (from, to) => setState(() => stows.gameOrder.value = jsonEncode(moveId(order, from, to))),
                          child: tiles[k]!,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
        ),
      ),
    );
  }
}
