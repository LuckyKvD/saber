import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/move/achievements.dart';

/// Ein Spielpokal: der Pokal, die Bedingung in Worten und die Prüfung gegen die Bestenliste.
class GameTrophy {
  const GameTrophy(this.trophy, this.how, this.reached);
  final Trophy trophy;
  final String how;
  final bool Function(GameStats s) reached;
}

typedef _B = TrophyTier;
typedef _S = TrophyShape;

GameTrophy _g(String id, TrophyTier tier, TrophyShape shape, String title, String cheer, String how, bool Function(GameStats) reached) =>
    GameTrophy(Trophy(id, tier, shape, title, cheer), how, reached);

/// Zähler über alle drei Computerstufen.
int _sum(GameStats s, String prefix, int Function(WlRecord) f) => [for (var l = 1; l <= 3; l++) s.duels['$prefix$l']].nonNulls.fold(0, (a, r) => a + f(r));
int _wins(GameStats s, String p) => _sum(s, p, (r) => r.won);
int _played(GameStats s, String p) => _sum(s, p, (r) => r.played);
int _streak(GameStats s, String p) => [for (var l = 1; l <= 3; l++) s.duels['$p$l']?.bestStreak ?? 0].reduce((a, b) => a > b ? a : b);
int _at(GameStats s, String p, int level) => s.duels['$p$level']?.won ?? 0;

/// Acht Erfolge, die jedes Spiel gegen den Computer hat; die Titel sind je Spiel eigene.
List<GameTrophy> _duel(String game, String p, TrophyShape shape, List<String> t) => [
  _g('g_${p}_all', _B.silver, _S.compass, '$game-Allwetter', '$game: auf allen drei Stufen gewonnen.', 'Je ein Sieg auf Leicht, Mittel und Schwer', (s) => _at(s, p, 1) > 0 && _at(s, p, 2) > 0 && _at(s, p, 3) > 0),
  _g('g_${p}_p100', _B.silver, _S.flag, '$game-Dauergast', '$game: 100 Partien.', '100 Partien', (s) => _played(s, p) >= 100),
  _g('g_${p}_l10', _B.bronze, _S.sprout, 'Stehaufmännchen ($game)', 'Zehnmal verloren und immer noch da.', '10 Niederlagen (ja, auch dafür)', (s) => _sum(s, p, (r) => r.lost) >= 10),
  _g('g_${p}_h10', _B.gold, _S.mountain, '$game-Bergsteiger', 'Zehn Siege auf „Schwer“.', '10 Siege auf Stufe Schwer', (s) => _at(s, p, 3) >= 10),
  _g('g_${p}_h50', _B.diamond, _S.mountain, '$game-Gipfelkönig', '50 Siege auf „Schwer“!', '50 Siege auf Stufe Schwer', (s) => _at(s, p, 3) >= 50),
  _g('g_${p}_w100', _B.diamond, _S.crown, '$game-Legende', '100 Siege. Eine Legende.', '100 Siege', (s) => _wins(s, p) >= 100),
  _g('g_${p}_s10', _B.diamond, _S.flame, '$game-Wahnsinn', 'Zehn Siege in Folge!', '10 Siege in Folge auf einer Stufe', (s) => _streak(s, p) >= 10),
  _g('g_${p}_first', _B.bronze, shape, t[0], '$game: erster Sieg gegen den Computer.', 'Ein Sieg gegen den Computer', (s) => _wins(s, p) >= 1),
  _g('g_${p}_ten', _B.bronze, _S.flag, t[1], '$game: zehn Partien gespielt.', '10 Partien gegen den Computer', (s) => _played(s, p) >= 10),
  _g('g_${p}_w5', _B.silver, shape, t[2], '$game: fünf Siege.', '5 Siege', (s) => _wins(s, p) >= 5),
  _g('g_${p}_w25', _B.gold, _S.cup, t[3], '$game: 25 Siege.', '25 Siege', (s) => _wins(s, p) >= 25),
  _g('g_${p}_mid', _B.silver, _S.bolt, t[4], '$game: auf „Mittel“ gewonnen.', 'Ein Sieg auf Stufe Mittel oder Schwer', (s) => _at(s, p, 2) + _at(s, p, 3) >= 1),
  _g('g_${p}_hard', _B.gold, _S.mountain, t[5], '$game: auf „Schwer“ gewonnen!', 'Ein Sieg auf Stufe Schwer', (s) => _at(s, p, 3) >= 1),
  _g('g_${p}_s3', _B.gold, _S.flame, t[6], '$game: drei Siege in Folge.', '3 Siege in Folge auf einer Stufe', (s) => _streak(s, p) >= 3),
  _g('g_${p}_s5', _B.diamond, _S.crown, t[7], '$game: fünf Siege in Folge!', '5 Siege in Folge auf einer Stufe', (s) => _streak(s, p) >= 5),
];

GameTrophy _draw(String game, String p) =>
    _g('g_${p}_draw', _B.silver, _S.masks, 'Friedensschluss ($game)', '$game: ein Remis ausgehandelt.', 'Ein Remis gegen den Computer', (s) => _sum(s, p, (r) => r.drawn) >= 1);

/// In wie vielen der zehn Spiele schon einmal gewonnen wurde (Flugspiel: bis ans Ende gekommen).
int _gamesWon(GameStats s) => [
  _solWon(s) > 0,
  s.mau.won > 0,
  s.skat.declaredWon > 0,
  for (final p in const ['schach', 'dame', 'ludo', 'sperr', 'schebulon', 'bg', 'offs']) _wins(s, p) > 0,
  s.pyro.bestSection >= 12,
].where((w) => w).length;

int _allWins(GameStats s) =>
    _solWon(s) + s.mau.won + s.skat.declaredWon + s.skat.defendedWon + [for (final p in const ['schach', 'dame', 'ludo', 'sperr', 'schebulon', 'bg', 'offs']) _wins(s, p)].fold(0, (a, b) => a + b);

int _allPlayed(GameStats s) =>
    s.sol1.played + s.sol3.played + s.mau.played + s.skat.games + s.pyro.played + [for (final p in const ['schach', 'dame', 'ludo', 'sperr', 'schebulon', 'bg', 'offs']) _played(s, p)].fold(0, (a, b) => a + b);

int _solWon(GameStats s) => s.sol1.won + s.sol3.won;
bool _solTime(GameStats s, int sec) => [s.sol1.bestSeconds, s.sol3.bestSeconds].nonNulls.any((t) => t <= sec);
bool _skatKind(GameStats s, int kind) => s.skat.history.any((e) => e.kind == kind && e.role == 0 && e.won);

/// Alle Spielpokale, nach Spiel geordnet.
final Map<String, List<GameTrophy>> gameTrophies = {
  'Alle Spiele': [
    _g('g_all_g3', _B.bronze, _S.compass, 'Neugierig', 'In drei Spielen gewonnen.', 'In 3 verschiedenen Spielen gewinnen', (s) => _gamesWon(s) >= 3),
    _g('g_all_g5', _B.silver, _S.masks, 'Allrounder', 'In fünf Spielen gewonnen.', 'In 5 verschiedenen Spielen gewinnen', (s) => _gamesWon(s) >= 5),
    _g('g_all_g10', _B.diamond, _S.crown, 'Zehnkämpfer', 'In zehn verschiedenen Spielen gewonnen!', 'In 10 verschiedenen Spielen gewinnen (Flugspiel: letzter Abschnitt)', (s) => _gamesWon(s) >= 10),
    _g('g_all_w50', _B.silver, _S.star, 'Siegertyp', '50 Siege quer durch alle Spiele.', '50 Siege insgesamt', (s) => _allWins(s) >= 50),
    _g('g_all_w250', _B.gold, _S.cup, 'Spielhallenheld', '250 Siege insgesamt.', '250 Siege insgesamt', (s) => _allWins(s) >= 250),
    _g('g_all_w1000', _B.diamond, _S.rocket, 'Tausendsassa', '1.000 Siege. Gibt es dich auch draußen?', '1.000 Siege insgesamt', (s) => _allWins(s) >= 1000),
    _g('g_all_p100', _B.bronze, _S.die, 'Spielkind', '100 Partien gespielt.', '100 Partien insgesamt', (s) => _allPlayed(s) >= 100),
    _g('g_all_p1000', _B.diamond, _S.hat, 'Spieltrieb ohne Ende', '1.000 Partien. Respekt.', '1.000 Partien insgesamt', (s) => _allPlayed(s) >= 1000),
  ],
  'Solitär': [
    _g('g_sol_first', _B.bronze, _S.spade, 'Aufgeräumt', 'Solitär: erstes Spiel geschafft.', 'Ein Spiel gewinnen', (s) => _solWon(s) >= 1),
    _g('g_sol_p25', _B.bronze, _S.flag, 'Geduldsfaden', 'Solitär: 25 Spiele begonnen.', '25 Spiele beginnen', (s) => s.sol1.played + s.sol3.played >= 25),
    _g('g_sol_w10', _B.silver, _S.spade, 'Kartenordner', 'Solitär: zehn Siege.', '10 Siege', (s) => _solWon(s) >= 10),
    _g('g_sol_w50', _B.gold, _S.cup, 'Großmeister der Geduld', 'Solitär: 50 Siege.', '50 Siege', (s) => _solWon(s) >= 50),
    _g('g_sol_t5', _B.silver, _S.bolt, 'Flinke Finger', 'Solitär in unter fünf Minuten.', 'Sieg in höchstens 5 Minuten', (s) => _solTime(s, 300)),
    _g('g_sol_t3', _B.diamond, _S.rocket, 'Kartenblitz', 'Solitär in unter drei Minuten!', 'Sieg in höchstens 3 Minuten', (s) => _solTime(s, 180)),
    _g('g_sol_m', _B.gold, _S.feather, 'Sparfuchs', 'Solitär mit höchstens 120 Zügen.', 'Sieg in höchstens 120 Zügen', (s) => [s.sol1.bestMoves, s.sol3.bestMoves].nonNulls.any((m) => m <= 120)),
    _g('g_sol_three', _B.gold, _S.mountain, 'Dreierbezwinger', 'Solitär mit drei Karten gewonnen.', 'Sieg beim Ziehen von 3 Karten', (s) => s.sol3.won >= 1),
    _g('g_sol_three10', _B.diamond, _S.mountain, 'Dreierkönig', 'Zehn Siege mit drei Karten.', '10 Siege beim Ziehen von 3 Karten', (s) => s.sol3.won >= 10),
    _g('g_sol_w200', _B.diamond, _S.crown, 'Ordnungsamt', '200 Spiele aufgeräumt.', '200 Siege', (s) => _solWon(s) >= 200),
    _g('g_sol_p250', _B.gold, _S.flag, 'Nur noch eins', '250 Spiele begonnen.', '250 Spiele beginnen', (s) => s.sol1.played + s.sol3.played >= 250),
    _g('g_sol_t2', _B.diamond, _S.bolt, 'Schallmauer', 'Solitär in unter zwei Minuten!', 'Sieg in höchstens 2 Minuten', (s) => _solTime(s, 120)),
    _g('g_sol_m100', _B.diamond, _S.feather, 'Keine Bewegung zu viel', 'Höchstens 100 Züge.', 'Sieg in höchstens 100 Zügen', (s) => [s.sol1.bestMoves, s.sol3.bestMoves].nonNulls.any((m) => m <= 100)),
  ],
  'Mau-Mau': [
    _g('g_mau_first', _B.bronze, _S.spade, 'Mau!', 'Mau-Mau: erster Sieg.', 'Ein Spiel gewinnen', (s) => s.mau.won >= 1),
    _g('g_mau_p25', _B.bronze, _S.flag, 'Stammtisch', 'Mau-Mau: 25 Spiele.', '25 Spiele', (s) => s.mau.played >= 25),
    _g('g_mau_w10', _B.silver, _S.spade, 'Mau-Mau!', 'Zehn Siege im Mau-Mau.', '10 Siege', (s) => s.mau.won >= 10),
    _g('g_mau_w50', _B.gold, _S.cup, 'Bubenkönig', 'Mau-Mau: 50 Siege.', '50 Siege', (s) => s.mau.won >= 50),
    _g('g_mau_s3', _B.gold, _S.flame, 'Heiße Hand', 'Drei Mau-Mau-Siege in Folge.', '3 Siege in Folge', (s) => s.mau.bestStreak >= 3),
    _g('g_mau_s5', _B.diamond, _S.crown, 'Unaufhaltsam', 'Fünf Mau-Mau-Siege in Folge!', '5 Siege in Folge', (s) => s.mau.bestStreak >= 5),
    _g('g_mau_t10', _B.silver, _S.bolt, 'Schnell weg', 'Gewonnen in höchstens zehn Zügen.', 'Sieg in höchstens 10 Zügen', (s) => (s.mau.fewestTurns ?? 999) <= 10),
    _g('g_mau_t6', _B.diamond, _S.rocket, 'Blitz-Mau', 'Gewonnen in höchstens sechs Zügen!', 'Sieg in höchstens 6 Zügen', (s) => (s.mau.fewestTurns ?? 999) <= 6),
    _g('g_mau_t4', _B.diamond, _S.rocket, 'Kaum gesessen', 'Gewonnen in höchstens vier Zügen!', 'Sieg in höchstens 4 Zügen', (s) => (s.mau.fewestTurns ?? 999) <= 4),
    _g('g_mau_s10', _B.diamond, _S.flame, 'Zehnerlauf', 'Zehn Mau-Mau-Siege in Folge!', '10 Siege in Folge', (s) => s.mau.bestStreak >= 10),
    _g('g_mau_w100', _B.diamond, _S.crown, 'Ass im Ärmel', '100 Siege.', '100 Siege', (s) => s.mau.won >= 100),
    _g('g_mau_p200', _B.gold, _S.flag, 'Kartenmarathon', '200 Spiele Mau-Mau.', '200 Spiele', (s) => s.mau.played >= 200),
    _g('g_mau_l50', _B.silver, _S.sprout, 'Pech im Spiel', '50 Niederlagen. Dafür Glück in der Liebe.', '50 Spiele verlieren', (s) => s.mau.played - s.mau.won >= 50),
  ],
  'Skat': [
    _g('g_skat_first', _B.bronze, _S.spade, 'Gereizt und gewonnen', 'Skat: erstes Alleinspiel gewonnen.', 'Ein Alleinspiel gewinnen', (s) => s.skat.declaredWon >= 1),
    _g('g_skat_w10', _B.silver, _S.spade, 'Skatbruder', 'Zehn Alleinspiele gewonnen.', '10 Alleinspiele gewinnen', (s) => s.skat.declaredWon >= 10),
    _g('g_skat_w50', _B.gold, _S.cup, 'Kartenfuchs', '50 Alleinspiele gewonnen.', '50 Alleinspiele gewinnen', (s) => s.skat.declaredWon >= 50),
    _g('g_skat_def', _B.bronze, _S.heart, 'Guter Partner', 'Als Gegenspieler gewonnen.', 'Als Gegenspieler gewinnen', (s) => s.skat.defendedWon >= 1),
    _g('g_skat_def10', _B.silver, _S.heart, 'Bollwerk', 'Zehnmal erfolgreich dagegengehalten.', '10 Siege als Gegenspieler', (s) => s.skat.defendedWon >= 10),
    _g('g_skat_grand', _B.gold, _S.crown, 'Grand Slam', 'Einen Grand gewonnen.', 'Einen Grand gewinnen', (s) => _skatKind(s, SkatKind.grand.index)),
    _g('g_skat_null', _B.gold, _S.feather, 'Nullnummer', 'Ein Nullspiel gewonnen.', 'Ein Nullspiel gewinnen', (s) => _skatKind(s, SkatKind.nullGame.index)),
    _g('g_skat_v48', _B.silver, _S.bolt, 'Hoch gepokert', 'Ein Spiel mit Wert 48 oder mehr.', 'Gewonnenes Spiel mit Spielwert ab 48', (s) => (s.skat.bestValue ?? 0) >= 48),
    _g('g_skat_v96', _B.diamond, _S.rocket, 'Riesenblatt', 'Spielwert 96 oder mehr!', 'Gewonnenes Spiel mit Spielwert ab 96', (s) => (s.skat.bestValue ?? 0) >= 96),
    _g('g_skat_100', _B.silver, _S.flag, 'Dauerbrenner', '100 Skatspiele.', '100 Spiele', (s) => s.skat.games >= 100),
    _g('g_skat_w100', _B.diamond, _S.crown, 'Skatmeister', '100 Alleinspiele gewonnen.', '100 Alleinspiele gewinnen', (s) => s.skat.declaredWon >= 100),
    _g('g_skat_def50', _B.gold, _S.heart, 'Eiserne Abwehr', '50 Siege als Gegenspieler.', '50 Siege als Gegenspieler', (s) => s.skat.defendedWon >= 50),
    _g('g_skat_v144', _B.diamond, _S.rocket, 'Matadore', 'Spielwert 144 oder mehr!', 'Gewonnenes Spiel mit Spielwert ab 144', (s) => (s.skat.bestValue ?? 0) >= 144),
    _g('g_skat_grand3', _B.diamond, _S.king, 'Grand-Gala', 'Drei Grands unter den letzten 40 Spielen.', '3 gewonnene Grands in 40 Spielen', (s) => s.skat.history.where((e) => e.kind == SkatKind.grand.index && e.role == 0 && e.won).length >= 3),
    _g('g_skat_ramsch', _B.silver, _S.drop, 'Ramschkönig', 'Zehnmal Ramsch mitgemacht.', '10 Ramsch-Spiele', (s) => s.skat.ramsch >= 10),
    _g('g_skat_pass', _B.bronze, _S.masks, 'Vornehme Zurückhaltung', 'Zehnmal eingepasst.', '10 eingepasste Spiele', (s) => s.skat.passedOut >= 10),
    _g('g_skat_pts', _B.gold, _S.star, 'Punktekonto', 'Über 1.000 Punkte auf dem Konto.', '1.000 Punkte Gesamtstand', (s) => s.skat.points >= 1000),
    _g('g_skat_500', _B.diamond, _S.flag, 'Kneipenlegende', '500 Skatspiele.', '500 Spiele', (s) => s.skat.games >= 500),
  ],
  'Offiziersskat': _duel('Offiziersskat', 'offs', _S.spade, const ['Erstes Patent', 'Kasinogast', 'Feldherrnblick', 'General', 'Aufgedeckt', 'Meisterstratege', 'Drei Streifen', 'Marschallstab']),
  'Schach': _duel('Schach', 'schach', _S.king, const ['Schachmatt', 'Eröffnungskenner', 'Taktiker', 'Großmeister', 'Stratege', 'Rechenknecht-Bezwinger', 'Lauf im Brett', 'Unbesiegbar'])..add(_draw('Schach', 'schach')),
  'Dame': _duel('Dame', 'dame', _S.checker, const ['Erste Dame', 'Brettgast', 'Doppelsprung', 'Damenkönig', 'Weitblick', 'Meisterzug', 'Dreierschlag', 'Durchmarsch'])..add(_draw('Dame', 'dame')),
  'Ludo': _duel('Ludo', 'ludo', _S.die, const ['Alle im Haus', 'Würfelfreund', 'Rauswerfer', 'Ludo-Legende', 'Glückspilz', 'Würfelzähmer', 'Sechserlauf', 'Fortunas Liebling']),
  'Sperrstein': _duel('Sperrstein', 'sperr', _S.checker, const ['Durchgekommen', 'Steinsammler', 'Wegefinder', 'Sperrmeister', 'Umgehungsprofi', 'Labyrinthbezwinger', 'Freie Bahn', 'Unaufsperrbar']),
  'Schebulon': _duel('Schebulon', 'schebulon', _S.die, const ['Erster Block', 'Becherschwinger', 'Straßenbauer', 'Würfelkaiser', 'Volles Haus', 'Fünflingsflüsterer', 'Schreiblauf', 'Block-Buster']),
  'Backgammon': [
    ..._duel('Backgammon', 'bg', _S.die, const ['Ausgewürfelt', 'Brettläufer', 'Heimbringer', 'Backgammon-Baron', 'Gute Rechnung', 'Doppelpasch-Meister', 'Rückenwind', 'Orientexpress']),
    _g('g_bg_gammon', _B.gold, _S.rocket, 'Gammon!', 'Gewonnen, bevor der Gegner einen Stein ausspielte.', 'Ein Gammon gegen den Computer', (s) => _at(s, 'bgG', 1) + _at(s, 'bgG', 2) + _at(s, 'bgG', 3) >= 1),
    _g('g_bg_gammon10', _B.diamond, _S.rocket, 'Gammon-Fabrik', 'Zehn Gammons.', '10 Gammons gegen den Computer', (s) => _at(s, 'bgG', 1) + _at(s, 'bgG', 2) + _at(s, 'bgG', 3) >= 10),
  ],
  'Tiefenlicht': [
    _g('g_tl_first', _B.bronze, _S.rocket, 'Erstes Licht', 'Tiefenlicht: der erste Einsatz ist geschafft.', 'Ein Level abschließen', (s) => s.tl.bestLevel >= 1),
    _g('g_tl_clean', _B.silver, _S.feather, 'Sanfte Hand', 'Ein Level ohne Absturz.', 'Ein Level ohne verlorenes Leben schaffen', (s) => s.tl.feats.contains('noloss')),
    _g('g_tl_r25', _B.silver, _S.heart, 'Lebensretter', '25 Menschen gerettet.', '25 Menschen retten', (s) => s.tl.rescued >= 25),
    _g('g_tl_r100', _B.gold, _S.heart, 'Schutzengel', '100 Menschen gerettet!', '100 Menschen retten', (s) => s.tl.rescued >= 100),
    _g('g_tl_bombs', _B.gold, _S.drop, 'Friedensflug', 'Ein Level, ohne die Kanone zu benutzen.', 'Ein Level nur mit Bomben schaffen', (s) => s.tl.feats.contains('bombs')),
    _g('g_tl_drop', _B.silver, _S.flame, 'Auf dem letzten Funken', 'Mit fast leerem Tank gelandet.', 'Mit unter 3 % Treibstoff landen und das Level schaffen', (s) => s.tl.feats.contains('lastdrop')),
    _g('g_tl_ghost', _B.gold, _S.masks, 'Geisterjäger', 'Zehn Geisterhubschrauber erledigt.', '10 Geisterhubschrauber abschießen', (s) => s.tl.ghosts >= 10),
    _g('g_tl_half', _B.silver, _S.compass, 'Höhlenforscher', 'Die halbe Tiefe liegt hinter dir.', 'Level 4 abschließen', (s) => s.tl.bestLevel >= 4),
    _g('g_tl_boss', _B.diamond, _S.king, 'Schlundbezwinger', 'Der Schlund ist besiegt!', 'Den Endgegner in Level 8 besiegen', (s) => s.tl.feats.contains('boss')),
    _g('g_tl_hard', _B.diamond, _S.crown, 'Nerven aus Glas', 'Der Schlund auf „Schwer“ besiegt!', 'Level 8 auf Schwer schaffen', (s) => s.tl.feats.contains('hard')),
  ],
  'Pyrojet': [
    _g('g_pyro_first', _B.bronze, _S.rocket, 'Abgehoben', 'Pyrojet: erster Flug.', 'Einen Flug starten', (s) => s.pyro.played >= 1),
    _g('g_pyro_p25', _B.bronze, _S.flag, 'Vielflieger', '25 Flüge.', '25 Flüge', (s) => s.pyro.played >= 25),
    _g('g_pyro_b1', _B.silver, _S.flame, 'Volltreffer', 'Die erste Basis ist gefallen.', 'Eine Basis zerstören', (s) => s.pyro.bases >= 1),
    _g('g_pyro_b10', _B.gold, _S.flame, 'Abrissbirne', 'Zehn Basen zerstört.', '10 Basen zerstören', (s) => s.pyro.bases >= 10),
    _g('g_pyro_10k', _B.silver, _S.star, 'Punktejäger', '10.000 Punkte.', '10.000 Punkte in einem Flug', (s) => s.pyro.bestScore >= 10000),
    _g('g_pyro_50k', _B.gold, _S.star, 'Highscore-Held', '50.000 Punkte!', '50.000 Punkte in einem Flug', (s) => s.pyro.bestScore >= 50000),
    _g('g_pyro_100k', _B.diamond, _S.crown, 'Sechsstellig', '100.000 Punkte. Unglaublich!', '100.000 Punkte in einem Flug', (s) => s.pyro.bestScore >= 100000),
    _g('g_pyro_s6', _B.gold, _S.compass, 'Halbzeit', 'Abschnitt 6 erreicht.', 'Bis Abschnitt 6 kommen', (s) => s.pyro.bestSection >= 6),
    _g('g_pyro_s12', _B.diamond, _S.mountain, 'Bis ans Ende', 'Den letzten Abschnitt erreicht!', 'Bis Abschnitt 12 kommen', (s) => s.pyro.bestSection >= 12),
    _g('g_pyro_p100', _B.silver, _S.flag, 'Flugschein', '100 Flüge.', '100 Flüge', (s) => s.pyro.played >= 100),
    _g('g_pyro_p500', _B.diamond, _S.compass, 'Meilensammler', '500 Flüge!', '500 Flüge', (s) => s.pyro.played >= 500),
    _g('g_pyro_b50', _B.diamond, _S.flame, 'Feuerwerker', '50 Basen zerstört.', '50 Basen zerstören', (s) => s.pyro.bases >= 50),
    _g('g_pyro_s3', _B.bronze, _S.compass, 'Warmgeflogen', 'Abschnitt 3 erreicht.', 'Bis Abschnitt 3 kommen', (s) => s.pyro.bestSection >= 3),
    _g('g_pyro_250k', _B.diamond, _S.rocket, 'Überschall', '250.000 Punkte!', '250.000 Punkte in einem Flug', (s) => s.pyro.bestScore >= 250000),
    _g('g_pyro_500k', _B.diamond, _S.king, 'Unmöglich', '500.000 Punkte. Wir glauben es kaum.', '500.000 Punkte in einem Flug', (s) => s.pyro.bestScore >= 500000),
  ],
};

final _gameNames = <String, String>{
  for (final g in gameTrophies.entries)
    for (final t in g.value) t.trophy.id: g.key,
};

/// Das Spiel zu einem Pokal; `null` bei Gesundheitspokalen.
String? gameNameOf(String id) => _gameNames[id];

GameTrophy? gameTrophyById(String id) => gameTrophies.values.expand((l) => l).where((t) => t.trophy.id == id).firstOrNull;
