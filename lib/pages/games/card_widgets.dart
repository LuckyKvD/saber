import 'package:material_ui/material_ui.dart';
import 'package:saber/data/custom_images.dart';
import 'package:saber/data/games/cards.dart';

/// Vorderseite einer Spielkarte.
class CardFace extends StatelessWidget {
  const CardFace(this.card, {super.key, required this.width, this.selected = false});

  final PlayingCard card;
  final double width;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = card.red ? const Color(0xFFC62828) : const Color(0xFF212121);
    final fs = width * 0.26;
    return Container(
      width: width,
      height: width * 1.4,
      padding: EdgeInsets.all(width * 0.06),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(width * 0.1),
        border: Border.all(color: selected ? Colors.amber : Colors.black26, width: selected ? 3 : 1),
      ),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Text('${card.rankLabel}\n${card.suit.symbol}', style: TextStyle(color: color, fontSize: fs, height: 1.0, fontWeight: FontWeight.bold)),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(card.suit.symbol, style: TextStyle(color: color, fontSize: fs * 1.6, height: 1.0)),
          ),
        ],
      ),
    );
  }
}

/// Rückseite: eigenes Bild (rund) auf dunklem Grund, sonst ein schlichtes Muster.
class CardBack extends StatelessWidget {
  const CardBack({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    final img = CustomImages.instance.provider(ImageSlot.cardBack, width: 256);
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
