import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';

/// Farben der Konten für den schmalen Randstreifen in den Maillisten.
abstract final class MailColors {
  /// Unterscheidbare, kräftige Farben (ARGB), gut auf hellem und dunklem Grund.
  static const palette = <int>[
    0xFF1E88E5, // Blau
    0xFF43A047, // Grün
    0xFFFB8C00, // Orange
    0xFF8E24AA, // Violett
    0xFFE53935, // Rot
    0xFF00ACC1, // Türkis
    0xFFFDD835, // Gelb
    0xFF6D4C41, // Braun
  ];

  /// Stabile Vorgabe aus der Kennung (für Konten ohne gewählte Farbe).
  static int autoFor(String accountId) {
    var h = 2166136261;
    for (final c in accountId.codeUnits) {
      h = ((h ^ c) * 16777619) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }

  /// Gewählte Farbe oder die Vorgabe.
  static Color of(MailAccount a) => Color(a.color ?? autoFor(a.id));

  /// Farbe für eine Kontokennung aus der Kontenliste (unbekannt: Vorgabe aus der Kennung).
  static Color forId(Iterable<MailAccount> accounts, String id) {
    for (final a in accounts) {
      if (a.id == id) return of(a);
    }
    return Color(autoFor(id));
  }

  /// Erste Palettenfarbe, die noch kein anderes Konto nutzt (für neue Konten).
  static int firstUnused(Iterable<MailAccount> accounts) {
    final used = {for (final a in accounts) a.color ?? autoFor(a.id)};
    for (final c in palette) {
      if (!used.contains(c)) return c;
    }
    return palette[accounts.length % palette.length];
  }

  /// Zeile mit schmalem Farbstreifen am linken Rand.
  static Widget strip(Color color, Widget child) => DecoratedBox(
    decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4))),
    child: child,
  );
}
