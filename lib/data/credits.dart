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
  Credit('flutter_quill (Fork von adil192)', 'MIT', 'Texteditor der Dokumente'),
  Credit('pdf, printing', 'Apache-2.0', 'PDF-Export und Drucken'),
  Credit('enough_mail', 'MPL-2.0', 'E-Mail (IMAP/SMTP), unverändert genutzt'),
  Credit('webview_flutter', 'BSD-3-Clause', 'Eingebauter Browser'),
  Credit('Drachen-Bilder (assets/dragon)', 'eigene Bilder des Besitzers von Feder', 'Bildbögen für den kleinen Drachen, vom Besitzer bereitgestellt'),
  Credit('whisper.cpp und ggml', 'MIT', 'Offline-Spracherkennung (in die App eingebaut)'),
  Credit('Whisper-Modelle (OpenAI, Umwandlung von ggerganov)', 'MIT', 'werden auf Wunsch von Hugging Face geladen, nicht in der App'),
  Credit('Bouncy Castle (bcprov)', 'MIT', 'Argon2id (Passwort-Ableitung)'),
  Credit('Google ML Kit (Digital Ink, Übersetzen, Sprache erkennen)', 'ML-Kit-Nutzungsbedingungen von Google', 'auf dem Gerät; kein freier Quelltext'),
  Credit('AndroidX, Media3, Material Components, Kotlin', 'Apache-2.0', 'Android-Bausteine und Videowiedergabe'),
  Credit('flutter_epub_viewer (mit epub.js)', 'BSD/MIT', 'EPUB-Anzeige in der Lesestube'),
  Credit('SQLite3MultipleCiphers', 'MIT', 'verschlüsselte Mail-Datenbank'),
  Credit('OpenStreetMap', 'Daten: ODbL', 'Karte im Tagebuch, © OpenStreetMap-Mitwirkende'),
  Credit('TMDB', 'API-Nutzungsbedingungen', 'This product uses the TMDB API but is not endorsed or certified by TMDB.'),
  Credit('Open-Meteo', 'Daten: CC BY 4.0', 'Wetterdaten von open-meteo.com'),
  Credit('PDFium (PDF-Engine hinter pdfrx)', 'Apache-2.0', 'PDF-Darstellung; Binärpaket von bblanchon/pdfium-binaries (MIT)'),
  Credit('Flutter und weitere Pakete', 'siehe Lizenzseite', 'vollständige Liste in den Einstellungen'),
];
