import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_stats.dart';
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
Future<bool?> showDuelEnd(BuildContext context, {required String game, required String keyPrefix, required DuelOutcome outcome, required String reason, required Key againKey}) async {
  final level = stows.duelLevel.value;
  final key = '$keyPrefix$level';
  final stats = GameStats.parse(stows.gameStats.value)..duelDone(key, outcome == DuelOutcome.win ? true : (outcome == DuelOutcome.loss ? false : null));
  stows.gameStats.value = stats.toJson();
  final rec = stats.duel(key);
  final summary = '$game, ${duelLevelName(level)}: ${rec.won} Siege · ${rec.drawn} Remis · ${rec.lost} Niederlagen';
  if (outcome == DuelOutcome.win) {
    return showWinCelebration(context, title: 'Gewonnen!', badge: rec.streak >= 2 ? '${rec.streak} Siege in Folge!' : null, lines: [reason, summary], againKey: againKey);
  }
  return showDialog<bool>(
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
