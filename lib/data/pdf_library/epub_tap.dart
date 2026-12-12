/// EPUB-Ansicht: Tipp auf den linken oder rechten Rand blättert (wie im PDF-Leser: links 30 %, rechts 30 %).
class EpubTap {
  const EpubTap._();

  static const edge = 0.3;

  /// Die WebView meldet Koordinaten entweder als Anteil (0 bis 1) oder in Bildpunkten; [width] ist die Breite der Ansicht.
  static double fraction(double v, double width) => v <= 1.0 || width <= 0 ? v : (v / width).clamp(0.0, 1.0);

  /// -1 = zurück, 1 = weiter, 0 = Mitte, `null` = kein Tipp (Wischen oder langes Verschieben, Auswahl).
  static int? zone({required double downX, required double downY, required double upX, required double upY, required double width, required double height}) {
    final dx = fraction(upX, width) - fraction(downX, width);
    final dy = (height <= 0 || upY <= 1.0 ? upY : upY / height) - (height <= 0 || downY <= 1.0 ? downY : downY / height);
    if (dx.abs() > 0.03 || dy.abs() > 0.03) return null;
    final x = fraction(upX, width);
    if (x < edge) return -1;
    if (x > 1 - edge) return 1;
    return 0;
  }
}
