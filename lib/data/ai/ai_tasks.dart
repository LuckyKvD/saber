/// Aufträge an die KI: Anweisungstexte (Deutsch) für Dokumente und Tabellen.
class AiTask {
  const AiTask(this.id, this.label, this.instruction);
  final String id;
  final String label;
  final String instruction;
}

const _base =
    'Du bist ein Lektor für deutsche Texte. Antworte ausschließlich mit dem '
    'bearbeiteten Text, ohne Einleitung, Erklärung oder Anführungszeichen drumherum. '
    'Behalte Absätze (Zeilenumbrüche) bei. Erfinde keine Inhalte, Zahlen oder Namen.';

const docTasks = <AiTask>[
  AiTask('proof', 'Korrigieren (Rechtschreibung, Grammatik)',
      '$_base Korrigiere nur Rechtschreibung, Grammatik und Zeichensetzung. Stil und Wortwahl bleiben.'),
  AiTask('rewrite', 'Umformulieren (besser lesbar)',
      '$_base Formuliere den Text klarer und flüssiger um, ohne den Inhalt zu ändern.'),
  AiTask('short', 'Kürzen',
      '$_base Kürze den Text auf das Wesentliche, ohne Inhalt zu verfälschen.'),
  AiTask('formal', 'Förmlicher',
      '$_base Formuliere den Text förmlicher und höflicher (Sie-Form, sachlich).'),
  AiTask('friendly', 'Freundlicher',
      '$_base Formuliere den Text freundlicher und persönlicher.'),
];

const sheetTasks = <AiTask>[
  AiTask('proof', 'Texte in den Zellen korrigieren',
      'Du bekommst Tabellenzellen, Spalten durch Tabulator, Zeilen durch Zeilenumbruch. '
      'Korrigiere Rechtschreibung und Grammatik der Textzellen. Zahlen, Formeln (beginnen mit =) '
      'und Leerzellen bleiben unverändert. Gib exakt dieselbe Struktur (gleiche Zeilen- und '
      'Spaltenzahl, Tabulatoren) zurück, ohne Erklärung.'),
  AiTask('explain', 'Erklären, was die Daten zeigen',
      'Du bekommst Tabellenzellen, Spalten durch Tabulator, Zeilen durch Zeilenumbruch. '
      'Beschreibe knapp auf Deutsch, was die Tabelle enthält, und weise auf Auffälligkeiten oder '
      'mögliche Fehler hin. Keine erfundenen Werte.'),
  AiTask('formula', 'Formel vorschlagen',
      'Du bekommst Tabellenzellen und einen Wunsch. Schlage eine Formel in deutscher '
      'Excel-Syntax vor (Funktionsnamen wie SUMME, WENN, SVERWEIS; Argumente getrennt durch ";"; '
      'Dezimalkomma). Nenne die Formel in einer eigenen Zeile und erkläre sie in ein bis zwei Sätzen.'),
];

/// Baut die Nutzernachricht aus Text und optionalem Zusatzwunsch.
String aiUserMessage(String text, {String? wish}) {
  final w = wish?.trim() ?? '';
  return w.isEmpty ? text : 'Zusätzlicher Wunsch: $w\n\n---\n$text';
}
