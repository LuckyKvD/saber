import 'dart:math';

enum Suit {
  clubs('♣', false),
  spades('♠', false),
  hearts('♥', true),
  diamonds('♦', true);

  const Suit(this.symbol, this.red);
  final String symbol;
  final bool red;
}

/// Eine Spielkarte; [rank] 1 = Ass, 11 = Bube, 12 = Dame, 13 = König.
class PlayingCard {
  const PlayingCard(this.suit, this.rank);

  final Suit suit;
  final int rank;

  bool get red => suit.red;

  String get rankLabel => switch (rank) {
    1 => 'A',
    11 => 'B',
    12 => 'D',
    13 => 'K',
    _ => '$rank',
  };

  @override
  String toString() => '${suit.symbol}$rankLabel';

  @override
  bool operator ==(Object other) => other is PlayingCard && other.suit == suit && other.rank == rank;

  @override
  int get hashCode => Object.hash(suit, rank);

  /// Vollständiges Blatt mit den Rängen [ranks] (Standard 1 bis 13).
  static List<PlayingCard> deck({Iterable<int>? ranks}) => [
    for (final s in Suit.values)
      for (final r in ranks ?? List.generate(13, (i) => i + 1)) PlayingCard(s, r),
  ];

  static List<PlayingCard> shuffled(List<PlayingCard> cards, Random rnd) => List.of(cards)..shuffle(rnd);
}
