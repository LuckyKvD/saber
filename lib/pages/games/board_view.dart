import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/games/figure_image.dart';

/// Brett mit 8 × 8 Feldern für Schach und Dame: Felder antippen oder Figuren mit dem Finger ziehen.
/// Feldnummer = Reihe * 8 + Linie, a1 = 0; [flipped] dreht das Brett (Schwarz unten).
class BoardView extends StatelessWidget {
  const BoardView({
    super.key,
    required this.pieceAt,
    required this.canDrag,
    required this.onTap,
    required this.onPick,
    required this.onMove,
    this.marks = const {},
    this.dots = const {},
    this.flipped = false,
    this.light = const Color(0xFFEEDDB8),
    this.dark = const Color(0xFF8B5A2B),
    this.skin = false,
  });

  /// Figur auf dem Feld (null = leer); [cell] ist die Feldgröße.
  final Widget? Function(int sq, double cell) pieceAt;
  final bool Function(int sq) canDrag;
  final void Function(int sq) onTap;

  /// Ziehen beginnt auf diesem Feld (Auswahl, kein Umschalten).
  final void Function(int sq) onPick;
  final void Function(int from, int to) onMove;

  /// Feldfarben als halbtransparente Markierung.
  final Map<int, Color> marks;

  /// Felder mit Punkt (mögliche Ziele).
  final Set<int> dots;
  final bool flipped;
  final Color light;
  final Color dark;

  /// Bildbrett liegt dahinter: Felder bleiben durchsichtig (Markierungen und Figuren bleiben).
  final bool skin;


  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : 320.0;
        final cell = side / 8;
        return SizedBox(
          width: side,
          height: side,
          child: Column(
            children: [
              for (var row = 0; row < 8; row++)
                Expanded(
                  child: Row(
                    children: [
                      for (var col = 0; col < 8; col++)
                        Expanded(child: _square(context, flipped ? row : 7 - row, flipped ? 7 - col : col, cell)),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _square(BuildContext context, int rank, int file, double cell) {
    final sq = rank * 8 + file;
    final isDark = (rank + file).isEven;
    final piece = pieceAt(sq, cell);
    final Widget inner = Stack(
      fit: StackFit.expand,
      children: [
        if (!skin) ColoredBox(color: isDark ? dark : light),
        if (marks[sq] != null) ColoredBox(color: marks[sq]!),
        if (dots.contains(sq))
          Center(
            child: Container(
              key: Key('dot-$sq'),
              width: cell * (piece == null ? 0.3 : 0.8),
              height: cell * (piece == null ? 0.3 : 0.8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: piece == null ? Colors.black38 : null,
                border: piece == null ? null : Border.all(color: Colors.black38, width: 4),
              ),
            ),
          ),
        if (piece != null)
          Center(
            child: canDrag(sq)
                ? Draggable<int>(
                    data: sq,
                    maxSimultaneousDrags: 1,
                    onDragStarted: () => onPick(sq),
                    feedback: Transform.translate(
                      offset: Offset(-cell * 0.1, -cell * 0.6),
                      child: Material(type: MaterialType.transparency, child: SizedBox(width: cell * 1.2, height: cell * 1.2, child: pieceAt(sq, cell * 1.2))),
                    ),
                    childWhenDragging: Opacity(opacity: 0.25, child: piece),
                    child: piece,
                  )
                : piece,
          ),
      ],
    );
    final Widget content = DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != sq,
      onAcceptWithDetails: (d) => onMove(d.data, sq),
      builder: (context, _, _) => inner,
    );
    return GestureDetector(key: Key('sq-$sq'), behavior: HitTestBehavior.opaque, onTap: () => onTap(sq), child: content);
  }
}

/// Rahmen mit Bildbrett (2048 px, Rand 128 px, Felder 8 x 224 px): das Spielfeld sitzt in der Mitte,
/// der Rahmen liegt außen herum. Ohne Bildbrett wird [child] unverändert gezeigt.
class BoardFrame extends StatelessWidget {
  const BoardFrame({super.key, required this.skinName, required this.child});

  final String skinName;
  final Widget child;

  static const double inset = 128 / 2048;

  @override
  Widget build(BuildContext context) {
    if (!BoardSkin.usable(skinName)) return child;
    return LayoutBuilder(
      builder: (context, box) {
        final side = box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : 320.0;
        return SizedBox(
          width: side,
          height: side,
          child: Stack(
            children: [
              Positioned.fill(child: BoardSkin(name: skinName)),
              Positioned.fill(
                child: Padding(padding: EdgeInsets.all(side * inset), child: child),
              ),
            ],
          ),
        );
      },
    );
  }
}
