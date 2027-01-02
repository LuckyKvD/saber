import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/win_celebration.dart';

enum DuelOutcome { win, loss, draw }

const duelLevelNames = ['Leicht', 'Mittel', 'Schwer'];

String duelLevelName(int level) => duelLevelNames[(level.clamp(1, 3)) - 1];

/// Menüeinträge für die Stufe (✓ bei der aktuellen).
List<PopupMenuEntry<String>> duelLevelItems() => [
  for (var l = 1; l <= 3; l++) PopupMenuItem(value: 'level$l', child: Text('${stows.duelLevel.value == l ? '✓ ' : ''}Stufe ${duelLevelName(l)} (neues Spiel)')),
];

/// Partie zu Ende: Ergebnis in die Bestenliste, danach Gewinn-Bildschirm oder Hinweis. Liefert true bei „Neues Spiel“.
Future<bool?> showDuelEnd(BuildContext context, {required String game, required String keyPrefix, required DuelOutcome outcome, required String reason, required Key againKey, int? level}) async {
  level ??= stows.duelLevel.value;
  final key = '$keyPrefix$level';
  final stats = GameStats.parse(stows.gameStats.value)..duelDone(key, outcome == DuelOutcome.win ? true : (outcome == DuelOutcome.loss ? false : null));
  stows.gameStats.value = stats.toJson();
  final rec = stats.duel(key);
  final summary = '$game, ${duelLevelName(level)}: ${rec.won} Siege · ${rec.drawn} Remis · ${rec.lost} Niederlagen';
  if (outcome == DuelOutcome.win) {
    return showWinCelebration(context, title: 'Gewonnen!', badge: rec.streak >= 2 ? '${rec.streak} Siege in Folge!' : null, lines: [reason, summary], againKey: againKey);
  }
  return showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => AlertDialog(
      title: Text(outcome == DuelOutcome.loss ? 'Verloren' : 'Remis'),
      content: Text('$reason\n\n$summary'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
        FilledButton(key: againKey, onPressed: () => Navigator.pop(c, true), child: const Text('Neues Spiel')),
      ],
    ),
  );
}

/// Auswahl im Dialog „Neues Spiel“.
class NewDuel {
  NewDuel({required this.mode, required this.level, required this.humanWhite, required this.p1, required this.p2, required this.name});

  final String mode;
  final int level;
  final bool humanWhite;
  final String p1;
  final String p2;
  final String name;
}

String duelDefaultName(String title) {
  final d = DateTime.now();
  return '$title ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}. ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Dialog für ein neues Spiel: gegen den Computer, zwei Spieler am Tisch oder Brett reichen; mit Namen.
Future<NewDuel?> showNewDuelDialog(BuildContext context, {required String title, required String whiteLabel, required String blackLabel}) {
  var mode = 'ai';
  var level = stows.duelLevel.value;
  var white = true;
  final name = TextEditingController(text: duelDefaultName(title));
  final p1 = TextEditingController(text: whiteLabel);
  final p2 = TextEditingController(text: blackLabel);
  return showDialog<NewDuel>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        key: const Key('new-duel-dialog'),
        title: Text('Neues Spiel: $title'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<String>(
                groupValue: mode,
                onChanged: (v) => setS(() => mode = v ?? mode),
                child: const Column(
                  children: [
                    RadioListTile<String>(key: Key('mode-ai'), value: 'ai', title: Text('Gegen den Computer'), dense: true),
                    RadioListTile<String>(key: Key('mode-table'), value: 'table', title: Text('Zwei Spieler am Tisch'), subtitle: Text('Tablet liegt zwischen euch, die Figuren des oberen Spielers stehen auf dem Kopf'), dense: true),
                    RadioListTile<String>(key: Key('mode-pass'), value: 'pass', title: Text('Zwei Spieler, Brett wird gedreht'), subtitle: Text('Das Brett dreht sich nach jedem Zug zum Spieler am Zug'), dense: true),
                  ],
                ),
              ),
              if (mode == 'ai') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (var l = 1; l <= 3; l++) ChoiceChip(key: Key('level-$l'), label: Text(duelLevelName(l)), selected: level == l, onSelected: (_) => setS(() => level = l)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(key: const Key('side-white'), label: Text('Ich spiele $whiteLabel'), selected: white, onSelected: (_) => setS(() => white = true)),
                    ChoiceChip(key: const Key('side-black'), label: Text('Ich spiele $blackLabel'), selected: !white, onSelected: (_) => setS(() => white = false)),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 8),
                TextField(contextMenuBuilder: federContextMenu, key: const Key('name-p1'), controller: p1, maxLength: 16, decoration: InputDecoration(labelText: 'Name ($whiteLabel)')),
                TextField(contextMenuBuilder: federContextMenu, key: const Key('name-p2'), controller: p2, maxLength: 16, decoration: InputDecoration(labelText: 'Name ($blackLabel)')),
              ],
              const SizedBox(height: 8),
              TextField(contextMenuBuilder: federContextMenu, key: const Key('name-game'), controller: name, maxLength: 30, decoration: const InputDecoration(labelText: 'Name der Partie')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('new-duel-ok'),
            onPressed: () => Navigator.pop(
              c,
              NewDuel(
                mode: mode,
                level: level,
                humanWhite: white,
                p1: p1.text.trim().isEmpty ? whiteLabel : p1.text.trim(),
                p2: p2.text.trim().isEmpty ? blackLabel : p2.text.trim(),
                name: name.text.trim().isEmpty ? duelDefaultName(title) : name.text.trim(),
              ),
            ),
            child: const Text('Starten'),
          ),
        ],
      ),
    ),
  );
}

String duelModeText(SavedGame g) => g.mode == 'ai' ? 'gegen den Computer (${duelLevelName(g.level)})' : '${g.p1} gegen ${g.p2}';

/// Liste der gemerkten Partien zum Wiederaufrufen oder Löschen.
Future<SavedGame?> showSavedGamesDialog(BuildContext context, String game, {String? currentId}) {
  return showDialog<SavedGame>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final list = SavedGames.all(game: game);
        return AlertDialog(
          key: const Key('saved-games-dialog'),
          title: const Text('Gemerkte Partien'),
          content: SizedBox(
            width: 420,
            child: list.isEmpty
                ? const Text('Noch keine Partie gemerkt.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final g in list)
                        ListTile(
                          key: Key('saved-${g.id}'),
                          dense: true,
                          selected: g.id == currentId,
                          title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${duelModeText(g)} · ${(g.game == 'ludo' || g.game == 'schebulon' || g.game == 'sperrstein' || g.game == 'offskat') ? '' : '${g.moves.length} Züge · '}${g.result ?? 'läuft'}'),
                          onTap: () => Navigator.pop(c, g),
                          trailing: IconButton(
                            key: Key('saved-del-${g.id}'),
                            tooltip: 'Löschen',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () {
                              SavedGames.remove(g.id);
                              setS(() {});
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
        );
      },
    ),
  );
}

/// Ende einer Partie zwischen Menschen (keine Bestenliste). true = neues Spiel.
Future<bool?> showHumanEnd(BuildContext context, {required String title, required String reason, required Key againKey, bool celebrate = false}) {
  if (celebrate) return showWinCelebration(context, title: title, lines: [reason], againKey: againKey);
  return showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(reason),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
        FilledButton(key: againKey, onPressed: () => Navigator.pop(c, true), child: const Text('Neues Spiel')),
      ],
    ),
  );
}
