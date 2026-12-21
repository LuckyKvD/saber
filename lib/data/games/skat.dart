import 'dart:math';

import 'package:saber/data/games/cards.dart';

/// Spielart im Skat.
enum SkatKind {
  clubs('Kreuz', 12),
  spades('Pik', 11),
  hearts('Herz', 10),
  diamonds('Karo', 9),
  grand('Grand', 24),
  nullGame('Null', 23);

  const SkatKind(this.label, this.base);
  final String label;

  /// Grundwert (bei Null der Wert des einfachen Nullspiels).
  final int base;

  bool get isSuit => index <= 3;
  Suit? get trumpSuit => isSuit ? Suit.values[index] : null;
}

/// Regeln und Rechnungen nach der Internationalen Skatordnung (Dreiertisch).
class Skat {
  Skat._();

  static const nullValue = 23, nullHandValue = 35, nullOuvertValue = 46, nullOuvertHandValue = 59;

  /// Alle 32 Karten: Ass, 10, König, Dame, Bube, 9, 8, 7.
  static final deck = PlayingCard.deck(ranks: [1, 7, 8, 9, 10, 11, 12, 13]);

  static bool isJack(PlayingCard c) => c.rank == 11;

  /// Stärke der Buben: Kreuz 4, Pik 3, Herz 2, Karo 1.
  static int jackPower(PlayingCard c) => 4 - c.suit.index;

  static int augen(PlayingCard c) => switch (c.rank) {
    1 => 11,
    10 => 10,
    13 => 4,
    12 => 3,
    11 => 2,
    _ => 0,
  };

  static bool isTrump(PlayingCard c, SkatKind k) {
    if (k == SkatKind.nullGame) return false;
    if (isJack(c)) return true;
    return k.isSuit && c.suit == k.trumpSuit;
  }

  /// Farbgruppe einer Karte für Bedienen und Stechen: 4 = Trumpf, sonst der Farbindex.
  static int group(PlayingCard c, SkatKind k) => isTrump(c, k) ? 4 : c.suit.index;

  /// Rangfolge innerhalb einer Gruppe, höher = stärker.
  static int power(PlayingCard c, SkatKind k) {
    if (isTrump(c, k) && isJack(c)) return 100 + jackPower(c);
    if (k == SkatKind.nullGame) {
      return switch (c.rank) {
        1 => 8,
        13 => 7,
        12 => 6,
        11 => 5,
        10 => 4,
        9 => 3,
        8 => 2,
        _ => 1,
      };
    }
    return switch (c.rank) {
      1 => 7,
      10 => 6,
      13 => 5,
      12 => 4,
      9 => 3,
      8 => 2,
      _ => 1,
    };
  }

  /// Zulässige Karten: Bedienpflicht (Trumpf oder angespielte Farbe), sonst frei.
  static List<PlayingCard> legal(List<PlayingCard> hand, List<PlayingCard> trick, SkatKind k) {
    if (trick.isEmpty) return List.of(hand);
    final led = group(trick.first, k);
    final follow = [for (final c in hand) if (group(c, k) == led) c];
    return follow.isEmpty ? List.of(hand) : follow;
  }

  /// Index (in [trick]) der stichgewinnenden Karte.
  static int trickWinner(List<PlayingCard> trick, SkatKind k) {
    final led = group(trick.first, k);
    final anyTrump = trick.any((c) => isTrump(c, k));
    var best = 0;
    for (var i = 1; i < trick.length; i++) {
      final c = trick[i], b = trick[best];
      final cg = group(c, k), bg = group(b, k);
      if (anyTrump) {
        if (cg != 4) continue;
        if (bg != 4 || power(c, k) > power(b, k)) best = i;
      } else {
        if (cg != led) continue;
        if (power(c, k) > power(b, k)) best = i;
      }
    }
    return best;
  }

  /// Spitzen: (mit?, Anzahl). Bei Null (0).
  static ({bool withTop, int count}) spitzen(Iterable<PlayingCard> cards, SkatKind k) {
    if (k == SkatKind.nullGame) return (withTop: true, count: 0);
    final have = cards.toSet();
    final order = <PlayingCard>[
      for (final s in Suit.values) PlayingCard(s, 11),
      if (k.isSuit)
        for (final r in [1, 10, 13, 12, 9, 8, 7]) PlayingCard(k.trumpSuit!, r),
    ];
    final withTop = have.contains(order.first);
    var n = 0;
    for (final c in order) {
      if (have.contains(c) == withTop) {
        n++;
      } else {
        break;
      }
    }
    return (withTop: withTop, count: n);
  }

  /// Reizwerte aufsteigend: alle Vielfachen der Grundwerte (ab 18) und die Nullwerte.
  static final bidValues = () {
    final s = <int>{23, 35, 46, 59};
    for (final b in [9, 10, 11, 12, 24]) {
      for (var m = 2; m <= 18; m++) {
        s.add(b * m);
      }
    }
    return s.toList()..sort();
  }();

  /// Nächsthöherer Reizwert nach [v] (0 = noch keiner gesagt); null, wenn es keinen gibt.
  static int? nextBid(int v) {
    for (final b in bidValues) {
      if (b > v) return b;
    }
    return null;
  }

  /// Größter Reizwert, der höchstens [v] ist (0, wenn v unter 18 liegt).
  static int bidAtMost(int v) {
    var r = 0;
    for (final b in bidValues) {
      if (b <= v) r = b;
    }
    return r;
  }

  /// Wert eines Nullspiels.
  static int nullBase(bool hand, {bool ouvert = false}) => ouvert ? (hand ? nullOuvertHandValue : nullOuvertValue) : (hand ? nullHandValue : nullValue);

  /// Kleinstes Vielfaches von [base], das mindestens [bid] ist.
  static int ceilMultiple(int bid, int base) => ((bid + base - 1) ~/ base) * base;
}

/// Abrechnung eines Einzelspiels.
class SkatResult {
  SkatResult({
    required this.kind,
    required this.hand,
    this.ouvert = false,
    this.factor = 1,
    required this.schneiderAnn,
    required this.schwarzAnn,
    required this.bid,
    required this.withTop,
    required this.spitzen,
    required this.declarerAugen,
    required this.declarerTricks,
    required this.won,
    required this.overbid,
    required this.multiplier,
    required this.value,
    required this.declarerScore,
    required this.opponentScore,
    required this.notes,
  });

  final SkatKind kind;
  final bool hand, schneiderAnn, schwarzAnn;

  /// Alleinspieler spielt mit offenen Karten.
  final bool ouvert;

  /// Kontra (2), Re (4) und Bockrunde (2) multiplizieren den Spielwert bei der Abrechnung.
  final int factor;
  final int bid;
  final bool withTop;
  final int spitzen;
  final int declarerAugen, declarerTricks;
  final bool won, overbid;
  final int multiplier;

  /// Spielwert (bei überreizten Spielen der Wert, mit dem das Spiel verloren wird).
  final int value;
  final int declarerScore;

  /// Gutschrift je Gegenspieler.
  final int opponentScore;
  final List<String> notes;

  /// Rechnet ein Spiel ab. [declarerCards] = die Karten des Alleinspielers für die Spitzen
  /// (bei aufgenommenem Skat alle zwölf, bei Hand die zehn Handkarten).
  static SkatResult evaluate({
    required SkatKind kind,
    required bool hand,
    bool ouvert = false,
    int factor = 1,
    required bool schneiderAnn,
    required bool schwarzAnn,
    required int bid,
    required Iterable<PlayingCard> declarerCards,
    required int declarerAugen,
    required int declarerTricks,
  }) {
    final notes = <String>[];
    if (kind == SkatKind.nullGame) {
      final v = Skat.nullBase(hand, ouvert: ouvert);
      final won = declarerTricks == 0 && v >= bid;
      var value = v;
      final over = v < bid;
      if (over) value = Skat.ceilMultiple(bid, 9);
      notes.add('Null${ouvert ? ' ouvert' : ''}${hand ? ' Hand' : ''} ($v)');
      if (over) notes.add('Überreizt: gereizt bis $bid');
      if (declarerTricks > 0) notes.add('Der Alleinspieler hat $declarerTricks Stich${declarerTricks == 1 ? '' : 'e'}');
      return SkatResult(
        kind: kind,
        hand: hand,
        ouvert: ouvert,
        factor: factor,
        schneiderAnn: false,
        schwarzAnn: false,
        bid: bid,
        withTop: true,
        spitzen: 0,
        declarerAugen: 0,
        declarerTricks: declarerTricks,
        won: won,
        overbid: over,
        multiplier: 1,
        value: value,
        declarerScore: won ? 50 + value * factor : -50 - 2 * value * factor,
        opponentScore: won ? 0 : 40,
        notes: notes,
      );
    }
    final sp = Skat.spitzen(declarerCards, kind);
    var won = declarerAugen >= 61;
    if (schneiderAnn && declarerAugen < 90) won = false;
    if (schwarzAnn && declarerTricks != 10) won = false;
    final schneiderWin = declarerAugen >= 90;
    final schwarzWin = declarerTricks == 10;
    final declSchneider = declarerAugen <= 30;
    final declSchwarz = declarerTricks == 0;
    var mult = sp.count + 1;
    notes.add('${sp.withTop ? 'Mit' : 'Ohne'} ${sp.count}, Spiel ${sp.count + 1}');
    if (hand) {
      mult++;
      notes.add('Hand +1');
    }
    if (won) {
      if (schneiderWin) {
        mult++;
        notes.add('Schneider +1');
      }
      if (schwarzWin) {
        mult++;
        notes.add('Schwarz +1');
      }
    } else {
      if (declSchneider) {
        mult++;
        notes.add('Alleinspieler Schneider +1');
      }
      if (declSchwarz) {
        mult++;
        notes.add('Alleinspieler Schwarz +1');
      }
    }
    if (schneiderAnn || schwarzAnn) {
      mult++;
      notes.add('Schneider angesagt +1');
    }
    if (schwarzAnn) {
      mult++;
      notes.add('Schwarz angesagt +1');
    }
    if (ouvert) {
      mult++;
      notes.add('Ouvert +1');
    }
    var value = kind.base * mult;
    var over = false;
    if (value < bid) {
      over = true;
      won = false;
      value = Skat.ceilMultiple(bid, kind.base);
      notes.add('Überreizt: gereizt bis $bid');
    }
    return SkatResult(
      kind: kind,
      hand: hand,
      ouvert: ouvert,
      factor: factor,
      schneiderAnn: schneiderAnn,
      schwarzAnn: schwarzAnn,
      bid: bid,
      withTop: sp.withTop,
      spitzen: sp.count,
      declarerAugen: declarerAugen,
      declarerTricks: declarerTricks,
      won: won,
      overbid: over,
      multiplier: mult,
      value: value,
      declarerScore: won ? 50 + value * factor : -50 - 2 * value * factor,
      opponentScore: won ? 0 : 40,
      notes: notes,
    );
  }

  Map<String, dynamic> toJson() => {
    'k': kind.index,
    'h': hand,
    'ou': ouvert,
    'f': factor,
    'sa': schneiderAnn,
    'wa': schwarzAnn,
    'b': bid,
    'wt': withTop,
    'sp': spitzen,
    'au': declarerAugen,
    'tr': declarerTricks,
    'w': won,
    'o': overbid,
    'm': multiplier,
    'v': value,
    'ds': declarerScore,
    'os': opponentScore,
    'n': notes,
  };

  static SkatResult? fromJson(Object? o) {
    try {
      final j = o as Map;
      return SkatResult(
        kind: SkatKind.values[j['k'] as int],
        hand: j['h'] as bool,
        ouvert: j['ou'] == true,
        factor: (j['f'] as int?) ?? 1,
        schneiderAnn: j['sa'] as bool,
        schwarzAnn: j['wa'] as bool,
        bid: j['b'] as int,
        withTop: j['wt'] as bool,
        spitzen: j['sp'] as int,
        declarerAugen: j['au'] as int,
        declarerTricks: j['tr'] as int,
        won: j['w'] as bool,
        overbid: j['o'] as bool,
        multiplier: j['m'] as int,
        value: j['v'] as int,
        declarerScore: j['ds'] as int,
        opponentScore: j['os'] as int,
        notes: [for (final n in (j['n'] as List)) n as String],
      );
    } on Object {
      return null;
    }
  }
}

enum SkatPhase { bidding, skatChoice, discard, announce, play, finished }

/// Ein Skatspiel am Dreiertisch. Spieler 0 ist der Mensch; die Reihenfolge geht im Uhrzeigersinn
/// (Spieler + 1 sitzt links). Geber = [dealer], Vorhand = links vom Geber, Mittelhand = danach, Hinterhand = Geber.
class SkatGame {
  SkatGame.deal(Random rnd, this.names, {required this.dealer, this.ramschEnabled = false}) {
    assert(names.length == 3);
    final cards = PlayingCard.shuffled(Skat.deck, rnd);
    hands = [cards.sublist(0, 10), cards.sublist(10, 20), cards.sublist(20, 30)];
    skat = cards.sublist(30, 32);
    _startBidding();
  }

  SkatGame._empty(this.names, this.dealer);

  final List<String> names;
  final int dealer;

  /// Wenn alle passen: Ramsch statt Einpassen.
  bool ramschEnabled = false;

  /// Kontra/Re-Fenster nach der Ansage (Vereinsregel, nicht Teil der ISkO).
  bool kontraEnabled = false;

  /// Bockrunden zählen: Kontra/Re oder Ramsch/Einpassen lösen sie aus (siehe [SkatSeries]).
  bool bockEnabled = false;

  /// Dieses Spiel ist ein Bockspiel (Spielwert verdoppelt).
  bool bock = false;

  /// Das Kontra/Re-Fenster ist offen (vor der ersten Karte).
  bool kontraOpen = false;

  /// 0 = keins, 1 = Kontra, 2 = Re.
  int kontra = 0;
  int kontraBy = -1;
  final List<int> _kontraQueue = [];
  late List<List<PlayingCard>> hands;
  late List<PlayingCard> skat;

  SkatPhase phase = SkatPhase.bidding;
  final List<String> log = [];

  // ---- Reizen
  int stage = 1;

  /// Wer gerade ein Gebot sagt, und wer antwortet (hört).
  int caller = 0, hearer = 0;

  /// Zuletzt gesagtes und gehaltenes Gebot (0 = noch keins).
  int bid = 0;

  /// Das Gebot von [caller] wartet auf die Antwort von [hearer].
  bool awaitingHear = false;

  /// Alle haben gepasst und der Vorhand entscheidet: spielen (18) oder einpassen.
  bool forced = false;

  /// Alle haben gepasst, kein Spiel (eingepasst).
  bool passedOut = false;

  int get forehand => (dealer + 1) % 3;
  int get middlehand => (dealer + 2) % 3;
  int get rearhand => dealer;

  // ---- Spiel
  int declarer = -1;
  bool hand = false;
  bool ouvert = false;

  /// Ramsch läuft (kein Alleinspieler, [declarer] ist -1).
  bool ramsch = false;
  final List<int> ramschScores = [0, 0, 0];
  final List<int> ramschAugen = [0, 0, 0];

  /// Bekannte Fehlfarben: Spieler * 10 + Gruppe (siehe [Skat.group]).
  final Set<int> voids = {};

  /// Alle Karten des Spiels in Reihenfolge: [Spieler, Farbe, Rang].
  final List<List<int>> moves = [];

  /// Stand unmittelbar vor der ersten Karte (für den Trainer).
  Map<String, dynamic>? playStart;
  bool tookSkat = false;
  List<PlayingCard> discarded = [];
  SkatKind? kind;
  bool schneiderAnn = false, schwarzAnn = false;

  /// Karten des Alleinspielers für die Spitzen.
  List<PlayingCard> spitzenCards = [];

  List<PlayingCard> trick = [];
  List<int> trickPlayers = [];
  int leader = 0;
  int current = 0;
  List<PlayingCard> lastTrick = [];
  List<int> lastTrickPlayers = [];
  int lastTrickWinner = -1;
  final List<int> tricksWon = [0, 0, 0];
  final List<int> augenWon = [0, 0, 0];
  final Set<PlayingCard> played = {};
  int trickCount = 0;
  SkatResult? result;

  void _startBidding() {
    phase = SkatPhase.bidding;
    stage = 1;
    caller = middlehand;
    hearer = forehand;
    bid = 0;
    awaitingHear = false;
    forced = false;
    passedOut = false;
  }

  /// Wer als Nächster handeln muss.
  int get actor {
    switch (phase) {
      case SkatPhase.bidding:
        if (forced) return forehand;
        return awaitingHear ? hearer : caller;
      case SkatPhase.skatChoice || SkatPhase.discard || SkatPhase.announce:
        return declarer;
      case SkatPhase.play:
        return kontraOpen && _kontraQueue.isNotEmpty ? _kontraQueue.first : current;
      case SkatPhase.finished:
        return declarer;
    }
  }

  /// Nächster Wert, den [caller] sagen müsste.
  int? get nextCall => Skat.nextBid(bid);

  void _say(String t) => log.add(t);

  /// [caller] sagt das nächste Gebot.
  void call() {
    assert(phase == SkatPhase.bidding && !awaitingHear && !forced);
    final v = nextCall;
    if (v == null) {
      passCall();
      return;
    }
    bid = v;
    awaitingHear = true;
    _say('${names[caller]}: $v');
  }

  /// [caller] passt.
  void passCall() {
    assert(phase == SkatPhase.bidding && !awaitingHear && !forced);
    _say('${names[caller]}: weg');
    _stageWon(hearer);
  }

  /// [hearer] hält das Gebot.
  void hold() {
    assert(phase == SkatPhase.bidding && awaitingHear);
    awaitingHear = false;
    _say('${names[hearer]}: ja');
  }

  /// [hearer] passt: der Rufende gewinnt die Runde.
  void passHear() {
    assert(phase == SkatPhase.bidding && awaitingHear);
    awaitingHear = false;
    _say('${names[hearer]}: weg');
    _stageWon(caller);
  }

  void _stageWon(int winner) {
    if (stage == 1) {
      stage = 2;
      caller = rearhand;
      hearer = winner;
      awaitingHear = false;
      return;
    }
    if (bid == 0) {
      // Niemand hat gereizt: Vorhand wurde nie gefragt und darf jetzt mit 18 spielen. Sonst wird eingepasst
      // oder (bei eingeschaltetem Ramsch) Ramsch gespielt.
      forced = true;
      return;
    }
    _setDeclarer(winner);
  }

  /// Vorhand spielt nach dem Rundum-Passen mit 18.
  void forcedPlay() {
    assert(forced);
    forced = false;
    bid = 18;
    _say('${names[forehand]} spielt mit 18');
    _setDeclarer(forehand);
  }

  /// Alle passen: das Spiel wird eingepasst (zählt, 0 Punkte).
  void forcedPass() {
    assert(forced);
    forced = false;
    if (ramschEnabled) {
      _startRamsch();
      return;
    }
    passedOut = true;
    _say('Eingepasst');
    phase = SkatPhase.finished;
  }

  void _startRamsch() {
    ramsch = true;
    kind = SkatKind.grand;
    declarer = -1;
    phase = SkatPhase.play;
    leader = forehand;
    current = forehand;
    trick = [];
    trickPlayers = [];
    _say('Alle haben gepasst: Ramsch');
    playStart = toJson(light: true);
  }

  void _setDeclarer(int d) {
    declarer = d;
    phase = SkatPhase.skatChoice;
    _say('${names[d]} spielt, Reizwert $bid');
  }

  /// Alleinspieler nimmt den Skat auf.
  void takeSkat() {
    assert(phase == SkatPhase.skatChoice);
    tookSkat = true;
    spitzenCards = [...hands[declarer], ...skat];
    hands[declarer].addAll(skat);
    phase = SkatPhase.discard;
  }

  /// Alleinspieler spielt aus der Hand (ohne Skat).
  void playHand() {
    assert(phase == SkatPhase.skatChoice);
    hand = true;
    spitzenCards = List.of(hands[declarer]);
    phase = SkatPhase.announce;
  }

  /// Zwei Karten drücken.
  bool discard(List<PlayingCard> two) {
    if (phase != SkatPhase.discard || two.length != 2 || two[0] == two[1]) return false;
    final h = hands[declarer];
    if (!two.every(h.contains)) return false;
    for (final c in two) {
      h.remove(c);
    }
    discarded = List.of(two);
    phase = SkatPhase.announce;
    return true;
  }

  /// Ob [k] bei diesem Stand als Ansage erlaubt ist (Null nur, wenn der Nullwert den Reizwert deckt).
  bool canAnnounce(SkatKind k, {bool ouvert = false}) {
    if (phase != SkatPhase.announce) return false;
    if (k == SkatKind.nullGame) return Skat.nullBase(hand, ouvert: ouvert) >= bid;
    if (ouvert && !hand) return false;
    return true;
  }

  /// Spielansage. Schneider und Schwarz sagt man nur bei Hand an (Schwarz schließt Schneider ein).
  bool announce(SkatKind k, {bool schneider = false, bool schwarz = false, bool ouvert = false}) {
    if (!canAnnounce(k, ouvert: ouvert)) return false;
    if ((schneider || schwarz) && (!hand || k == SkatKind.nullGame)) return false;
    kind = k;
    this.ouvert = ouvert;
    // Ouvert (Farbe, Grand) zählt als Schwarz angesagt.
    schwarzAnn = (schwarz || ouvert) && k != SkatKind.nullGame;
    schneiderAnn = (schneider || schwarz || ouvert) && k != SkatKind.nullGame;
    _say('${names[declarer]} spielt ${k.label}${ouvert ? ' ouvert' : ''}${hand ? ' Hand' : ''}${schwarzAnn && !ouvert ? ', Schwarz angesagt' : schneiderAnn && !ouvert ? ', Schneider angesagt' : ''}');
    phase = SkatPhase.play;
    leader = forehand;
    current = forehand;
    trick = [];
    trickPlayers = [];
    if (kontraEnabled) {
      kontra = 0;
      kontraBy = -1;
      kontraOpen = true;
      _kontraQueue
        ..clear()
        ..add((declarer + 1) % 3)
        ..add((declarer + 2) % 3);
    } else {
      playStart = toJson(light: true);
    }
    return true;
  }

  // ---- Kontra und Re

  /// Wer gerade Kontra oder Re sagen darf (null: Fenster zu).
  int? get kontraActor => kontraOpen && _kontraQueue.isNotEmpty ? _kontraQueue.first : null;

  /// Der Alleinspieler darf auf ein Kontra mit Re antworten.
  bool get declarerMayRe => kontraOpen && kontra == 1 && _kontraQueue.isNotEmpty && _kontraQueue.first == declarer;

  /// Faktor aus Kontra (2), Re (4) und Bockspiel (2).
  int get factor => (kontra == 0 ? 1 : (kontra == 1 ? 2 : 4)) * (bock ? 2 : 1);

  /// Der Gegenspieler am Zug sagt Kontra. Danach darf der Alleinspieler Re sagen.
  void sayKontra() {
    final p = kontraActor;
    if (p == null || kontra != 0 || p == declarer) return;
    kontra = 1;
    kontraBy = p;
    _say('${names[p]}: Kontra!');
    _kontraQueue
      ..clear()
      ..add(declarer);
  }

  /// Der Alleinspieler antwortet auf Kontra mit Re.
  void sayRe() {
    if (!declarerMayRe) return;
    kontra = 2;
    _say('${names[declarer]}: Re!');
    closeKontra();
  }

  /// Wer am Zug ist, sagt nichts.
  void kontraDecline() {
    if (_kontraQueue.isEmpty) return;
    _kontraQueue.removeAt(0);
    if (_kontraQueue.isEmpty) closeKontra();
  }

  /// Fenster schließen; ab hier gilt der Stand als Beginn des Kartenspiels (Trainer).
  void closeKontra() {
    kontraOpen = false;
    _kontraQueue.clear();
    playStart = toJson(light: true);
  }

  List<PlayingCard> legalCards(int p) => Skat.legal(hands[p], trick, kind!);

  /// Spielt [card] für Spieler [p]. false, wenn nicht erlaubt.
  bool play(int p, PlayingCard card) {
    if (phase != SkatPhase.play || p != current || kontraOpen) return false;
    if (!legalCards(p).contains(card)) return false;
    if (trick.isNotEmpty && Skat.group(card, kind!) != Skat.group(trick.first, kind!)) {
      voids.add(p * 10 + Skat.group(trick.first, kind!));
    }
    moves.add([p, card.suit.index, card.rank]);
    hands[p].remove(card);
    trick.add(card);
    trickPlayers.add(p);
    played.add(card);
    if (trick.length < 3) {
      current = (current + 1) % 3;
      return true;
    }
    final wi = Skat.trickWinner(trick, kind!);
    final w = trickPlayers[wi];
    tricksWon[w]++;
    augenWon[w] += trick.fold<int>(0, (a, c) => a + Skat.augen(c));
    lastTrick = List.of(trick);
    lastTrickPlayers = List.of(trickPlayers);
    lastTrickWinner = w;
    trick = [];
    trickPlayers = [];
    trickCount++;
    leader = w;
    current = w;
    if (trickCount == 10) _finish();
    return true;
  }

  void _finishRamsch() {
    phase = SkatPhase.finished;
    for (var i = 0; i < 3; i++) {
      ramschAugen[i] = augenWon[i];
    }
    // Der Skat zählt für den Gewinner des letzten Stichs.
    ramschAugen[lastTrickWinner] += skat.fold<int>(0, (a, c) => a + Skat.augen(c));
    final through = tricksWon.indexWhere((t) => t == 10);
    final f = bock ? 2 : 1;
    if (through >= 0) {
      ramschScores[through] = 120 * f;
      _say('Durchmarsch: ${names[through]} +${120 * f}');
      return;
    }
    final most = ramschAugen.reduce(max);
    for (var i = 0; i < 3; i++) {
      if (ramschAugen[i] == most) ramschScores[i] = -most * f;
    }
    _say('Ramsch beendet');
  }

  void _finish() {
    if (ramsch) {
      _finishRamsch();
      return;
    }
    phase = SkatPhase.finished;
    final k = kind!;
    final skatAugen = (tookSkat ? discarded : skat).fold<int>(0, (a, c) => a + Skat.augen(c));
    result = SkatResult.evaluate(
      kind: k,
      hand: hand,
      ouvert: ouvert,
      factor: factor,
      schneiderAnn: schneiderAnn,
      schwarzAnn: schwarzAnn,
      bid: bid,
      declarerCards: spitzenCards,
      declarerAugen: augenWon[declarer] + skatAugen,
      declarerTricks: tricksWon[declarer],
    );
    if (kontra > 0) result!.notes.add(kontra == 1 ? 'Kontra von ${names[kontraBy]}: Spielwert ×2' : 'Kontra und Re: Spielwert ×4');
    if (bock) result!.notes.add('Bockspiel: Spielwert ×2');
    _say('Spiel beendet');
  }

  bool get over => phase == SkatPhase.finished;

  /// Schnelle Kopie (ohne Verlauf), z. B. für Probespiele der KI.
  SkatGame copy() => SkatGame.fromJson(toJson(light: true), check: false)!;

  /// Punkte dieses Spiels je Spieler (Wertungspunkte der Serie).
  List<int> scores() {
    if (ramsch) return List.of(ramschScores);
    final s = [0, 0, 0];
    final r = result;
    if (r == null || declarer < 0) return s;
    for (var i = 0; i < 3; i++) {
      s[i] = i == declarer ? r.declarerScore : r.opponentScore;
    }
    return s;
  }

  // ------------------------------------------------------------- Speichern

  /// [light]: ohne Spielverlauf und Trainer-Stand (für schnelle Kopien).
  Map<String, dynamic> toJson({bool light = false}) {
    List<List<int>> cards(Iterable<PlayingCard> l) => [for (final c in l) [c.suit.index, c.rank]];
    return {
      if (!light) 'mv': [for (final m in moves) List.of(m)],
      if (!light && playStart != null) 'ps': playStart,
      'n': List.of(names),
      'd': dealer,
      'h': [for (final h in hands) cards(h)],
      's': cards(skat),
      'ph': phase.index,
      'log': List.of(log),
      'st': stage,
      'ca': caller,
      'he': hearer,
      'b': bid,
      'ah': awaitingHear,
      'fo': forced,
      'po': passedOut,
      'de': declarer,
      'ha': hand,
      'ou': ouvert,
      'ke': kontraEnabled,
      'be': bockEnabled,
      'bo': bock,
      'ko': kontra,
      'kb': kontraBy,
      'kq': List.of(_kontraQueue),
      'kopen': kontraOpen,
      'ra': ramsch,
      're': ramschEnabled,
      'rs': List.of(ramschScores),
      'rg': List.of(ramschAugen),
      'vd': voids.toList(),
      'ts': tookSkat,
      'di': cards(discarded),
      'ki': kind?.index,
      'sa': schneiderAnn,
      'wa': schwarzAnn,
      'sc': cards(spitzenCards),
      'tr': cards(trick),
      'tp': List.of(trickPlayers),
      'le': leader,
      'cu': current,
      'lt': cards(lastTrick),
      'ltp': List.of(lastTrickPlayers),
      'ltw': lastTrickWinner,
      'tw': List.of(tricksWon),
      'aw': List.of(augenWon),
      'pl': cards(played),
      'tc': trickCount,
      if (result != null) 'r': result!.toJson(),
    };
  }

  static SkatGame? fromJson(Map<String, dynamic> j, {bool check = true}) {
    try {
      PlayingCard card(Object? e) => PlayingCard(Suit.values[(e as List)[0] as int], e[1] as int);
      List<PlayingCard> cards(Object? o) => [for (final e in (o as List)) card(e)];
      List<int> ints(Object? o) => [for (final e in (o as List)) e as int];
      final names = [for (final n in (j['n'] as List)) n as String];
      if (names.length != 3) return null;
      final g = SkatGame._empty(names, (j['d'] as int).clamp(0, 2));
      g.hands = [for (final h in (j['h'] as List)) cards(h)];
      if (g.hands.length != 3) return null;
      g.skat = cards(j['s']);
      g.phase = SkatPhase.values[j['ph'] as int];
      g.log.addAll([for (final x in (j['log'] as List)) x as String]);
      g.stage = j['st'] as int;
      g.caller = j['ca'] as int;
      g.hearer = j['he'] as int;
      g.bid = j['b'] as int;
      g.awaitingHear = j['ah'] as bool;
      g.forced = j['fo'] as bool;
      g.passedOut = j['po'] as bool;
      g.declarer = j['de'] as int;
      g.hand = j['ha'] as bool;
      g.ouvert = j['ou'] == true;
      g.kontraEnabled = j['ke'] == true;
      g.bockEnabled = j['be'] == true;
      g.bock = j['bo'] == true;
      g.kontra = (j['ko'] as int?) ?? 0;
      g.kontraBy = (j['kb'] as int?) ?? -1;
      g.kontraOpen = j['kopen'] == true;
      if (j['kq'] is List) g._kontraQueue.addAll(ints(j['kq']));
      g.ramsch = j['ra'] == true;
      g.ramschEnabled = j['re'] == true;
      if (j['rs'] is List) g.ramschScores.setAll(0, ints(j['rs']));
      if (j['rg'] is List) g.ramschAugen.setAll(0, ints(j['rg']));
      if (j['vd'] is List) g.voids.addAll(ints(j['vd']));
      g.tookSkat = j['ts'] as bool;
      g.discarded = cards(j['di']);
      final ki = j['ki'] as int?;
      g.kind = ki == null ? null : SkatKind.values[ki];
      g.schneiderAnn = j['sa'] as bool;
      g.schwarzAnn = j['wa'] as bool;
      g.spitzenCards = cards(j['sc']);
      g.trick = cards(j['tr']);
      g.trickPlayers = ints(j['tp']);
      g.leader = j['le'] as int;
      g.current = j['cu'] as int;
      g.lastTrick = cards(j['lt']);
      g.lastTrickPlayers = ints(j['ltp']);
      g.lastTrickWinner = j['ltw'] as int;
      if (j['mv'] is List) {
        for (final m in (j['mv'] as List)) {
          g.moves.add(ints(m));
        }
      }
      if (j['ps'] is Map) g.playStart = Map<String, dynamic>.from(j['ps'] as Map);
      g.tricksWon.setAll(0, ints(j['tw']));
      g.augenWon.setAll(0, ints(j['aw']));
      g.played.addAll(cards(j['pl']));
      g.trickCount = j['tc'] as int;
      if (j['r'] != null) g.result = SkatResult.fromJson(j['r']);
      // Plausibilität: alle 32 Karten genau einmal (Hand, Skat, Gedrückte, Stich, Gespielte).
      final all = <PlayingCard>[
        for (final h in g.hands) ...h,
        ...g.skat.where((c) => !g.tookSkat),
        ...g.discarded,
        ...g.played,
      ];
      // Aufgenommene Skatkarten stecken in der Hand oder den Gedrückten; die gespielten Karten
      // des laufenden Stichs stehen schon in played.
      if (check && (all.length != 32 || all.toSet().length != 32)) return null;
      if (check && g.phase == SkatPhase.finished && !g.passedOut && !g.ramsch && g.result == null) return null;
      return g;
    } on Object {
      return null;
    }
  }
}

/// Eine abgeschlossene Zeile der Spielliste.
class SkatLine {
  SkatLine({required this.declarer, required this.kindIndex, required this.value, required this.won, required this.points, this.passedOut = false, this.ramsch = false});

  /// Alleinspieler (-1 bei eingepasst).
  final int declarer;
  final int kindIndex;
  final int value;
  final bool won;
  final List<int> points;
  final bool passedOut;
  final bool ramsch;

  SkatKind? get kind => kindIndex < 0 || kindIndex >= SkatKind.values.length ? null : SkatKind.values[kindIndex];

  Map<String, dynamic> toJson() => {'d': declarer, 'k': kindIndex, 'v': value, 'w': won, 'p': points, if (passedOut) 'x': true, if (ramsch) 'rm': true};

  static SkatLine? fromJson(Object? o) {
    try {
      final j = o as Map;
      return SkatLine(
        declarer: j['d'] as int,
        kindIndex: j['k'] as int,
        value: j['v'] as int,
        won: j['w'] as bool,
        points: [for (final e in (j['p'] as List)) e as int],
        passedOut: j['x'] == true,
        ramsch: j['rm'] == true,
      );
    } on Object {
      return null;
    }
  }
}

/// Serie (Spielliste) über mehrere Spiele am Tisch.
class SkatSeries {
  SkatSeries({List<int>? points, this.dealer = 0}) : points = points ?? [0, 0, 0];

  final List<int> points;
  final List<SkatLine> lines = [];
  int dealer;

  /// Noch offene Bockspiele (Spielwert verdoppelt).
  int bockLeft = 0;

  int get games => lines.length;

  /// Löst das Spiel Bockspiele aus? Kontra/Re, Ramsch oder Einpassen (nur wenn Bock eingeschaltet war).
  static bool triggersBock(SkatGame g) => g.bockEnabled && (g.kontra > 0 || g.ramsch || g.passedOut);

  /// Trägt ein beendetes Spiel ein und lässt den Nächsten geben.
  void add(SkatGame g) {
    final s = g.scores();
    for (var i = 0; i < 3; i++) {
      points[i] += s[i];
    }
    final r = g.result;
    lines.add(
      SkatLine(
        declarer: g.passedOut || g.ramsch ? -1 : g.declarer,
        kindIndex: g.ramsch ? 6 : (g.kind?.index ?? -1),
        value: r?.value ?? 0,
        won: r?.won ?? false,
        points: s,
        passedOut: g.passedOut,
        ramsch: g.ramsch,
      ),
    );
    dealer = (g.dealer + 1) % 3;
    if (g.bock && bockLeft > 0) bockLeft--;
    // Drei Bockspiele = eine Runde am Dreiertisch.
    if (triggersBock(g)) bockLeft += 3;
  }

  Map<String, dynamic> toJson() => {'p': points, 'd': dealer, 'l': [for (final l in lines) l.toJson()], if (bockLeft > 0) 'bk': bockLeft};

  static SkatSeries fromJson(Object? o) {
    final s = SkatSeries();
    try {
      final j = o as Map;
      final p = [for (final e in (j['p'] as List)) e as int];
      if (p.length == 3) {
        s.points.setAll(0, p);
      }
      s.dealer = ((j['d'] as int?) ?? 0).clamp(0, 2);
      s.bockLeft = ((j['bk'] as int?) ?? 0).clamp(0, 99);
      for (final e in (j['l'] as List)) {
        final l = SkatLine.fromJson(e);
        if (l != null) s.lines.add(l);
      }
    } on Object {
      // leere Serie
    }
    return s;
  }
}
