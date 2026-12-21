import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Seitenbereich beim Import eines PDFs in eine Notiz (1-basiert, beide Grenzen eingeschlossen).
class PdfImportRange {
  const PdfImportRange(this.from, this.to);

  final int from, to;

  int get count => to - from + 1;

  /// Ab dieser Seitenzahl fragt Feder nach einem Bereich, statt alles anzulegen.
  static const askAbove = 200;

  /// Vorschlag für den Bereich bei [total] Seiten.
  static PdfImportRange suggest(int total) => PdfImportRange(1, total > askAbove ? askAbove : total);

  /// Grenzen auf 1 bis [total] bringen; vertauschte Grenzen werden getauscht. `null`, wenn nichts übrig bleibt.
  static PdfImportRange? clamp(int total, int? from, int? to) {
    if (total < 1) return null;
    var a = (from ?? 1).clamp(1, total);
    var b = (to ?? total).clamp(1, total);
    if (a > b) {
      final t = a;
      a = b;
      b = t;
    }
    return PdfImportRange(a, b);
  }

  /// Bis zu dieser Zahl neu angelegter Seiten gibt es für jede Seite einen Rückgängig-Eintrag.
  /// Darüber nicht: Tausende Einträge würden den Arbeitsspeicher füllen.
  static const undoUpTo = 50;
}

/// Fragt nach dem Seitenbereich. `null` = abgebrochen.
Future<PdfImportRange?> askPdfImportRange(BuildContext context, int total) {
  final s = PdfImportRange.suggest(total);
  final from = TextEditingController(text: '${s.from}');
  final to = TextEditingController(text: '${s.to}');
  return showDialog<PdfImportRange>(useRootNavigator: false, 
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Großes PDF'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Dieses PDF hat $total Seiten. Jede Seite wird zu einer Notizseite; sehr viele Seiten machen das Notizbuch '
            'langsam. Lege besser einen Bereich an. Weitere Seiten kannst du danach mit demselben PDF und dem nächsten '
            'Bereich anhängen.',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(contextMenuBuilder: federContextMenu, 
                  key: const Key('pdf-range-from'),
                  controller: from,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Von Seite'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(contextMenuBuilder: federContextMenu, 
                  key: const Key('pdf-range-to'),
                  controller: to,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Bis Seite'),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('pdf-range-ok'),
          onPressed: () => Navigator.pop(
            c,
            PdfImportRange.clamp(total, int.tryParse(from.text.trim()), int.tryParse(to.text.trim())),
          ),
          child: const Text('Anlegen'),
        ),
      ],
    ),
  );
}
