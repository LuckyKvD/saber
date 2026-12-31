import 'package:saber/data/games/saved_games.dart';

/// Ein Level: Name und ob es dunkel ist. Die Karte liegt unter `assets/tiefenlicht/level<n>.txt`.
typedef TlStage = ({String name, bool dark});

const tlStages = <TlStage>[
  (name: 'Höhlenwerk', dark: false),
  (name: 'Tropfsteinhallen', dark: false),
  (name: 'Windkamine', dark: false),
  (name: 'Altes Hebewerk', dark: false),
  (name: 'Pilzwald', dark: false),
  (name: 'Schwarzer Schacht', dark: true),
  (name: 'Geisterstollen', dark: true),
  (name: 'Der Schlund', dark: false),
];

String tlAsset(int stage) => 'assets/tiefenlicht/level${stage + 1}.txt';

/// Stand einer Spielreihe: nächstes Level (ab 0), Punkte bisher, Stufe, Runde, Flugzeit.
/// Liegt bei den gemerkten Partien und wird mit ihnen abgeglichen.
class TlSave {
  const TlSave({required this.stage, this.score = 0, this.diff = 1, this.round = 0, this.seconds = 0, this.updated});
  final int stage, score, diff, round, seconds;
  final DateTime? updated;

  /// 0 ist der automatische Platz, 1 bis 3 wählt der Spieler selbst.
  static const slots = 3;
  static String _id(int slot) => slot == 0 ? 'tl-auto' : 'tl-slot$slot';
  static String slotName(int slot) => slot == 0 ? 'Automatisch' : 'Platz $slot';

  static TlSave? read(int slot) {
    final g = SavedGames.byId(_id(slot));
    final x = g?.extra;
    if (g == null || x == null) return null;
    int value(String key) => x[key] is int ? x[key] as int : 0;
    return TlSave(stage: value('l').clamp(0, tlStages.length - 1), score: value('s'), diff: value('d'), round: value('r'), seconds: value('t'), updated: g.updated);
  }

  /// Der zuletzt geschriebene Stand, gleich auf welchem Platz.
  static TlSave? latest() {
    TlSave? best;
    for (var slot = 0; slot <= slots; slot++) {
      final s = read(slot);
      if (s != null && (best == null || s.updated!.isAfter(best.updated!))) best = s;
    }
    return best;
  }

  void write(int slot) => SavedGames.upsert(SavedGame(id: _id(slot), game: 'tiefenlicht', name: slotName(slot), extra: {'l': stage, 's': score, 'd': diff, 'r': round, 't': seconds}));

  /// Bis zu welchem Level (ab 0) gewählt werden darf.
  static int unlocked(int bestLevel) {
    var out = bestLevel;
    for (var slot = 0; slot <= slots; slot++) {
      final s = read(slot);
      if (s != null && (s.round > 0 ? tlStages.length - 1 : s.stage) > out) out = s.round > 0 ? tlStages.length - 1 : s.stage;
    }
    return out.clamp(0, tlStages.length - 1);
  }
}
