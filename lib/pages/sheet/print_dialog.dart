import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_pdf.dart';

/// Ergebnis des Druckdialogs: Einstellungen und was damit geschehen soll.
typedef PrintChoice = ({SheetPrintOptions options, bool share});

Future<PrintChoice?> showPrintDialog(
  BuildContext context, {
  required SheetPrintOptions initial,
  required bool hasSelection,
}) {
  final o = SheetPrintOptions(
    scope: initial.scope == PrintScope.selection && !hasSelection ? PrintScope.sheet : initial.scope,
    landscape: initial.landscape,
    fit: initial.fit,
    percent: initial.percent,
    gridlines: initial.gridlines,
    headings: initial.headings,
    header: initial.header,
    footer: initial.footer,
    margin: initial.margin,
    paper: initial.paper,
  );
  final percent = TextEditingController(text: '${o.percent}');
  final header = TextEditingController(text: o.header);
  final footer = TextEditingController(text: o.footer);
  return showDialog<PrintChoice>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        PrintChoice done(bool share) {
          o.percent = int.tryParse(percent.text) ?? 100;
          o.header = header.text;
          o.footer = footer.text;
          return (options: o, share: share);
        }

        return AlertDialog(
          title: const Text('Drucken / PDF'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<PrintScope>(
                    initialValue: o.scope,
                    decoration: const InputDecoration(labelText: 'Was drucken'),
                    items: [
                      DropdownMenuItem(
                        value: PrintScope.selection,
                        enabled: hasSelection,
                        child: Text(hasSelection ? 'Nur die markierten Zellen' : 'Nur die markierten Zellen (nichts markiert)'),
                      ),
                      const DropdownMenuItem(value: PrintScope.sheet, child: Text('Aktuelles Blatt')),
                      const DropdownMenuItem(value: PrintScope.all, child: Text('Alle Blätter')),
                    ],
                    onChanged: (v) => setState(() => o.scope = v ?? o.scope),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, label: Text('${o.paper} hoch'), icon: const Icon(Icons.stay_current_portrait)),
                      ButtonSegment(value: true, label: Text('${o.paper} quer'), icon: const Icon(Icons.stay_current_landscape)),
                    ],
                    selected: {o.landscape},
                    onSelectionChanged: (s) => setState(() => o.landscape = s.first),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PrintFit>(
                    initialValue: o.fit,
                    decoration: const InputDecoration(labelText: 'Größe'),
                    items: const [
                      DropdownMenuItem(value: PrintFit.none, child: Text('Maßstab in Prozent')),
                      DropdownMenuItem(value: PrintFit.page, child: Text('Alles auf eine Seite (füllt das Blatt)')),
                      DropdownMenuItem(value: PrintFit.width, child: Text('Alle Spalten auf eine Seite')),
                      DropdownMenuItem(value: PrintFit.height, child: Text('Alle Zeilen auf eine Seite')),
                    ],
                    onChanged: (v) => setState(() => o.fit = v ?? o.fit),
                  ),
                  if (o.fit == PrintFit.none)
                    TextField(contextMenuBuilder: federContextMenu, 
                      controller: percent,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Maßstab (%)', suffixText: '%'),
                    ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: o.gridlines,
                    onChanged: (v) => setState(() => o.gridlines = v ?? false),
                    title: const Text('Gitternetzlinien drucken'),
                  ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: o.headings,
                    onChanged: (v) => setState(() => o.headings = v ?? false),
                    title: const Text('Zeilen- und Spaltenüberschriften drucken'),
                  ),
                  TextField(contextMenuBuilder: federContextMenu, 
                    controller: header,
                    decoration: const InputDecoration(
                      labelText: 'Kopfzeile',
                      helperText: 'links|mitte|rechts, Platzhalter: {Blatt} {Datum} {Zeit} {Seite} {Seiten}',
                      helperMaxLines: 2,
                    ),
                  ),
                  TextField(contextMenuBuilder: federContextMenu, controller: footer, decoration: const InputDecoration(labelText: 'Fußzeile')),
                  const SizedBox(height: 10),
                  Text(
                    'Seitenumbrüche setzt du über langes Drücken auf einen Zeilen- oder Spaltenkopf. '
                    'Das PDF verlässt den geschützten Bereich von Feder und ist nicht verschlüsselt.',
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.of(c).pop(done(true)), child: const Text('PDF teilen')),
            FilledButton(onPressed: () => Navigator.of(c).pop(done(false)), child: const Text('Vorschau / Drucken')),
          ],
        );
      },
    ),
  );
}
