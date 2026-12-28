/// Gängige Papierformate, Maße im Hochformat in Punkt.
const paperFormats = <String, (double, double)>{
  'A3': (841.89, 1190.55),
  'A4': (595.28, 841.89),
  'A5': (419.53, 595.28),
  'B4': (708.66, 1000.63),
  'B5': (498.90, 708.66),
  'Letter': (612, 792),
  'Legal': (612, 1008),
  'Tabloid': (792, 1224),
};

/// Name des Formats zu [w] × [h] (egal ob hoch oder quer), sonst `null`.
String? paperName(double w, double h) {
  final a = w < h ? w : h, b = w < h ? h : w;
  for (final e in paperFormats.entries) {
    if ((e.value.$1 - a).abs() < 4 && (e.value.$2 - b).abs() < 4) return e.key;
  }
  return null;
}
