import 'package:material_ui/material_ui.dart';

/// Gibt ein Objekt in Klötzchen frei, die nach und nach erscheinen.
class PixelClipper extends CustomClipper<Path> {
  const PixelClipper(this.t, {this.cell = 12});
  final double t;

  /// Kantenlänge eines Klötzchens.
  final double cell;

  /// Feste, scheinbar zufällige Reihenfolge (0 bis 999) je Klötzchen.
  static int order(int x, int y) => ((x * 73856093) ^ (y * 19349663)).abs() % 1000;

  @override
  Path getClip(Size size) {
    final path = Path();
    if (t >= 1) return path..addRect(Offset.zero & size);
    final limit = (t * 1000).floor();
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        if (order(x, y) < limit) path.addRect(Rect.fromLTWH(x * cell, y * cell, cell, cell));
      }
    }
    return path;
  }

  @override
  bool shouldReclip(PixelClipper old) => old.t != t || old.cell != cell;
}
