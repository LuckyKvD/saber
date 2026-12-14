import 'package:flutter/painting.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/games/cards.dart';

/// Lage der Symbole (x, y jeweils 0 bis 1 im Innenfeld) für die Zahlenkarten 2 bis 10.
const Map<int, List<(double, double)>> _pips = {
  2: [(0.5, 0), (0.5, 1)],
  3: [(0.5, 0), (0.5, 0.5), (0.5, 1)],
  4: [(0, 0), (1, 0), (0, 1), (1, 1)],
  5: [(0, 0), (1, 0), (0.5, 0.5), (0, 1), (1, 1)],
  6: [(0, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (1, 1)],
  7: [(0, 0), (1, 0), (0.5, 0.25), (0, 0.5), (1, 0.5), (0, 1), (1, 1)],
  8: [(0, 0), (1, 0), (0.5, 0.25), (0, 0.5), (1, 0.5), (0.5, 0.75), (0, 1), (1, 1)],
  9: [(0, 0), (1, 0), (0, 0.333), (1, 0.333), (0.5, 0.5), (0, 0.667), (1, 0.667), (0, 1), (1, 1)],
  10: [(0, 0), (1, 0), (0.5, 0.167), (0, 0.333), (1, 0.333), (0, 0.667), (1, 0.667), (0.5, 0.833), (0, 1), (1, 1)],
};

/// Vorderseite einer Spielkarte: Eckzeichen, Symbole wie auf echten Karten, Bildkarten mit Wappenfeld.
class CardFace extends StatelessWidget {
  const CardFace(this.card, {super.key, required this.width, this.selected = false, this.hinted = false});

  final PlayingCard card;
  final double width;
  final bool selected;
  final bool hinted;

  static const _gold = Color(0xFFC9A227);

  IconData get _courtIcon => switch (card.rank) {
    11 => Icons.shield,
    12 => Icons.local_florist,
    _ => Icons.castle,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.cardStyle, CardImages.instance]),
      builder: (context, _) {
        if (stows.cardStyle.value == 1) {
          final img = CardImages.instance.face(card, width: (width * 2.5).round().clamp(64, 300).toInt());
          if (img != null) return _imageFace(img);
        }
        return _drawn(context);
      },
    );
  }

  /// Bildkarte aus dem eingelesenen Satz (Ecken sind im Bild schon abgerundet).
  Widget _imageFace(ImageProvider img) {
    return Container(
      width: width,
      height: width * 1.4,
      foregroundDecoration: selected || hinted
          ? BoxDecoration(borderRadius: BorderRadius.circular(width * 0.075), border: Border.all(color: selected ? Colors.amber : Colors.lightBlueAccent, width: 3))
          : null,
      child: Image(image: img, width: width, height: width * 1.4, fit: BoxFit.fill, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox()),
    );
  }

  Widget _drawn(BuildContext context) {
    final color = card.red ? const Color(0xFFB71C1C) : const Color(0xFF1A1A2E);
    final h = width * 1.4;
    final idx = width * 0.24;
    final sym = card.suit.symbol;
    final border = selected
        ? Border.all(color: Colors.amber, width: 3)
        : hinted
        ? Border.all(color: Colors.lightBlueAccent, width: 3)
        : Border.all(color: Colors.black38, width: 1);
    // Innenfeld für die Symbole (ohne Eckzeichen an den Rändern).
    final innerL = width * 0.24, innerR = width * 0.24, innerT = h * 0.1, innerB = h * 0.1;
    final iw = width - innerL - innerR, ih = h - innerT - innerB;
    final pipSize = width * 0.24;

    Widget corner() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(card.rankLabel, style: TextStyle(color: color, fontSize: idx, height: 1.0, fontWeight: FontWeight.bold)),
        Text(sym, style: TextStyle(color: color, fontSize: idx * 0.9, height: 1.0)),
      ],
    );

    Widget center;
    if (card.rank == 1) {
      center = Center(child: Text(sym, style: TextStyle(color: color, fontSize: width * 0.7, height: 1.0)));
    } else if (card.rank >= 11) {
      center = Container(
        margin: EdgeInsets.symmetric(vertical: ih * 0.04),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.06),
          border: Border.all(color: _gold, width: 1.5),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.12), _gold.withValues(alpha: 0.22)]),
        ),
        child: Stack(
          children: [
            Center(child: Icon(_courtIcon, color: color, size: width * 0.42)),
            Positioned(top: 2, left: 3, child: Text(sym, style: TextStyle(color: color, fontSize: pipSize * 0.8, height: 1.0))),
            Positioned(bottom: 2, right: 3, child: Transform.rotate(angle: 3.14159, child: Text(sym, style: TextStyle(color: color, fontSize: pipSize * 0.8, height: 1.0)))),
          ],
        ),
      );
    } else {
      final pips = _pips[card.rank]!;
      center = Stack(
        children: [
          for (final (x, y) in pips)
            Positioned(
              left: x * (iw - pipSize),
              top: y * (ih - pipSize * 1.1),
              width: pipSize,
              height: pipSize * 1.1,
              child: Transform.rotate(
                angle: y > 0.5 ? 3.14159 : 0,
                child: FittedBox(child: Text(sym, style: TextStyle(color: color, height: 1.0))),
              ),
            ),
        ],
      );
    }

    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFFFF), Color(0xFFF3EBD8)]),
        borderRadius: BorderRadius.circular(width * 0.1),
        border: border,
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Stack(
        children: [
          Positioned(top: h * 0.04, left: width * 0.06, child: corner()),
          Positioned(bottom: h * 0.04, right: width * 0.06, child: Transform.rotate(angle: 3.14159, child: corner())),
          Positioned(left: innerL, right: innerR, top: innerT, bottom: innerB, child: center),
        ],
      ),
    );
  }
}

/// Rückseite: Bild aus der Bildersammlung (rund) auf dunklem Grund, sonst ein schlichtes Muster.
class CardBack extends StatelessWidget {
  const CardBack({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ImageLibrary.instance, stows.cardBackImage, stows.cardStyle, stows.cardBackSuit, CardImages.instance]),
      builder: (context, _) {
        // Bildkarten bringen eigene Rückseiten mit; ein gewähltes Bild aus der Bildersammlung hat aber Vorrang.
        if (stows.cardStyle.value == 1 && stows.cardBackImage.value == 0) {
          final back = CardImages.instance.back(stows.cardBackSuit.value, width: (width * 2.5).round().clamp(64, 300).toInt());
          if (back != null) return SizedBox(width: width, height: width * 1.4, child: Image(image: back, fit: BoxFit.fill, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox()));
        }
        final img = ImageLibrary.instance.provider(stows.cardBackImage.value, width: 256);
        return Container(
          width: width,
          height: width * 1.4,
          padding: EdgeInsets.all(width * 0.08),
          decoration: BoxDecoration(
            color: const Color(0xFF14213D),
            borderRadius: BorderRadius.circular(width * 0.1),
            border: Border.all(color: const Color(0xFFC9A227), width: 1.5),
          ),
          child: img == null
              ? DecoratedBox(
                  decoration: BoxDecoration(border: Border.all(color: const Color(0xFFC9A227), width: 1), borderRadius: BorderRadius.circular(width * 0.06)),
                  child: Center(child: Icon(Icons.auto_awesome, color: const Color(0xFFC9A227), size: width * 0.4)),
                )
              : Center(child: ClipOval(child: Image(image: img, width: width * 0.84, height: width * 0.84, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()))),
        );
      },
    );
  }
}

/// Leerer Platz (Ablage, Stapel, leere Spalte).
class CardSlot extends StatelessWidget {
  const CardSlot({super.key, required this.width, this.label, this.selected = false});

  final double width;
  final String? label;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 1.4,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(width * 0.1),
      border: Border.all(color: selected ? Colors.amber : Colors.white38, width: selected ? 3 : 1.5),
    ),
    child: label == null ? null : Text(label!, style: TextStyle(color: Colors.white54, fontSize: width * 0.4)),
  );
}
