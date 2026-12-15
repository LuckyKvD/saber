import 'dart:math';

import 'package:saber/data/games/cards.dart';

/// Mau-Mau mit 32 Karten und vier Spielern (Spieler 0 ist der Mensch, Reihenfolge im Uhrzeigersinn).
///
/// Regeln: Farbe oder Wert bedienen. 7: der Nächste zieht zwei Karten (7er darf man draufsetzen, dann
/// wächst der Zug), 8: der Nächste setzt aus, Bube: auf fast alles, dann wird eine Farbe gewünscht.
/// Wer nicht legen kann, zieht eine Karte und darf sie legen, wenn sie passt, sonst passt er.
class MauMau {
  MauMau.deal(Random rnd, this.names, {this.handSize = 5}) : _rnd = rnd {
    assert(names.length == 4);
    final cards = PlayingCard.shuffled(deckCards, rnd);
    hands = List.generate(4, (_) => <PlayingCard>[]);
    var i = 0;
    for (var r = 0; r < handSize; r++) {
      for (var p = 0; p < 4; p++) {
        hands[p].add(cards[i++]);
      }
    }
    // Als Startkarte keine Sonderkarte, sonst beginnt das Spiel mit einem Zwang.
    var start = i;
    while (_special(cards[start])) {
      start++;
      if (start >= cards.length) {
        start = i;
        break;
      }
    }
    discard.add(cards[start]);
    for (var k = i; k < cards.length; k++) {
      if (k != start) stock.add(cards[k]);
    }
  }

  MauMau._restore(this.names, this._rnd, this.handSize, List<List<PlayingCard>> h) {
    hands = h;
  }

  /// Speicherstand der laufenden Partie.
  Map<String, dynamic> toJson() {
    List<List<int>> cards(Iterable<PlayingCard> l) => [for (final c in l) [c.suit.index, c.rank]];
    return {
      'n': names,
      'hs': handSize,
      'h': [for (final h in hands) cards(h)],
      's': cards(stock),
      'd': cards(discard),
      'c': current,
      'p': pendingDraw,
      'w': wish?.index,
      'dr': drew,
      'log': log,
      'win': winner,
      'lp': [for (final c in lastPlayed) c == null ? null : [c.suit.index, c.rank]],
      'ln': lastNote,
    };
  }

  /// Liest einen Speicherstand; bei kaputten Daten null.
  static MauMau? fromJson(Map<String, dynamic> j, Random rnd) {
    try {
      PlayingCard card(Object? e) => PlayingCard(Suit.values[(e as List)[0] as int], e[1] as int);
      List<PlayingCard> cards(Object? o) => [for (final e in (o as List)) card(e)];
      final names = [for (final n in (j['n'] as List)) n as String];
      if (names.length != 4) return null;
      final hands = [for (final h in (j['h'] as List)) cards(h)];
      if (hands.length != 4) return null;
      final g = MauMau._restore(names, rnd, (j['hs'] as int?) ?? 5, hands);
      g.stock.addAll(cards(j['s']));
      g.discard.addAll(cards(j['d']));
      if (g.discard.isEmpty) return null;
      g.current = (j['c'] as int).clamp(0, 3);
      g.pendingDraw = j['p'] as int;
      final w = j['w'] as int?;
      g.wish = w == null ? null : Suit.values[w];
      g.drew = j['dr'] as bool;
      g.log.addAll([for (final x in (j['log'] as List)) x as String]);
      g.winner = j['win'] as int?;
      final lp = j['lp'] as List;
      final ln = j['ln'] as List;
      for (var i = 0; i < 4; i++) {
        g.lastPlayed[i] = lp[i] == null ? null : card(lp[i]);
        g.lastNote[i] = ln[i] as String?;
      }
      final total = g.hands.fold<int>(0, (a, h) => a + h.length) + g.stock.length + g.discard.length;
      if (total != deckCards.length) return null;
      return g;
    } on Object {
      return null;
    }
  }

  static final deckCards = PlayingCard.deck(ranks: [1, 7, 8, 9, 10, 11, 12, 13]);

  static bool _special(PlayingCard c) => c.rank == 7 || c.rank == 8 || c.rank == 11;

  final List<String> names;
  final int handSize;
  final Random _rnd;
  late final List<List<PlayingCard>> hands;
  final List<PlayingCard> stock = [];
  final List<PlayingCard> discard = [];

  /// Spieler, der gerade am Zug ist.
  int current = 0;

  /// Karten, die der Spieler am Zug wegen 7er ziehen müsste (0 = keine).
  int pendingDraw = 0;

  /// Gewünschte Farbe nach einem Buben (null = keine).
  Suit? wish;

  /// Hat der Spieler am Zug in diesem Zug schon gezogen (dann darf er passen).
  bool drew = false;

  /// Meldungen des letzten Zugs (neueste zuletzt).
  final List<String> log = [];

  int? winner;

  /// Letzte gelegte Karte und letzte Aktion („legt“, „zieht“, „passt“) je Spieler, damit man dem Spiel folgen kann.
  final List<PlayingCard?> lastPlayed = List.filled(4, null);
  final List<String?> lastNote = List.filled(4, null);

  PlayingCard get top => discard.last;
  bool get over => winner != null;

  /// Farbe, die jetzt bedient werden muss.
  Suit get activeSuit => wish ?? top.suit;

  int _next(int p) => (p + 1) % 4;

  bool canPlay(PlayingCard c) {
    if (over) return false;
    if (pendingDraw > 0) return c.rank == 7;
    if (c.rank == 11) return true;
    return c.suit == activeSuit || (wish == null && c.rank == top.rank);
  }

  List<PlayingCard> playable(int p) => [for (final c in hands[p]) if (canPlay(c)) c];

  void _say(String s) => log.add(s);

  /// Karte [c] von Spieler [current] legen. Bei einem Buben ist [wishSuit] anzugeben.
  /// Gibt false zurück, wenn der Zug nicht erlaubt ist.
  bool play(PlayingCard c, {Suit? wishSuit}) {
    if (over || !hands[current].contains(c) || !canPlay(c)) return false;
    if (c.rank == 11 && wishSuit == null) return false;
    log.clear();
    final p = current;
    hands[p].remove(c);
    discard.add(c);
    lastPlayed[p] = c;
    lastNote[p] = 'legt';
    wish = null;
    drew = false;
    var skip = false;
    if (c.rank == 7) {
      pendingDraw += 2;
      _say('${names[p]} legt $c.');
    } else if (c.rank == 8) {
      skip = true;
      _say('${names[p]} legt $c: ${names[_next(p)]} setzt aus.');
    } else if (c.rank == 11) {
      wish = wishSuit;
      _say('${names[p]} legt $c und wünscht ${wishSuit!.symbol}.');
    } else {
      _say('${names[p]} legt $c.');
    }
    if (hands[p].isEmpty) {
      winner = p;
      _say('${names[p]} hat gewonnen!');
      return true;
    }
    if (hands[p].length == 1) _say('${names[p]}: Mau!');
    current = _next(p);
    if (skip) {
      // Der Nächste setzt aus; liegt ein 7er-Zwang auf ihm, bleibt er davon unberührt.
      current = _next(current);
    }
    return true;
  }

  PlayingCard? _drawOne() {
    if (stock.isEmpty) {
      if (discard.length <= 1) return null;
      final keep = discard.removeLast();
      stock.addAll(PlayingCard.shuffled(discard, _rnd));
      discard
        ..clear()
        ..add(keep);
    }
    return stock.isEmpty ? null : stock.removeLast();
  }

  /// Der Spieler am Zug zieht: bei 7er-Zwang alle fälligen Karten und der Zug ist vorbei,
  /// sonst eine Karte (er darf sie dann legen, wenn sie passt, oder passen).
  /// Gibt die gezogenen Karten zurück.
  List<PlayingCard> draw() {
    if (over || (drew && pendingDraw == 0)) return const [];
    log.clear();
    final p = current;
    final got = <PlayingCard>[];
    if (pendingDraw > 0) {
      for (var i = 0; i < pendingDraw; i++) {
        final c = _drawOne();
        if (c == null) break;
        got.add(c);
      }
      hands[p].addAll(got);
      _say('${names[p]} zieht ${got.length} Karten.');
      lastNote[p] = 'zieht ${got.length}';
      pendingDraw = 0;
      drew = false;
      current = _next(p);
      return got;
    }
    final c = _drawOne();
    if (c == null) {
      _say('${names[p]} kann nicht ziehen und passt.');
      pass();
      return got;
    }
    got.add(c);
    hands[p].add(c);
    drew = true;
    _say('${names[p]} zieht eine Karte.');
    lastNote[p] = 'zieht';
    return got;
  }

  /// Nach dem Ziehen passen (oder wenn gar nichts mehr geht).
  void pass() {
    if (over) return;
    if (drew) lastNote[current] = 'zieht, passt';
    drew = false;
    current = _next(current);
  }

  /// Zug eines Computerspielers.
  void aiTurn() {
    if (over || current == 0) return;
    final p = current;
    final options = playable(p);
    if (options.isNotEmpty) {
      _aiPlay(p, options);
      return;
    }
    draw();
    // Bei einem 7er-Zwang oder leerem Stapel ist der Zug damit schon vorbei.
    if (current != p || !drew) return;
    final extra = playable(p);
    if (extra.isEmpty) {
      pass();
      return;
    }
    final prefix = List<String>.of(log);
    _aiPlay(p, extra);
    log.insertAll(0, prefix);
  }

  void _aiPlay(int p, List<PlayingCard> options) {
    // Buben aufheben, solange es andere Karten gibt; 7er und 8er bevorzugen, um Gegner zu bremsen.
    final nonJack = options.where((c) => c.rank != 11).toList();
    final pool = nonJack.isNotEmpty ? nonJack : options;
    final specials = pool.where((c) => c.rank == 7 || c.rank == 8).toList();
    final from = specials.isNotEmpty && _rnd.nextInt(3) > 0 ? specials : pool;
    final pick = from[_rnd.nextInt(from.length)];
    // Gewünscht wird die häufigste Farbe der Resthand.
    final counts = {for (final s in Suit.values) s: 0};
    for (final c in hands[p]) {
      if (c != pick) counts[c.suit] = counts[c.suit]! + 1;
    }
    final best = Suit.values.reduce((a, b) => counts[a]! >= counts[b]! ? a : b);
    play(pick, wishSuit: pick.rank == 11 ? best : null);
  }

  /// Anzahl Karten der Spieler (für die Anzeige).
  List<int> get counts => [for (final h in hands) h.length];
}
