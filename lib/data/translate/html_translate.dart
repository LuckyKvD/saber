/// Schützt eingebettete Bilddaten (data:-Adressen) vor der Übersetzung:
/// sie wären riesig und müssen unverändert bleiben.
class MaskedHtml {
  MaskedHtml(this.html, this.parts);
  final String html;
  final List<String> parts;

  static final _data = RegExp(r'data:[^"\x27\s)]+', caseSensitive: false);

  static MaskedHtml mask(String input) {
    final parts = <String>[];
    final out = input.replaceAllMapped(_data, (m) {
      parts.add(m.group(0)!);
      return 'data:feder-mask-${parts.length - 1}';
    });
    return MaskedHtml(out, parts);
  }

  /// Setzt die Originaldaten wieder ein.
  String restore(String translated) => translated.replaceAllMapped(
    RegExp(r'data:feder-mask-(\d+)'),
    (m) {
      final i = int.parse(m.group(1)!);
      return i < parts.length ? parts[i] : m.group(0)!;
    },
  );
}
