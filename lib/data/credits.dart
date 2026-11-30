/// Freie Software und Daten, die in Feder gebündelt sind (nur geprüfte Angaben
/// aus den mitgelieferten Lizenzdateien). Die Lizenzen aller übrigen Pakete
/// zeigt die Lizenzseite der App (Einstellungen → Lizenzen).
class Credit {
  const new(this.name, this.license, this.note);
  final String name;
  final String license;
  final String note;
}

const federCredits = <Credit>[
  Credit('Saber (Adil Hanney und Mitwirkende)', 'GPL-3.0', 'Grundlage von Feder'),
  Credit('Liberation Fonts', 'SIL OFL 1.1', 'Schriften im Textdokument'),
  Credit('Carlito', 'SIL OFL 1.1', 'Schrift im Textdokument'),
  Credit('Atkinson Hyperlegible Next', 'SIL OFL', 'Oberflächenschrift'),
  Credit('Dekko, Fira Mono, Neucha', 'SIL OFL', 'Schriften für Notizen'),
  Credit('de_DE_frami (Rechtschreibwörterbuch)', 'GPL 2 oder 3', 'Basis igerman98'),
  Credit('pdfrx, pdfrx_engine, pdfium_dart', 'MIT', 'PDF-Anzeige und Anbindung an PDFium'),
  Credit('PDFium (Binärpaket von bblanchon/pdfium-binaries)', 'siehe Lizenzseite', 'Lizenz und Drittcode noch nicht einzeln geprüft'),
  Credit('Flutter und weitere Pakete', 'siehe Lizenzseite', 'vollständige Liste in den Einstellungen'),
];
