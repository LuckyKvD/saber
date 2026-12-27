import 'package:saber/data/move/health_findings.dart';

/// Ein Begriff in einfacher Sprache: wofür er steht und was eine Abweichung bedeuten kann.
class Meaning {
  const Meaning(this.pattern, this.name, this.what, [this.high = '', this.low = '']);
  final String pattern, name, what, high, low;
}

/// Feste, allgemeine Erklärungen. Sie ersetzen keine Einschätzung der Praxis.
abstract class HealthExplain {
  // Die Reihenfolge zählt: Genaueres steht vor Allgemeinerem.
  static const lab = [
    Meaning('neutro', 'Neutrophile (Teil der weißen Blutkörperchen)', 'Die schnelle Abwehr vor allem gegen Bakterien.', 'Oft Infekt, Entzündung oder Stress.', 'Abwehr geschwächt.'),
    Meaning('lymph', 'Lymphozyten (Teil der weißen Blutkörperchen)', 'Gezielte Abwehr, vor allem gegen Viren.', 'Oft ein Virusinfekt.', 'Etwa nach Belastung oder durch Medikamente.'),
    Meaning('monozyt', 'Monozyten (Teil der weißen Blutkörperchen)', 'Fresszellen, die Erreger und Zellreste beseitigen.', 'Oft in der Erholung nach Infekten.', 'Meist ohne Bedeutung.'),
    Meaning('eosin', 'Eosinophile (Teil der weißen Blutkörperchen)', 'Abwehr gegen Parasiten, aktiv bei Allergien.', 'Oft Allergie oder Asthma.', 'Meist ohne Bedeutung.'),
    Meaning('basoph', 'Basophile (Teil der weißen Blutkörperchen)', 'Kleine Gruppe, die bei Allergien Botenstoffe wie Histamin freisetzt.', 'Zum Beispiel bei Allergien oder Entzündungen.', 'Meist ohne Bedeutung.'),
    Meaning('retikul', 'Junge rote Blutkörperchen (Retikulozyten)', 'Zeigen, wie fleißig das Knochenmark Blut nachbildet.', 'Blut wird verstärkt nachgebildet.', 'Zu wenig Nachschub.'),
    Meaning(r'\brdw|erythrozytenverteil', 'Größenunterschiede der roten Blutkörperchen (RDW)', 'Wie verschieden groß die roten Blutkörperchen sind.', 'Kann zu einem Mangel an Eisen oder Vitaminen passen.', 'Ohne Bedeutung.'),
    Meaning(r'\bmpv\b|plättchenvolumen', 'Größe der Blutplättchen (MPV)', 'Wie groß die Blutplättchen im Mittel sind.', 'Viele junge Plättchen.', 'Meist ohne Bedeutung.'),
    Meaning('mikroalbumin|albumin.{0,12}urin', 'Eiweiß im Urin (Mikroalbumin)', 'Frühes Zeichen, ob die Nieren belastet sind.', 'Die Nieren sind belastet; kontrollieren lassen.'),
    Meaning('cystatin', 'Cystatin C', 'Zweiter Messwert für die Filterleistung der Niere, unabhängig von Muskeln.', 'Die Nieren filtern schwächer.'),
    Meaning('chlorid', 'Chlorid', 'Teil des Salzes, wichtig für Wasser- und Säurehaushalt.', 'Zum Beispiel bei Flüssigkeitsmangel.', 'Zum Beispiel bei Erbrechen oder Entwässerung.'),
    Meaning(r'phosphat(?!ase)|phosphor', 'Phosphat', 'Baustoff für Knochen und Energie der Zellen.', 'Oft bei schwachen Nieren.', 'Zum Beispiel bei Mangelernährung.'),
    Meaning(r'\bldh\b|laktatdehydro', 'LDH', 'Enzym, das in fast allen Zellen steckt.', 'Irgendwo gehen vermehrt Zellen zugrunde; Zusammenhang prüfen.'),
    Meaning(r'\bck\b|kreatinkinase|creatinkinase|ck-mb', 'Muskelenzym (CK)', 'Gelangt ins Blut, wenn Muskeln beansprucht oder verletzt sind.', 'Oft Sport; auch Muskel- oder Herzschaden möglich.'),
    Meaning('cholinesterase|^che\\b', 'Cholinesterase', 'Enzym aus der Leber; zeigt, wie gut sie Eiweiße herstellt.', 'Oft bei Übergewicht oder Fettleber.', 'Leber prüfen lassen.'),
    Meaning('troponin', 'Troponin', 'Eiweiß aus dem Herzmuskel; Warnzeichen für Herzschäden.', 'Sofort ärztlich abklären.'),
    Meaning('bnp', 'Herzschwäche-Wert (BNP)', 'Steigt, wenn das Herz stark gedehnt und belastet wird.', 'Hinweis auf eine Herzschwäche; abklären.'),
    Meaning('homocystein', 'Homocystein', 'Zwischenprodukt im Eiweißstoffwechsel.', 'Belastet die Gefäße; oft Mangel an B-Vitaminen.'),
    Meaning('fibrinogen', 'Fibrinogen', 'Eiweiß für die Blutgerinnung.', 'Zum Beispiel bei Entzündungen.', 'Blutungsneigung möglich.'),
    Meaning(r'\ba?ptt\b', 'Gerinnungszeit (PTT)', 'Wie lange ein Teil der Blutgerinnung braucht.', 'Blut gerinnt langsamer.', 'Meist ohne Bedeutung.'),
    Meaning('zink', 'Zink', 'Wichtig für Abwehr, Haut und Wundheilung.', 'Meist durch Tabletten.', 'Mangel.'),
    Meaning('selen', 'Selen', 'Spurenelement für Zellschutz und Schilddrüse.', 'Meist durch Tabletten.', 'Mangel.'),
    Meaning('testosteron', 'Testosteron', 'Geschlechtshormon für Muskeln, Knochen, Antrieb und Lust.', 'Ärztlich einordnen.', 'Kann müde und antriebslos machen.'),
    Meaning('cortisol|kortisol', 'Cortisol', 'Stresshormon; schwankt stark über den Tag.', 'Stress oder Medikamente.', 'Ärztlich abklären.'),
    Meaning('insulin', 'Insulin', 'Hormon, das den Zucker aus dem Blut in die Zellen bringt.', 'Die Zellen reagieren schlechter darauf.', 'Die Bauchspeicheldrüse bildet wenig.'),
    Meaning(r'parathormon|\bpth\b', 'Nebenschilddrüsenhormon', 'Regelt Calcium und Knochen.', 'Zum Beispiel bei Vitamin-D-Mangel.', 'Abklären.'),
    Meaning(r'immunglobulin|\big[agm]\b', 'Antikörper (Immunglobuline)', 'Abwehrstoffe gegen Erreger.', 'Infekt, Entzündung oder Leber.', 'Abwehr geschwächt.'),
    Meaning('hba1c', 'Langzeitzucker', 'Zeigt, wie hoch der Blutzucker in den letzten zwei bis drei Monaten im Mittel war.', 'Der Zucker war länger erhöht.', 'Selten ein Problem.'),
    Meaning('gluk|gluc|blutzucker|nüchternzucker', 'Blutzucker', 'Zucker im Blut zum Zeitpunkt der Abnahme.', 'Erhöht, wenn man gegessen hat oder der Körper Zucker schlecht verarbeitet.', 'Unterzucker, etwa nach langem Fasten.'),
    Meaning('non.?hdl', 'Cholesterin ohne HDL', 'Alles Cholesterin, das sich in Gefäßen ablagern kann.', 'Höheres Risiko für die Gefäße.'),
    Meaning('ldl', 'LDL, „schlechtes“ Cholesterin', 'Bringt Fett zu den Gefäßwänden; dort kann es sich ablagern.', 'Höheres Risiko für Herz und Gefäße.', 'Meist günstig.'),
    Meaning('hdl', 'HDL, „gutes“ Cholesterin', 'Räumt überschüssiges Fett aus den Gefäßen ab.', 'Meist günstig.', 'Weniger Schutz für die Gefäße.'),
    Meaning('cholest', 'Gesamtcholesterin', 'Alle Cholesterinarten zusammen.', 'Sinnvoll ist der Blick auf LDL und HDL.', 'Meist unbedenklich.'),
    Meaning('triglyc', 'Blutfette (Triglyzeride)', 'Fette aus dem Essen und aus der Leber.', 'Oft durch Zucker, Alkohol, Übergewicht oder nicht nüchtern.'),
    Meaning(r'lipoprotein|lp\(a\)', 'Lipoprotein(a)', 'Ein vererbtes Blutfett, das sich durch Lebensstil kaum ändert.', 'Höheres Gefäßrisiko; mit der Praxis besprechen.'),
    Meaning('mchc', 'Farbstoffdichte der roten Blutkörperchen', 'Wie dicht der rote Blutfarbstoff in den Zellen gepackt ist.', 'Allein meist ohne Bedeutung.', 'Kann zu Eisenmangel passen.'),
    Meaning(r'\bmch\b', 'Blutfarbstoff je rotes Blutkörperchen', 'Menge des Farbstoffs in einer Zelle.', 'Kann zu Mangel an Vitamin B12 oder Folsäure passen.', 'Kann zu Eisenmangel passen.'),
    Meaning(r'\bmcv\b', 'Größe der roten Blutkörperchen', 'Wie groß die roten Blutkörperchen im Mittel sind.', 'Zum Beispiel bei Vitamin-B12-Mangel oder Alkohol.', 'Zum Beispiel bei Eisenmangel.'),
    Meaning('hämoglobin|haemoglobin|hemoglobin|^hb\\b', 'Roter Blutfarbstoff', 'Transportiert den Sauerstoff im Blut.', 'Zum Beispiel bei wenig Trinken oder Rauchen.', 'Blutarmut, oft durch Eisenmangel.'),
    Meaning('hämatokrit|hkt', 'Anteil der Blutzellen', 'Wie viel vom Blut aus Zellen besteht.', 'Das Blut ist „dicker“, etwa bei Flüssigkeitsmangel.', 'Passt zu Blutarmut.'),
    Meaning('erythro', 'Rote Blutkörperchen', 'Tragen den Sauerstoff.', 'Zum Beispiel bei Flüssigkeitsmangel.', 'Blutarmut.'),
    Meaning('leuko|wbc', 'Weiße Blutkörperchen', 'Die Abwehrzellen des Körpers.', 'Oft eine Entzündung oder ein Infekt.', 'Abwehr geschwächt, etwa nach Infekten oder durch Medikamente.'),
    Meaning('thrombo|plt', 'Blutplättchen', 'Sorgen dafür, dass eine Wunde aufhört zu bluten.', 'Zum Beispiel nach Entzündungen.', 'Erhöhte Blutungsneigung möglich.'),
    Meaning('egfr|gfr|filtrationsrate', 'Filterleistung der Niere (geschätzt)', 'Wie viel Blut die Nieren je Minute reinigen.', 'Gut.', 'Die Nieren filtern schwächer; im Verlauf beobachten.'),
    Meaning('kreatinin', 'Kreatinin', 'Abfallstoff aus den Muskeln, den die Nieren ausscheiden.', 'Kann auf schwächere Nieren hinweisen; auch viel Muskelmasse erhöht ihn.', 'Meist ohne Bedeutung.'),
    Meaning('harnstoff|urea|bun', 'Harnstoff', 'Abfallstoff aus dem Eiweiß.', 'Viel Eiweiß, wenig Trinken oder schwächere Nieren.', 'Meist ohne Bedeutung.'),
    Meaning('harnsäure', 'Harnsäure', 'Entsteht beim Abbau von Zellen und aus Fleisch oder Bier.', 'Kann Gicht oder Nierensteine begünstigen.'),
    Meaning('natrium', 'Natrium (Salz)', 'Regelt den Wasserhaushalt.', 'Oft zu wenig getrunken.', 'Zum Beispiel durch Entwässerungstabletten; bei deutlicher Abweichung zum Arzt.'),
    Meaning('kalium', 'Kalium', 'Wichtig für Herz und Muskeln.', 'Kann den Herzrhythmus stören; bald abklären.', 'Kann den Herzrhythmus stören; bald abklären.'),
    Meaning('calcium|kalzium', 'Calcium', 'Baustoff für Knochen, wichtig für Muskeln und Nerven.', 'Abklären lassen.', 'Zum Beispiel bei Vitamin-D-Mangel.'),
    Meaning('magnesium', 'Magnesium', 'Wichtig für Muskeln und Nerven.', 'Selten, etwa bei schwachen Nieren.', 'Kann Krämpfe begünstigen.'),
    Meaning(r'gpt|\balat?\b|alanin', 'Leberwert GPT (ALT)', 'Ein Enzym, das vor allem bei gereizten Leberzellen ins Blut gelangt.', 'Die Leber ist gereizt, etwa durch Fettleber, Alkohol oder Medikamente.'),
    Meaning(r'got|\basat?\b|aspartat', 'Leberwert GOT (AST)', 'Enzym aus Leber und Muskeln.', 'Leber gereizt oder Muskeln stark beansprucht.'),
    Meaning('ggt|gamma', 'Leberwert Gamma-GT', 'Reagiert empfindlich auf Leber und Galle.', 'Oft durch Alkohol, Fettleber, Galle oder Medikamente.'),
    Meaning(r'phosphatase|\bap\b', 'Alkalische Phosphatase', 'Enzym aus Leber, Galle und Knochen.', 'Galle oder Knochenstoffwechsel prüfen lassen.'),
    Meaning('bilirubin', 'Bilirubin (Gallenfarbstoff)', 'Entsteht beim Abbau roter Blutkörperchen.', 'Leber oder Galle, oft auch harmlos vererbt.'),
    Meaning('lipase|amylase', 'Verdauungsenzym der Bauchspeicheldrüse', 'Hilft beim Verdauen.', 'Die Bauchspeicheldrüse kann gereizt sein.'),
    Meaning('albumin', 'Albumin', 'Das wichtigste Eiweiß im Blut.', 'Oft Flüssigkeitsmangel.', 'Leber, Niere oder Ernährung prüfen.'),
    Meaning('eiwei|protein gesamt|gesamtprotein', 'Gesamteiweiß', 'Alle Eiweiße im Blut.', 'Zum Beispiel Flüssigkeitsmangel oder Entzündung.', 'Ernährung, Leber oder Niere prüfen.'),
    Meaning(r'crp|c-reaktiv', 'Entzündungswert CRP', 'Steigt, wenn irgendwo im Körper eine Entzündung ist.', 'Entzündung oder Infekt.'),
    Meaning('bsg|senkung', 'Blutsenkung', 'Allgemeiner, langsamer Entzündungswert.', 'Entzündung möglich.'),
    Meaning('tsh', 'TSH', 'Steuerhormon für die Schilddrüse.', 'Die Schilddrüse arbeitet eher zu wenig.', 'Die Schilddrüse arbeitet eher zu viel.'),
    Meaning(r'ft3|ft4|\bt3\b|\bt4\b', 'Schilddrüsenhormon', 'Bestimmt, wie schnell der Stoffwechsel läuft.', 'Eher Überfunktion.', 'Eher Unterfunktion.'),
    Meaning('vitamin ?d|25-oh', 'Vitamin D', 'Wichtig für Knochen und Abwehr; die Haut bildet es im Sonnenlicht.', 'Zu viel durch Tabletten möglich.', 'Mangel, häufig im Winter.'),
    Meaning('b ?12|cobalamin', 'Vitamin B12', 'Wichtig für Nerven und Blutbildung.', 'Oft durch Tabletten, sonst abklären.', 'Kann müde machen und die Nerven stören.'),
    Meaning('fols', 'Folsäure', 'Wichtig für neue Zellen und Blut.', 'Meist unbedenklich.', 'Mangel.'),
    Meaning('ferritin', 'Eisenspeicher', 'Zeigt, wie voll die Eisenreserven sind.', 'Entzündung, Leber oder zu viel Eisen.', 'Eisenmangel.'),
    Meaning('transferrin', 'Eisentransport', 'Eiweiß, das Eisen durch das Blut trägt.', 'Kann zu Eisenmangel passen.', 'Kann zu Entzündungen passen.'),
    Meaning('eisen', 'Eisen', 'Baustoff für den roten Blutfarbstoff; schwankt über den Tag.', 'Allein wenig aussagekräftig.', 'Allein wenig aussagekräftig; der Eisenspeicher zählt mehr.'),
    Meaning('psa', 'Prostatawert PSA', 'Eiweiß aus der Prostata.', 'Nicht automatisch Krebs; ärztlich abklären.'),
    Meaning('inr|quick', 'Blutgerinnung', 'Zeigt, wie schnell das Blut gerinnt. Wichtig bei Blutverdünnern.', 'Bei INR: Blut gerinnt langsamer. Bei Quick: schneller.', 'Bei INR: Blut gerinnt schneller. Bei Quick: langsamer.'),
  ];

  static const ekg = [
    Meaning('sinusrhythmus', 'Regelmäßiger Normaltakt (Sinusrhythmus)', 'Der normale Herzschlag: Der Takt kommt von der richtigen Stelle im Herzen.'),
    Meaning('vorhofflimmern|afib', 'Vorhofflimmern', 'Die oberen Herzkammern zucken ungeordnet, der Puls ist unregelmäßig. Neu aufgetreten: zum Arzt.'),
    Meaning('tachykard', 'Schneller Herzschlag (Tachykardie)', 'Schneller Herzschlag, in Ruhe über 100 je Minute.'),
    Meaning('bradykard', 'Langsamer Herzschlag (Bradykardie)', 'Langsamer Herzschlag, unter 60 je Minute; bei Sportlichen oft normal.'),
    Meaning('arrhythm', 'Unregelmäßiger Herzschlag (Arrhythmie)', 'Unregelmäßiger Herzschlag.'),
    Meaning('extrasystol', 'Zusatzschlag (Extrasystole)', 'Ein zusätzlicher Herzschlag außer der Reihe, häufig harmlos.'),
    Meaning('p-well', 'P-Welle', 'Die kleine erste Zacke: Die oberen Herzkammern ziehen sich zusammen.'),
    Meaning('pq[- ]|pr[- ]', 'PQ-Zeit', 'Wie lange das Signal von den oberen zu den unteren Kammern braucht.'),
    Meaning('qrs', 'Kammerzacke (QRS)', 'Die große Zacke: Die unteren Herzkammern pumpen.'),
    Meaning('qtc|qt[- ]', 'QT-Zeit', 'Dauer, bis sich die Herzkammern elektrisch erholt haben.'),
    Meaning('t-well', 'T-Welle', 'Die Zacke nach dem Pumpen: Das Herz erholt sich.'),
    Meaning('st-streck|st-heb|st-senk', 'ST-Strecke', 'Abschnitt zwischen Pumpen und Erholung; Veränderungen muss ein Arzt prüfen.'),
    Meaning('lagetyp|herzachse', 'Richtung der Herzerregung (Lagetyp)', 'Die Richtung, in die das elektrische Signal im Herzen läuft.'),
    Meaning('av-block', 'Leitungsbremse zwischen Vorhof und Kammer (AV-Block)', 'Das Signal wird zwischen oben und unten gebremst.'),
    Meaning('schenkelblock', 'Verzögerte Leitungsbahn (Schenkelblock)', 'Eine Leitungsbahn in den unteren Kammern leitet verzögert.'),
  ];

  static const vaccines = [
    Meaning('tetanus|^td', 'Tetanus', 'Wundstarrkrampf, durch verschmutzte Wunden.'),
    Meaning('diphth|^td', 'Diphtherie', 'Schwere Infektion von Rachen und Atemwegen.'),
    Meaning('pertussis|keuchhusten|tdap', 'Pertussis', 'Keuchhusten.'),
    Meaning('polio|kinderlähm|ipv', 'Polio', 'Kinderlähmung.'),
    Meaning('masern|mumps|röteln|mmr', 'Masern, Mumps, Röteln', 'Ansteckende Viruskrankheiten.'),
    Meaning('fsme|zecke', 'FSME', 'Hirnhautentzündung durch Zeckenstiche.'),
    Meaning('grippe|influenza', 'Grippe', 'Die echte Grippe; Impfung jedes Jahr neu.'),
    Meaning('covid|corona', 'Covid-19', 'Coronavirus.'),
    Meaning('pneumo', 'Pneumokokken', 'Bakterien, die Lungenentzündung auslösen können.'),
    Meaning('gürtel|zoster', 'Gürtelrose', 'Schmerzhafter Ausschlag durch das Windpocken-Virus.'),
    Meaning('hepatitis|hep ', 'Hepatitis', 'Leberentzündung durch Viren.'),
    Meaning('rsv', 'RSV', 'Atemwegsvirus, gefährlich für Ältere und Babys.'),
  ];

  /// Weitere Begriffe, die in Berichten vorkommen.
  static const general = [
    Meaning('herzfrequenzvariab|hrv|rmssd', 'Herzfrequenzvariabilität (HRV)', 'Wie stark der Abstand zwischen den Herzschlägen schwankt; mehr Schwankung spricht eher für Erholung.'),
    Meaning('vo2', 'VO2max', 'Wie viel Sauerstoff der Körper bei Belastung höchstens nutzen kann; ein Maß für die Ausdauer.'),
    Meaning('bmi|body.?mass', 'BMI', 'Verhältnis von Gewicht zu Körpergröße; sagt nichts über Muskeln oder Fett.'),
    Meaning('systol|diastol|blutdruck', 'Blutdruck (oben/unten)', 'Oben: Druck, wenn das Herz pumpt. Unten: Druck in der Pause.'),
    Meaning('ruhepuls', 'Ruhepuls', 'Herzschläge je Minute in Ruhe.'),
    Meaning('sauerstoffsätt|spo2', 'Sauerstoffsättigung', 'Anteil des roten Blutfarbstoffs, der Sauerstoff trägt.'),
    Meaning('sonograph|ultraschall', 'Ultraschall (Sonographie)', 'Bild aus dem Körperinneren mit Schallwellen, ohne Strahlen.'),
    Meaning(r'\bmrt\b|kernspin', 'MRT (Kernspin)', 'Schnittbilder mit einem Magnetfeld, ohne Röntgenstrahlen.'),
    Meaning(r'\bct\b|computertomo', 'CT', 'Schnittbilder mit Röntgenstrahlen.'),
    Meaning('hypertonie', 'Bluthochdruck (Hypertonie)', 'Der Druck in den Gefäßen ist dauerhaft zu hoch.'),
    Meaning('anämie', 'Blutarmut (Anämie)', 'Zu wenig roter Blutfarbstoff.'),
    Meaning('insuffizienz', 'Schwäche eines Organs (Insuffizienz)', 'Ein Organ oder eine Klappe arbeitet nicht vollständig.'),
    Meaning('stenose', 'Verengung (Stenose)', 'Ein Gefäß, Kanal oder eine Klappe ist enger als normal.'),
  ];

  /// Alle im Text vorkommenden Begriffe; Treffer zählen nur am Wortanfang.
  static List<Meaning> terms(String text) => [
    for (final m in [...ekg, ...general, ...lab])
      if (RegExp('(?<![a-zäöüß])(?:${m.pattern.replaceAll('^', '')})', caseSensitive: false).hasMatch(text)) m,
  ];

  static bool _hit(Meaning m, String text) => RegExp(m.pattern, caseSensitive: false).hasMatch(text);

  static Meaning? labMeaning(String name) => lab.where((m) => _hit(m, name)).firstOrNull;

  /// Die im Text vorkommenden EKG-Begriffe.
  static List<Meaning> ekgTerms(String text) => [for (final m in ekg) if (_hit(m, text)) m];

  static String vaccine(String name) => [for (final m in vaccines) if (_hit(m, name)) m.what].join(' ');

  /// Wie der Wert zum Bereich auf dem Laborblatt liegt und was das heißen kann.
  static String verdict(LabValue v) {
    final m = labMeaning(v.name);
    if (v.low == null && v.high == null) return 'Auf dem Blatt steht kein Bereich zum Vergleichen.';
    if (v.high != null && v.value > v.high!) return 'Zu hoch. ${m?.high ?? ''}'.trim();
    if (v.low != null && v.value < v.low!) return 'Zu niedrig. ${m?.low ?? ''}'.trim();
    return 'Im Bereich.';
  }

  /// „Name: wofür. Dein Wert: Einordnung.“ Unbekannte Werte erklärt die KI im Befundtext.
  static String sentence(LabValue v) {
    final m = labMeaning(v.name);
    return '${v.name}${m == null || m.name == v.name ? '' : ' = ${m.name}'}. ${m == null ? 'Siehe Einschätzung im Befund.' : m.what} Dein Wert ${v.text}: ${verdict(v)}';
  }
}
