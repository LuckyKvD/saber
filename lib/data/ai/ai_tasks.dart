/// Aufträge an die KI: Anweisungstexte (Deutsch) für Dokumente und Tabellen.
/// Wie die Antwort zu behandeln ist: Fließtext, genau eine Formel oder Zellen
/// (Tabulator-Tabelle, die in die Auswahl zurückgeschrieben werden kann).
enum AiKind { text, formula, cells }

class AiTask {
  const AiTask(this.id, this.label, this.instruction, {this.kind = AiKind.text});
  final String id;
  final String label;
  final String instruction;
  final AiKind kind;
}

/// Die KI-Antwort zu einem Auftrag samt Auftrag (für den Aufrufer).
class AiOutcome {
  const AiOutcome(this.task, this.text);
  final AiTask task;
  final String text;
}

/// Zieht die Formel aus einer Antwort der KI: erste Zeile, die mit `=` beginnt
/// (auch hinter „Formel:“, Aufzählungszeichen oder Rückwärts-Hochkommas). Der Rest ist der Hinweis.
class AiFormula {
  const AiFormula(this.formula, this.note);
  final String formula;
  final String note;

  static AiFormula? parse(String answer) {
    final lines = answer.replaceAll('\r\n', '\n').split('\n');
    String? found;
    final rest = <String>[];
    for (final raw in lines) {
      final l = raw.trim();
      if (l.startsWith('```')) continue;
      if (found == null) {
        var t = l.replaceFirst(RegExp(r'^(?:[-*•]\s*)?(?:\*\*)?(?:korrigierte\s+)?formel\s*(?:\*\*)?\s*:\s*(?:\*\*)?\s*', caseSensitive: false), '');
        t = t.replaceAll('`', '').trim();
        if (t.startsWith('=') && t.length > 1) {
          found = t;
          continue;
        }
      }
      if (l.isNotEmpty || rest.isNotEmpty) rest.add(l);
    }
    if (found == null) return null;
    return AiFormula(found, rest.join('\n').trim());
  }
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

const _mailBase =
    'Du bist ein Lektor für deutsche E-Mails. Antworte ausschließlich mit dem bearbeiteten '
    'Mailtext, ohne Einleitung, Erklärung oder Anführungszeichen drumherum. Behalte Absätze '
    '(Zeilenumbrüche) bei. Erfinde keine Inhalte, Zahlen, Namen oder Termine. Lass Anrede und '
    'Grußformel nur weg oder ändere sie nur, wenn der Auftrag es verlangt.';

/// KI-Aufträge für das Schreiben von E-Mails.
const mailTasks = <AiTask>[
  AiTask('proof', 'Rechtschreibung und Grammatik prüfen',
      '$_mailBase Korrigiere nur Rechtschreibung, Grammatik und Zeichensetzung. Stil und Wortwahl bleiben.'),
  AiTask('proof-emoji', 'Rechtschreibung und Grammatik prüfen, mit vielen Emojis anreichern',
      '$_mailBase Korrigiere Rechtschreibung, Grammatik und Zeichensetzung und reichere den Text '
      'reichlich mit passenden Emojis an: mehrere pro Absatz, gern am Satzende und an Schlüsselwörtern, '
      'abwechslungsreich und zum Inhalt passend. Anrede und Grußformel bleiben ohne Emoji. Wortwahl und Inhalt bleiben.'),
  AiTask('professional', 'Professionell umformulieren',
      '$_mailBase Formuliere den Text professionell, sachlich und höflich um (Sie-Form, wenn der Text es nicht anders vorgibt), ohne den Inhalt zu ändern.'),
  AiTask('casual', 'Locker umformulieren',
      '$_mailBase Formuliere den Text locker, freundlich und natürlich um (wie unter Bekannten, aber nicht albern), ohne den Inhalt zu ändern.'),
  AiTask('free', 'Freie Anweisung (Wunsch unten eintragen)',
      '$_mailBase Setze den „Zusätzlichen Wunsch“ des Nutzers am Text um. Fehlt der Wunsch, gib den Text unverändert zurück.'),
];

const _formulaFormat =
    'Antworte in genau diesem Format: Erste Zeile nur die Formel, beginnend mit = in deutscher '
    'Schreibweise (Funktionsnamen wie SUMME, WENN, SVERWEIS; Argumente durch ";" getrennt; Dezimalkomma; '
    'Bezüge passend zu den gelieferten Zellen). Danach eine Leerzeile und höchstens zwei kurze Sätze '
    'dazu (was geändert wurde oder was sie tut). Keine Markdown-Zeichen, keine weitere Erklärung.';

const sheetTasks = <AiTask>[
  AiTask('fix', 'Formel prüfen und korrigieren',
      'Du bekommst Tabellenzellen (Spalten durch Tabulator, Zeilen durch Zeilenumbruch), die erste Zelle '
      'enthält eine Formel. Prüfe sie auf Fehler (falsche Funktion, Bezug, Klammer, Trennzeichen). '
      'Ist sie richtig, gib sie unverändert zurück und sag das. $_formulaFormat',
      kind: AiKind.formula),
  AiTask('explain', 'Kurz erklären, was die Daten zeigen',
      'Du bekommst Tabellenzellen, Spalten durch Tabulator, Zeilen durch Zeilenumbruch. '
      'Erkläre auf Deutsch in höchstens fünf kurzen Stichpunkten, was sie enthalten oder bei einer Formel '
      'tut, und weise auf Fehler hin. Keine erfundenen Werte, kein Fließtext, keine Wiederholung der Eingabe.'),
  AiTask('formula', 'Formel vorschlagen',
      'Du bekommst Tabellenzellen und einen Wunsch. Schlage eine passende Formel vor. $_formulaFormat',
      kind: AiKind.formula),
  AiTask('proof', 'Texte in den Zellen korrigieren',
      'Du bekommst Tabellenzellen, Spalten durch Tabulator, Zeilen durch Zeilenumbruch. '
      'Korrigiere Rechtschreibung und Grammatik der Textzellen. Zahlen, Formeln (beginnen mit =) '
      'und Leerzellen bleiben unverändert. Gib exakt dieselbe Struktur (gleiche Zeilen- und '
      'Spaltenzahl, Tabulatoren) zurück, ohne Erklärung.',
      kind: AiKind.cells),
];

/// Baut die Nutzernachricht aus Text und optionalem Zusatzwunsch.
String aiUserMessage(String text, {String? wish}) {
  final w = wish?.trim() ?? '';
  return w.isEmpty ? text : 'Zusätzlicher Wunsch: $w\n\n---\n$text';
}
